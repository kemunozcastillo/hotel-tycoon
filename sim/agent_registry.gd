class_name AgentRegistry
extends RefCounted
## Crea, guarda y mueve a los agentes.
##
## Cada agente sigue una ruta de A* a velocidad constante (Agent.speed, en celdas por minuto de
## juego), así que el reloj del juego manda: en pausa no se mueven y a x3 van el triple de
## rápido. Si el mapa cambia, antes de seguir comprueba que su ruta aún es transitable; si no,
## la recalcula, y si ya no hay camino queda BLOCKED y reintenta cuando el mapa vuelva a cambiar.
##
## Las rutas van por (celda, planta): para cambiar de planta sube o baja una escalera (más despacio,
## según su perfil) o pide un ascensor por `ride_requested` y espera en el rellano
## (WAITING_ELEVATOR). Quien lleva la cabina (ElevatorSystem) lo sube (`board`), lo lleva de planta
## en planta (`ride_to`) y lo deja en el rellano de su planta (`alight`).

## Apareció un agente.
signal agent_added(agent: Agent)
## Un agente desapareció (el objeto conserva su último estado y su id).
signal agent_removed(agent: Agent)
## Cambió el estado de un agente o su ruta (nuevo destino, ruta recalculada, llegada, bloqueo).
## Las posiciones no emiten señal: la vista las lee cada fotograma.
signal agent_state_changed(agent: Agent)

## Gancho `Callable(agent: Agent, elevator_id: int, to_level: int) -> bool`: el agente pide el ascensor
## en su rellano para ir a `to_level`. Sin él (o si devuelve false) no puede usar ascensores y busca
## otra ruta.
var ride_requested: Callable
## Gancho `Callable(agent_id: int)`: el agente ya no espera ni va en el ascensor (se paró, se le dio
## otro destino, desapareció o su ruta dejó de valer).
var ride_cancelled: Callable

var _grid: GridMap2D
var _agents: Dictionary = {} # id -> Agent
var _next_id: int = 1


func _init(grid: GridMap2D) -> void:
	_grid = grid


## Crea un agente en el centro de la celda. Devuelve null si la celda no se puede pisar.
func spawn(cell: Vector2i, level: int) -> Agent:
	if not _grid.is_walkable(cell, level):
		return null
	var agent := Agent.new(_next_id, level, Vector2(cell) + Vector2(0.5, 0.5))
	_next_id += 1
	_agents[agent.id] = agent
	agent_added.emit(agent)
	return agent


func remove(id: int) -> bool:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null:
		return false
	_cancel_ride(agent)
	_agents.erase(id)
	agent_removed.emit(agent)
	return true


func get_agent(id: int) -> Agent:
	return _agents.get(id) as Agent


## Todos los agentes, ordenados por id.
func get_agents() -> Array[Agent]:
	var result: Array[Agent] = []
	for agent: Agent in _agents.values():
		result.append(agent)
	result.sort_custom(func(a: Agent, b: Agent) -> bool: return a.id < b.id)
	return result


func get_agent_at(cell: Vector2i, level: int) -> Agent:
	for agent: Agent in get_agents():
		if agent.level == level and agent.get_cell() == cell:
			return agent
	return null


## Manda al agente a una celda de una planta (por defecto, la suya). Devuelve false (sin cambiar
## nada) si el agente no existe o no hay camino hasta allí. A quien va en la cabina se le cambia el
## destino y sigue al llegar a su planta.
func set_destination(id: int, cell: Vector2i, level: int = Agent.CURRENT_LEVEL) -> bool:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null:
		return false
	var target_level: int = agent.level if level == Agent.CURRENT_LEVEL else level
	if agent.state == Agent.State.RIDING:
		if not _grid.is_walkable(cell, target_level):
			return false
		agent.destination = cell
		agent.destination_level = target_level
		agent.has_destination = true
		agent_state_changed.emit(agent)
		return true
	var route: Array[Vector3i] = _route(agent, cell, target_level)
	if route.is_empty():
		return false
	_cancel_ride(agent)
	_leave_stairs(agent)
	_apply_path(agent, route)
	agent.destination = cell
	agent.destination_level = target_level
	agent.has_destination = true
	_set_state(agent, Agent.State.WALKING)
	agent_state_changed.emit(agent)
	return true


