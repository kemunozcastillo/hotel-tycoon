class_name GuestRegistry
extends RefCounted
## Gobierna el ciclo de estancia de los huéspedes: llegada por una entrada, cola y check-in en una
## recepción, asignación de un dormitorio operativo, estancia y salida. Cada huésped usa un Agent
## como cuerpo (le ordena adónde ir y observa cuándo llega). Todos los tiempos son minutos de
## juego, así que el reloj manda.
##
## Asignación: al terminar el check-in se elige el dormitorio libre y operativo más cercano (por
## coste de ruta desde donde está el huésped) entre los alcanzables, y se reserva en `occupancy`
## en ese mismo instante, así que dos huéspedes nunca reciben el mismo. Si no hay ninguno, el
## huésped espera y se reintenta cada vez que cambia el mapa, las habitaciones o la ocupación.
## Si su habitación deja de ser válida (derribada, sin tipo, no operativa), la pierde y vuelve a
## esperar con la paciencia renovada.
##
## Los números de abajo son provisionales: cuando haya personal y economía se ajustarán.

## Ids de los tipos de habitación (data/room_types.json) que el hotel necesita.
const BEDROOM_TYPE: StringName = &"bedroom"
const RECEPTION_TYPE: StringName = &"reception"
## Ids de los muebles (data/furniture_types.json) en los que se hace el check-in y se duerme.
const DESK_FURNITURE: StringName = &"desk"
const BED_FURNITURE: StringName = &"bed"
## Celda que devuelven las consultas de mostrador y cama cuando la habitación no tiene ninguno
## utilizable.
const NO_CELL: Vector2i = Vector2i(-1, -1)

## Duración del check-in (de uno en uno).
const CHECK_IN_MINUTES: float = 3.0
## Cuánto espera un huésped, desde que llega hasta que le dan habitación, antes de marcharse.
const PATIENCE_MINUTES: float = 60.0
## Cuánto aguanta sin camino (puerta cerrada...) antes de rendirse al irse.
const BLOCKED_PATIENCE_MINUTES: float = 30.0
## Máximo de huéspedes esperando a la vez (llegando, en cola, en check-in o sin habitación).
const MAX_WAITING: int = 4
## Duración de la estancia de siempre (2 a 6 horas de juego): el valor por defecto de
## `GuestRules.stay_min_minutes / stay_max_minutes`, que es lo que se usa.
const STAY_MIN_MINUTES: float = 120.0
const STAY_MAX_MINUTES: float = 360.0

## Estados en los que el huésped ocupa un puesto en la línea de la recepción.
const LINE_STATES: Array[Guest.State] = [
	Guest.State.ARRIVING, Guest.State.QUEUED, Guest.State.CHECKING_IN, Guest.State.WAITING_ROOM,
]

## Por qué está parado o esperando un huésped (`wait_reason`), para explicarlo al jugador.
enum WaitReason {
	NONE, ## Nada que explicar: avanza o espera su turno con normalidad.
	NO_PATH, ## Su agente está bloqueado: no encuentra camino.
	DESK_UNSTAFFED, ## En la cola o en el check-in, pero nadie atiende el mostrador.
	NO_BEDROOMS, ## Espera dormitorio y no hay ninguno operativo.
	ALL_OCCUPIED, ## Espera dormitorio y todos están ocupados.
	ALL_DIRTY, ## Espera dormitorio y los libres están sucios.
	UNREACHABLE, ## Espera dormitorio, hay alguno libre y limpio, pero no puede llegar a él.
	NO_BATHROOM, ## Alojado con ganas de ir al baño, pero no hay ningún baño al que pueda llegar.
	BATHROOMS_BUSY, ## Alojado con ganas de ir al baño, pero los baños están ocupados.
}

## Llegó un huésped nuevo.
signal guest_arrived(guest: Guest)
## El huésped dejó su nota al irse (`guest.review`).
signal guest_reviewed(guest: Guest)
## Un huésped cambió de estado.
signal guest_state_changed(guest: Guest)
## A un huésped se le asignó dormitorio (acaba de terminar el check-in o recuperó uno).
signal guest_checked_in(guest: Guest)
## Un huésped terminó su estancia (se va contento): es el momento de cobrarle el resto.
signal guest_stay_completed(guest: Guest)
## Un huésped pierde su dormitorio antes de terminar la estancia (derribado, sin tipo, no operativo
## o inalcanzable). Se emite con la habitación todavía asignada.
signal guest_room_lost(guest: Guest)
## Un huésped se fue (el objeto conserva su último estado y `left_unhappy`).
signal guest_left(guest: Guest)

var rng := RandomNumberGenerator.new()
## Reglas de necesidades y notas (las fija GameState; por defecto, sin efectos). Las comparte con
## `needs`.
var rules: GuestRules = GuestRules.disabled():
	set(value):
		rules = value
		if needs != null:
			needs.rules = value
## Las ganas de ir al baño de los huéspedes alojados.
var needs: GuestNeeds
## Gancho `Callable(id_de_recepción) -> bool`: si esa recepción tiene a alguien en el mostrador. Sin
## él (vacío) siempre está atendida. Un check-in solo empieza con la recepción atendida y su cuenta
## atrás solo avanza mientras lo está; la paciencia del huésped cuenta siempre.
var desk_staffed: Callable
var occupancy := RoomOccupancy.new()
## Qué dormitorios están sucios.
var cleanliness := RoomCleanliness.new()
## Si al irse el huésped su dormitorio queda sucio (lo pone GameState: solo con personal exigido).
var dirties_rooms: bool = false

var total_arrived: int = 0
var total_checked_in: int = 0
var total_left_happy: int = 0
var total_left_unhappy: int = 0

