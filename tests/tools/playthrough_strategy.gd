extends RefCounted
## Un jugador sencillo y determinista para las partidas simuladas. Solo usa los comandos del jugador
## (`BuildCommands`, `RoomRegistry.set_room_type`, `StaffRegistry.hire / set_hours`); nunca toca el
## estado a pelo. Decide una vez por hora de juego (`decide`).
##
## Construye por «proyectos» (una lista de pasos): la recepción, cada dormitorio, cada baño. Solo
## empieza uno si el saldo cubre su coste estimado más una reserva; si un paso falla (dinero, sitio)
## se reintenta a la hora siguiente, así nunca deja nada a medias para siempre.
##
## Estrategias (ver `create`):
##   - basica: el jugador que no toca los horarios: 1 recepcionista y limpiadoras con el horario por
##     defecto (08-16, lunes a viernes); dormitorios de 4x3, sin muebles de confort.
##   - 24h: el mostrador y la limpieza cubiertos las 24 h todos los días (turnos de 8 h); dormitorios
##     de 4x3, sin muebles de confort.
##   - confort: como 24h, con dormitorios de 6x3 y los muebles de confort en cuanto se desbloquean.

const Layout := preload("res://tests/tools/playthrough_layout.gd")

const RECEPTIONIST: StringName = &"receptionist"
const CLEANER: StringName = &"cleaner"
## Baños junto a la recepción (como mucho 2: oeste y este).
const RECEPTION_BATHS: int = 1
const COMFORT_ORDER: Array[StringName] = [&"plant", &"nightstand", &"rug", &"wardrobe", &"sofa"]

var name: String = ""
## Ancho (en celdas) de cada dormitorio: con 3 filas, 4 → 12 celdas, 6 → 18.
var bedroom_width: int = 4
## true: turnos que cubren las 24 h; false: el horario por defecto de cada contratado.
var full_coverage: bool = false
var comfort_furniture: bool = false
var max_bedrooms: int = 14
## Dormitorios por baño público.
var bedrooms_per_bath: int = 5
## Dormitorios por equipo de limpieza (una limpiadora con el horario por defecto, o un equipo que
## cubre las 24 h todos los días).
var bedrooms_per_cleaning_team: int = 6
## Saldo que se deja sin gastar al empezar un proyecto (además de su coste y de lo que cuesta un
## día de mantenimiento y sueldos).
var reserve: int = 300
## Con `full_coverage`, dormitorios a partir de los cuales se cubre el mostrador las 24 h (con el
## primero: de noche también llegan huéspedes) y la limpieza las 24 h; antes basta una persona con el
## horario por defecto (lo que haría un jugador que empieza pequeño).
var desk_coverage_from: int = 3
var cleaning_coverage_from: int = 3
## La apertura: la recepción, un baño y estos dormitorios se construyen sin guardar reserva (con el
## dinero inicial).
var opening_bedrooms: int = 3
## Con `comfort_furniture`, dormitorios a partir de los cuales se amueblan los que hay (con lo que
## esté desbloqueado) antes de construir otro.
var comfort_from: int = 4

## Lo que ha ido haciendo, para el informe: [día, hora, texto].
var log: Array = []

var _project: Array[Callable] = []
var _project_label: String = ""
var _reception_done: bool = false
var _next_slot: int = 0
var _bedrooms: Array[int] = [] # ids de los dormitorios construidos (y su ranura)
var _bedroom_slots: Dictionary = {} # id de habitación -> Vector2i(fila, lado)
var _baths: int = 0
var _reception_baths: int = 0
var _staff_shifts: Dictionary = {} # tipo -> número de equipos programados


static func create(strategy_name: String) -> RefCounted:
	var strategy: RefCounted = load("res://tests/tools/playthrough_strategy.gd").new()
	strategy.name = strategy_name
	match strategy_name:
		"basica":
			pass
		"24h":
			strategy.full_coverage = true
		"confort":
			strategy.full_coverage = true
			strategy.comfort_furniture = true
			strategy.bedroom_width = 6
		_:
			return null
	return strategy


static func names() -> Array[String]:
	return ["basica", "24h", "confort"]


## Decide qué hacer esta hora.
func decide(state: GameState) -> void:
	if not _project.is_empty():
		_run_project(state)
		if not _project.is_empty():
			return
	if not _reception_done:
		_start_reception(state)
		return
	var bedrooms: int = _bedrooms.size()
	_manage_staff(state)
	if bedrooms > 0 and _baths < ceili(bedrooms / float(bedrooms_per_bath)):
		_start_bath(state)
		return
	if comfort_furniture and bedrooms >= comfort_from and _add_comfort(state):
		return
	if bedrooms < max_bedrooms:
		if _start_bedroom(state):
			return
	if comfort_furniture:
		_add_comfort(state)


