class_name GridMap2D
extends RefCounted
## Mapa de cuadrícula del edificio con soporte de varios niveles (pisos).
## Una celda es un Vector2i; el nivel es un int aparte (0 = planta baja,
## negativos = sótanos). Solo guarda y consulta datos; no conoce ninguna vista.

## El suelo de una celda cambió.
signal cell_changed(cell: Vector2i, level: int)
## Una pared (arista) cambió.
signal edge_changed(edge: Edge, level: int)
## Se creó un nivel nuevo.
signal level_added(level: int)
## El terreno de una celda cambió.
signal terrain_changed(cell: Vector2i, level: int)
## Se añadió o se quitó un mueble.
signal furniture_changed(item: PlacedFurniture, level: int)
## Un ascensor apareció, cambió de plantas o desapareció (se emite con su id).
signal elevator_changed(elevator_id: int)
## Una celda de una planta ganó o perdió un hueco de ascensor (no se emite si sigue siéndolo al
## ampliar, unir o partir un ascensor).
signal shaft_changed(cell: Vector2i, level: int)

## Las plantas que puede tener el hotel de una partida real (sótano y cuatro sobre la baja). El mapa
## de `GameState.new(...)` solo tiene el nivel 0; `GameState.new_hotel_game()` las crea todas.
const MIN_HOTEL_LEVEL: int = -1
const MAX_HOTEL_LEVEL: int = 4

var size: Vector2i
## Los terrenos exteriores que existen (calle, acera, césped...). Una celda sin terreno se comporta
## como antes de haber exterior: solo se puede pisar si tiene suelo construido.
var terrain: TerrainCatalog
## Los tipos de mueble que existen (cama, mostrador...).
var furniture: FurnitureCatalog
## Id que recibirá el próximo mueble (nunca se reutilizan).
var next_furniture_id: int = 1
## Los modelos de ascensor que existen.
var elevator_types: ElevatorCatalog
## Id que recibirá el próximo ascensor (nunca se reutilizan).
var next_elevator_id: int = 1

## Contador que sube con cada cambio del mapa (suelo, paredes, puertas o niveles). Permite a
## quien guarda un resultado derivado (como una ruta) saber si sigue siendo válido.
var revision: int = 0

var _levels: Dictionary = {} # int -> LevelLayer
var _furniture_items: Dictionary = {} # int (id) -> PlacedFurniture
var _elevators: Dictionary = {} # int (id) -> Elevator
var _shafts: Dictionary = {} # Vector3i (x, y, nivel) -> id del ascensor
# Enlaces entre plantas por nodo de origen, calculados para `_links_revision` (no es estado de la
# partida: se deducen de las escaleras, los ascensores y lo que se pisa).
var _links: Dictionary = {} # Vector3i -> Array[FloorLink]
var _links_revision: int = -1
var _no_links: Array[FloorLink] = []
# Pasos y costes de cada nivel calculados para `_steps_revision` (caché del buscador de rutas).
var _steps: Dictionary = {} # nivel -> StepData
var _steps_revision: int = -1


## Lo que el buscador de rutas necesita de un nivel, calculado de una vez: para cada celda (índice
## y × ancho + x), qué pasos se pueden dar desde ella (`masks`: bits 0..3 en el orden de
## Pathfinder.ORTHOGONAL_STEPS y 4..7 en el de DIAGONAL_STEPS, con las mismas reglas que
## Pathfinder.is_step_legal) y su coste de pisarla (`costs`, el de get_walk_cost).
class StepData extends RefCounted:
	var masks: PackedByteArray
	var costs: PackedFloat64Array


## El nivel 0 siempre existe.
func _init(p_size: Vector2i, p_terrain: TerrainCatalog = null, p_furniture: FurnitureCatalog = null,
		p_elevators: ElevatorCatalog = null) -> void:
	size = p_size
	elevator_types = p_elevators if p_elevators != null else ElevatorCatalog.load_default()
	furniture = p_furniture if p_furniture != null else FurnitureCatalog.load_default()
	terrain = p_terrain if p_terrain != null else TerrainCatalog.new()
	add_level(0)


## Crea un nivel vacío. Devuelve false si ya existía.
func add_level(level: int) -> bool:
	if _levels.has(level):
		return false
	_levels[level] = LevelLayer.new(size)
	revision += 1
	level_added.emit(level)
	return true