var _grid: GridMap2D
var _agents: AgentRegistry
var _rooms: RoomRegistry
var _entrances: EntrancePoints
var _guests: Dictionary = {} # id -> Guest
var _by_agent: Dictionary = {} # id del agente -> id del huésped
var _next_id: int = 1
var _next_ticket: int = 1
var _dirty_lines: Dictionary = {} # id de recepción -> true
# Hay que reintentar la asignación de los que esperan habitación (algo cambió).
var _assign_dirty: bool = true
var _seen_revision: int = -1
# Si alguna recepción operativa se alcanza desde una entrada; se recalcula solo cuando cambia el
# mapa, las habitaciones o las entradas (no es estado de la partida: se deduce de ellos).
var _reachable_value: bool = false
var _reachable_level: int = 0
var _reachable_revision: int = -1
var _reachable_dirty: bool = true
# id del huésped -> BedCheck: la última comprobación de su cama que lo encontró todo en orden (no es
# estado de la partida: sin ella se comprueba de nuevo y sale lo mismo).
var _bed_checks: Dictionary = {}


## Una comprobación de la cama que no pedía hacer nada: en qué estado y dormitorio estaba el
## huésped, con qué revisión del mapa y en qué celda (su agente si estaba alojado, su objetivo si iba
## al dormitorio). Mientras todo siga igual, el resultado sería el mismo y no se repite.
class BedCheck extends RefCounted:
	var state: Guest.State
	var room_id: int
	var revision: int
	var cell: Vector2i


func _init(grid: GridMap2D, agents: AgentRegistry, rooms: RoomRegistry, entrances: EntrancePoints) -> void:
	_grid = grid
	_agents = agents
	_rooms = rooms
	_entrances = entrances
	rng.randomize()
	needs = GuestNeeds.new(grid, agents, rooms, rules, _send)
	agents.agent_removed.connect(_on_agent_removed)
	rooms.room_created.connect(_on_rooms_changed)
	rooms.room_changed.connect(_on_rooms_changed)
	rooms.room_removed.connect(_on_rooms_changed)
	rooms.room_type_changed.connect(_on_rooms_changed)
	occupancy.occupancy_changed.connect(_mark_assignment_dirty)
	cleanliness.cleanliness_changed.connect(_mark_assignment_dirty)
	rooms.room_removed.connect(_on_room_removed_for_cleanliness)
	entrances.entrances_changed.connect(_mark_reachable_dirty)


## Fija la semilla del azar (para pruebas reproducibles).
func set_seed(seed_value: int) -> void:
	rng.seed = seed_value


# --- Consultas -----------------------------------------------------------------------------

## Todos los huéspedes, ordenados por id.
func get_guests() -> Array[Guest]:
	var result: Array[Guest] = []
	for guest: Guest in _guests.values():
		result.append(guest)
	result.sort_custom(func(a: Guest, b: Guest) -> bool: return a.id < b.id)
	return result


func get_guest(id: int) -> Guest:
	return _guests.get(id) as Guest


## El huésped que usa ese agente como cuerpo, o null si el agente no es un huésped.
func get_guest_by_agent(agent_id: int) -> Guest:
	return _guests.get(_by_agent.get(agent_id, 0)) as Guest


func get_guest_count() -> int:
	return _guests.size()


func count_in_state(state: Guest.State) -> int:
	var count: int = 0
	for guest: Guest in _guests.values():
		if guest.state == state:
			count += 1
	return count


## true si hay alguna recepción operativa en el nivel (sin ella no pueden llegar huéspedes).
func has_operational_reception(level: int) -> bool:
	for room: Room in _rooms.get_rooms(level):
		if room.type_id == RECEPTION_TYPE and _rooms.get_status(room).is_operational():
			return true
	return false


## true si hay alguna recepción operativa en cualquier planta.
func has_operational_reception_anywhere() -> bool:
	for level: int in _grid.get_levels():
		if has_operational_reception(level):
			return true
	return false


## true si algún huésped que llegue por una entrada válida podría llegar a una recepción operativa
## (es decir, hay camino de la calle a la recepción, por una puerta). Se guarda el resultado hasta
## que cambie el mapa, las habitaciones o las entradas.
func is_reception_reachable(level: int) -> bool:
	if _reachable_dirty or _reachable_revision != _grid.revision or _reachable_level != level:
		_reachable_dirty = false
		_reachable_revision = _grid.revision
		_reachable_level = level
		_reachable_value = false
		for entrance: Vector2i in _entrances.get_valid(level):
			if _pick_reception(entrance, level) != null:
				_reachable_value = true
				break
	return _reachable_value


## Dormitorios operativos del nivel y cuántos de ellos están libres y limpios.
func count_bedrooms(level: int) -> Vector2i:
	var total: int = 0
	var free: int = 0
	for room: Room in _rooms.get_rooms(level):
		if _is_usable_bedroom(room):
			total += 1
			if occupancy.is_free(room.id) and not cleanliness.is_dirty(room.id):
				free += 1
	return Vector2i(free, total)


## Dormitorios operativos del nivel que están sucios.
func count_dirty_bedrooms(level: int) -> int:
	var count: int = 0
	for room: Room in _rooms.get_rooms(level):
		if _is_usable_bedroom(room) and cleanliness.is_dirty(room.id):
			count += 1
	return count


## Por qué está parado o esperando el huésped: sin camino (su agente está bloqueado), sin nadie en
## el mostrador (en la cola o en el check-in) o, esperando dormitorio, si no hay ninguno operativo,
## están todos ocupados, los libres están sucios o no llega a ninguno libre y limpio (la asignación
## ya lo habría mandado allí). Solo cuenta dormitorios, sin rutas: es barata para llamarla en cada
## fotograma.
func wait_reason(guest: Guest) -> WaitReason:
	var agent: Agent = _agents.get_agent(guest.agent_id)
	if agent != null and agent.state == Agent.State.BLOCKED:
		return WaitReason.NO_PATH
	match guest.state:
		Guest.State.QUEUED, Guest.State.CHECKING_IN:
			if not _is_desk_staffed(guest.reception_room_id):
				return WaitReason.DESK_UNSTAFFED
		Guest.State.WAITING_ROOM:
			return _bedroom_shortage_all()
		Guest.State.STAYING:
			match needs.waiting_reason(guest):
				GuestNeeds.Waiting.NO_BATHROOM:
					return WaitReason.NO_BATHROOM
				GuestNeeds.Waiting.BUSY:
					return WaitReason.BATHROOMS_BUSY
	return WaitReason.NONE