# --- Proyectos -----------------------------------------------------------------------------------

func _run_project(state: GameState) -> void:
	while not _project.is_empty():
		var step: Callable = _project[0]
		if not bool(step.call(state)):
			return
		_project.pop_front()
	_note(state, "Terminado: %s" % _project_label)


func _begin(state: GameState, label: String, cost: int, steps: Array[Callable]) -> bool:
	if state.ledger.balance < cost + (mini(reserve, 0) if _is_opening() else _reserve_now(state)):
		return false
	_project = steps
	_project_label = label
	_note(state, "Empieza: %s (unos %d €)" % [label, cost])
	_run_project(state)
	return true


func _start_reception(state: GameState) -> void:
	var rect: Rect2i = Layout.RECEPTION_RECT
	var doors: Array[Edge] = Layout.reception_doors()
	var corridor: Rect2i = Layout.corridor_rect(0)
	var cost: int = _room_cost(state, rect, doors.size()) + _floor_cost(state, corridor) + _price(state, &"desk")
	var steps: Array[Callable] = [
		func(s: GameState) -> bool: return _build_room(s, rect),
		func(s: GameState) -> bool: return _door(s, doors[0]),
		func(s: GameState) -> bool: return _door(s, doors[1]),
		func(s: GameState) -> bool: return _floor(s, corridor),
		func(s: GameState) -> bool: return s.build.place_furniture(&"desk", Layout.DESK_ORIGIN, 0, 0),
		func(s: GameState) -> bool: return _set_type(s, rect.position, GuestRegistry.RECEPTION_TYPE),
		func(_s: GameState) -> bool:
			_reception_done = true
			return true,
	]
	_begin(state, "recepción", cost, steps)


func _start_bedroom(state: GameState) -> bool:
	if _next_slot >= Layout.slot_order().size():
		return false
	var slot: Vector2i = Layout.slot_order()[_next_slot]
	var rect: Rect2i = Layout.slot_rect(slot.x, slot.y, bedroom_width)
	var door: Edge = Layout.slot_door(slot.x, slot.y, bedroom_width)
	var corridor: Rect2i = Layout.corridor_rect(slot.x)
	var bed: Array = Layout.bedroom_furniture(bedroom_width)[0]
	var cost: int = _room_cost(state, rect, 1) + _floor_cost(state, corridor) + _price(state, &"bed")
	var steps: Array[Callable] = [
		func(s: GameState) -> bool: return _floor(s, corridor),
		func(s: GameState) -> bool: return _build_room(s, rect),
		func(s: GameState) -> bool: return _door(s, door),
		func(s: GameState) -> bool: return _set_type(s, rect.position, GuestRegistry.BEDROOM_TYPE),
		func(s: GameState) -> bool: return _place_slot_item(s, slot, bedroom_width, bed),
		func(s: GameState) -> bool:
			var room: Room = s.rooms.get_room_at(rect.position, 0)
			_bedrooms.append(room.id)
			_bedroom_slots[room.id] = slot
			return true,
	]
	if _begin(state, "dormitorio %d" % (_bedrooms.size() + 1), cost, steps):
		_next_slot += 1
		return true
	return false


## Un baño público: el primero junto a la recepción y los demás en una ranura del pasillo (más cerca
## de los dormitorios del fondo).
func _start_bath(state: GameState) -> void:
	var cost: int
	var steps: Array[Callable] = []
	var furniture: Array = Layout.bath_furniture()
	if _reception_baths < RECEPTION_BATHS:
		var side: int = _reception_baths
		var rect: Rect2i = Layout.reception_bath_rect(side)
		var door: Edge = Layout.reception_bath_door(side)
		cost = _room_cost(state, rect, 1) + _price(state, &"toilet") + _price(state, &"sink")
		steps = [
			func(s: GameState) -> bool: return _build_room(s, rect),
			func(s: GameState) -> bool: return _door(s, door),
			func(s: GameState) -> bool: return _set_type(s, rect.position, BathroomFinder.BATHROOM_TYPE),
		]
		for item: Array in furniture:
			steps.append(func(s: GameState) -> bool: return _place_item(s, item, func(local: Vector2i) -> Vector2i:
				return _reception_bath_cell(side, local)))
		steps.append(func(_s: GameState) -> bool:
			_reception_baths += 1
			_baths += 1
			return true)
	else:
		if _next_slot >= Layout.slot_order().size():
			return
		var slot: Vector2i = Layout.slot_order()[_next_slot]
		var rect: Rect2i = Layout.slot_rect(slot.x, slot.y, Layout.BATH_WIDTH)
		var door: Edge = Layout.slot_door(slot.x, slot.y, Layout.BATH_WIDTH)
		var corridor: Rect2i = Layout.corridor_rect(slot.x)
		cost = _room_cost(state, rect, 1) + _floor_cost(state, corridor) + _price(state, &"toilet") + _price(state, &"sink")
		steps = [
			func(s: GameState) -> bool: return _floor(s, corridor),
			func(s: GameState) -> bool: return _build_room(s, rect),
			func(s: GameState) -> bool: return _door(s, door),
			func(s: GameState) -> bool: return _set_type(s, rect.position, BathroomFinder.BATHROOM_TYPE),
		]
		for item: Array in furniture:
			steps.append(func(s: GameState) -> bool: return _place_slot_item(s, slot, Layout.BATH_WIDTH, item))
		steps.append(func(_s: GameState) -> bool:
			_baths += 1
			return true)
	var uses_slot: bool = _reception_baths >= RECEPTION_BATHS
	if _begin(state, "baño %d" % (_baths + 1), cost, steps) and uses_slot:
		_next_slot += 1


