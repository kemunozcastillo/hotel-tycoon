class_name ElevatorPlacement
extends RefCounted
## Reglas para construir una planta de ascensor (función pura, sin estado). Devuelve el primer motivo
## por el que no se puede, en este orden:
##  1. La celda está en el mapa, en una planta que existe.
##  2. El modelo está desbloqueado.
##  3. La celda tiene suelo, sin mueble, otro hueco de ascensor ni montón.
##  4. El rellano (delante de la puerta) tiene suelo, no está bajo un mueble que bloquee ni es otro
##     hueco, y no lo separa una pared del hueco (una puerta sí vale).

enum Problem { NONE, OUT_OF_BOUNDS, NO_FLOOR, OCCUPIED, PILE, LANDING_BLOCKED, LOCKED }


## `piles` puede ser null (entonces no hay regla del montón).
static func check(grid: GridMap2D, piles: PiecePiles, type: ElevatorType, cell: Vector2i, rotation: int,
		level: int, unlocked: bool) -> ElevatorPlacement.Problem:
	if type == null or not grid.has_level(level) or not grid.in_bounds(cell):
		return Problem.OUT_OF_BOUNDS
	if not unlocked:
		return Problem.LOCKED
	if grid.get_floor_type(cell, level) == CellTypes.FloorType.NONE:
		return Problem.NO_FLOOR
	if grid.get_furniture_at(cell, level) != null or grid.get_elevator_at(cell, level) != null:
		return Problem.OCCUPIED
	if piles != null and piles.count_at(cell, level) > 0:
		return Problem.PILE
	var landing: Vector2i = Elevator.landing_of(cell, rotation)
	if not grid.in_bounds(landing) or grid.get_floor_type(landing, level) == CellTypes.FloorType.NONE:
		return Problem.LANDING_BLOCKED
	var covering: PlacedFurniture = grid.get_furniture_at(landing, level)
	if (covering != null and covering.blocks()) or grid.get_elevator_at(landing, level) != null:
		return Problem.LANDING_BLOCKED
	if grid.is_blocked_between(cell, landing, level):
		return Problem.LANDING_BLOCKED
	return Problem.NONE