## Huéspedes alojados que esperan con ganas de ir al baño en ese nivel: x = sin ningún baño al que
## llegar, y = con los baños ocupados.
func count_bath_waiting(level: int) -> Vector2i:
	var result := Vector2i.ZERO
	for guest: Guest in _guests.values():
		if guest.level != level or guest.state != Guest.State.STAYING:
			continue
		match needs.waiting_reason(guest):
			GuestNeeds.Waiting.NO_BATHROOM:
				result.x += 1
			GuestNeeds.Waiting.BUSY:
				result.y += 1
	return result


## Por qué no hay dormitorio para quien lo espera (en todo el hotel).
func _bedroom_shortage_all() -> WaitReason:
	var usable: int = 0
	var free: int = 0
	var free_and_clean: int = 0
	for room: Room in _all_rooms():
		if not _is_usable_bedroom(room):
			continue
		usable += 1
		if occupancy.is_free(room.id):
			free += 1
			if not cleanliness.is_dirty(room.id):
				free_and_clean += 1
	if usable == 0:
		return WaitReason.NO_BEDROOMS
	if free == 0:
		return WaitReason.ALL_OCCUPIED
	if free_and_clean == 0:
		return WaitReason.ALL_DIRTY
	return WaitReason.UNREACHABLE


## Dormitorios operativos de todo el hotel y cuántos de ellos están libres y limpios.
func count_bedrooms_all() -> Vector2i:
	var result := Vector2i.ZERO
	for level: int in _grid.get_levels():
		result += count_bedrooms(level)
	return result


## Dormitorios operativos sucios de todo el hotel.
func count_dirty_bedrooms_all() -> int:
	var count: int = 0
	for level: int in _grid.get_levels():
		count += count_dirty_bedrooms(level)
	return count


## Huéspedes que esperan algo (llegando, en cola, en check-in o sin habitación) en todo el hotel.
func get_waiting_count_all() -> int:
	var count: int = 0
	for guest: Guest in _guests.values():
		if LINE_STATES.has(guest.state):
			count += 1
	return count


## Huéspedes alojados que esperan con ganas de ir al baño en todo el hotel (x = sin baño al que
## llegar, y = con los baños ocupados).
func count_bath_waiting_all() -> Vector2i:
	var result := Vector2i.ZERO
	for guest: Guest in _guests.values():
		if guest.state != Guest.State.STAYING:
			continue
		match needs.waiting_reason(guest):
			GuestNeeds.Waiting.NO_BATHROOM:
				result.x += 1
			GuestNeeds.Waiting.BUSY:
				result.y += 1
	return result


## Huéspedes que esperan ahora el ascensor en un rellano y llevan en total más de `min_minutes`
## esperándolo.
func count_elevator_waiting(min_minutes: float) -> int:
	var count: int = 0
	for guest: Guest in _guests.values():
		var agent: Agent = _agents.get_agent(guest.agent_id)
		if agent != null and agent.state == Agent.State.WAITING_ELEVATOR and guest.elevator_wait_minutes >= min_minutes:
			count += 1
	return count


## El huésped que usa ese agente acaba de subir a un ascensor: se apunta lo que suma el modelo a la
## nota (el panorámico).
func note_elevator_ride(agent_id: int, elevator_id: int) -> void:
	var guest: Guest = get_guest_by_agent(agent_id)
	var elevator: Elevator = _grid.get_elevator_by_id(elevator_id)
	if guest != null and elevator != null:
		guest.elevator_bonus = maxi(guest.elevator_bonus, elevator.type.review_bonus)


## Huéspedes que esperan algo en ese nivel (llegando, en cola, en check-in o sin habitación).
func get_waiting_count(level: int) -> int:
	var count: int = 0
	for guest: Guest in _guests.values():
		if guest.level == level and LINE_STATES.has(guest.state):
			count += 1
	return count


## Celda del recepcionista: la del empleado del primer mostrador utilizable de la recepción
## (`NO_CELL` si no hay ninguno). Ningún huésped hace cola en ella. Estas cuatro consultas usan
## `RoomFurniture.first_open_spot`, que no se recalcula mientras el mapa no cambie.
static func desk_staff_cell(room: Room, grid: GridMap2D) -> Vector2i:
	var desk: PlacedFurniture = RoomFurniture.first_open_spot(room, grid, DESK_FURNITURE).usable
	return desk.staff_cell() if desk != null and desk.has_staff_cell() else NO_CELL


## Celda del check-in: el primer punto de uso alcanzable del primer mostrador utilizable (`NO_CELL`
## si no hay ninguno). Es el primer puesto de la cola.
static func desk_guest_cell(room: Room, grid: GridMap2D) -> Vector2i:
	return RoomFurniture.first_open_spot(room, grid, DESK_FURNITURE).cell


## Adónde va el huésped en su dormitorio (y la limpiadora): el primer punto de uso alcanzable de la
## primera cama utilizable (`NO_CELL` si no hay ninguna).
static func bed_use_cell(room: Room, grid: GridMap2D) -> Vector2i:
	return RoomFurniture.first_open_spot(room, grid, BED_FURNITURE).cell


## Dónde se tumba el huésped: la celda de la cama de `bed_use_cell` que linda con ese punto de uso
## (`NO_CELL` si no hay cama utilizable).
static func bed_rest_cell(room: Room, grid: GridMap2D) -> Vector2i:
	var spot: RoomFurniture.Spot = RoomFurniture.first_open_spot(room, grid, BED_FURNITURE)
	if spot.item == null:
		return NO_CELL
	var footprint: Array[Vector2i] = spot.item.cells()
	for step: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if footprint.has(spot.cell + step):
			return spot.cell + step
	return footprint[0]


## Huéspedes que esperan ser atendidos en esa recepción: llegando, en cola o en check-in (no
## cuentan los que ya se registraron y esperan habitación).
func get_line_length(reception_id: int) -> int:
	var count: int = 0
	for guest: Guest in _guests.values():
		if guest.reception_room_id == reception_id and (guest.state == Guest.State.ARRIVING \
				or guest.state == Guest.State.QUEUED or guest.state == Guest.State.CHECKING_IN):
			count += 1
	return count


