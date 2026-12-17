class_name Elevator
extends RefCounted
## Un ascensor construido: su modelo, el hueco (una celda, la misma en todas las plantas que sirve),
## hacia dónde da la puerta y qué plantas sirve (consecutivas). Delante de la puerta, en cada planta,
## está el rellano donde se espera. Es inmutable: ampliarlo, recortarlo o partirlo lo sustituye por
## otros (ver GridMap2D.reshape_elevators). La cabina y quién va dentro son de ElevatorSystem.

var id: int = 0
var type: ElevatorType
var cell: Vector2i = Vector2i.ZERO
## Cuartos de vuelta (0..3): con 0 la puerta da a +y; gira como los muebles.
var rotation: int = 0
var min_level: int = 0
var max_level: int = 0


func _init(p_id: int, p_type: ElevatorType, p_cell: Vector2i, p_rotation: int, p_min_level: int, p_max_level: int) -> void:
	id = p_id
	type = p_type
	cell = p_cell
	rotation = posmod(p_rotation, 4)
	min_level = mini(p_min_level, p_max_level)
	max_level = maxi(p_min_level, p_max_level)


## La celda de delante de la puerta (la misma en todas sus plantas).
static func landing_of(shaft: Vector2i, door_rotation: int) -> Vector2i:
	return shaft + FurnitureType.rotate_offset(Vector2i(0, 1), Vector2i(1, 1), door_rotation)


func landing_cell() -> Vector2i:
	return landing_of(cell, rotation)


func serves(level: int) -> bool:
	return level >= min_level and level <= max_level


func level_count() -> int:
	return max_level - min_level + 1


## Las plantas que sirve, de abajo arriba.
func levels() -> Array[int]:
	var result: Array[int] = []
	for level in range(min_level, max_level + 1):
		result.append(level)
	return result


## Minutos que se prevé tardar de una planta a otra: la espera media (media vuelta del recorrido
## más las puertas) y el viaje. Es fija, no depende de dónde esté la cabina, para que las rutas no
## cambien a cada momento.
func travel_estimate(from_level: int, to_level: int) -> float:
	return float(level_count() - 1) / type.speed + type.door_minutes + float(absi(to_level - from_level)) / type.speed