func has_level(level: int) -> bool:
	return _levels.has(level)


func get_levels() -> Array[int]:
	var result: Array[int] = []
	for level: int in _levels.keys():
		result.append(level)
	result.sort()
	return result


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y


## Una arista es válida si cae dentro del perímetro del mapa (incluido su borde sur/este).
func is_edge_valid(edge: Edge, level: int) -> bool:
	return has_level(level) and _layer(level).in_bounds_edge(edge)


func get_floor_type(cell: Vector2i, level: int) -> CellTypes.FloorType:
	if not has_level(level):
		return CellTypes.FloorType.NONE
	return _layer(level).get_floor_type(cell)


## Devuelve true si el suelo cambió (y entonces emite cell_changed).
func set_floor_type(cell: Vector2i, level: int, type: CellTypes.FloorType) -> bool:
	if not has_level(level):
		return false
	if not _layer(level).set_floor_type(cell, type):
		return false
	revision += 1
	cell_changed.emit(cell, level)
	return true


func get_edge_type(edge: Edge, level: int) -> CellTypes.EdgeType:
	if not has_level(level):
		return CellTypes.EdgeType.NONE
	return _layer(level).get_edge_type(edge)


## Devuelve true si la arista cambió de tipo (y entonces emite edge_changed).
func set_edge_type(edge: Edge, level: int, type: CellTypes.EdgeType) -> bool:
	if not has_level(level):
		return false
	if not _layer(level).set_edge_type(edge, type):
		return false
	revision += 1
	edge_changed.emit(edge, level)
	return true


func has_wall(edge: Edge, level: int) -> bool:
	return get_edge_type(edge, level) == CellTypes.EdgeType.WALL


func has_door(edge: Edge, level: int) -> bool:
	return get_edge_type(edge, level) == CellTypes.EdgeType.DOOR


## Atajo: `on` pone una pared (sustituyendo una puerta si la hubiera); `off` solo quita una
## pared, nunca una puerta.
func set_wall(edge: Edge, level: int, on: bool) -> bool:
	if on:
		return set_edge_type(edge, level, CellTypes.EdgeType.WALL)
	if not has_wall(edge, level):
		return false
	return set_edge_type(edge, level, CellTypes.EdgeType.NONE)


## Índice (TerrainCatalog) del terreno de la celda; 0 = sin terreno.
func get_terrain_index(cell: Vector2i, level: int) -> int:
	if not has_level(level):
		return 0
	return _layer(level).get_terrain(cell)


## El tipo de terreno de la celda ("sin terreno" si no hay).
func get_terrain_type(cell: Vector2i, level: int) -> TerrainType:
	return terrain.get_by_index(get_terrain_index(cell, level))


## Devuelve true si el terreno cambió (y entonces emite terrain_changed).
func set_terrain_index(cell: Vector2i, level: int, index: int) -> bool:
	if not has_level(level) or index >= terrain.count():
		return false
	if not _layer(level).set_terrain(cell, index):
		return false
	revision += 1
	terrain_changed.emit(cell, level)
	return true


## Única función que decide si una celda se puede pisar: tiene suelo construido o su terreno es
## caminable, y no hay un mueble que bloquee. Pathfinder, agentes y paseo preguntan solo aquí.
func is_walkable(cell: Vector2i, level: int) -> bool:
	if not has_level(level) or not in_bounds(cell):
		return false
	var item: PlacedFurniture = get_furniture_at(cell, level)
	if item != null and item.blocks():
		return false
	if not _shafts.is_empty() and _shafts.has(Vector3i(cell.x, cell.y, level)):
		return false
	return get_floor_type(cell, level) != CellTypes.FloorType.NONE or get_terrain_type(cell, level).walkable


## Coste de pisar la celda, como multiplicador de la distancia (1.0 = normal; siempre >= 1.0). Con
## suelo construido es 1.0; si no, el del terreno (la calle cuesta más que la acera).
func get_walk_cost(cell: Vector2i, level: int) -> float:
	if get_floor_type(cell, level) != CellTypes.FloorType.NONE:
		return 1.0
	return maxf(get_terrain_type(cell, level).cost, 1.0)


## Mueble que ocupa la celda, o null.
func get_furniture_at(cell: Vector2i, level: int) -> PlacedFurniture:
	if not has_level(level):
		return null
	return _furniture_items.get(_layer(level).get_furniture_id(cell)) as PlacedFurniture


