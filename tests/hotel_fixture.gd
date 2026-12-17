class_name HotelFixture
extends RefCounted
## Hotel de prueba para los tests de huéspedes: un vestíbulo de suelo abierto con una entrada, una
## recepción y N dormitorios, todos con su puerta al vestíbulo.
##
##   mapa 30x14, entrada en (1,7), recepción de 4x3 en (8,2) con la puerta al oeste,
##   dormitorios de 3x2 en la fila 9 (x = 3, 8, 13, ...) con la puerta al norte.
##
## Muebles: el mostrador en (10,3) sin girar (huella (10,3)-(11,3), el huésped en (10,4) y el
## recepcionista en (10,2)); en cada dormitorio una cama en (5 + 5i, 9) girada 2 (huella en la
## columna del este, puntos de uso en la del medio: (4,9) y (4,10) en el dormitorio 0).

const MAP_SIZE: Vector2i = Vector2i(30, 14)
const ENTRANCE: Vector2i = Vector2i(1, 7)
const RECEPTION_RECT: Rect2i = Rect2i(Vector2i(8, 2), Vector2i(4, 3))
const DESK_ORIGIN: Vector2i = Vector2i(10, 3)
## Baño privado del dormitorio 0: debajo de él (filas 11-12), con la puerta en la arista norte de
## (4,11), que da al punto de uso de la cama (4,10). Para otro dormitorio, desplazado 5 en x.
const PRIVATE_BATH_RECT: Rect2i = Rect2i(Vector2i(3, 11), Vector2i(3, 2))
## Baño público: en el vestíbulo, al este de la recepción, con la puerta al oeste de (14,2).
const PUBLIC_BATH_RECT: Rect2i = Rect2i(Vector2i(14, 2), Vector2i(3, 2))


static func bedroom_rect(index: int) -> Rect2i:
	return Rect2i(Vector2i(3 + index * 5, 9), Vector2i(3, 2))


## Las llegadas automáticas están desactivadas por defecto: cada test llama a `guests.arrive` a su
## ritmo. Con `auto_arrivals` se activan. Con `economy_rules` el hotel se construye con esas reglas
## (por defecto no cuesta nada, así que el saldo empieza en 0 y no se mueve al construir). Con
## `staff_rules` se usan esas reglas de personal (por defecto no se exige personal). Con
## `guest_rules`, las de los huéspedes (por defecto sin efectos: GuestRules.disabled()). Con
## `star_levels`, ese catálogo de estrellas (por defecto desactivado).
static func build(bedroom_count: int = 2, seed_value: int = 1, auto_arrivals: bool = false,
		economy_rules: EconomyRules = null, staff_rules: StaffRules = null,
		guest_rules: GuestRules = null, star_levels: StarLevels = null) -> GameState:
	var state := GameState.new(MAP_SIZE, null, economy_rules, null, staff_rules, null, guest_rules,
			star_levels)
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP_SIZE), 0)
	state.build.build_room(RECEPTION_RECT, 0)
	state.build.place_door(Edge.from_side(Vector2i(8, 3), Edge.Side.WEST), 0)
	for i in range(bedroom_count):
		var rect: Rect2i = bedroom_rect(i)
		state.build.build_room(rect, 0)
		state.build.place_door(Edge.from_side(rect.position, Edge.Side.NORTH), 0)
	state.build.place_furniture(GuestRegistry.DESK_FURNITURE, DESK_ORIGIN, 0, 0)
	for i in range(bedroom_count):
		state.build.place_furniture(GuestRegistry.BED_FURNITURE, Vector2i(5 + 5 * i, 9), 2, 0)
	state.entrances.add(ENTRANCE, 0)
	state.rooms.set_room_type(reception(state).id, GuestRegistry.RECEPTION_TYPE)
	for i in range(bedroom_count):
		state.rooms.set_room_type(bedroom(state, i).id, GuestRegistry.BEDROOM_TYPE)
	state.guests.set_seed(seed_value)
	state.wander.set_seed(seed_value)
	state.spawner.set_seed(seed_value)
	state.spawner.enabled = auto_arrivals
	return state


