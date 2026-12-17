class_name ElevatorSystem
extends RefCounted
## Lleva las cabinas de los ascensores. Un agente que llega al rellano pide el ascensor (`request`, lo
## llama AgentRegistry por su gancho `ride_requested`); la cabina va a su planta, abre las puertas, lo
## sube si cabe y lo deja en el rellano de la planta que pidió.
##
## Control colectivo, como los ascensores de verdad: con gente dentro la cabina sigue en su sentido y
## para donde alguien baja o donde alguien espera para ir en ese mismo sentido (si cabe); vacía, va
## a la llamada más cercana por delante en su sentido (o a la más lejana, donde da la vuelta), y si no
## hay ninguna por delante da la vuelta; sin llamadas se queda donde está. Al abrir: primero bajan,
## luego suben por orden de llamada hasta llenarse (los demás esperan la siguiente vuelta). Todo es
## determinista: las cabinas por id de ascensor y las colas por orden de llamada.
##
## Si un ascensor se quita, se recorta o se parte, quien va dentro sale en la planta servida más
## cercana (o en el hueco, si ya no queda ascensor) y recalcula su ruta; las llamadas que ya no se
## pueden atender se olvidan (sus agentes ven que su ruta dejó de valer y buscan otra).

## La cabina cambió (paró, abrió o cerró, subió o bajó alguien, recibió una llamada).
signal cabin_changed(elevator_id: int)
## Un agente entró en la cabina de un ascensor.
signal agent_boarded(agent_id: int, elevator_id: int)

const NO_STOP: int = -9999
## Cota de vueltas del bucle de un tick (cada vuelta cierra puertas, llega o viaja).
const MAX_STEPS_PER_TICK: int = 64

var _grid: GridMap2D
var _agents: AgentRegistry
var _cabins: Dictionary = {} # id del ascensor -> ElevatorCabin
var _by_agent: Dictionary = {} # id del agente -> id del ascensor (esperando o dentro)
var _next_order: int = 1


func _init(grid: GridMap2D, agents: AgentRegistry) -> void:
	_grid = grid
	_agents = agents
	grid.elevator_changed.connect(_on_elevator_changed)
	for elevator: Elevator in grid.get_elevators():
		_cabins[elevator.id] = ElevatorCabin.new(elevator.id, float(elevator.min_level))


# --- Consultas -------------------------------------------------------------------------------

## La cabina del ascensor, o null.
func cabin_of(elevator_id: int) -> ElevatorCabin:
	return _cabins.get(elevator_id) as ElevatorCabin


## Cuántos esperan ese ascensor en esa planta.
func waiting_at(elevator_id: int, level: int) -> int:
	var cabin: ElevatorCabin = cabin_of(elevator_id)
	if cabin == null:
		return 0
	var count: int = 0
	for call: Dictionary in cabin.calls:
		if int(call["from_level"]) == level:
			count += 1
	return count


## El ascensor que espera o en el que va el agente (0 si ninguno).
func elevator_of(agent_id: int) -> int:
	return int(_by_agent.get(agent_id, 0))


# --- Llamadas ----------------------------------------------------------------------------------

## El agente, en el rellano de su planta, pide ir a `to_level`. Devuelve false si el ascensor no
## existe, no sirve alguna de las dos plantas o es del personal y el agente no.
func request(agent: Agent, elevator_id: int, to_level: int) -> bool:
	var elevator: Elevator = _grid.get_elevator_by_id(elevator_id)
	if elevator == null or not elevator.serves(agent.level) or not elevator.serves(to_level) or to_level == agent.level:
		return false
	if elevator.type.staff_only and not TravelProfile.of(agent.profile).staff:
		return false
	cancel(agent.id)
	var cabin: ElevatorCabin = _cabin_for(elevator)
	cabin.calls.append({"agent_id": agent.id, "from_level": agent.level, "to_level": to_level, "order": _next_order})
	_next_order += 1
	_by_agent[agent.id] = elevator_id
	cabin_changed.emit(elevator_id)
	return true


## El agente ya no espera ni va en el ascensor (no mueve al agente).
func cancel(agent_id: int) -> void:
	if not _by_agent.has(agent_id):
		return
	var elevator_id: int = _by_agent[agent_id]
	_by_agent.erase(agent_id)
	var cabin: ElevatorCabin = cabin_of(elevator_id)
	if cabin == null:
		return
	cabin.calls = cabin.calls.filter(func(call: Dictionary) -> bool: return int(call["agent_id"]) != agent_id)
	cabin.riders = cabin.riders.filter(func(rider: Dictionary) -> bool: return int(rider["agent_id"]) != agent_id)
	cabin_changed.emit(elevator_id)