## Cancela el destino y deja al agente quieto donde esté.
func stop(id: int) -> void:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null:
		return
	_cancel_ride(agent)
	_leave_stairs(agent)
	_clear_route(agent)
	_set_state(agent, Agent.State.IDLE)
	agent_state_changed.emit(agent)


## Cancela el destino y pone al agente quieto en el centro de la celda, aunque no se pueda pisar
## (un huésped tumbado en la cama). Desde ahí puede volver a salir: el pathfinder admite un origen
## no pisable.
func place(id: int, cell: Vector2i) -> void:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null:
		return
	_cancel_ride(agent)
	_leave_stairs(agent)
	_clear_route(agent)
	agent.position = Vector2(cell) + Vector2(0.5, 0.5)
	_set_state(agent, Agent.State.IDLE)
	agent_state_changed.emit(agent)


## Avanza a todos los agentes con los minutos de juego transcurridos.
func tick(game_minutes: float) -> void:
	if game_minutes <= 0.0:
		return
	for agent: Agent in get_agents():
		match agent.state:
			Agent.State.WALKING:
				if agent.planned_revision != _grid.revision and not _revalidate(agent):
					continue
				_advance(agent, game_minutes)
			Agent.State.BLOCKED:
				if agent.planned_revision != _grid.revision:
					_retry_blocked(agent)
			Agent.State.WAITING_ELEVATOR:
				# Si el ascensor (o el resto del camino) dejó de valer, deja de esperar y busca otro.
				if agent.planned_revision != _grid.revision and not _path_is_still_valid(agent):
					_cancel_ride(agent)
					_set_state(agent, Agent.State.WALKING)
					_revalidate(agent)
				elif agent.planned_revision != _grid.revision:
					agent.planned_revision = _grid.revision


# --- Ascensor --------------------------------------------------------------------------------

## El agente entra en la cabina, cuyo hueco está en `shaft` (RIDING).
func board(id: int, shaft: Vector2i) -> void:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null:
		return
	agent.position = Vector2(shaft) + Vector2(0.5, 0.5)
	_set_state(agent, Agent.State.RIDING)
	agent_state_changed.emit(agent)


## La cabina con el agente pasa por otra planta.
func ride_to(id: int, level: int) -> void:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null or agent.level == level:
		return
	agent.level = level
	agent_state_changed.emit(agent)


## El agente sale de la cabina al rellano `landing` de la planta `level` y sigue su ruta (o, si su
## destino cambió mientras viajaba, la recalcula).
func alight(id: int, landing: Vector2i, level: int) -> void:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null:
		return
	agent.position = Vector2(landing) + Vector2(0.5, 0.5)
	agent.level = level
	var index: int = -1
	for i in range(agent.path.size()):
		if agent.path[i] == landing and agent.path_levels[i] == level:
			index = i
			break
	if index >= 0:
		agent.path = agent.path.slice(index + 1)
		agent.path_levels = agent.path_levels.slice(index + 1)
	_set_state(agent, Agent.State.WALKING)
	# Si le cambiaron el destino mientras viajaba, la ruta que le queda ya no lleva a él.
	var last: Vector3i = agent.get_spot()
	if not agent.path.is_empty():
		var end: int = agent.path.size() - 1
		last = Vector3i(agent.path[end].x, agent.path[end].y, agent.path_levels[end])
	if index < 0 or (agent.has_destination and last != _destination_spot(agent)):
		if not agent.has_destination or not _replan(agent):
			_arrive_or_block(agent)
			return
	elif agent.path.is_empty():
		_clear_route(agent)
		_set_state(agent, Agent.State.IDLE)
	agent_state_changed.emit(agent)