func get_furniture_by_id(id: int) -> PlacedFurniture:
	return _furniture_items.get(id) as PlacedFurniture


## Escaleras cuya planta de arriba es `level` (las que dejan su hueco en ese nivel), ordenadas por id.
func get_upper_parts(level: int) -> Array[PlacedFurniture]:
	var result: Array[PlacedFurniture] = []
	for item: PlacedFurniture in get_stairs():
		if item.upper_level() == level:
			result.append(item)
	return result


## Todas las escaleras, ordenadas por id.
func get_stairs() -> Array[PlacedFurniture]:
	var result: Array[PlacedFurniture] = []
	var ids: Array = _furniture_items.keys()
	ids.sort()
	for id: int in ids:
		var item: PlacedFurniture = _furniture_items[id]
		if item.has_climb():
			result.append(item)
	return result


## La escalera que sale en esa celda de esa planta, o null.
func get_stairs_exiting_at(cell: Vector2i, level: int) -> PlacedFurniture:
	for item: PlacedFurniture in get_upper_parts(level):
		if item.exit_cell() == cell:
			return item
	return null


## Muebles de un nivel, ordenados por id.
func get_furniture_list(level: int) -> Array[PlacedFurniture]:
	var result: Array[PlacedFurniture] = []
	var ids: Array = _furniture_items.keys()
	ids.sort()
	for id: int in ids:
		var item: PlacedFurniture = _furniture_items[id]
		if item.level == level:
			result.append(item)
	return result


## Coloca un mueble. Devuelve null si alguna celda cae fuera del mapa o ya está ocupada (una escalera,
## también en la planta de encima, que tiene que existir). Solo valida eso: las reglas de juego
## (suelo, habitación, dinero) son de BuildCommands.
func add_furniture(type: FurnitureType, origin: Vector2i, rotation: int, level: int) -> PlacedFurniture:
	if type == null or not has_level(level):
		return null
	var item := PlacedFurniture.new(next_furniture_id, type, level, origin, rotation)
	if not _furniture_fits(item):
		return null
	next_furniture_id += 1
	_mark_furniture(item, item.id)
	_furniture_items[item.id] = item
	revision += 1
	furniture_changed.emit(item, level)
	return item


## Quita un mueble. Devuelve false si no existe.
func remove_furniture(id: int) -> bool:
	var item: PlacedFurniture = get_furniture_by_id(id)
	if item == null:
		return false
	_mark_furniture(item, 0)
	_furniture_items.erase(id)
	revision += 1
	furniture_changed.emit(item, item.level)
	return true


# --- Caché de pasos -----------------------------------------------------------------------------

## Los pasos y costes del nivel (ver StepData). Se calculan una vez por revisión del mapa; no
## modificar lo devuelto.
func step_data(level: int) -> StepData:
	if _steps_revision != revision:
		_steps.clear()
		_steps_revision = revision
	var data: StepData = _steps.get(level) as StepData
	if data == null:
		data = _compute_steps(level)
		_steps[level] = data
	return data