# --- Avance ------------------------------------------------------------------------------------

func tick(game_minutes: float) -> void:
	if game_minutes <= 0.0 or _cabins.is_empty():
		return
	var ids: Array = _cabins.keys()
	ids.sort()
	for id: int in ids:
		var elevator: Elevator = _grid.get_elevator_by_id(id)
		if elevator != null:
			_tick_cabin(_cabins[id] as ElevatorCabin, elevator, game_minutes)


func _tick_cabin(cabin: ElevatorCabin, elevator: Elevator, game_minutes: float) -> void:
	var budget: float = game_minutes
	var steps: int = 0
	while budget > 0.0 and steps < MAX_STEPS_PER_TICK:
		steps += 1
		if cabin.doors_open():
			# Con las puertas abiertas sube quien llegue tarde (si va en su sentido y cabe).
			_board(cabin, elevator, cabin.current_level())
			var spent: float = minf(budget, cabin.door_minutes_left)
			cabin.door_minutes_left -= spent
			budget -= spent
			if cabin.door_minutes_left <= 0.0:
				cabin.door_minutes_left = 0.0
				cabin_changed.emit(cabin.elevator_id)
			continue
		var target: int = _next_stop(cabin, elevator)
		if target == NO_STOP:
			cabin.direction = 0
			return
		if is_equal_approx(cabin.position, float(target)):
			cabin.position = float(target)
			_arrive(cabin, elevator, target)
			continue
		cabin.direction = 1 if float(target) > cabin.position else -1
		var distance: float = absf(float(target) - cabin.position)
		var travel: float = elevator.type.speed * budget
		if travel >= distance:
			cabin.position = float(target)
			budget -= distance / elevator.type.speed
		else:
			cabin.position += float(cabin.direction) * travel
			budget = 0.0
		for rider: Dictionary in cabin.riders:
			_agents.ride_to(int(rider["agent_id"]), cabin.current_level())


## Llega a una parada: bajan los que van a ella, suben los que esperan en su sentido y abre las
## puertas.
func _arrive(cabin: ElevatorCabin, elevator: Elevator, level: int) -> void:
	var staying: Array[Dictionary] = []
	for rider: Dictionary in cabin.riders:
		if int(rider["to_level"]) == level:
			_by_agent.erase(int(rider["agent_id"]))
			_agents.alight(int(rider["agent_id"]), elevator.landing_cell(), level)
		else:
			staying.append(rider)
	cabin.riders = staying
	if not cabin.riders.is_empty():
		cabin.direction = signi(int(cabin.riders[0]["to_level"]) - level)
	elif cabin.direction == 0 or not _calls_ahead(cabin, level, cabin.direction):
		cabin.direction = 0
		var first: Dictionary = _first_call_at(cabin, level)
		if not first.is_empty():
			cabin.direction = signi(int(first["to_level"]) - level)
	_board(cabin, elevator, level)
	cabin.door_minutes_left = maxf(elevator.type.door_minutes, 0.0001)
	cabin_changed.emit(cabin.elevator_id)


## Suben los que esperan en `level` para ir en el sentido de la cabina, por orden, mientras quepan.
func _board(cabin: ElevatorCabin, elevator: Elevator, level: int) -> void:
	var remaining: Array[Dictionary] = []
	var changed: bool = false
	for call: Dictionary in cabin.calls:
		var call_direction: int = signi(int(call["to_level"]) - int(call["from_level"]))
		if int(call["from_level"]) != level or cabin.riders.size() >= elevator.type.capacity:
			remaining.append(call)
			continue
		if cabin.direction == 0:
			cabin.direction = call_direction
		if call_direction != cabin.direction:
			remaining.append(call)
			continue
		cabin.riders.append({"agent_id": call["agent_id"], "to_level": call["to_level"]})
		_agents.board(int(call["agent_id"]), elevator.cell)
		agent_boarded.emit(int(call["agent_id"]), elevator.id)
		changed = true
	cabin.calls = remaining
	if changed:
		cabin_changed.emit(cabin.elevator_id)


