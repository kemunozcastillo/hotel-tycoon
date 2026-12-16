class_name RoomValidator
extends RefCounted
## Comprueba una habitación contra los requisitos de un tipo. Función pura.
##
## Solo se generan comprobaciones para los requisitos que el tipo define (un máximo de 0 o un
## lado mínimo de 0 significan "sin requisito"). Orden fijo: área mínima, área máxima, lado
## corto, puertas y suelo; después, una por cada mueble exigido (`required_furniture`, por id en
## orden alfabético), que cumple si hay al menos tantos muebles utilizables de ese tipo (ver
## RoomFurniture.is_usable) y anota cuántos hay y si alguno falla solo por su lado del empleado.
## RoomRegistry.get_status guarda el resultado mientras no cambien el mapa ni el tipo.


## Sin `grid` no se ve ningún mueble (cuentan 0).
static func evaluate(room: Room, type: RoomType, grid: GridMap2D = null) -> RoomStatus:
	var status := RoomStatus.new()
	var area: int = room.get_area()

	status.checks.append(RoomCheck.new(RoomCheck.Kind.MIN_AREA, area >= type.min_area, area, type.min_area))
	if type.max_area > 0:
		status.checks.append(RoomCheck.new(RoomCheck.Kind.MAX_AREA, area <= type.max_area, area, type.max_area))
	if type.min_short_side > 0:
		var side: int = room.get_short_side()
		status.checks.append(RoomCheck.new(RoomCheck.Kind.MIN_SHORT_SIDE, side >= type.min_short_side, side, type.min_short_side))
	if type.min_doors > 0:
		var doors: int = room.doors.size()
		status.checks.append(RoomCheck.new(RoomCheck.Kind.MIN_DOORS, doors >= type.min_doors, doors, type.min_doors))
	if type.requires_complete_floor:
		status.checks.append(RoomCheck.new(RoomCheck.Kind.COMPLETE_FLOOR, room.missing_floor_cells == 0, room.missing_floor_cells, 0))

	var ids: Array = type.required_furniture.keys()
	# Alfabético por texto: ordenar StringName directamente no sigue el abecedario.
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	# Los muebles de la habitación y sus celdas alcanzables se calculan una sola vez para todos los
	# requisitos.
	var items: Array[PlacedFurniture] = []
	var reachable: Dictionary = {}
	if grid != null and not ids.is_empty():
		items = RoomFurniture.furniture_in(room, grid)
		if not items.is_empty():
			reachable = RoomFurniture.reachable_cells(room, grid)
	for furniture_id: StringName in ids:
		var needed: int = type.required_furniture[furniture_id]
		var present: int = 0
		var usable: int = 0
		var label: String = str(furniture_id)
		var feminine: bool = false
		if grid != null:
			var counts: Vector2i = RoomFurniture.count_in(items, reachable, grid, furniture_id)
			present = counts.x
			usable = counts.y
			var furniture_type: FurnitureType = grid.furniture.get_type(furniture_id)
			if furniture_type != null:
				label = furniture_type.display_name
				feminine = furniture_type.feminine
		var check := RoomCheck.new(RoomCheck.Kind.REQUIRED_FURNITURE, usable >= needed, usable, needed)
		check.furniture_id = furniture_id
		check.furniture_name = label
		check.furniture_feminine = feminine
		check.present = present
		check.staff_side_blocked = not check.passed and grid != null \
				and RoomFurniture.staff_side_blocked_in(items, reachable, grid, furniture_id)
		status.checks.append(check)
	return status