## El sistema de ascensores olvidó la llamada del agente (su ascensor cambió de id, se unió a otro o
## desapareció): deja de esperar y, en el próximo avance, comprueba su ruta y vuelve a pedir el
## ascensor que le toque (o busca otro camino).
func ride_dropped(id: int) -> void:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null or agent.state != Agent.State.WAITING_ELEVATOR:
		return
	agent.planned_revision = -1
	_set_state(agent, Agent.State.WALKING)
	agent_state_changed.emit(agent)


## El agente deja la cabina sin llegar a su planta (quitaron el ascensor o la planta): queda en
## `cell` de `level` y, si tenía destino, recalcula la ruta desde ahí.
func eject(id: int, cell: Vector2i, level: int) -> void:
	var agent: Agent = _agents.get(id) as Agent
	if agent == null:
		return
	agent.position = Vector2(cell) + Vector2(0.5, 0.5)
	agent.level = level
	_set_state(agent, Agent.State.WALKING)
	if not agent.has_destination or not _replan(agent):
		_arrive_or_block(agent)
		return
	agent_state_changed.emit(agent)


## Sin ruta: si tenía destino queda BLOCKED (reintenta al cambiar el mapa); si no, IDLE.
func _arrive_or_block(agent: Agent) -> void:
	agent.path = []
	agent.path_levels = []
	agent.planned_revision = _grid.revision
	_set_state(agent, Agent.State.BLOCKED if agent.has_destination else Agent.State.IDLE)
	agent_state_changed.emit(agent)


func _cancel_ride(agent: Agent) -> void:
	if (agent.state == Agent.State.WAITING_ELEVATOR or agent.state == Agent.State.RIDING) and not ride_cancelled.is_null():
		ride_cancelled.call(agent.id)


func _destination_spot(agent: Agent) -> Vector3i:
	return Vector3i(agent.destination.x, agent.destination.y, agent.destination_level)


# --- Rutas -------------------------------------------------------------------------------

## Guarda la ruta calculada desde la celda del agente (sin esa primera celda, salvo que el
## destino sea la propia celda: entonces va hasta su centro).
func _apply_path(agent: Agent, route: Array[Vector3i]) -> void:
	var cells: Array[Vector2i] = []
	var levels: Array[int] = []
	for i in range(route.size()):
		if i == 0 and route.size() > 1:
			continue
		cells.append(Vector2i(route[i].x, route[i].y))
		levels.append(route[i].z)
	agent.path = cells
	agent.path_levels = levels
	agent.planned_revision = _grid.revision


func _clear_route(agent: Agent) -> void:
	agent.path = []
	agent.path_levels = []
	agent.has_destination = false
	agent.planned_revision = -1


## La ruta del agente a (cell, level) con su perfil. Solo pide ascensores si hay quien los lleve.
func _route(agent: Agent, cell: Vector2i, level: int) -> Array[Vector3i]:
	return Pathfinder.find_route(_grid, agent.get_spot(), Vector3i(cell.x, cell.y, level), _profile_of(agent))


## El perfil con el que viaja el agente. Sin quien lleve los ascensores (`ride_requested`) no puede
## usarlos.
func _profile_of(agent: Agent) -> TravelProfile:
	var profile: TravelProfile = TravelProfile.of(agent.profile)
	profile.elevators = not ride_requested.is_null()
	return profile


## Recalcula la ruta hacia el destino actual. Devuelve false si ya no hay camino.
func _replan(agent: Agent) -> bool:
	_leave_stairs(agent)
	var route: Array[Vector3i] = _route(agent, agent.destination, agent.destination_level)
	if route.is_empty():
		return false
	_apply_path(agent, route)
	return true


## Si estaba en una escalera, se queda donde está (en su planta actual) y deja de subir.
func _leave_stairs(agent: Agent) -> void:
	agent.on_stairs = false
	agent.climb = 0.0


## Tras un cambio del mapa: conserva la ruta si sigue siendo transitable, si no la recalcula, y
## si tampoco hay camino pasa a BLOCKED. Devuelve true si el agente puede seguir caminando.
func _revalidate(agent: Agent) -> bool:
	if _path_is_still_valid(agent):
		agent.planned_revision = _grid.revision
		return true
	if _replan(agent):
		agent_state_changed.emit(agent)
		return true
	agent.path = []
	agent.path_levels = []
	agent.planned_revision = _grid.revision
	_set_state(agent, Agent.State.BLOCKED)
	agent_state_changed.emit(agent)
	return false