## La próxima planta en la que parar, o NO_STOP si no hay nada que hacer.
func _next_stop(cabin: ElevatorCabin, elevator: Elevator) -> int:
	var here: float = cabin.position
	if not cabin.riders.is_empty():
		var best: int = NO_STOP
		var has_room: bool = cabin.riders.size() < elevator.type.capacity
		for rider: Dictionary in cabin.riders:
			best = _nearer(best, int(rider["to_level"]), here)
		if has_room:
			for call: Dictionary in cabin.calls:
				var from: int = int(call["from_level"])
				var call_direction: int = signi(int(call["to_level"]) - from)
				var at_or_ahead: bool = _is_ahead(from, here, cabin.direction) or is_equal_approx(float(from), here)
				if call_direction == cabin.direction and at_or_ahead:
					best = _nearer(best, from, here)
		return best
	if cabin.calls.is_empty():
		return NO_STOP
	if cabin.direction != 0:
		var stop: int = _stop_towards(cabin, here, cabin.direction)
		if stop != NO_STOP:
			return stop
		stop = _stop_towards(cabin, here, -cabin.direction)
		if stop != NO_STOP:
			return stop
	# Quieta: la llamada más cercana (a igual distancia, la más baja; luego la más antigua).
	var nearest: int = NO_STOP
	for call: Dictionary in cabin.calls:
		var from: int = int(call["from_level"])
		if nearest == NO_STOP or absf(float(from) - here) < absf(float(nearest) - here) \
				or (absf(float(from) - here) == absf(float(nearest) - here) and from < nearest):
			nearest = from
	return nearest


## Vacía, mirando en `direction`: la llamada más cercana que va en ese sentido o, si no hay, la más
## lejana por delante (donde dará la vuelta). NO_STOP si no hay llamadas por delante (o aquí mismo).
func _stop_towards(cabin: ElevatorCabin, here: float, direction: int) -> int:
	var same: int = NO_STOP
	var farthest: int = NO_STOP
	for call: Dictionary in cabin.calls:
		var from: int = int(call["from_level"])
		if not _is_ahead(from, here, direction) and not is_equal_approx(float(from), here):
			continue
		if signi(int(call["to_level"]) - from) == direction:
			same = _nearer(same, from, here)
		if farthest == NO_STOP or absf(float(from) - here) > absf(float(farthest) - here):
			farthest = from
	return same if same != NO_STOP else farthest


func _calls_ahead(cabin: ElevatorCabin, level: int, direction: int) -> bool:
	for call: Dictionary in cabin.calls:
		if _is_ahead(int(call["from_level"]), float(level), direction):
			return true
	return false


func _first_call_at(cabin: ElevatorCabin, level: int) -> Dictionary:
	for call: Dictionary in cabin.calls:
		if int(call["from_level"]) == level:
			return call
	return {}


static func _is_ahead(level: int, here: float, direction: int) -> bool:
	return (direction > 0 and float(level) > here and not is_equal_approx(float(level), here)) \
			or (direction < 0 and float(level) < here and not is_equal_approx(float(level), here))


## De `current` y `candidate`, la más cercana a `here` (a igual distancia, la que ya había).
static func _nearer(current: int, candidate: int, here: float) -> int:
	if current == NO_STOP or absf(float(candidate) - here) < absf(float(current) - here):
		return candidate
	return current


# --- Cambios del ascensor -----------------------------------------------------------------------

func _cabin_for(elevator: Elevator) -> ElevatorCabin:
	if not _cabins.has(elevator.id):
		_cabins[elevator.id] = ElevatorCabin.new(elevator.id, float(elevator.min_level))
	return _cabins[elevator.id] as ElevatorCabin