static func _reception_bath_cell(side: int, local: Vector2i) -> Vector2i:
	# La columna local 2 da a la recepción.
	var rect: Rect2i = Layout.reception_bath_rect(side)
	var x: int = rect.position.x + local.x if side == Layout.Side.WEST else rect.end.x - 1 - local.x
	return Vector2i(x, rect.position.y + local.y)


## Pone en los dormitorios los muebles de confort desbloqueados que falten. Devuelve true si aún falta
## alguno (no llegaba el dinero).
func _add_comfort(state: GameState) -> bool:
	for room_id: int in _bedrooms:
		var slot: Vector2i = _bedroom_slots[room_id]
		for item: Array in Layout.bedroom_furniture(bedroom_width):
			var id: StringName = item[0]
			if not COMFORT_ORDER.has(id):
				continue
			var type: FurnitureType = state.furniture.get_type(id)
			if not state.stars.is_unlocked(type.required_stars):
				continue
			var cell: Vector2i = Layout.to_world(slot.x, slot.y, bedroom_width, (item[1] as Array)[0])
			if state.grid.get_furniture_at(cell, 0) != null:
				continue
			if state.ledger.balance < type.price + _reserve_now(state):
				return true
			if _place_slot_item(state, slot, bedroom_width, item):
				_note(state, "Mueble: %s en el dormitorio %d" % [type.display_name, room_id])
	return false


func _is_opening() -> bool:
	return _bedrooms.size() < opening_bedrooms


## La reserva de ahora: la fija más un día de mantenimiento y de sueldos.
func _reserve_now(state: GameState) -> int:
	var wages_per_week: int = 0
	for member: StaffMember in state.staff.get_members():
		wages_per_week += member.schedule.hours_per_week() * state.staff.get_rules().get_type(member.type_id).hourly_wage
	return reserve + state.economy.daily_upkeep() + wages_per_week / StaffSchedule.DAYS


# --- Personal ------------------------------------------------------------------------------------

func _manage_staff(state: GameState) -> void:
	var bedrooms: int = _bedrooms.size()
	var cleaning_teams: int = maxi(1, ceili(bedrooms / float(bedrooms_per_cleaning_team))) if bedrooms > 0 else 0
	if full_coverage:
		if bedrooms >= desk_coverage_from:
			_staff_team(state, RECEPTIONIST, 1, _shifts([0, 8, 16]))
		else:
			_staff_default(state, RECEPTIONIST, 1)
		if bedrooms >= cleaning_coverage_from:
			_staff_team(state, CLEANER, cleaning_teams, _shifts([0, 8, 16]))
		else:
			_staff_default(state, CLEANER, mini(cleaning_teams, 1))
	else:
		_staff_default(state, RECEPTIONIST, 1)
		_staff_default(state, CLEANER, cleaning_teams)


## Contrata hasta tener `count` del tipo, con el horario por defecto.
func _staff_default(state: GameState, type_id: StringName, count: int) -> void:
	while _count(state, type_id) < count:
		if not state.ledger.can_afford(_hire_cost(state, type_id)):
			return
		var member: StaffMember = state.staff.hire(type_id)
		if member == null:
			return
		_note(state, "Contrata: %s (%s)" % [member.name, type_id])


## Turnos de 8 h que empiezan a esas horas, todos los días: [día, hora de inicio].
static func _shifts(starts: Array) -> Array[Vector2i]:
	var shifts: Array[Vector2i] = []
	for day in range(StaffSchedule.DAYS):
		for start: int in starts:
			shifts.append(Vector2i(day, start))
	return shifts


