class_name StarProgress
extends RefCounted
## Progreso del hotel por estrellas (catálogo: StarLevels). El hotel empieza sin estrellas; en cada
## tick (`update`, lo llama GameState.tick al final) se miden las metas aún no tachadas de la
## siguiente estrella preguntando a lo que ya existe (habitaciones, huéspedes, personal, reputación y
## libro de cuentas, siempre en el nivel 0). Una meta cumplida **se tacha y se queda tachada** aunque
## el valor baje después, y las estrellas nunca se pierden. Con todas tachadas se gana la estrella:
## se anota su premio en el libro (`Ledger.Category.AWARD`) y se pasa a la siguiente. **Una estrella
## por llamada**: si la siguiente ya se cumple, se gana en el próximo tick.
##
## Desactivado (`StarLevels.disabled()`, lo que usa `GameState.new(...)`) no hace nada y no bloquea
## nada (`is_unlocked` siempre true). El bloqueo de muebles lo aplica BuildCommands con
## `stars_provider` = `get_stars`.

## Se tachó una meta: `star` es la estrella a la que pertenece (1..5) y `goal_index`, su posición en
## las metas de esa estrella.
signal goal_completed(star: int, goal_index: int)
## Se ganó una estrella: `stars` son las que tiene ahora (con `stars == max_stars()`, el final).
signal star_earned(stars: int)

## Planta de la calle: la de los puntos de llegada, desde donde se mide si se llega a la recepción.
## Las habitaciones se cuentan en todas las plantas.
const LEVEL: int = 0

var enabled: bool = false

var _levels: StarLevels
var _rooms: RoomRegistry
var _guests: GuestRegistry
var _staff: StaffRegistry
var _reputation: Reputation
var _ledger: Ledger
var _clock: GameClock
var _grid: GridMap2D
var _guest_rules: GuestRules
var _stars: int = 0
## Metas tachadas de la siguiente estrella: índice -> true.
var _done: Dictionary = {}
## El mejor día de ingresos por estancias visto hasta ahora (no baja: un día pasado no cambia).
var _best_day_income: int = 0
## El último día que se miró en el libro. No se guarda: al cargar empieza en el día del reloj, que es
## el que tenía la partida tras su último tick.
var _last_seen_day: int = 1


func _init(levels: StarLevels, rooms: RoomRegistry, guests: GuestRegistry, staff: StaffRegistry,
		reputation: Reputation, ledger: Ledger, clock: GameClock, grid: GridMap2D,
		guest_rules: GuestRules) -> void:
	_levels = levels
	_rooms = rooms
	_guests = guests
	_staff = staff
	_reputation = reputation
	_ledger = ledger
	_clock = clock
	_grid = grid
	_guest_rules = guest_rules
	enabled = levels.enabled
	_last_seen_day = clock.get_day()


func get_levels() -> StarLevels:
	return _levels


func get_stars() -> int:
	return _stars


## Las estrellas que se pueden conseguir (los niveles del catálogo).
func max_stars() -> int:
	return _levels.count()


## true si ya tiene todas las estrellas del catálogo.
func is_complete() -> bool:
	return enabled and _stars >= max_stars()


## true si el hotel tiene las estrellas que pide algo (siempre, con el progreso desactivado).
func is_unlocked(required_stars: int) -> bool:
	return not enabled or unlocked_stars() >= required_stars


## Las estrellas que cuentan para desbloquear: las que tiene o, con todas las del catálogo, el máximo
## posible. Así un catálogo con menos niveles (o vacío) no deja nada bloqueado para siempre. Es lo
## que GameState da a BuildCommands como `stars_provider`.
func unlocked_stars() -> int:
	return StarLevels.MAX_STARS if is_complete() else _stars


## La siguiente estrella por conseguir, o null si no queda ninguna (o está desactivado).
func next_level() -> StarLevel:
	if not enabled or is_complete():
		return null
	return _levels.get_level(_stars + 1)


## true si la meta `goal_index` de la siguiente estrella ya está tachada.
func is_goal_done(goal_index: int) -> bool:
	return _done.has(goal_index)


## El mejor día de ingresos por estancias (anticipos más liquidaciones; ni ventas ni devoluciones).
func best_day_income() -> int:
	return _best_day_income


## Lo que mide ahora mismo esa meta (para tacharla y para el panel).
func goal_value(goal: StarGoal) -> float:
	match goal.kind:
		StarGoal.Kind.OPERATIONAL_ROOMS:
			return float(_operational_rooms(goal.room_type).size())
		StarGoal.Kind.RECEPTION_REACHABLE:
			return 1.0 if _guests.is_reception_reachable(LEVEL) else 0.0
		StarGoal.Kind.STAFF_COUNT:
			var count: int = 0
			for member: StaffMember in _staff.get_members():
				if member.type_id == goal.staff_type:
					count += 1
			return float(count)
		StarGoal.Kind.GUESTS_SERVED:
			return float(_guests.total_left_happy)
		StarGoal.Kind.REPUTATION:
			return _reputation.get_value()
		StarGoal.Kind.DAY_INCOME:
			return float(maxi(_best_day_income, _stay_income(_clock.get_day())))
		StarGoal.Kind.COMFORT_ROOMS:
			return float(_comfort_rooms(goal.comfort_level))
	return 0.0