func _retry_blocked(agent: Agent) -> void:
	if _replan(agent):
		_set_state(agent, Agent.State.WALKING)
		agent_state_changed.emit(agent)
	else:
		agent.planned_revision = _grid.revision # no volver a intentarlo hasta el próximo cambio


func _path_is_still_valid(agent: Agent) -> bool:
	if not _grid.is_walkable(agent.destination, agent.destination_level):
		return false
	var profile: TravelProfile = _profile_of(agent)
	var previous: Vector3i = agent.stairs_from if agent.on_stairs else agent.get_spot()
	for i in range(agent.path.size()):
		var node := Vector3i(agent.path[i].x, agent.path[i].y, agent.path_levels[i])
		if node != previous and not Pathfinder.is_route_step_legal(_grid, previous, node, profile):
			return false
		previous = node
	return true


# --- Movimiento ----------------------------------------------------------------------------

func _advance(agent: Agent, game_minutes: float) -> void:
	var budget: float = agent.speed * game_minutes # celdas que puede recorrer en este tick (a pie llano)
	while budget > 0.0 and not agent.path.is_empty():
		var next_level: int = agent.path_levels[0]
		if not agent.on_stairs and next_level != agent.level:
			# Cambio de planta: escalera o ascensor.
			var next := Vector3i(agent.path[0].x, agent.path[0].y, next_level)
			var link: FloorLink = Pathfinder.best_link(_grid, agent.get_spot(), next, _profile_of(agent))
			if link == null:
				if not _replan(agent):
					_arrive_or_block(agent)
				return
			if link.kind == FloorLink.Kind.ELEVATOR:
				if not bool(ride_requested.call(agent, link.ref_id, next_level)):
					if not _replan(agent):
						_arrive_or_block(agent)
					return
				_set_state(agent, Agent.State.WAITING_ELEVATOR)
				agent_state_changed.emit(agent)
				return
			agent.on_stairs = true
			agent.stairs_from = agent.get_spot()
		# En la escalera cada celda cuesta más (y más con maleta).
		var cell_cost: float = 1.0
		if agent.on_stairs:
			cell_cost = Pathfinder.STAIRS_COST * TravelProfile.of(agent.profile).stairs_factor
		var target: Vector2 = Vector2(agent.path[0]) + Vector2(0.5, 0.5)
		var distance: float = agent.position.distance_to(target)
		if distance * cell_cost <= budget:
			agent.position = target
			budget -= distance * cell_cost
			agent.path.pop_front()
			agent.path_levels.pop_front()
			if agent.on_stairs:
				agent.level = next_level
				_leave_stairs(agent)
				agent_state_changed.emit(agent)
		else:
			agent.position += (target - agent.position).normalized() * (budget / cell_cost)
			budget = 0.0
			if agent.on_stairs:
				_update_climb(agent, next_level, target)
	if agent.path.is_empty():
		_clear_route(agent)
		_set_state(agent, Agent.State.IDLE)
		agent_state_changed.emit(agent)


## En la escalera: la planta cambia al pasar la mitad y `climb` dice la altura sobre ella.
func _update_climb(agent: Agent, to_level: int, target: Vector2) -> void:
	var start: Vector2 = Vector2(agent.stairs_from.x, agent.stairs_from.y) + Vector2(0.5, 0.5)
	var total: float = start.distance_to(target)
	if total <= 0.0:
		return
	var progress: float = clampf(start.distance_to(agent.position) / total, 0.0, 1.0)
	var direction: float = signf(float(to_level - agent.stairs_from.z))
	var level_before: int = agent.level
	if progress >= 0.5:
		agent.level = to_level
		agent.climb = direction * (progress - 1.0)
	else:
		agent.level = agent.stairs_from.z
		agent.climb = direction * progress
	if agent.level != level_before:
		agent_state_changed.emit(agent)


func _set_state(agent: Agent, new_state: Agent.State) -> void:
	agent.state = new_state