## Coloca los muebles que exige el tipo de la habitación (`required_furniture`), por id en orden
## alfabético: para cada uno prueba las celdas de la habitación (por y, luego x) y los giros 0..3 y
## se queda con el primer sitio que cumple las reglas de colocación y en el que todos los muebles de
## la habitación siguen siendo utilizables (si uno posterior no cabe, prueba el siguiente sitio del
## anterior). Los sitios se prueban con el mapa a pelo (sin dinero) y los elegidos se colocan con
## `build`. Devuelve false si alguno no cabe (o la habitación no tiene tipo).
static func furnish(state: GameState, room: Room) -> bool:
	var room_type: RoomType = state.rooms.get_type_of(room)
	if room_type == null:
		return false
	var ids: Array = room_type.required_furniture.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var pending: Array[FurnitureType] = []
	for furniture_id: StringName in ids:
		var type: FurnitureType = state.grid.furniture.get_type(furniture_id)
		if type == null:
			return false
		for _n in range(int(room_type.required_furniture[furniture_id])):
			pending.append(type)
	var cells: Array[Vector2i] = room.cells.duplicate()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var chosen: Array = [] # [tipo, celda, giro]
	if not _probe_sites(state, room, pending, 0, cells, chosen):
		return false
	for site: Array in chosen:
		if not state.build.place_furniture((site[0] as FurnitureType).id, site[1], site[2], room.level):
			return false
	return true


## Busca sitio para `pending[index]` y los siguientes, colocándolos a pelo en el mapa para probar y
## quitándolos antes de volver. Deja en `chosen` los sitios elegidos.
static func _probe_sites(state: GameState, room: Room, pending: Array[FurnitureType], index: int,
		cells: Array[Vector2i], chosen: Array) -> bool:
	if index >= pending.size():
		return true
	var type: FurnitureType = pending[index]
	for cell: Vector2i in cells:
		for rotation in range(4):
			if state.build.placement_problem(type, cell, rotation, room.level) != FurniturePlacement.Problem.NONE:
				continue
			var probe: PlacedFurniture = state.grid.add_furniture(type, cell, rotation, room.level)
			if probe == null:
				continue
			var found: bool = _all_usable(state, room) \
					and _probe_sites(state, room, pending, index + 1, cells, chosen)
			state.grid.remove_furniture(probe.id)
			if found:
				chosen.push_front([type, cell, rotation])
				return true
	return false


static func _all_usable(state: GameState, room: Room) -> bool:
	var reachable: Dictionary = RoomFurniture.reachable_cells(room, state.grid)
	for item: PlacedFurniture in RoomFurniture.furniture_in(room, state.grid):
		if not RoomFurniture.is_usable(item, reachable, state.grid):
			return false
	return true


## Construye y amuebla el baño privado del dormitorio `bedroom_index` (debajo de él, con una sola
## puerta que da al dormitorio). Devuelve el baño, o null si no se pudo amueblar.
static func add_private_bath(state: GameState, bedroom_index: int = 0) -> Room:
	var rect := Rect2i(PRIVATE_BATH_RECT.position + Vector2i(5 * bedroom_index, 0), PRIVATE_BATH_RECT.size)
	return _add_bath(state, rect, Edge.from_side(rect.position + Vector2i(1, 0), Edge.Side.NORTH))


## Construye y amuebla un baño público (puerta al oeste de su esquina, que da al vestíbulo).
## Devuelve el baño, o null si no se pudo amueblar.
static func add_public_bath(state: GameState, rect: Rect2i = PUBLIC_BATH_RECT) -> Room:
	return _add_bath(state, rect, Edge.from_side(rect.position, Edge.Side.WEST))


static func _add_bath(state: GameState, rect: Rect2i, door: Edge) -> Room:
	state.build.build_room(rect, 0)
	state.build.place_door(door, 0)
	var bath: Room = state.rooms.get_room_at(rect.position, 0)
	state.rooms.set_room_type(bath.id, BathroomFinder.BATHROOM_TYPE)
	if not furnish(state, bath):
		return null
	return state.rooms.get_room_at(rect.position, 0)