func _compute_steps(level: int) -> StepData:
	var data := StepData.new()
	var count: int = size.x * size.y
	data.masks.resize(count)
	data.costs.resize(count)
	if not has_level(level):
		data.costs.fill(1.0)
		return data
	var layer: LevelLayer = _layer(level)
	var edges_x: PackedByteArray = layer.edges_x_bytes()
	var edges_y: PackedByteArray = layer.edges_y_bytes()
	var wall: int = CellTypes.EdgeType.WALL
	# Qué celdas se pisan y cuánto cuestan: se pregunta a is_walkable y get_walk_cost (las únicas que lo
	# deciden), una vez por celda.
	var walk := PackedByteArray()
	walk.resize(count)
	for y in range(size.y):
		for x in range(size.x):
			var cell := Vector2i(x, y)
			walk[y * size.x + x] = 1 if is_walkable(cell, level) else 0
			data.costs[y * size.x + x] = get_walk_cost(cell, level)
	# Pasos ortogonales: arriba (y−1), abajo (y+1), izquierda (x−1), derecha (x+1); las paredes de cada
	# lado están en la arista norte u oeste de la celda o de su vecina.
	var row: int = size.x + 1
	var ortho := PackedByteArray()
	ortho.resize(count)
	for y in range(size.y):
		for x in range(size.x):
			var bits: int = 0
			if y > 0 and walk[(y - 1) * size.x + x] == 1 and edges_x[y * row + x] != wall:
				bits |= 1
			if y < size.y - 1 and walk[(y + 1) * size.x + x] == 1 and edges_x[(y + 1) * row + x] != wall:
				bits |= 2
			if x > 0 and walk[y * size.x + x - 1] == 1 and edges_y[y * row + x] != wall:
				bits |= 4
			if x < size.x - 1 and walk[y * size.x + x + 1] == 1 and edges_y[y * row + x + 1] != wall:
				bits |= 8
			ortho[y * size.x + x] = bits
	# Diagonales: los dos pasos ortogonales desde la celda y los dos desde las celdas de los lados.
	for y in range(size.y):
		for x in range(size.x):
			var i: int = y * size.x + x
			var bits: int = ortho[i]
			# (1, 1): derecha y abajo; desde la de la derecha, abajo; desde la de abajo, derecha.
			if bits & 8 and bits & 2 and ortho[i + 1] & 2 and ortho[i + size.x] & 8:
				bits |= 16
			# (1, −1): derecha y arriba.
			if bits & 8 and bits & 1 and ortho[i + 1] & 1 and ortho[i - size.x] & 8:
				bits |= 32
			# (−1, 1): izquierda y abajo.
			if bits & 4 and bits & 2 and ortho[i - 1] & 2 and ortho[i + size.x] & 4:
				bits |= 64
			# (−1, −1): izquierda y arriba.
			if bits & 4 and bits & 1 and ortho[i - 1] & 1 and ortho[i - size.x] & 4:
				bits |= 128
			data.masks[i] = bits
	return data


# --- Enlaces entre plantas -------------------------------------------------------------------------

## Los pasos a otras plantas que salen de esa celda: la entrada o la salida de una escalera, o el
## rellano de un ascensor (uno por cada otra planta que sirve). Solo los que se pueden usar ahora: los
## dos extremos se pisan y no los separa una pared de la escalera o del hueco. Se recalculan cuando
## cambia `revision`; no modificar la lista.
func get_links(cell: Vector2i, level: int) -> Array[FloorLink]:
	if _links_revision != revision:
		_rebuild_links()
	if _links.is_empty():
		return _no_links
	var links: Variant = _links.get(Vector3i(cell.x, cell.y, level))
	return links as Array[FloorLink] if links != null else _no_links


## El primer enlace de `from` a `to`, o null.
func link_between(from: Vector3i, to: Vector3i) -> FloorLink:
	for link: FloorLink in get_links(Vector2i(from.x, from.y), from.z):
		if link.to == to:
			return link
	return null


func _rebuild_links() -> void:
	_links_revision = revision
	_links = {}
	for stairs: PlacedFurniture in get_stairs():
		var entry := Vector3i(stairs.entry_cell().x, stairs.entry_cell().y, stairs.level)
		var exit := Vector3i(stairs.exit_cell().x, stairs.exit_cell().y, stairs.upper_level())
		if _stairs_end_open(stairs, entry) and _stairs_end_open(stairs, exit):
			_add_link(entry, FloorLink.new(FloorLink.Kind.STAIRS, exit, stairs.id))
			_add_link(exit, FloorLink.new(FloorLink.Kind.STAIRS, entry, stairs.id))
	for elevator: Elevator in get_elevators():
		var landing: Vector2i = elevator.landing_cell()
		var open: Array[int] = []
		for level: int in elevator.levels():
			if is_walkable(landing, level) and not is_blocked_between(elevator.cell, landing, level):
				open.append(level)
		for from_level: int in open:
			for to_level: int in open:
				if from_level == to_level:
					continue
				var link := FloorLink.new(FloorLink.Kind.ELEVATOR, Vector3i(landing.x, landing.y, to_level), elevator.id)
				link.minutes = elevator.travel_estimate(from_level, to_level)
				link.staff_only = elevator.type.staff_only
				_add_link(Vector3i(landing.x, landing.y, from_level), link)


## Un extremo de la escalera se puede usar si se pisa y no lo separa una pared de la huella.
func _stairs_end_open(stairs: PlacedFurniture, end: Vector3i) -> bool:
	var cell := Vector2i(end.x, end.y)
	if not is_walkable(cell, end.z):
		return false
	for step: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if stairs.contains(cell + step):
			return not is_blocked_between(cell, cell + step, end.z)
	return false


