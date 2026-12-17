class_name RoomComfort
extends RefCounted
## Confort de una habitación (función pura). Es la suma de tres partes:
##   - muebles: el confort de cada **tipo** de mueble presente, una vez por tipo (dos plantas suman
##     lo de una); utilizables o no;
##   - tamaño: +1 por cada `comfort_cells_step` celdas por encima de `min_area` del tipo;
##   - baño propio: +`private_bath_comfort` si tiene baño privado, solo si se pide
##     (`count_private_bath`: con las necesidades de los huéspedes activas).
## Lo usan el precio de la estancia, la nota del huésped, el panel y las metas de estrellas.


## El desglose del confort.
class Breakdown extends RefCounted:
	var furniture: int = 0
	var size: int = 0
	var bath: int = 0

	func total() -> int:
		return furniture + size + bath


## Desglose del confort de la habitación. Con `type` null solo cuentan los muebles.
static func evaluate(room: Room, type: RoomType, grid: GridMap2D, rooms: RoomRegistry,
		count_private_bath: bool) -> RoomComfort.Breakdown:
	var result := Breakdown.new()
	var seen: Dictionary = {}
	for item: PlacedFurniture in RoomFurniture.furniture_in(room, grid):
		if seen.has(item.type.id):
			continue
		seen[item.type.id] = true
		result.furniture += item.type.comfort
	if type == null:
		return result
	if type.comfort_cells_step > 0:
		result.size = maxi(room.get_area() - type.min_area, 0) / type.comfort_cells_step
	if count_private_bath and type.private_bath_comfort > 0 and rooms != null \
			and BathroomFinder.private_bath_of(room, rooms) != null:
		result.bath = type.private_bath_comfort
	return result


## El confort total de la habitación.
static func of(room: Room, type: RoomType, grid: GridMap2D, rooms: RoomRegistry,
		count_private_bath: bool) -> int:
	return evaluate(room, type, grid, rooms, count_private_bath).total()