## Evalúa la siguiente estrella: tacha las metas que se cumplen y, si quedan todas tachadas, da la
## estrella y su premio. Desactivado o completo no hace nada.
func update() -> void:
	if not enabled:
		return
	_refresh_day_income()
	var level: StarLevel = next_level()
	if level == null:
		return
	var star: int = _stars + 1
	for i in range(level.goals.size()):
		if _done.has(i):
			continue
		if goal_value(level.goals[i]) >= level.goals[i].target:
			_done[i] = true
			goal_completed.emit(star, i)
	if _done.size() < level.goals.size():
		return
	_stars = star
	_done.clear()
	if level.reward > 0:
		_ledger.record(Ledger.Category.AWARD, level.reward, "Premio: %d estrella(s)" % _stars)
	star_earned.emit(_stars)


## Para partidas de versiones anteriores: mira todo el libro para el mejor día y da, en cascada, las
## estrellas cuyas metas ya se cumplen, **sin premios ni señales**; deja tachadas las metas que ya
## cumpla la siguiente. Devuelve cuántas estrellas reconoce.
func recognize_existing() -> int:
	if not enabled:
		return 0
	for day: int in _ledger.get_days():
		_best_day_income = maxi(_best_day_income, _stay_income(day))
	_last_seen_day = _clock.get_day()
	var recognized: int = 0
	var level: StarLevel = next_level()
	while level != null:
		for i in range(level.goals.size()):
			if not _done.has(i) and goal_value(level.goals[i]) >= level.goals[i].target:
				_done[i] = true
		if _done.size() < level.goals.size():
			break
		_stars += 1
		_done.clear()
		recognized += 1
		level = next_level()
	return recognized


## Solo para pruebas (comprobaciones con ventana): fija las estrellas y limpia las metas tachadas,
## sin premios ni señales.
func debug_set_stars(stars: int) -> void:
	_stars = clampi(stars, 0, max_stars())
	_done.clear()


## Solo para pruebas: tacha todas las metas de la siguiente estrella (se gana en el próximo update).
func debug_complete_goals() -> void:
	var level: StarLevel = next_level()
	if level == null:
		return
	for i in range(level.goals.size()):
		_done[i] = true


## Estado guardado: si está activo, las estrellas, las metas tachadas de la siguiente y el mejor día.
## El catálogo no se guarda (se lee de data/star_levels.json).
func serialize() -> Dictionary:
	var done: Array = []
	for index: int in _done.keys():
		done.append(index)
	done.sort()
	return {"enabled": enabled, "stars": _stars, "done": done, "best_day_income": _best_day_income}


## Restaura lo guardado (`enabled` lo lee antes SaveGame para elegir el catálogo). Es un error lo mal
## escrito (estrellas fuera de 0..5, metas negativas o repetidas, mejor día negativo); si el catálogo
## cambió, se recorta con un aviso: más estrellas que niveles (y entonces sin metas tachadas) o metas
## tachadas que la siguiente estrella ya no tiene.
func restore(data: Dictionary, reader: SaveReader) -> void:
	var where: String = "estrellas"
	var stars: int = reader.read_int(data, "stars", where, 0, StarLevels.MAX_STARS)
	var done_list: Array = reader.read_array(data, "done", where)
	var done: Dictionary = {}
	for i in range(done_list.size()):
		var index: int = reader.as_int(done_list[i], "%s.done[%d]" % [where, i], 0)
		if done.has(index):
			reader.fail("%s.done: la meta %d está repetida" % [where, index])
		done[index] = true
	var best: int = reader.read_int(data, "best_day_income", where, 0)
	_last_seen_day = _clock.get_day()
	if not reader.is_ok() or not enabled:
		return
	_best_day_income = best
	if stars > max_stars():
		reader.warn("La partida tenía %d estrella(s) y ahora hay %d: se recortan" % [stars, max_stars()])
		stars = max_stars()
		done.clear()
	_stars = stars
	_done.clear()
	var level: StarLevel = next_level()
	var goal_count: int = level.goals.size() if level != null else 0
	var indices: Array = done.keys()
	indices.sort()
	for index: int in indices:
		if index < goal_count:
			_done[index] = true
		else:
			reader.warn("La meta %d de la estrella %d ya no existe: se quita" % [index, _stars + 1])


## Ingresos por estancias de ese día.
func _stay_income(day: int) -> int:
	return _ledger.get_day_total(day, Ledger.Category.STAY_DEPOSIT) \
			+ _ledger.get_day_total(day, Ledger.Category.STAY_FINAL)


## Mira los días desde el último visto hasta hoy (ambos incluidos): un cobro anotado en el día que
## acaba de terminar también cuenta.
func _refresh_day_income() -> void:
	var today: int = _clock.get_day()
	for day in range(_last_seen_day, today + 1):
		_best_day_income = maxi(_best_day_income, _stay_income(day))
	_last_seen_day = today


## Las habitaciones operativas de ese tipo, en todas las plantas del hotel.
func _operational_rooms(type_id: StringName) -> Array[Room]:
	var result: Array[Room] = []
	for level: int in _grid.get_levels():
		for room: Room in _rooms.get_rooms(level):
			if room.type_id == type_id and _rooms.get_status(room).is_operational():
				result.append(room)
	return result


## Los dormitorios operativos cuyo nivel de confort es ese o uno mayor.
func _comfort_rooms(level_name: String) -> int:
	var count: int = 0
	for room: Room in _operational_rooms(GuestRegistry.BEDROOM_TYPE):
		var type: RoomType = _rooms.get_type_of(room)
		if type == null:
			continue
		var wanted: int = -1
		for i in range(type.comfort_levels.size()):
			if type.comfort_levels[i].name == level_name:
				wanted = i
		if wanted < 0:
			continue
		var comfort: int = RoomComfort.of(room, type, _grid, _rooms, _guest_rules.needs_enabled)
		var reached: RoomType.ComfortLevel = type.comfort_level_for(comfort)
		if reached != null and type.comfort_levels.find(reached) >= wanted:
			count += 1
	return count
