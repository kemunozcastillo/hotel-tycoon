class_name GuestNeeds
extends RefCounted
## Las ganas de ir al baño de los huéspedes alojados (cuelga de GuestRegistry, que le pasa cada
## huésped en STAYING). Todos los tiempos son minutos de juego; las cifras vienen de GuestRules.
##
## Ciclo: tumbado en su cama, cada 2-3 h de estancia le entran ganas. Busca entre los baños que puede
## usar (BathroomFinder.usable_baths_for: su privado o los compartidos) el libre más cercano con
## inodoro y lavabo alcanzables, lo reserva (un baño, una persona) y va al inodoro (GOING). Las
## búsquedas de cada paso se hacen al final (`assign_pending`), primero quien lleva más tiempo con
## ganas: un baño que queda libre es para el que más ha esperado. Lo usa
## unos minutos (TOILET), se le quitan las ganas, va al lavabo y se lava las manos (SINK), suelta el
## baño y vuelve a la cama (de eso se encarga GuestRegistry). Si no hay baño libre o alcanzable
## espera en la cama (WAITING) y se reintenta cuando cambia el mapa, las habitaciones o una reserva.
## El huésped sigue en STAYING todo el tiempo y su estancia sigue contando.
##
## Lo que cuenta para su nota: esperar a que quede libre un baño, tardar mucho en llegar y pasar
## mucho tiempo con ganas; con ganas durante `give_up_minutes` se marcha antes de tiempo.

## Se reservó o se soltó un baño (para refrescar el panel de la habitación).
signal bath_reservations_changed

enum Outcome {
	STAY, ## Sigue alojado.
	GIVE_UP, ## Lleva demasiado tiempo sin poder ir al baño: se va.
}

## Por qué espera con ganas (`waiting_reason`).
enum Waiting {
	NONE,
	NO_BATHROOM, ## No hay ningún baño que pueda usar y al que pueda llegar.
	BUSY, ## Los baños a los que puede llegar están ocupados.
}

var rng := RandomNumberGenerator.new()
var rules: GuestRules

var _grid: GridMap2D
var _agents: AgentRegistry
var _rooms: RoomRegistry
## `Callable(guest: Guest, cell: Vector2i, level: int) -> bool`: manda al huésped a una celda de una
## planta (GuestRegistry._send).
var _send: Callable
var _bath_users: Dictionary = {} # id del baño -> id del huésped
var _reasons: Dictionary = {} # id del huésped -> Waiting
## Sube con cada cambio que puede cambiar el resultado de buscar baño o de comprobar el suyo (mapa,
## habitaciones, reservas). Un huésped no repite la búsqueda ni la comprobación con la misma versión.
var _version: int = 0
var _seen_revision: int = -1
var _searched: Dictionary = {} # id del huésped -> versión de su última búsqueda sin éxito
var _checked: Dictionary = {} # id del huésped -> versión de la última comprobación de su baño
var _pending: Array[Guest] = [] # los que buscarán baño al final de este paso


## Lo que encuentra una búsqueda de baño (sin reservar nada).
class Probe extends RefCounted:
	## El baño libre más cercano que puede usar y al que llega (null si no hay).
	var best: Room = null
	## Si llega a alguno de los baños que puede usar (libre o no).
	var any_reachable: bool = false


func _init(grid: GridMap2D, agents: AgentRegistry, rooms: RoomRegistry, p_rules: GuestRules, send: Callable) -> void:
	_grid = grid
	_agents = agents
	_rooms = rooms
	rules = p_rules
	_send = send
	rng.randomize()


## Fija la semilla del azar (para pruebas reproducibles).
func set_seed(seed_value: int) -> void:
	rng.seed = seed_value


## Algo cambió (habitaciones): las búsquedas y comprobaciones se repiten.
func mark_dirty() -> void:
	_version += 1


## El huésped (0 = nadie) que tiene reservado ese baño.
func bath_user(bath_id: int) -> int:
	return int(_bath_users.get(bath_id, 0))