func _add_link(from: Vector3i, link: FloorLink) -> void:
	if not _links.has(from):
		var list: Array[FloorLink] = []
		_links[from] = list
	(_links[from] as Array[FloorLink]).append(link)


# --- Ascensores ---------------------------------------------------------------------------------

## El ascensor cuyo hueco está en esa celda de esa planta, o null.
func get_elevator_at(cell: Vector2i, level: int) -> Elevator:
	if _shafts.is_empty():
		return null
	return _elevators.get(_shafts.get(Vector3i(cell.x, cell.y, level), 0)) as Elevator


func get_elevator_by_id(id: int) -> Elevator:
	return _elevators.get(id) as Elevator


## Todos los ascensores, ordenados por id.
func get_elevators() -> Array[Elevator]:
	var result: Array[Elevator] = []
	var ids: Array = _elevators.keys()
	ids.sort()
	for id: int in ids:
		result.append(_elevators[id] as Elevator)
	return result


## Añade un ascensor (con `id` 0 recibe uno nuevo). Devuelve null si alguna de sus plantas no existe,
## la celda está fuera del mapa o ya tiene un hueco. Solo valida eso: las reglas de juego son de
## BuildCommands (ElevatorPlacement).
func add_elevator(type: ElevatorType, cell: Vector2i, rotation: int, min_level: int, max_level: int,
		id: int = 0) -> Elevator:
	var added: Array[Elevator] = reshape_elevators([], [Elevator.new(id, type, cell, rotation, min_level, max_level)])
	return added[0] if not added.is_empty() else null


## Quita un ascensor. Devuelve false si no existe.
func remove_elevator(id: int) -> bool:
	if not _elevators.has(id):
		return false
	reshape_elevators([id], [])
	return true


## Sustituye de una vez unos ascensores por otros (ampliar, unir, recortar o partir): quita los de
## `old_ids` y añade `new_ones` (los de id 0 reciben uno nuevo; los demás conservan el suyo). Si alguno
## nuevo no cabe (planta inexistente, fuera del mapa, hueco ocupado), no cambia nada y devuelve una
## lista vacía. Emite `shaft_changed` solo de las celdas que ganan o pierden hueco y `elevator_changed`
## de cada id afectado.
func reshape_elevators(old_ids: Array[int], new_ones: Array[Elevator]) -> Array[Elevator]:
	var removed: Dictionary = {} # Vector3i -> true
	var old_ones: Array[Elevator] = []
	for id: int in old_ids:
		var old: Elevator = _elevators.get(id) as Elevator
		if old != null:
			old_ones.append(old)
			for key: Vector3i in _shaft_keys(old):
				removed[key] = true
	var added: Dictionary = {}
	for elevator: Elevator in new_ones:
		if elevator.type == null or not in_bounds(elevator.cell):
			return [] as Array[Elevator]
		for key: Vector3i in _shaft_keys(elevator):
			if not has_level(key.z) or added.has(key) or (_shafts.has(key) and not removed.has(key)):
				return [] as Array[Elevator]
			added[key] = true
	for old: Elevator in old_ones:
		_elevators.erase(old.id)
		for key: Vector3i in _shaft_keys(old):
			_shafts.erase(key)
	var result: Array[Elevator] = []
	var touched: Dictionary = {}
	for old: Elevator in old_ones:
		touched[old.id] = true
	for elevator: Elevator in new_ones:
		var placed: Elevator = elevator
		if elevator.id == 0:
			placed = Elevator.new(next_elevator_id, elevator.type, elevator.cell, elevator.rotation,
					elevator.min_level, elevator.max_level)
		next_elevator_id = maxi(next_elevator_id, placed.id + 1)
		_elevators[placed.id] = placed
		for key: Vector3i in _shaft_keys(placed):
			_shafts[key] = placed.id
		touched[placed.id] = true
		result.append(placed)
	revision += 1
	var changed: Array = []
	for key: Vector3i in removed.keys():
		if not added.has(key):
			changed.append(key)
	for key: Vector3i in added.keys():
		if not removed.has(key):
			changed.append(key)
	changed.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return [a.z, a.y, a.x] < [b.z, b.y, b.x])
	for key: Vector3i in changed:
		shaft_changed.emit(Vector2i(key.x, key.y), key.z)
	var ids: Array = touched.keys()
	ids.sort()
	for id: int in ids:
		elevator_changed.emit(id)
	return result