## true si alguien está haciendo el check-in en esa recepción.
func is_checking_in_at(reception_id: int) -> bool:
	for guest: Guest in _guests.values():
		if guest.reception_room_id == reception_id and guest.state == Guest.State.CHECKING_IN:
			return true
	return false


# --- Llegada ---------------------------------------------------------------------------------

## Hace llegar a un huésped por una entrada válida al azar. Devuelve null si no se puede: no hay
## entrada válida, no hay recepción operativa y alcanzable desde ella, o ya hay demasiados
## huéspedes esperando. Con `only_if_open` (las llegadas automáticas) tampoco llega si nadie atiende
## el mostrador de esa recepción: el hotel está «cerrado» (con personal exigido; sin él, nunca).
func arrive(level: int, only_if_open: bool = false) -> Guest:
	if get_waiting_count(level) >= MAX_WAITING:
		return null
	var entrances: Array[Vector2i] = _entrances.get_valid(level)
	if entrances.is_empty():
		return null
	var entrance: Vector2i = entrances[rng.randi_range(0, entrances.size() - 1)]
	var reception: Room = _pick_reception(entrance, level)
	if reception == null:
		return null
	if only_if_open and not _is_desk_staffed(reception.id):
		return null
	var agent: Agent = _agents.spawn(entrance, level)
	if agent == null:
		return null
	agent.wanders = false
	agent.profile = TravelProfile.Kind.GUEST

	var guest := Guest.new(_next_id, agent.id, level)
	_next_id += 1
	guest.ticket = _next_ticket
	_next_ticket += 1
	guest.entrance_cell = entrance
	guest.reception_room_id = reception.id
	_guests[guest.id] = guest
	_by_agent[agent.id] = guest.id
	total_arrived += 1
	guest_arrived.emit(guest)
	_dirty_lines[reception.id] = true
	_flush_lines()
	return guest


## La recepción operativa más cercana (por coste de ruta, en cualquier planta) a la entrada, o null.
func _pick_reception(entrance: Vector2i, level: int) -> Room:
	var costs: Dictionary = Pathfinder.route_costs(_grid, Vector3i(entrance.x, entrance.y, level), _guest_profile())
	var best: Room = null
	var best_cost: float = INF
	for room: Room in _all_rooms():
		if room.type_id != RECEPTION_TYPE or not _rooms.get_status(room).is_operational():
			continue
		for cell: Vector2i in room.cells:
			var key := Vector3i(cell.x, cell.y, room.level)
			if costs.has(key) and float(costs[key]) < best_cost:
				best_cost = costs[key]
				best = room
	return best


## Las habitaciones de todas las plantas, de abajo arriba y por id.
func _all_rooms() -> Array[Room]:
	var result: Array[Room] = []
	for level: int in _grid.get_levels():
		result.append_array(_rooms.get_rooms(level))
	return result


## Cómo viaja un huésped (la escalera, con maleta, le cuesta más; no usa el montacargas). Si sus
## agentes no pueden usar ascensores (nadie lleva las cabinas), tampoco cuentan aquí.
func _guest_profile() -> TravelProfile:
	var profile: TravelProfile = TravelProfile.of(TravelProfile.Kind.GUEST)
	profile.elevators = not _agents.ride_requested.is_null()
	return profile


# --- Avance --------------------------------------------------------------------------------

## Avanza a los huéspedes con los minutos de juego transcurridos.
func tick(game_minutes: float) -> void:
	if game_minutes <= 0.0:
		return
	for guest: Guest in get_guests():
		var agent: Agent = _agents.get_agent(guest.agent_id)
		if agent == null:
			continue
		guest.blocked_minutes = guest.blocked_minutes + game_minutes if agent.state == Agent.State.BLOCKED else 0.0
		if agent.state == Agent.State.WAITING_ELEVATOR:
			guest.elevator_wait_minutes += game_minutes
		match guest.state:
			Guest.State.ARRIVING:
				_wait(guest, game_minutes)
				if guest.state == Guest.State.ARRIVING and _is_at_target(guest, agent):
					_set_state(guest, Guest.State.QUEUED)
			Guest.State.QUEUED, Guest.State.WAITING_ROOM:
				_wait(guest, game_minutes)
			Guest.State.CHECKING_IN:
				_wait(guest, game_minutes)
				# Sin nadie en el mostrador la cuenta atrás se para (la paciencia no).
				if guest.state == Guest.State.CHECKING_IN and _is_desk_staffed(guest.reception_room_id):
					guest.timer_minutes -= game_minutes
					if guest.timer_minutes <= 0.0:
						_finish_check_in(guest)
			Guest.State.GOING_TO_ROOM:
				if not _room_is_valid(guest) or guest.blocked_minutes >= BLOCKED_PATIENCE_MINUTES:
					_revoke_room(guest)
				elif not _follow_bed(guest):
					_revoke_room(guest)
				elif _is_at_target(guest, agent):
					var room: Room = _rooms.get_room(guest.room_id)
					var use: Vector2i = bed_use_cell(room, _grid)
					if agent.get_cell() == use and agent.level == room.level:
						# Junto a la cama: se tumba en ella.
						_agents.place(agent.id, bed_rest_cell(room, _grid))
						guest.timer_minutes = rng.randf_range(rules.stay_min_minutes, rules.stay_max_minutes)
						_set_state(guest, Guest.State.STAYING)
						needs.start_stay(guest)
					elif not _send(guest, use, room.level): # la cama cambió mientras llegaba
						_revoke_room(guest)
			Guest.State.STAYING:
				if not _room_is_valid(guest):
					_revoke_room(guest)
				elif needs.tick_guest(guest, agent, game_minutes) == GuestNeeds.Outcome.GIVE_UP:
					_start_leaving(guest, true, true) # demasiado tiempo sin poder ir al baño
				else:
					# En la cama (o volviendo a ella) salvo mientras va al baño o está en él.
					if guest.bath_phase == Guest.BathPhase.NONE or guest.bath_phase == Guest.BathPhase.WAITING:
						_keep_in_bed(guest, agent)
					guest.timer_minutes -= game_minutes
					if guest.timer_minutes <= 0.0:
						_start_leaving(guest, false)
			Guest.State.LEAVING:
				if _is_at_target(guest, agent) or guest.blocked_minutes >= BLOCKED_PATIENCE_MINUTES:
					_despawn(guest)
	needs.assign_pending()
	_start_next_check_ins()
	_assign_waiting_guests()
	_flush_lines()


