class_name FurniturePlacement
extends RefCounted
## Reglas de colocación de un mueble (función pura, sin estado). Devuelve el primer motivo por el
## que no se puede colocar, en este orden:
##  1. La huella entera está en el mapa, con suelo construido, sin otro mueble y sin montón.
##  2. No hay pared ni puerta entre dos celdas de la huella.
##  3. Cada punto de uso y el del empleado tiene suelo, no está bajo un mueble que bloquee y no hay
##     pared ni puerta entre él y la celda de la huella con la que linda.
##  4. Si el mueble bloquea, no tapa un punto de uso o de empleado de otro mueble ya colocado (ni la
##     salida de una escalera que llega a esa planta, ni el rellano de un ascensor). No va en el hueco
##     de un ascensor (regla 1: ocupado).
##  5. Una escalera necesita la planta de encima; allí su huella tiene suelo y está libre, su salida
##     tiene suelo, no está bajo un mueble que bloquee ni la separa pared ni puerta de la huella, y la
##     huella no tapa ningún punto de uso de esa planta.

## LOCKED no lo devuelve `check`: lo añade BuildCommands.placement_problem cuando el hotel aún no tiene
## las estrellas que pide el mueble.
enum Problem {
	NONE, OUT_OF_BOUNDS, NO_FLOOR, OCCUPIED, PILE, CROSSES_WALL, SPOT_BLOCKED, COVERS_SPOT, LOCKED,
	NO_UPPER_LEVEL, NO_UPPER_FLOOR, EXIT_BLOCKED,
}

const _STEPS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## `piles` puede ser null (entonces no hay regla del montón).
static func check(grid: GridMap2D, piles: PiecePiles, type: FurnitureType, origin: Vector2i,
		rotation: int, level: int) -> FurniturePlacement.Problem:
	if type == null or not grid.has_level(level):
		return Problem.OUT_OF_BOUNDS
	var footprint: Array[Vector2i] = type.footprint(origin, rotation)
	# Regla 1.
	for cell: Vector2i in footprint:
		if not grid.in_bounds(cell):
			return Problem.OUT_OF_BOUNDS
		if grid.get_floor_type(cell, level) == CellTypes.FloorType.NONE:
			return Problem.NO_FLOOR
		if grid.get_furniture_at(cell, level) != null or grid.get_elevator_at(cell, level) != null:
			return Problem.OCCUPIED
		if piles != null and piles.count_at(cell, level) > 0:
			return Problem.PILE
	# Regla 2.
	for cell: Vector2i in footprint:
		for step: Vector2i in _STEPS:
			var other: Vector2i = cell + step
			if footprint.has(other) and grid.is_room_boundary(cell, other, level):
				return Problem.CROSSES_WALL
	# Regla 3.
	var spots: Array[Vector2i] = type.use_cells(origin, rotation)
	if type.has_staff_spot:
		spots.append(type.staff_cell(origin, rotation))
	for spot: Vector2i in spots:
		if not grid.in_bounds(spot) or grid.get_floor_type(spot, level) == CellTypes.FloorType.NONE:
			return Problem.SPOT_BLOCKED
		var covering: PlacedFurniture = grid.get_furniture_at(spot, level)
		if covering != null and covering.blocks():
			return Problem.SPOT_BLOCKED
		for step: Vector2i in _STEPS:
			var neighbour: Vector2i = spot + step
			if footprint.has(neighbour) and grid.is_room_boundary(spot, neighbour, level):
				return Problem.SPOT_BLOCKED
	# Regla 4.
	if type.blocks and _covers_spot(grid, footprint, level):
		return Problem.COVERS_SPOT
	# Regla 5.
	if type.has_climb:
		return _check_upper(grid, piles, type, footprint, origin, rotation, level + 1)
	return Problem.NONE


## La regla 5: lo que necesita una escalera en la planta de encima (`upper`).
static func _check_upper(grid: GridMap2D, piles: PiecePiles, type: FurnitureType, footprint: Array[Vector2i],
		origin: Vector2i, rotation: int, upper: int) -> FurniturePlacement.Problem:
	if not grid.has_level(upper):
		return Problem.NO_UPPER_LEVEL
	for cell: Vector2i in footprint:
		if grid.get_floor_type(cell, upper) == CellTypes.FloorType.NONE:
			return Problem.NO_UPPER_FLOOR
		if grid.get_furniture_at(cell, upper) != null or grid.get_elevator_at(cell, upper) != null:
			return Problem.OCCUPIED
		if piles != null and piles.count_at(cell, upper) > 0:
			return Problem.PILE
	var exit: Vector2i = type.exit_cell(origin, rotation)
	if not grid.in_bounds(exit) or grid.get_floor_type(exit, upper) == CellTypes.FloorType.NONE:
		return Problem.NO_UPPER_FLOOR
	var covering: PlacedFurniture = grid.get_furniture_at(exit, upper)
	if covering != null and covering.blocks():
		return Problem.EXIT_BLOCKED
	for step: Vector2i in _STEPS:
		var neighbour: Vector2i = exit + step
		if footprint.has(neighbour) and grid.is_room_boundary(exit, neighbour, upper):
			return Problem.EXIT_BLOCKED
	if type.blocks and _covers_spot(grid, footprint, upper):
		return Problem.COVERS_SPOT
	return Problem.NONE


## true si alguna celda de `footprint` es un punto de uso o de empleado de un mueble de ese nivel, la
## salida de una escalera que llega a él o el rellano de un ascensor que lo sirve.
static func _covers_spot(grid: GridMap2D, footprint: Array[Vector2i], level: int) -> bool:
	for item: PlacedFurniture in grid.get_furniture_list(level):
		for cell: Vector2i in footprint:
			if item.use_cells().has(cell) or (item.has_staff_cell() and item.staff_cell() == cell):
				return true
	for stairs: PlacedFurniture in grid.get_upper_parts(level):
		if footprint.has(stairs.exit_cell()):
			return true
	for elevator: Elevator in grid.get_elevators():
		if elevator.serves(level) and footprint.has(elevator.landing_cell()):
			return true
	return false