## Las reglas de personal del juego real (data/staff_types.json: se exige personal).
static func staffed_rules() -> StaffRules:
	return StaffRules.load_default()


static func reception(state: GameState) -> Room:
	return state.rooms.get_room_at(RECEPTION_RECT.position, 0)


static func bedroom(state: GameState, index: int) -> Room:
	return state.rooms.get_room_at(bedroom_rect(index).position, 0)


## Avanza `minutes` minutos de juego a velocidad x1 (pasos de 0,1 s reales = 0,1 min).
static func run(state: GameState, minutes: float) -> void:
	for i in range(roundi(minutes / 0.1)):
		state.tick(0.1)


## Avanza hasta que se cumpla la condición (o se agoten `max_minutes`). Devuelve los minutos
## transcurridos, o -1.0 si no se cumplió.
static func run_until(state: GameState, condition: Callable, max_minutes: float = 200.0) -> float:
	var elapsed: float = 0.0
	while elapsed < max_minutes:
		if condition.call():
			return elapsed
		state.tick(0.1)
		elapsed += 0.1
	return elapsed if condition.call() else -1.0


# --- Varias plantas ------------------------------------------------------------------------------

## Crea las plantas que falten hasta `level` (o desde él hasta la 0, si es un sótano) con suelo en
## todo el mapa (cada una apoyada en la de debajo).
static func add_level(state: GameState, level: int) -> void:
	var step: int = 1 if level > 0 else -1
	for current in range(step, level + step, step):
		if state.grid.add_level(current):
			state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP_SIZE), current)


## Un dormitorio amueblado en la planta `level` (la crea si hace falta) con la puerta al norte de su
## esquina. Devuelve la habitación, o null si no se pudo amueblar.
static func add_upper_bedroom(state: GameState, level: int, rect: Rect2i) -> Room:
	add_level(state, level)
	state.build.build_room(rect, level)
	state.build.place_door(Edge.from_side(rect.position, Edge.Side.NORTH), level)
	state.rooms.set_room_type(state.rooms.get_room_at(rect.position, level).id, GuestRegistry.BEDROOM_TYPE)
	if not furnish(state, state.rooms.get_room_at(rect.position, level)):
		return null
	return state.rooms.get_room_at(rect.position, level)


## Un ascensor del modelo `type_id` en `cell` con la puerta hacia `rotation`, de `min_level` a
## `max_level` (crea las plantas que falten).
static func add_elevator(state: GameState, type_id: StringName, cell: Vector2i, rotation: int,
		min_level: int, max_level: int) -> Elevator:
	add_level(state, min_level)
	add_level(state, max_level)
	for level in range(min_level, max_level + 1):
		state.build.place_elevator(type_id, cell, rotation, level)
	return state.grid.get_elevator_at(cell, min_level)


## Una escalera en `origin` de la planta `level` hacia la de encima (crea las plantas que falten).
static func add_stairs(state: GameState, origin: Vector2i, level: int, rotation: int = 0) -> PlacedFurniture:
	add_level(state, level + 1)
	if level < 0:
		add_level(state, level)
	state.build.place_furniture(&"stairs", origin, rotation, level)
	return state.grid.get_furniture_at(origin, level)


## Un baño amueblado en la planta `level` con la puerta `door`. Devuelve el baño, o null si no se pudo
## amueblar.
static func add_bath_at(state: GameState, rect: Rect2i, door: Edge, level: int) -> Room:
	add_level(state, level)
	state.build.build_room(rect, level)
	state.build.place_door(door, level)
	var bath: Room = state.rooms.get_room_at(rect.position, level)
	state.rooms.set_room_type(bath.id, BathroomFinder.BATHROOM_TYPE)
	if not furnish(state, bath):
		return null
	return state.rooms.get_room_at(rect.position, level)