## Un huésped alojado está tumbado en la primera cama utilizable de su dormitorio. Si esa cama ya no
## es en la que está (la quitaron o dejó de poder usarse y queda otra), se levanta y va a su punto de
## uso; al llegar se tumba. La estancia sigue contando mientras tanto.
func _keep_in_bed(guest: Guest, agent: Agent) -> void:
	var cell: Vector2i = agent.get_cell()
	var room: Room = _rooms.get_room(guest.room_id)
	if _bed_checked(guest, cell) and agent.level == room.level:
		return
	var rest: Vector2i = bed_rest_cell(room, _grid)
	if cell == rest and agent.level == room.level:
		_mark_bed_checked(guest, cell)
		return
	var use: Vector2i = bed_use_cell(room, _grid)
	if agent.state == Agent.State.IDLE and cell == use and agent.level == room.level:
		_agents.place(agent.id, rest)
	elif not (guest.has_target and guest.target_cell == use and guest.target_level == room.level \
			and agent.has_destination and agent.destination == use and agent.destination_level == room.level):
		_send(guest, use, room.level)


## Un huésped que va a su dormitorio va al punto de uso de su cama: si cambia por el camino (pusieron
## o quitaron un mueble), va al nuevo en vez de quedarse bloqueado. Devuelve false si no hay camino.
func _follow_bed(guest: Guest) -> bool:
	if _bed_checked(guest, guest.target_cell):
		return true
	var room: Room = _rooms.get_room(guest.room_id)
	var use: Vector2i = bed_use_cell(room, _grid)
	if use != NO_CELL and use != guest.target_cell and not _send(guest, use, room.level):
		return false
	_mark_bed_checked(guest, guest.target_cell)
	return true


## true si la cama del huésped ya se comprobó en este estado y dormitorio, con esta revisión del mapa
## y esta celda.
func _bed_checked(guest: Guest, cell: Vector2i) -> bool:
	var check: BedCheck = _bed_checks.get(guest.id) as BedCheck
	return check != null and check.state == guest.state and check.room_id == guest.room_id \
			and check.revision == _grid.revision and check.cell == cell


func _mark_bed_checked(guest: Guest, cell: Vector2i) -> void:
	var check := BedCheck.new()
	check.state = guest.state
	check.room_id = guest.room_id
	check.revision = _grid.revision
	check.cell = cell
	_bed_checks[guest.id] = check


## Suma tiempo de espera y, si se acaba la paciencia, el huésped se marcha enfadado.
func _wait(guest: Guest, game_minutes: float) -> void:
	guest.waited_minutes += game_minutes
	if not guest.first_room_assigned:
		guest.wait_total_minutes += game_minutes
	if guest.waited_minutes >= PATIENCE_MINUTES:
		_start_leaving(guest, true)


func _is_at_target(guest: Guest, agent: Agent) -> bool:
	return guest.has_target and agent.state == Agent.State.IDLE and agent.get_cell() == guest.target_cell \
			and agent.level == guest.target_level


func _finish_check_in(guest: Guest) -> void:
	guest.timer_minutes = 0.0
	_set_state(guest, Guest.State.WAITING_ROOM)
	_try_assign_room(guest)


# --- Asignación de dormitorio ----------------------------------------------------------------

func _on_rooms_changed(room: Room) -> void:
	needs.mark_dirty()
	_assign_dirty = true
	_reachable_dirty = true
	if room.type_id == RECEPTION_TYPE:
		_dirty_lines[room.id] = true # su mostrador pudo cambiar: se recoloca la cola


func _on_room_removed_for_cleanliness(room: Room) -> void:
	cleanliness.forget(room.id)


func _mark_reachable_dirty() -> void:
	_reachable_dirty = true


func _mark_assignment_dirty() -> void:
	_assign_dirty = true


## true si la habitación es un dormitorio que ahora mismo cumple sus requisitos.
func _is_usable_bedroom(room: Room) -> bool:
	return room.type_id == BEDROOM_TYPE and _rooms.get_status(room).is_operational()


## true si el dormitorio asignado al huésped sigue existiendo y siendo utilizable.
func _room_is_valid(guest: Guest) -> bool:
	var room: Room = _rooms.get_room(guest.room_id)
	return room != null and _is_usable_bedroom(room)


## Reintenta dar habitación a los que esperan, solo si algo cambió desde la última vez: el mapa,
## las habitaciones o la ocupación. Los más antiguos van primero.
func _assign_waiting_guests() -> void:
	if _grid.revision != _seen_revision:
		_seen_revision = _grid.revision
		_assign_dirty = true
	if not _assign_dirty:
		return
	_assign_dirty = false
	var waiting: Array[Guest] = []
	for guest: Guest in _guests.values():
		if guest.state == Guest.State.WAITING_ROOM:
			waiting.append(guest)
	waiting.sort_custom(func(a: Guest, b: Guest) -> bool: return a.ticket < b.ticket)
	for guest: Guest in waiting:
		_try_assign_room(guest)