## Por qué espera con ganas el huésped (NONE si no espera). Si todavía no lo sabe (recién cargada la
## partida), lo averigua sin reservar nada.
func waiting_reason(guest: Guest) -> Waiting:
	if guest.bath_phase != Guest.BathPhase.WAITING:
		return Waiting.NONE
	if not _reasons.has(guest.id):
		var agent: Agent = _agents.get_agent(guest.agent_id)
		if agent == null:
			return Waiting.NONE
		var probe: Probe = _probe(guest, agent)
		if probe.best != null:
			return Waiting.NONE # hay uno libre: lo cogerá en el próximo paso
		_reasons[guest.id] = Waiting.BUSY if probe.any_reachable else Waiting.NO_BATHROOM
	return _reasons[guest.id] as Waiting


## El huésped acaba de tumbarse en su dormitorio: si no tiene ganas pendientes, sortea cuándo le
## entrarán.
func start_stay(guest: Guest) -> void:
	if not rules.needs_enabled:
		return
	if guest.urge_minutes < 0.0 and guest.urge_minutes_left <= 0.0:
		_schedule_urge(guest)


## El huésped deja de estar alojado (se va, pierde la habitación o desaparece): suelta su baño y se
## olvidan sus ganas.
func release(guest: Guest) -> void:
	_unreserve(guest)
	guest.bath_phase = Guest.BathPhase.NONE
	guest.bath_timer = 0.0
	guest.bath_trip_minutes = 0.0
	guest.urge_minutes = -1.0
	guest.urge_minutes_left = 0.0
	_reasons.erase(guest.id)
	_searched.erase(guest.id)
	_checked.erase(guest.id)
	_pending.erase(guest)


## Avanza las ganas y la visita al baño de un huésped alojado.
func tick_guest(guest: Guest, agent: Agent, game_minutes: float) -> Outcome:
	if not rules.needs_enabled:
		return Outcome.STAY
	if _grid.revision != _seen_revision:
		_seen_revision = _grid.revision
		_version += 1

	if guest.urge_minutes < 0.0:
		guest.urge_minutes_left -= game_minutes
		if guest.urge_minutes_left <= 0.0 and guest.bath_phase == Guest.BathPhase.NONE:
			guest.urge_minutes_left = 0.0
			guest.urge_minutes = 0.0
			_searched.erase(guest.id)
	else:
		guest.urge_minutes += game_minutes
		if guest.urge_minutes >= rules.desperate_minutes:
			guest.noted_bath_desperate = true
		if guest.urge_minutes >= rules.give_up_minutes and guest.bath_phase != Guest.BathPhase.TOILET \
				and guest.bath_phase != Guest.BathPhase.SINK:
			return Outcome.GIVE_UP

	match guest.bath_phase:
		Guest.BathPhase.NONE, Guest.BathPhase.WAITING:
			if guest.urge_minutes >= 0.0:
				# Busca al final del paso (`assign_pending`), en orden de espera.
				guest.bath_phase = Guest.BathPhase.WAITING
				if int(_searched.get(guest.id, -1)) != _version and not _pending.has(guest):
					_pending.append(guest)
		Guest.BathPhase.GOING:
			guest.bath_trip_minutes += game_minutes
			if not _keep_target(guest, agent, BathroomFinder.TOILET_FURNITURE):
				_drop(guest)
			elif _is_at_target(guest, agent):
				guest.bath_phase = Guest.BathPhase.TOILET
				guest.bath_timer = rules.toilet_minutes
				if guest.bath_trip_minutes > rules.bath_far_minutes:
					guest.noted_bath_far = true
		Guest.BathPhase.TOILET:
			if not _bath_is_valid(guest):
				_drop(guest)
			else:
				guest.bath_timer -= game_minutes
				if guest.bath_timer <= 0.0:
					guest.urge_minutes = -1.0
					_go_to_sink(guest)
		Guest.BathPhase.SINK:
			if not _keep_target(guest, agent, BathroomFinder.SINK_FURNITURE):
				_finish(guest)
			elif _is_at_target(guest, agent):
				guest.bath_timer -= game_minutes
				if guest.bath_timer <= 0.0:
					_finish(guest)
	return Outcome.STAY


## Hace las búsquedas de baño pendientes de este paso, primero quien lleva más tiempo con ganas (a
## igualdad, el de id más bajo). Lo llama GuestRegistry después de avanzar a todos los huéspedes.
func assign_pending() -> void:
	if _pending.is_empty():
		return
	var pending: Array[Guest] = _pending.duplicate()
	_pending.clear()
	pending.sort_custom(func(a: Guest, b: Guest) -> bool:
		return a.urge_minutes > b.urge_minutes or (a.urge_minutes == b.urge_minutes and a.id < b.id))
	for guest: Guest in pending:
		if guest.state != Guest.State.STAYING or guest.bath_phase != Guest.BathPhase.WAITING or guest.urge_minutes < 0.0:
			continue
		var agent: Agent = _agents.get_agent(guest.agent_id)
		if agent != null:
			_try_start_trip(guest, agent)