static func _shaft_keys(elevator: Elevator) -> Array[Vector3i]:
	var keys: Array[Vector3i] = []
	for level: int in elevator.levels():
		keys.append(Vector3i(elevator.cell.x, elevator.cell.y, level))
	return keys


## Las capas que ocupa un mueble: la suya y, una escalera, también la de encima (con la misma huella).
func _furniture_layers(item: PlacedFurniture) -> Array[int]:
	var levels: Array[int] = [item.level]
	if item.has_climb():
		levels.append(item.upper_level())
	return levels


## true si todas las celdas del mueble están en el mapa y libres en sus capas.
func _furniture_fits(item: PlacedFurniture) -> bool:
	for level: int in _furniture_layers(item):
		if not has_level(level):
			return false
		for cell: Vector2i in item.cells():
			if not in_bounds(cell) or _layer(level).get_furniture_id(cell) != 0:
				return false
	return true


## Anota `id` (0 = libre) en las celdas del mueble de todas sus capas.
func _mark_furniture(item: PlacedFurniture, id: int) -> void:
	for level: int in _furniture_layers(item):
		for cell: Vector2i in item.cells():
			_layer(level).set_furniture_id(cell, id)


## true si se puede construir suelo (y paredes) en la celda. En la planta baja, si su terreno lo
## permite; en una planta de arriba, si hay suelo justo debajo (el apoyo); en el sótano, si el terreno
## de esa celda en la planta baja se puede construir (se excava bajo el césped, no bajo la acera ni la
## calle).
func is_buildable_cell(cell: Vector2i, level: int) -> bool:
	if not has_level(level) or not in_bounds(cell):
		return false
	if level > 0:
		return get_floor_type(cell, level - 1) != CellTypes.FloorType.NONE
	if level < 0:
		return get_terrain_type(cell, 0).buildable
	return get_terrain_type(cell, level).buildable


## true si el suelo de la celda sostiene el de la planta de encima (entonces no se puede quitar). El
## sótano no sostiene nada: la planta baja se apoya en el terreno.
func supports_above(cell: Vector2i, level: int) -> bool:
	return level >= 0 and has_level(level + 1) and get_floor_type(cell, level + 1) != CellTypes.FloorType.NONE


## true si se puede construir en la arista: basta con que una de las dos celdas que separa se pueda
## construir (así una puerta puede dar de un edificio sobre césped a la acera, que no se construye).
func is_buildable_edge(edge: Edge, level: int) -> bool:
	if not is_edge_valid(edge, level):
		return false
	var other: Vector2i = edge.cell + (Vector2i(0, -1) if edge.axis == Edge.Axis.X else Vector2i(-1, 0))
	return is_buildable_cell(edge.cell, level) or is_buildable_cell(other, level)


## true si no se puede pasar de `a` a `b`: solo lo bloquea una pared (las puertas se cruzan).
## Cualquier celda fuera del mapa, un nivel inexistente o un par de celdas no contiguas
## cuentan como bloqueados.
func is_blocked_between(a: Vector2i, b: Vector2i, level: int) -> bool:
	if not has_level(level) or not in_bounds(a) or not in_bounds(b):
		return true
	var edge: Edge = Edge.between(a, b)
	if edge == null:
		return true
	return has_wall(edge, level)


## true si entre `a` y `b` hay algo que separa habitaciones (pared o puerta). A diferencia de
## is_blocked_between, una celda vecina fuera del mapa NO cuenta como separada: solo la
## separa una pared o puerta en el borde. Las celdas no contiguas no están separadas.
func is_room_boundary(a: Vector2i, b: Vector2i, level: int) -> bool:
	if not has_level(level):
		return false
	var edge: Edge = Edge.between(a, b)
	if edge == null:
		return false
	return get_edge_type(edge, level) != CellTypes.EdgeType.NONE


func _layer(level: int) -> LevelLayer:
	return _levels[level] as LevelLayer


# --- Guardado -----------------------------------------------------------------------------------