## Busca el dormitorio libre, operativo y alcanzable más cercano a la posición del huésped, lo
## reserva y lo manda allí. Devuelve false si no hay ninguno.
func _try_assign_room(guest: Guest) -> bool:
	var agent: Agent = _agents.get_agent(guest.agent_id)
	if agent == null:
		return false
	var costs: Dictionary = Pathfinder.route_costs(_grid, agent.get_spot(), _guest_profile())
	var best: Room = null
	var best_cost: float = INF
	var spot: Vector2i = NO_CELL
	for room: Room in _all_rooms():
		if not _is_usable_bedroom(room) or not occupancy.is_free(room.id) or cleanliness.is_dirty(room.id):
			continue
		# Tiene que poder llegar a la cama (a su punto de uso).
		var use: Vector2i = bed_use_cell(room, _grid)
		if not costs.has(Vector3i(use.x, use.y, room.level)):
			continue
		for cell: Vector2i in room.cells:
			var key := Vector3i(cell.x, cell.y, room.level)
			if costs.has(key) and float(costs[key]) < best_cost:
				best_cost = costs[key]
				best = room
				spot = use
	if best == null:
		return false

	# Dentro del dormitorio va al punto de uso de la cama.
	if not occupancy.reserve(best.id, guest.id):
		return false
	guest.room_id = best.id
	if not _send(guest, spot, best.level):
		occupancy.release_guest(guest.id)
		guest.room_id = 0
		return false
	total_checked_in += 1
	guest.first_room_assigned = true
	_set_state(guest, Guest.State.GOING_TO_ROOM)
	guest_checked_in.emit(guest)
	return true


## El huésped pierde su habitación (ya no es válida o no puede llegar a ella) y vuelve a esperar
## otra, con la paciencia renovada.
func _revoke_room(guest: Guest) -> void:
	guest_room_lost.emit(guest) # antes de soltar la habitación: quien escuche aún la ve asignada
	guest.rooms_lost += 1
	needs.release(guest)
	_dirty_if_stayed(guest)
	occupancy.release_guest(guest.id)
	guest.room_id = 0
	guest.waited_minutes = 0.0
	guest.blocked_minutes = 0.0
	guest.timer_minutes = 0.0
	_set_state(guest, Guest.State.WAITING_ROOM)
	_try_assign_room(guest)


## true si la recepción tiene a alguien en el mostrador (siempre, sin gancho `desk_staffed`).
func _is_desk_staffed(reception_id: int) -> bool:
	return desk_staffed.is_null() or bool(desk_staffed.call(reception_id))


## Si la recepción está libre y atendida, el primero de la línea que ya esté en su puesto empieza
## el check-in. Es estricto: si el primero aún está llegando, nadie se le adelanta.
func _start_next_check_ins() -> void:
	var receptions: Dictionary = {}
	for guest: Guest in _guests.values():
		if LINE_STATES.has(guest.state):
			receptions[guest.reception_room_id] = true
	for reception_id: int in receptions.keys():
		var line: Array[Guest] = _line_of(reception_id)
		if line.is_empty():
			continue
		var head: Guest = line[0]
		var agent: Agent = _agents.get_agent(head.agent_id)
		if head.state == Guest.State.QUEUED and agent != null and _is_at_target(head, agent) \
				and _is_desk_staffed(reception_id) and _is_at_desk(head, reception_id):
			head.timer_minutes = CHECK_IN_MINUTES
			_set_state(head, Guest.State.CHECKING_IN)


## true si el huésped espera delante del mostrador de la recepción (sin mostrador utilizable no se
## empieza ningún check-in: la cola se queda donde está).
func _is_at_desk(guest: Guest, reception_id: int) -> bool:
	var room: Room = _rooms.get_room(reception_id)
	return room != null and guest.target_cell == desk_guest_cell(room, _grid) and guest.target_level == room.level


# --- Salida --------------------------------------------------------------------------------

## El huésped se va por la entrada por la que llegó (o por otra válida). Sin ninguna válida, o sin
## camino hasta ella, desaparece en el sitio. Antes deja su nota (con su dormitorio aún asignado, y
## antes de pagar: la economía la mira para el descuento por queja). Con `early` se va antes de
## tiempo por no poder ir al baño.
func _start_leaving(guest: Guest, unhappy: bool, early: bool = false) -> void:
	guest.left_unhappy = unhappy
	guest.left_early = early
	guest.review = GuestReview.evaluate(guest, _review_context(guest), rules)
	guest_reviewed.emit(guest)
	if not unhappy:
		guest.stay_completed = true
		guest_stay_completed.emit(guest)
	_dirty_if_stayed(guest)
	needs.release(guest)
	occupancy.release_guest(guest.id)
	guest.room_id = 0
	_set_state(guest, Guest.State.LEAVING)
	var exit: Vector2i = guest.entrance_cell
	if not _entrances.get_valid(guest.level).has(exit):
		var valid: Array[Vector2i] = _entrances.get_valid(guest.level)
		if valid.is_empty():
			_despawn(guest)
			return
		exit = valid[0]
	if not _send(guest, exit, guest.level):
		_despawn(guest)


## La nota que dejaría el huésped si se fuera ahora (no guarda nada).
func preview_review(guest: Guest) -> GuestReview.Result:
	return GuestReview.evaluate(guest, _review_context(guest), rules)


func _review_context(guest: Guest) -> GuestReview.Context:
	return GuestReview.context_for(_rooms.get_room(guest.room_id), _rooms, _grid, rules)


## Si el huésped estuvo alojado en su dormitorio (no de camino ni esperando), lo deja sucio. Se llama
## justo antes de soltarlo, con el estado todavía en STAYING.
func _dirty_if_stayed(guest: Guest) -> void:
	if dirties_rooms and guest.state == Guest.State.STAYING and _rooms.get_room(guest.room_id) != null:
		cleanliness.mark_dirty(guest.room_id)


func _despawn(guest: Guest) -> void:
	if not _guests.has(guest.id):
		return
	_forget(guest)
	if guest.left_unhappy:
		total_left_unhappy += 1
	else:
		total_left_happy += 1
	_agents.remove(guest.agent_id)
	guest_left.emit(guest)


## Quita al huésped de los registros (sin tocar su agente).
func _forget(guest: Guest) -> void:
	_guests.erase(guest.id)
	_bed_checks.erase(guest.id)
	_by_agent.erase(guest.agent_id)
	needs.release(guest)
	occupancy.release_guest(guest.id)
	_dirty_lines[guest.reception_room_id] = true