# --- Visita al baño ------------------------------------------------------------------------------

## Busca el baño libre más cercano que pueda usar y al que pueda llegar (inodoro y lavabo), lo
## reserva y va al inodoro. Si no hay, espera (WAITING) y anota si fue porque estaban ocupados.
func _try_start_trip(guest: Guest, agent: Agent) -> void:
	var probe: Probe = _probe(guest, agent)
	var best: Room = probe.best
	var any_reachable: bool = probe.any_reachable
	if best != null:
		_bath_users[best.id] = guest.id
		guest.bath_room_id = best.id
		bath_reservations_changed.emit()
		if _send.call(guest, BathroomFinder.toilet_use_cell(best, _grid), best.level):
			guest.bath_phase = Guest.BathPhase.GOING
			guest.bath_trip_minutes = 0.0
			_reasons.erase(guest.id)
			_searched.erase(guest.id)
			_checked[guest.id] = _version
			return
		_unreserve(guest)
	guest.bath_phase = Guest.BathPhase.WAITING
	if any_reachable:
		_reasons[guest.id] = Waiting.BUSY
		guest.noted_bath_queue = true
	else:
		_reasons[guest.id] = Waiting.NO_BATHROOM
	_searched[guest.id] = _version


## Busca, sin reservar nada, el baño libre más cercano que puede usar el huésped y al que llega (con
## inodoro y lavabo alcanzables), y si llega a alguno.
func _probe(guest: Guest, agent: Agent) -> Probe:
	var probe := Probe.new()
	var bedroom: Room = _rooms.get_room(guest.room_id)
	var baths: Array[Room] = BathroomFinder.usable_baths_for(bedroom, _rooms) if bedroom != null else ([] as Array[Room])
	if baths.is_empty():
		return probe
	var profile: TravelProfile = TravelProfile.of(TravelProfile.Kind.GUEST)
	profile.elevators = not _agents.ride_requested.is_null()
	var costs: Dictionary = Pathfinder.route_costs(_grid, agent.get_spot(), profile)
	var best_cost: float = INF
	for bath: Room in baths:
		var toilet: Vector2i = BathroomFinder.toilet_use_cell(bath, _grid)
		var sink: Vector2i = BathroomFinder.sink_use_cell(bath, _grid)
		var toilet_key := Vector3i(toilet.x, toilet.y, bath.level)
		if not costs.has(toilet_key) or not costs.has(Vector3i(sink.x, sink.y, bath.level)):
			continue
		probe.any_reachable = true
		if bath_user(bath.id) != 0 and bath_user(bath.id) != guest.id:
			continue
		if float(costs[toilet_key]) < best_cost:
			best_cost = costs[toilet_key]
			probe.best = bath
	return probe


## Del inodoro al lavabo. Sin lavabo al que ir, termina la visita.
func _go_to_sink(guest: Guest) -> void:
	var bath: Room = _rooms.get_room(guest.bath_room_id)
	var sink: Vector2i = BathroomFinder.sink_use_cell(bath, _grid) if bath != null else GuestRegistry.NO_CELL
	if sink == GuestRegistry.NO_CELL or not _send.call(guest, sink, bath.level):
		_finish(guest)
		return
	guest.bath_phase = Guest.BathPhase.SINK
	guest.bath_timer = rules.sink_minutes


## Fin de la visita: suelta el baño y sortea las próximas ganas. Vuelve a la cama solo.
func _finish(guest: Guest) -> void:
	_unreserve(guest)
	guest.bath_phase = Guest.BathPhase.NONE
	guest.bath_timer = 0.0
	guest.bath_trip_minutes = 0.0
	_schedule_urge(guest)


## Pierde el baño a mitad de visita (ya no puede usarlo o no llega): lo suelta y vuelve a esperar,
## con las mismas ganas.
func _drop(guest: Guest) -> void:
	_unreserve(guest)
	guest.bath_phase = Guest.BathPhase.WAITING
	guest.bath_timer = 0.0
	_reasons[guest.id] = Waiting.NO_BATHROOM
	_searched.erase(guest.id) # que busque enseguida otro


