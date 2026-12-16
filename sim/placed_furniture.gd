class_name PlacedFurniture
extends RefCounted
## Un mueble colocado en el mapa: su tipo, dónde está y cuánto está girado. Las celdas se deducen
## del tipo (huella, puntos de uso y celda del empleado), así que solo se guarda el origen y el giro.
##
## Es inmutable: para moverlo o girarlo se quita y se coloca otro. Por eso sus celdas se calculan una
## sola vez al crearlo (se consultan en cada fotograma); las listas que devuelve son las suyas y
## quien las recibe no debe modificarlas.

var id: int = 0
var type: FurnitureType
var level: int = 0
## Esquina de origen del mueble sin girar (el tipo calcula la huella girada a partir de ella).
var origin: Vector2i = Vector2i.ZERO
## Cuartos de vuelta (0..3).
var rotation: int = 0

var _cells: Array[Vector2i] = []
var _use_cells: Array[Vector2i] = []
var _staff_cell: Vector2i = Vector2i.ZERO


func _init(p_id: int, p_type: FurnitureType, p_level: int, p_origin: Vector2i, p_rotation: int) -> void:
	id = p_id
	type = p_type
	level = p_level
	origin = p_origin
	rotation = posmod(p_rotation, 4)
	_cells = type.footprint(origin, rotation)
	_use_cells = type.use_cells(origin, rotation)
	if type.has_staff_spot:
		_staff_cell = type.staff_cell(origin, rotation)


## Celdas que ocupa, ordenadas por y y luego x (no modificar la lista).
func cells() -> Array[Vector2i]:
	return _cells


## Celdas desde las que se usa, ordenadas por y y luego x (no modificar la lista).
func use_cells() -> Array[Vector2i]:
	return _use_cells


func has_staff_cell() -> bool:
	return type.has_staff_spot


## Celda del empleado (solo si `has_staff_cell`).
func staff_cell() -> Vector2i:
	return _staff_cell


## Si impide pisar sus celdas.
func blocks() -> bool:
	return type.blocks


func contains(cell: Vector2i) -> bool:
	return _cells.has(cell)