## Alguien eliminó el agente (la herramienta de desarrollo, por ejemplo): el huésped desaparece.
func _on_agent_removed(agent: Agent) -> void:
	var guest: Guest = get_guest_by_agent(agent.id)
	if guest == null:
		return
	_forget(guest)
	guest_left.emit(guest)
	_flush_lines()


# --- Línea de la recepción -----------------------------------------------------------------

## Huéspedes que hacen cola en esa recepción, en orden de atención: primero el que está en
## check-in, luego los que llegan o esperan turno por orden de llegada y al final los que ya se
## registraron pero esperan habitación (no deben bloquear a los demás).
func _line_of(reception_id: int) -> Array[Guest]:
	var line: Array[Guest] = []
	for guest: Guest in _guests.values():
		if guest.reception_room_id == reception_id and LINE_STATES.has(guest.state):
			line.append(guest)
	line.sort_custom(_compare_line)
	return line


func _compare_line(a: Guest, b: Guest) -> bool:
	var rank_a: int = _line_rank(a)
	var rank_b: int = _line_rank(b)
	if rank_a != rank_b:
		return rank_a < rank_b
	return a.ticket < b.ticket


func _line_rank(guest: Guest) -> int:
	match guest.state:
		Guest.State.CHECKING_IN:
			return 0
		Guest.State.WAITING_ROOM:
			return 2
		_:
			return 1


## Recoloca a los huéspedes de las recepciones marcadas: cada uno va al puesto que le toca.
func _flush_lines() -> void:
	var ids: Array = _dirty_lines.keys()
	_dirty_lines.clear()
	for reception_id: int in ids:
		_refresh_line(reception_id)


func _refresh_line(reception_id: int) -> void:
	var room: Room = _rooms.get_room(reception_id)
	if room == null:
		return
	# Sin mostrador utilizable nadie se mueve: la cola se recoloca cuando vuelva a haberlo.
	var slots: Array[Vector2i] = _line_cells(room)
	if slots.is_empty():
		return
	var line: Array[Guest] = _line_of(reception_id)
	for i in range(line.size()):
		var cell: Vector2i = slots[mini(i, slots.size() - 1)] # si no caben, comparten el último
		if not line[i].has_target or line[i].target_cell != cell or line[i].target_level != room.level:
			_send(line[i], cell, room.level)


## Puestos de la cola de una recepción: primero el punto de uso del mostrador (donde se hace el
## check-in) y luego las demás celdas pisables de la habitación a las que se llega desde la puerta,
## salvo la del recepcionista, de la más cercana al mostrador a la más lejana (empate: menor y, luego
## menor x). Vacío si no hay mostrador utilizable.
func _line_cells(room: Room) -> Array[Vector2i]:
	var front: Vector2i = desk_guest_cell(room, _grid)
	if front == NO_CELL:
		return [] as Array[Vector2i]
	var staff: Vector2i = desk_staff_cell(room, _grid)
	var others: Array[Vector2i] = []
	for cell: Vector2i in RoomFurniture.reachable_cells(room, _grid).keys():
		if cell != front and cell != staff:
			others.append(cell)
	var reference := Vector2(front)
	others.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var distance_a: float = Vector2(a).distance_squared_to(reference)
		var distance_b: float = Vector2(b).distance_squared_to(reference)
		if distance_a != distance_b:
			return distance_a < distance_b
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	var cells: Array[Vector2i] = [front]
	cells.append_array(others)
	return cells


# --- Utilidades ----------------------------------------------------------------------------

## Manda al agente del huésped a una celda de una planta y la recuerda como su objetivo. Devuelve false
## si no hay camino.
func _send(guest: Guest, cell: Vector2i, level: int) -> bool:
	guest.target_cell = cell
	guest.target_level = level
	guest.has_target = true
	return _agents.set_destination(guest.agent_id, cell, level)


func _set_state(guest: Guest, new_state: Guest.State) -> void:
	if guest.state == new_state:
		return
	guest.state = new_state
	_dirty_lines[guest.reception_room_id] = true
	guest_state_changed.emit(guest)


# --- Guardado -----------------------------------------------------------------------------------

func serialize() -> Dictionary:
	var rows: Array = []
	for guest in get_guests():
		rows.append({
			"id": guest.id, "agent_id": guest.agent_id, "level": guest.level, "state": guest.state,
			"ticket": guest.ticket, "entrance_cell": SaveReader.vec2i_data(guest.entrance_cell),
			"reception_room_id": guest.reception_room_id, "room_id": guest.room_id,
			"target_cell": SaveReader.vec2i_data(guest.target_cell), "target_level": guest.target_level,
			"has_target": guest.has_target,
			"elevator_wait_minutes": SaveReader.float_data(guest.elevator_wait_minutes),
			"elevator_bonus": guest.elevator_bonus,
			"waited_minutes": SaveReader.float_data(guest.waited_minutes),
			"blocked_minutes": SaveReader.float_data(guest.blocked_minutes),
			"timer_minutes": SaveReader.float_data(guest.timer_minutes), "left_unhappy": guest.left_unhappy,
			"stay_price": guest.stay_price, "deposit_paid": guest.deposit_paid, "stay_completed": guest.stay_completed,
			"urge_minutes_left": SaveReader.float_data(guest.urge_minutes_left),
			"urge_minutes": SaveReader.float_data(guest.urge_minutes),
			"bath_phase": guest.bath_phase, "bath_room_id": guest.bath_room_id,
			"bath_timer": SaveReader.float_data(guest.bath_timer),
			"bath_trip_minutes": SaveReader.float_data(guest.bath_trip_minutes),
			"wait_total_minutes": SaveReader.float_data(guest.wait_total_minutes),
			"first_room_assigned": guest.first_room_assigned, "rooms_lost": guest.rooms_lost,
			"noted_bath_queue": guest.noted_bath_queue, "noted_bath_far": guest.noted_bath_far,
			"noted_bath_desperate": guest.noted_bath_desperate, "left_early": guest.left_early,
		})
		if guest.review != null:
			(rows[rows.size() - 1] as Dictionary)["review"] = {
				"score": guest.review.score, "motives": Reputation.result_motives_data(guest.review),
			}
	var dirty: Array = _dirty_lines.keys()
	dirty.sort()
	return {
		"guests": rows, "occupancy": occupancy.serialize(), "rng": SaveReader.rng_data(rng),
		"next_id": _next_id, "next_ticket": _next_ticket, "total_arrived": total_arrived,
		"total_checked_in": total_checked_in, "total_left_happy": total_left_happy,
		"total_left_unhappy": total_left_unhappy, "dirty_lines": dirty,
		"assign_dirty": _assign_dirty, "seen_revision": _seen_revision, "needs": needs.serialize(),
	}


