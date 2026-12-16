class_name PlacedFurniture
extends RefCounted
## Un mueble colocado en el mapa: su tipo, dónde está y cuánto está girado. Las celdas se deducen
## del tipo (huella, puntos de uso y celda del empleado), así que solo se guarda el origen y el giro.

var id: int = 0
var type: FurnitureType
var level: int = 0
## Esquina de origen del mueble sin girar (el tipo calcula la huella girada a partir de ella).
var origin: Vector2i = Vector2i.ZERO
## Cuartos de vuelta (0..3).
var rotation: int = 0


func _init(p_id: int, p_type: FurnitureType, p_level: int, p_origin: Vector2i, p_rotation: int) -> void:
	id = p_id
	type = p_type
	level = p_level
	origin = p_origin
	rotation = posmod(p_rotation, 4)


## Celdas que ocupa.
func cells() -> Array[Vector2i]:
	return type.footprint(origin, rotation)


## Celdas desde las que se usa.
func use_cells() -> Array[Vector2i]:
	return type.use_cells(origin, rotation)


func has_staff_cell() -> bool:
	return type.has_staff_spot


## Celda del empleado (solo si `has_staff_cell`).
func staff_cell() -> Vector2i:
	return type.staff_cell(origin, rotation)


## Si impide pisar sus celdas.
func blocks() -> bool:
	return type.blocks


func contains(cell: Vector2i) -> bool:
	return cells().has(cell)