## Un ascensor apareció, cambió de plantas o desapareció: crea, recorta o quita su cabina. Quien va
## dentro y ya no puede llegar sale; las llamadas que ya no se atienden se olvidan.
func _on_elevator_changed(elevator_id: int) -> void:
	var elevator: Elevator = _grid.get_elevator_by_id(elevator_id)
	var cabin: ElevatorCabin = cabin_of(elevator_id)
	if elevator == null:
		if cabin == null:
			return
		_cabins.erase(elevator_id)
		for rider: Dictionary in cabin.riders:
			var agent_id: int = int(rider["agent_id"])
			_by_agent.erase(agent_id)
			var agent: Agent = _agents.get_agent(agent_id)
			if agent != null:
				# Si el hueco sigue siendo de otro ascensor (se unieron), sale a su rellano.
				var level: int = cabin.current_level()
				var other: Elevator = _grid.get_elevator_at(agent.get_cell(), level)
				_agents.eject(agent_id, other.landing_cell() if other != null else agent.get_cell(), level)
		for call: Dictionary in cabin.calls:
			_drop_call(call)
		cabin_changed.emit(elevator_id)
		return
	if cabin == null:
		_cabin_for(elevator)
		cabin_changed.emit(elevator_id)
		return
	var level: int = clampi(cabin.current_level(), elevator.min_level, elevator.max_level)
	var cabin_lost: bool = not elevator.serves(cabin.current_level())
	var staying: Array[Dictionary] = []
	for rider: Dictionary in cabin.riders:
		var agent_id: int = int(rider["agent_id"])
		if cabin_lost or not elevator.serves(int(rider["to_level"])):
			_by_agent.erase(agent_id)
			_agents.eject(agent_id, elevator.landing_cell(), level)
		else:
			staying.append(rider)
	cabin.riders = staying
	var calls: Array[Dictionary] = []
	for call: Dictionary in cabin.calls:
		if elevator.serves(int(call["from_level"])) and elevator.serves(int(call["to_level"])):
			calls.append(call)
		else:
			_drop_call(call)
	cabin.calls = calls
	if cabin_lost:
		cabin.position = float(level)
		cabin.door_minutes_left = 0.0
		cabin.direction = 0
	cabin_changed.emit(elevator_id)


## Olvida una llamada y avisa a su agente, que dejará de esperar y volverá a pedir el ascensor que le
## toque (o buscará otro camino).
func _drop_call(call: Dictionary) -> void:
	var agent_id: int = int(call["agent_id"])
	_by_agent.erase(agent_id)
	_agents.ride_dropped(agent_id)


# --- Guardado -----------------------------------------------------------------------------------

## Cada cabina con su posición, sentido, puertas, pasajeros ([agente, planta de destino]) y llamadas
## ([agente, planta, destino, orden]), más el contador de orden de las llamadas.
func serialize() -> Dictionary:
	var rows: Array = []
	var ids: Array = _cabins.keys()
	ids.sort()
	for id: int in ids:
		var cabin: ElevatorCabin = _cabins[id]
		var riders: Array = []
		for rider: Dictionary in cabin.riders:
			riders.append([rider["agent_id"], rider["to_level"]])
		var calls: Array = []
		for call: Dictionary in cabin.calls:
			calls.append([call["agent_id"], call["from_level"], call["to_level"], call["order"]])
		rows.append({
			"elevator_id": id, "position": SaveReader.float_data(cabin.position), "direction": cabin.direction,
			"door": SaveReader.float_data(cabin.door_minutes_left), "riders": riders, "calls": calls,
		})
	return {"next_order": _next_order, "cabins": rows}