func serialize() -> Dictionary:
	var levels: Dictionary = {}
	for level: int in get_levels():
		var layer_data: Dictionary = _layer(level).serialize()
		var furniture_rows: Array = []
		for item: PlacedFurniture in get_furniture_list(level):
			furniture_rows.append([item.id, str(item.type.id), item.origin.x, item.origin.y, item.rotation])
		layer_data["furniture"] = furniture_rows
		levels[str(level)] = layer_data
	# La paleta explica los índices de terreno guardados: así el archivo sigue valiendo si cambia el
	# orden de data/terrain_types.json.
	var palette: Array = [str(TerrainCatalog.NONE_ID)]
	for type: TerrainType in terrain.get_types():
		palette.append(str(type.id))
	var elevator_rows: Array = []
	for elevator: Elevator in get_elevators():
		elevator_rows.append([elevator.id, str(elevator.type.id), elevator.cell.x, elevator.cell.y,
				elevator.rotation, elevator.min_level, elevator.max_level])
	return {
		"size": SaveReader.vec2i_data(size), "revision": revision, "levels": levels, "terrain_palette": palette,
		"next_furniture_id": next_furniture_id, "elevators": elevator_rows, "next_elevator_id": next_elevator_id,
	}


## Rellena el mapa (que debe tener el mismo tamaño) con lo guardado. No emite señales de celdas o
## aristas: se usa sobre un estado recién creado, antes de que nadie lo mire. La revisión se
## restaura también, porque las rutas guardadas de los agentes se refieren a ella. Con
## `has_terrain` false (partidas de la versión 1) el mapa queda sin terreno. Un terreno que ya no
## existe en el catálogo se queda sin terreno, con un aviso.
func restore(data: Dictionary, reader: SaveReader, has_terrain: bool = true) -> void:
	var saved_size: Vector2i = reader.read_vec2i(data, "size", "mapa")
	if saved_size != size:
		reader.fail("mapa: el tamaño guardado %s no coincide con %s" % [str(saved_size), str(size)])
		return
	var saved_revision: int = reader.read_int(data, "revision", "mapa", 0)
	var levels: Dictionary = reader.read_dict(data, "levels", "mapa")
	if levels.is_empty():
		reader.fail("mapa: no hay ningún nivel")
		return
	var remap := PackedByteArray()
	if has_terrain:
		remap = _read_terrain_remap(data, reader)
	for key: Variant in levels.keys():
		if typeof(key) != TYPE_STRING or not (key as String).is_valid_int():
			reader.fail("mapa: nivel inválido '%s'" % str(key))
			continue
		var level: int = (key as String).to_int()
		if absi(level) > 64:
			reader.fail("mapa: nivel fuera de rango (%d)" % level)
			continue
		var layer_data: Dictionary = reader.as_dict(levels[key], "mapa.levels[%d]" % level)
		if layer_data.is_empty():
			continue
		add_level(level)
		_layer(level).restore(layer_data, reader, "mapa.levels[%d]" % level, remap)
	# Los muebles, cuando ya están todas las capas (una escalera ocupa también la de encima).
	for level: int in get_levels():
		var furniture_data: Variant = levels.get(str(level))
		if typeof(furniture_data) == TYPE_DICTIONARY:
			_restore_furniture(furniture_data as Dictionary, level, reader)
	# Sin la clave (partidas guardadas antes de los muebles) se empieza por el 1.
	var saved_next: int = reader.read_int(data, "next_furniture_id", "mapa", 1) if data.has("next_furniture_id") else 1
	for id: int in _furniture_items.keys():
		if id >= saved_next:
			reader.fail("mapa: el mueble %d no es menor que next_furniture_id (%d)" % [id, saved_next])
	next_furniture_id = saved_next
	_restore_elevators(data, reader)
	revision = saved_revision


