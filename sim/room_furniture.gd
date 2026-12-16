class_name RoomFurniture
extends RefCounted
## Consultas puras sobre los muebles de una habitación: cuáles hay, cuáles se pueden usar (se llega
## a sus puntos de uso andando por dentro de la habitación desde una puerta) y su confort total.


## Muebles de la habitación (los que tienen su primera celda dentro), ordenados por id.
static func furniture_in(room: Room, grid: GridMap2D) -> Array[PlacedFurniture]:
	var result: Array[PlacedFurniture] = []
	if not grid.has_level(room.level):
		return result
	for item: PlacedFurniture in grid.get_furniture_list(room.level):
		if room.contains(item.cells()[0]):
			result.append(item)
	result.sort_custom(func(a: PlacedFurniture, b: PlacedFurniture) -> bool: return a.id < b.id)
	return result


## Celdas de la habitación a las que se llega andando sin salir de ella, desde la celda interior de
## cualquier puerta. Una habitación sin puertas no tiene nada alcanzable.
static func reachable_cells(room: Room, grid: GridMap2D) -> Dictionary:
	var reached: Dictionary = {}
	var queue: Array[Vector2i] = []
	for door: Edge in room.doors:
		for cell: Vector2i in door.cells():
			if room.contains(cell) and grid.is_walkable(cell, room.level) and not reached.has(cell):
				reached[cell] = true
				queue.append(cell)
	var head: int = 0
	while head < queue.size():
		var current: Vector2i = queue[head]
		head += 1
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var next: Vector2i = current + Vector2i(dx, dy)
				if next == current or reached.has(next) or not room.contains(next):
					continue
				if Pathfinder.is_step_legal(grid, room.level, current, next):
					reached[next] = true
					queue.append(next)
	return reached


## true si el mueble se puede usar: con puntos de uso, alguno alcanzable y sin pared ni puerta entre
## él y la celda del mueble con la que linda; con celda de empleado, esa celda igual.
static func is_usable(item: PlacedFurniture, reachable: Dictionary, grid: GridMap2D) -> bool:
	var footprint: Array[Vector2i] = item.cells()
	if not item.type.use_spots.is_empty():
		var any_spot: bool = false
		for cell: Vector2i in item.use_cells():
			if _spot_is_open(cell, footprint, reachable, grid, item.level):
				any_spot = true
				break
		if not any_spot:
			return false
	if item.has_staff_cell() and not _spot_is_open(item.staff_cell(), footprint, reachable, grid, item.level):
		return false
	return true


## Puntos de uso del mueble que se pueden usar ahora (alcanzables y sin pared ni puerta entre ellos y
## el mueble), ordenados por y y luego x.
static func open_use_cells(item: PlacedFurniture, reachable: Dictionary, grid: GridMap2D) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var footprint: Array[Vector2i] = item.cells()
	for cell: Vector2i in item.use_cells():
		if _spot_is_open(cell, footprint, reachable, grid, item.level):
			result.append(cell)
	return result


## Cuántos muebles de ese tipo hay en `items` (x) y cuántos se pueden usar (y). Para quien ya tiene
## los muebles de la habitación y sus celdas alcanzables y no quiere recorrer el mapa otra vez.
static func count_in(items: Array[PlacedFurniture], reachable: Dictionary, grid: GridMap2D,
		type_id: StringName) -> Vector2i:
	var present: int = 0
	var usable: int = 0
	for item: PlacedFurniture in items:
		if item.type.id != type_id:
			continue
		present += 1
		if is_usable(item, reachable, grid):
			usable += 1
	return Vector2i(present, usable)


static func _spot_is_open(cell: Vector2i, footprint: Array[Vector2i], reachable: Dictionary,
		grid: GridMap2D, level: int) -> bool:
	if not reachable.has(cell):
		return false
	for step: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if footprint.has(cell + step):
			return not grid.is_room_boundary(cell, cell + step, level)
	return false


## Cuántos muebles de ese tipo hay en la habitación (utilizables o no).
static func count_of_type(room: Room, grid: GridMap2D, type_id: StringName) -> int:
	var count: int = 0
	for item: PlacedFurniture in furniture_in(room, grid):
		if item.type.id == type_id:
			count += 1
	return count


## Muebles utilizables de ese tipo, ordenados por id.
static func usable_of_type(room: Room, grid: GridMap2D, type_id: StringName) -> Array[PlacedFurniture]:
	var result: Array[PlacedFurniture] = []
	var reachable: Dictionary = {}
	var computed: bool = false
	for item: PlacedFurniture in furniture_in(room, grid):
		if item.type.id != type_id:
			continue
		if not computed:
			reachable = reachable_cells(room, grid)
			computed = true
		if is_usable(item, reachable, grid):
			result.append(item)
	return result


## El primer mueble utilizable de ese tipo (menor id), o null.
static func first_usable(room: Room, grid: GridMap2D, type_id: StringName) -> PlacedFurniture:
	var all: Array[PlacedFurniture] = usable_of_type(room, grid, type_id)
	return null if all.is_empty() else all[0]


## Confort de la habitación: la suma del de todos sus muebles.
static func comfort(room: Room, grid: GridMap2D) -> int:
	var total: int = 0
	for item: PlacedFurniture in furniture_in(room, grid):
		total += item.type.comfort
	return total