## Sustituye a los huéspedes por los guardados (los agentes ya deben estar restaurados). No emite
## señales: se usa sobre un estado recién creado.
func restore(data: Dictionary, reader: SaveReader) -> void:
	_guests.clear()
	_by_agent.clear()
	_dirty_lines.clear()
	_bed_checks.clear()
	var rows: Array = reader.read_array(data, "guests", "huéspedes")
	for i in range(rows.size()):
		var where: String = "huéspedes.guests[%d]" % i
		var row: Dictionary = reader.as_dict(rows[i], where)
		if row.is_empty():
			continue
		var id: int = reader.read_int(row, "id", where, 1)
		var agent_id: int = reader.read_int(row, "agent_id", where, 1)
		var level: int = reader.read_int(row, "level", where, -64, 64)
		if _guests.has(id) or _by_agent.has(agent_id):
			reader.fail("%s: huésped o agente repetidos" % where)
			continue
		if _agents.get_agent(agent_id) == null:
			reader.fail("%s: su agente %d no existe" % [where, agent_id])
			continue
		var guest := Guest.new(id, agent_id, level)
		guest.state = reader.read_enum(row, "state", where, Guest.State.size()) as Guest.State
		guest.ticket = reader.read_int(row, "ticket", where, 0)
		guest.entrance_cell = reader.read_vec2i(row, "entrance_cell", where)
		guest.reception_room_id = reader.read_int(row, "reception_room_id", where, 0)
		guest.room_id = reader.read_int(row, "room_id", where, 0)
		guest.target_cell = reader.read_vec2i(row, "target_cell", where)
		guest.target_level = reader.read_int(row, "target_level", where, -64, 64)
		guest.elevator_wait_minutes = reader.read_float(row, "elevator_wait_minutes", where, 0.0)
		guest.elevator_bonus = reader.read_int(row, "elevator_bonus", where, 0, 10)
		guest.has_target = reader.read_bool(row, "has_target", where)
		guest.waited_minutes = reader.read_float(row, "waited_minutes", where, 0.0)
		guest.blocked_minutes = reader.read_float(row, "blocked_minutes", where, 0.0)
		guest.timer_minutes = reader.read_float(row, "timer_minutes", where, -1.0e9)
		guest.left_unhappy = reader.read_bool(row, "left_unhappy", where)
		guest.stay_price = reader.read_int(row, "stay_price", where, 0)
		guest.deposit_paid = reader.read_int(row, "deposit_paid", where, 0)
		guest.stay_completed = reader.read_bool(row, "stay_completed", where)
		guest.urge_minutes_left = reader.read_float(row, "urge_minutes_left", where, -1.0e9)
		guest.urge_minutes = reader.read_float(row, "urge_minutes", where, -1.0)
		guest.bath_phase = reader.read_enum(row, "bath_phase", where, Guest.BathPhase.size()) as Guest.BathPhase
		guest.bath_room_id = reader.read_int(row, "bath_room_id", where, 0)
		guest.bath_timer = reader.read_float(row, "bath_timer", where, -1.0e9)
		guest.bath_trip_minutes = reader.read_float(row, "bath_trip_minutes", where, 0.0)
		guest.wait_total_minutes = reader.read_float(row, "wait_total_minutes", where, 0.0)
		guest.first_room_assigned = reader.read_bool(row, "first_room_assigned", where)
		guest.rooms_lost = reader.read_int(row, "rooms_lost", where, 0)
		guest.noted_bath_queue = reader.read_bool(row, "noted_bath_queue", where)
		guest.noted_bath_far = reader.read_bool(row, "noted_bath_far", where)
		guest.noted_bath_desperate = reader.read_bool(row, "noted_bath_desperate", where)
		guest.left_early = reader.read_bool(row, "left_early", where)
		if row.has("review"):
			guest.review = Reputation.read_result(reader.read_dict(row, "review", where), reader, where + ".review")
		_guests[id] = guest
		_by_agent[agent_id] = id
	occupancy.restore(reader.read_dict(data, "occupancy", "huéspedes"), reader)
	for guest_id in occupancy.get_guest_ids():
		if not _guests.has(guest_id):
			reader.fail("huéspedes.occupancy: el huésped %d no existe" % guest_id)
	reader.read_rng(data, "rng", "huéspedes", rng)
	_next_id = reader.read_int(data, "next_id", "huéspedes", 1)
	_next_ticket = reader.read_int(data, "next_ticket", "huéspedes", 1)
	for id: int in _guests.keys():
		_next_id = maxi(_next_id, id + 1)
	total_arrived = reader.read_int(data, "total_arrived", "huéspedes", 0)
	total_checked_in = reader.read_int(data, "total_checked_in", "huéspedes", 0)
	total_left_happy = reader.read_int(data, "total_left_happy", "huéspedes", 0)
	total_left_unhappy = reader.read_int(data, "total_left_unhappy", "huéspedes", 0)
	for raw: Variant in reader.read_array(data, "dirty_lines", "huéspedes"):
		_dirty_lines[reader.as_int(raw, "huéspedes.dirty_lines", 1)] = true
	_assign_dirty = reader.read_bool(data, "assign_dirty", "huéspedes")
	_seen_revision = reader.read_int(data, "seen_revision", "huéspedes", -1)
	needs.restore(reader.read_dict(data, "needs", "huéspedes"), reader)
	needs.rebuild_reservations(get_guests(), reader)