## Coloca los ascensores guardados sin emitir señales. Un modelo que ya no existe se quita con un
## aviso; un ascensor con plantas que no existen, fuera del mapa, encima de otro hueco o de un mueble,
## con id repetido o giro inválido es un error.
func _restore_elevators(data: Dictionary, reader: SaveReader) -> void:
	var rows: Array = reader.read_array(data, "elevators", "mapa")
	for i in range(rows.size()):
		var where: String = "mapa.elevators[%d]" % i
		if typeof(rows[i]) != TYPE_ARRAY or (rows[i] as Array).size() != 7 or typeof(rows[i][1]) != TYPE_STRING:
			reader.fail("%s: debe ser [id, tipo, x, y, giro, planta mínima, planta máxima]" % where)
			continue
		var row: Array = rows[i]
		var id: int = reader.as_int(row[0], where + ".id", 1)
		var cell := Vector2i(reader.as_int(row[2], where + ".x"), reader.as_int(row[3], where + ".y"))
		var rotation: int = reader.as_int(row[4], where + ".giro", 0, 3)
		var low: int = reader.as_int(row[5], where + ".mín", -64, 64)
		var high: int = reader.as_int(row[6], where + ".máx", low, 64)
		var type: ElevatorType = elevator_types.get_type(StringName(row[1] as String))
		if type == null:
			reader.warn("el ascensor '%s' ya no existe: se quita del mapa" % (row[1] as String))
			continue
		if _elevators.has(id):
			reader.fail("%s: el id %d está repetido" % [where, id])
			continue
		var elevator := Elevator.new(id, type, cell, rotation, low, high)
		var fits: bool = in_bounds(cell)
		for key: Vector3i in _shaft_keys(elevator):
			if not has_level(key.z) or _shafts.has(key) or (fits and _layer(key.z).get_furniture_id(cell) != 0):
				fits = false
		if not fits:
			reader.fail("%s: fuera del mapa, en una planta que no existe o encima de otra cosa" % where)
			continue
		_elevators[id] = elevator
		for key: Vector3i in _shaft_keys(elevator):
			_shafts[key] = id
	next_elevator_id = reader.read_int(data, "next_elevator_id", "mapa", 1)
	for id: int in _elevators.keys():
		if id >= next_elevator_id:
			reader.fail("mapa: el ascensor %d no es menor que next_elevator_id (%d)" % [id, next_elevator_id])


## Coloca los muebles guardados de un nivel con su id, sin emitir señales. Un tipo que ya no existe
## se omite con un aviso; un mueble fuera del mapa, solapado, con id repetido o giro inválido es un
## error. Sin la clave `furniture` (partidas guardadas antes de los muebles) el nivel queda sin muebles.
func _restore_furniture(layer_data: Dictionary, level: int, reader: SaveReader) -> void:
	if not layer_data.has("furniture"):
		return
	var rows: Array = reader.read_array(layer_data, "furniture", "mapa.levels[%d]" % level)
	for i in range(rows.size()):
		var where: String = "mapa.levels[%d].furniture[%d]" % [level, i]
		if typeof(rows[i]) != TYPE_ARRAY or (rows[i] as Array).size() != 5 or typeof(rows[i][1]) != TYPE_STRING:
			reader.fail("%s: debe ser [id, tipo, x, y, giro]" % where)
			continue
		var row: Array = rows[i]
		var id: int = reader.as_int(row[0], where + ".id", 1)
		var rotation: int = reader.as_int(row[4], where + ".giro", 0, 3)
		var origin := Vector2i(reader.as_int(row[2], where + ".x"), reader.as_int(row[3], where + ".y"))
		var type: FurnitureType = furniture.get_type(StringName(row[1] as String))
		if type == null:
			reader.warn("el mueble '%s' ya no existe: se quita del mapa" % (row[1] as String))
			continue
		if _furniture_items.has(id):
			reader.fail("%s: el id %d está repetido" % [where, id])
			continue
		var item := PlacedFurniture.new(id, type, level, origin, rotation)
		if not _furniture_fits(item):
			reader.fail("%s: fuera del mapa, encima de otro mueble o sin planta encima" % where)
			continue
		_mark_furniture(item, id)
		_furniture_items[id] = item


## Para cada índice de la paleta guardada, el índice del mismo terreno en el catálogo actual.
func _read_terrain_remap(data: Dictionary, reader: SaveReader) -> PackedByteArray:
	var remap := PackedByteArray()
	var palette: Array = reader.read_array(data, "terrain_palette", "mapa")
	if palette.is_empty() or palette.size() > TerrainCatalog.MAX_TYPES + 1:
		reader.fail("mapa: la paleta de terrenos debe tener entre 1 y %d ids" % (TerrainCatalog.MAX_TYPES + 1))
		return remap
	for i in range(palette.size()):
		if typeof(palette[i]) != TYPE_STRING:
			reader.fail("mapa.terrain_palette[%d] debe ser texto" % i)
			remap.append(0)
			continue
		var id := StringName(palette[i] as String)
		var index: int = terrain.index_of(id)
		if index < 0:
			reader.warn("el terreno '%s' ya no existe: esas celdas quedan sin terreno" % str(id))
			index = 0
		remap.append(index)
	return remap