## `teams` equipos que cubren cada uno todos los turnos. En cada equipo los turnos se reparten por
## turno rotatorio entre el mínimo de empleados que no pasa de las horas máximas por semana.
func _staff_team(state: GameState, type_id: StringName, teams: int, shifts: Array[Vector2i]) -> void:
	var rules: StaffRules = state.staff.get_rules()
	var per_person: int = maxi(1, rules.max_hours_per_week / 8)
	var people_per_team: int = ceili(shifts.size() / float(per_person))
	var wanted: int = teams * people_per_team
	var hired: bool = false
	while _count(state, type_id) < wanted:
		if not state.ledger.can_afford(_hire_cost(state, type_id)):
			break
		var member: StaffMember = state.staff.hire(type_id)
		if member == null:
			break
		hired = true
		_note(state, "Contrata: %s (%s)" % [member.name, type_id])
	if not hired and int(_staff_shifts.get(type_id, -1)) == _count(state, type_id):
		return
	# Reparte los turnos entre los contratados de ese tipo, por equipos completos.
	var members: Array[StaffMember] = _members_of(state, type_id)
	var full_teams: int = members.size() / people_per_team
	for i in range(members.size()):
		var member: StaffMember = members[i]
		for day in range(StaffSchedule.DAYS):
			state.staff.set_hours(member.id, day, 0, StaffSchedule.HOURS, false)
		var team: int = i / people_per_team
		if team >= full_teams:
			# Equipo incompleto: horario por defecto mientras tanto (de día, entre semana).
			state.staff.set_hours(member.id, 0, 8, 16, true)
			for day in range(1, 5):
				state.staff.set_hours(member.id, day, 8, 16, true)
			continue
		var index_in_team: int = i % people_per_team
		for k in range(shifts.size()):
			if k % people_per_team == index_in_team:
				var shift: Vector2i = shifts[k]
				state.staff.set_hours(member.id, shift.x, shift.y, shift.y + 8, true)
	_staff_shifts[type_id] = members.size()


func _members_of(state: GameState, type_id: StringName) -> Array[StaffMember]:
	var result: Array[StaffMember] = []
	for member: StaffMember in state.staff.get_members():
		if member.type_id == type_id:
			result.append(member)
	return result


func _count(state: GameState, type_id: StringName) -> int:
	return _members_of(state, type_id).size()


func _hire_cost(state: GameState, type_id: StringName) -> int:
	return state.staff.get_rules().get_type(type_id).hire_cost


# --- Pasos de construcción -----------------------------------------------------------------------

func _build_room(state: GameState, rect: Rect2i) -> bool:
	if state.build.plan_build_room(rect, 0).is_empty():
		return true
	return state.build.build_room(rect, 0) > 0


func _floor(state: GameState, rect: Rect2i) -> bool:
	if state.build.plan_fill_rect_floor(rect, 0).is_empty():
		return true
	return state.build.fill_rect_floor(rect, 0) > 0


func _door(state: GameState, edge: Edge) -> bool:
	if state.grid.get_edge_type(edge, 0) == CellTypes.EdgeType.DOOR:
		return true
	return state.build.place_door(edge, 0)


func _set_type(state: GameState, cell: Vector2i, type_id: StringName) -> bool:
	state.rooms.refresh()
	var room: Room = state.rooms.get_room_at(cell, 0)
	if room == null:
		return false
	if room.type_id == type_id:
		return true
	return state.rooms.set_room_type(room.id, type_id)


func _place_slot_item(state: GameState, slot: Vector2i, width: int, item: Array) -> bool:
	return _place_item(state, item, func(local: Vector2i) -> Vector2i:
		return Layout.to_world(slot.x, slot.y, width, local))


## Coloca un mueble del plano [id, huella local, uso local] con la transformación `to_world`.
func _place_item(state: GameState, item: Array, to_world: Callable) -> bool:
	var type: FurnitureType = state.furniture.get_type(item[0])
	var footprint: Array[Vector2i] = []
	for local: Vector2i in item[1]:
		footprint.append(to_world.call(local))
	if state.grid.get_furniture_at(footprint[0], 0) != null:
		return true
	var use: Array[Vector2i] = []
	for local: Vector2i in item[2]:
		use.append(to_world.call(local))
	var site: Array = Layout.furniture_site(type, footprint, use)
	if site.is_empty():
		push_error("Plano: no hay giro para %s en %s" % [type.id, str(footprint)])
		return false
	return state.build.place_furniture(type.id, site[0], site[1], 0)


# --- Costes estimados -----------------------------------------------------------------------------

func _room_cost(state: GameState, rect: Rect2i, doors: int) -> int:
	return state.build.quote(state.build.plan_build_room(rect, 0)).cost + doors * state.rules.door_price


func _floor_cost(state: GameState, rect: Rect2i) -> int:
	return state.build.quote(state.build.plan_fill_rect_floor(rect, 0)).cost


func _price(state: GameState, id: StringName) -> int:
	return state.furniture.get_type(id).price


func _note(state: GameState, text: String) -> void:
	log.append([state.clock.get_day(), state.clock.get_hour(), text])