# --- Guardado -----------------------------------------------------------------------------------

func serialize() -> Dictionary:
	var rows: Array = []
	for agent in get_agents():
		rows.append({
			"id": agent.id, "level": agent.level,
			"position": [SaveReader.float_data(agent.position.x), SaveReader.float_data(agent.position.y)],
			"speed": SaveReader.float_data(agent.speed), "state": agent.state, "has_destination": agent.has_destination,
			"destination": SaveReader.vec2i_data(agent.destination), "destination_level": agent.destination_level,
			"path": _route_data(agent), "planned_revision": agent.planned_revision, "wanders": agent.wanders,
			"profile": TravelProfile.id_of(agent.profile), "climb": SaveReader.float_data(agent.climb),
			"on_stairs": agent.on_stairs, "stairs_from": SaveReader.vec3i_data(agent.stairs_from),
		})
	return {"next_id": _next_id, "agents": rows}


## La ruta como una lista de tríos [x, y, planta].
static func _route_data(agent: Agent) -> Array:
	var rows: Array = []
	for i in range(agent.path.size()):
		rows.append([agent.path[i].x, agent.path[i].y, agent.path_levels[i]])
	return rows


## Sustituye a los agentes por los guardados. No emite `agent_added` (se usa sobre un estado recién
## creado, antes de que exista la vista).
func restore(data: Dictionary, reader: SaveReader) -> void:
	_agents.clear()
	var saved_next: int = reader.read_int(data, "next_id", "agentes", 1)
	var rows: Array = reader.read_array(data, "agents", "agentes")
	_next_id = saved_next
	for i in range(rows.size()):
		var where: String = "agentes.agents[%d]" % i
		var row: Dictionary = reader.as_dict(rows[i], where)
		if row.is_empty():
			continue
		var id: int = reader.read_int(row, "id", where, 1)
		var level: int = reader.read_int(row, "level", where, -64, 64)
		if _agents.has(id):
			reader.fail("%s: el id %d está repetido" % [where, id])
			continue
		if not _grid.has_level(level):
			reader.fail("%s: el nivel %d no existe" % [where, level])
			continue
		var position_raw: Variant = row.get("position")
		if typeof(position_raw) != TYPE_ARRAY or (position_raw as Array).size() != 2:
			reader.fail("%s: 'position' debe ser una pareja [x, y]" % where)
			continue
		var position := Vector2(
			reader.as_float((position_raw as Array)[0], where + ".position[0]", 0.0, float(_grid.size.x)),
			reader.as_float((position_raw as Array)[1], where + ".position[1]", 0.0, float(_grid.size.y)))
		var agent := Agent.new(id, level, position)
		agent.speed = reader.read_float(row, "speed", where, 0.0, 1000.0)
		agent.state = reader.read_enum(row, "state", where, Agent.State.size()) as Agent.State
		agent.has_destination = reader.read_bool(row, "has_destination", where)
		agent.destination = reader.read_vec2i(row, "destination", where)
		agent.destination_level = reader.read_int(row, "destination_level", where, -64, 64)
		agent.planned_revision = reader.read_int(row, "planned_revision", where, -1)
		agent.wanders = reader.read_bool(row, "wanders", where)
		var profile: int = TravelProfile.kind_from_id(reader.read_string(row, "profile", where))
		if profile < 0:
			reader.fail("%s: perfil de viaje desconocido" % where)
			continue
		agent.profile = profile
		agent.climb = reader.read_float(row, "climb", where, -0.5, 0.5)
		agent.on_stairs = reader.read_bool(row, "on_stairs", where)
		agent.stairs_from = reader.read_vec3i(row, "stairs_from", where)
		var path_raw: Array = reader.read_array(row, "path", where)
		for j in range(path_raw.size()):
			var node: Vector3i = reader.as_vec3i(path_raw[j], "%s.path[%d]" % [where, j])
			agent.path.append(Vector2i(node.x, node.y))
			agent.path_levels.append(node.z)
		_agents[id] = agent
		_next_id = maxi(_next_id, id + 1)