## Sustituye las cabinas por las guardadas (el mapa y los agentes ya deben estar restaurados). Es un
## error un pasajero o una llamada de un agente que no existe, que no está en ese estado
## (RIDING / WAITING_ELEVATOR) o que está dos veces, una planta que el ascensor no sirve y un agente
## RIDING o WAITING_ELEVATOR que no está en ninguna cabina. La cabina de un ascensor que ya no existe
## (su modelo desapareció) se descarta; un ascensor sin cabina guardada la recibe nueva.
func restore(data: Dictionary, reader: SaveReader) -> void:
	_cabins.clear()
	_by_agent.clear()
	var orphan_riders: Array[int] = []
	var orphan_waiters: Array[int] = []
	_next_order = reader.read_int(data, "next_order", "ascensores", 1)
	var rows: Array = reader.read_array(data, "cabins", "ascensores")
	for i in range(rows.size()):
		var where: String = "ascensores.cabins[%d]" % i
		var row: Dictionary = reader.as_dict(rows[i], where)
		if row.is_empty():
			continue
		var id: int = reader.read_int(row, "elevator_id", where, 1)
		var elevator: Elevator = _grid.get_elevator_by_id(id)
		if elevator == null:
			# Su modelo ya no existe (el mapa lo quitó con un aviso): quien iba dentro o lo esperaba
			# se queda donde está y busca otro camino.
			_note_orphans(row, "riders", orphan_riders)
			_note_orphans(row, "calls", orphan_waiters)
			continue
		if _cabins.has(id):
			reader.fail("%s: cabina repetida" % where)
			continue
		var cabin := ElevatorCabin.new(id, reader.read_float(row, "position", where, float(elevator.min_level), float(elevator.max_level)))
		cabin.direction = reader.read_int(row, "direction", where, -1, 1)
		cabin.door_minutes_left = reader.read_float(row, "door", where, 0.0, 1000.0)
		for j in range(reader.read_array(row, "riders", where).size()):
			var raw: Variant = (row["riders"] as Array)[j]
			var item: String = "%s.riders[%d]" % [where, j]
			if typeof(raw) != TYPE_ARRAY or (raw as Array).size() != 2:
				reader.fail("%s: debe ser [agente, planta]" % item)
				continue
			var agent_id: int = reader.as_int(raw[0], item + "[0]", 1)
			var to_level: int = reader.as_int(raw[1], item + "[1]", -64, 64)
			if _check_agent(agent_id, Agent.State.RIDING, item, reader) and _check_level(elevator, to_level, item, reader):
				cabin.riders.append({"agent_id": agent_id, "to_level": to_level})
				_by_agent[agent_id] = id
		for j in range(reader.read_array(row, "calls", where).size()):
			var raw: Variant = (row["calls"] as Array)[j]
			var item: String = "%s.calls[%d]" % [where, j]
			if typeof(raw) != TYPE_ARRAY or (raw as Array).size() != 4:
				reader.fail("%s: debe ser [agente, planta, destino, orden]" % item)
				continue
			var agent_id: int = reader.as_int(raw[0], item + "[0]", 1)
			var from_level: int = reader.as_int(raw[1], item + "[1]", -64, 64)
			var to_level: int = reader.as_int(raw[2], item + "[2]", -64, 64)
			var order: int = reader.as_int(raw[3], item + "[3]", 0, _next_order - 1)
			if _check_agent(agent_id, Agent.State.WAITING_ELEVATOR, item, reader) \
					and _check_level(elevator, from_level, item, reader) and _check_level(elevator, to_level, item, reader):
				cabin.calls.append({"agent_id": agent_id, "from_level": from_level, "to_level": to_level, "order": order})
				_by_agent[agent_id] = id
		_cabins[id] = cabin
	for elevator: Elevator in _grid.get_elevators():
		_cabin_for(elevator)
	for agent_id: int in orphan_riders:
		var agent: Agent = _agents.get_agent(agent_id)
		if agent != null and agent.state == Agent.State.RIDING and not _by_agent.has(agent_id):
			_agents.eject(agent_id, agent.get_cell(), agent.level)
	for agent_id: int in orphan_waiters:
		_agents.ride_dropped(agent_id)
	for agent: Agent in _agents.get_agents():
		if (agent.state == Agent.State.RIDING or agent.state == Agent.State.WAITING_ELEVATOR) and not _by_agent.has(agent.id):
			reader.fail("ascensores: el agente %d está en un ascensor o esperándolo pero no figura en ninguna cabina" % agent.id)


## Los agentes (primer valor de cada fila de `key`) de la cabina de un ascensor que ya no existe.
static func _note_orphans(row: Dictionary, key: String, into: Array[int]) -> void:
	if typeof(row.get(key)) != TYPE_ARRAY:
		return
	for entry: Variant in row[key]:
		if typeof(entry) == TYPE_ARRAY and not (entry as Array).is_empty() \
				and (typeof(entry[0]) == TYPE_INT or typeof(entry[0]) == TYPE_FLOAT):
			into.append(int(entry[0]))


func _check_agent(agent_id: int, expected: Agent.State, where: String, reader: SaveReader) -> bool:
	var agent: Agent = _agents.get_agent(agent_id)
	if agent == null or agent.state != expected or _by_agent.has(agent_id):
		reader.fail("%s: el agente %d no existe, no está %s o figura dos veces" % [where, agent_id,
				"dentro" if expected == Agent.State.RIDING else "esperando"])
		return false
	return true


func _check_level(elevator: Elevator, level: int, where: String, reader: SaveReader) -> bool:
	if not elevator.serves(level):
		reader.fail("%s: el ascensor %d no sirve la planta %d" % [where, elevator.id, level])
		return false
	return true