## true si el baño reservado sigue siendo uno que puede usar. Solo se comprueba de nuevo cuando algo
## cambió.
func _bath_is_valid(guest: Guest) -> bool:
	if int(_checked.get(guest.id, -1)) == _version:
		return true
	var bath: Room = _rooms.get_room(guest.bath_room_id)
	var bedroom: Room = _rooms.get_room(guest.room_id)
	if bath == null or bedroom == null or not BathroomFinder.usable_baths_for(bedroom, _rooms).has(bath):
		return false
	_checked[guest.id] = _version
	return true


## Mientras camina hacia un mueble del baño: si el baño ya no vale, false; si el punto de uso cambió,
## va al nuevo (false si no hay o no llega); si lleva demasiado bloqueado, false.
func _keep_target(guest: Guest, agent: Agent, furniture_id: StringName) -> bool:
	if guest.blocked_minutes >= GuestRegistry.BLOCKED_PATIENCE_MINUTES:
		return false
	if int(_checked.get(guest.id, -1)) == _version:
		return true
	if not _bath_is_valid(guest):
		return false
	var bath: Room = _rooms.get_room(guest.bath_room_id)
	var cell: Vector2i = RoomFurniture.first_open_spot(bath, _grid, furniture_id).cell
	if cell == GuestRegistry.NO_CELL:
		return false
	if cell != guest.target_cell or guest.target_level != bath.level or not guest.has_target:
		return bool(_send.call(guest, cell, bath.level))
	return true


func _is_at_target(guest: Guest, agent: Agent) -> bool:
	return guest.has_target and agent.state == Agent.State.IDLE and agent.get_cell() == guest.target_cell \
			and agent.level == guest.target_level


func _unreserve(guest: Guest) -> void:
	if guest.bath_room_id != 0 and bath_user(guest.bath_room_id) == guest.id:
		_bath_users.erase(guest.bath_room_id)
		_version += 1 # otro huésped puede usarlo ya
		bath_reservations_changed.emit()
	guest.bath_room_id = 0


# --- Guardado -----------------------------------------------------------------------------------

## Solo el azar: las reservas de los baños se rehacen con los huéspedes (`rebuild_reservations`) y
## lo demás son cachés que se recalculan.
func serialize() -> Dictionary:
	return {"rng": SaveReader.rng_data(rng)}


func restore(data: Dictionary, reader: SaveReader) -> void:
	reader.read_rng(data, "rng", "huéspedes.needs", rng)


## Rehace las reservas de los baños con los huéspedes restaurados y comprueba que cuadran: solo un
## huésped alojado puede estar de visita en el baño, el baño reservado tiene que existir y ser un
## baño, y no puede tenerlo nadie más.
func rebuild_reservations(guests: Array[Guest], reader: SaveReader) -> void:
	_bath_users.clear()
	_reasons.clear()
	_searched.clear()
	_checked.clear()
	_pending.clear()
	_version += 1
	for guest: Guest in guests:
		var where: String = "huéspedes: el huésped %d" % guest.id
		if guest.bath_phase != Guest.BathPhase.NONE and guest.state != Guest.State.STAYING:
			reader.fail("%s está de visita en el baño sin estar alojado" % where)
			continue
		var visiting: bool = guest.bath_phase == Guest.BathPhase.GOING or guest.bath_phase == Guest.BathPhase.TOILET \
				or guest.bath_phase == Guest.BathPhase.SINK
		if not visiting:
			if guest.bath_room_id != 0:
				reader.fail("%s tiene un baño reservado sin estar de visita" % where)
			continue
		var bath: Room = _rooms.get_room(guest.bath_room_id)
		if bath == null or bath.type_id != BathroomFinder.BATHROOM_TYPE:
			reader.fail("%s tiene reservado un baño que no existe (%d)" % [where, guest.bath_room_id])
		elif _bath_users.has(bath.id):
			reader.fail("%s tiene reservado el baño %d, que ya es de otro huésped" % [where, bath.id])
		else:
			_bath_users[bath.id] = guest.id


func _schedule_urge(guest: Guest) -> void:
	guest.urge_minutes = -1.0
	guest.urge_minutes_left = rng.randf_range(rules.urge_interval_min, rules.urge_interval_max)
