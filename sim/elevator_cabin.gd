class_name ElevatorCabin
extends RefCounted
## La cabina de un ascensor: dónde está, hacia dónde va, si tiene las puertas abiertas, quién va
## dentro y quién la ha llamado. Es solo estado: la mueve ElevatorSystem.

var elevator_id: int = 0
## Planta en la que está (decimal mientras viaja).
var position: float = 0.0
## −1 bajando, +1 subiendo, 0 quieta sin nada que hacer.
var direction: int = 0
## Minutos que les quedan abiertas a las puertas (0 = cerradas).
var door_minutes_left: float = 0.0
## Quién va dentro: {"agent_id": int, "to_level": int}, por orden de entrada.
var riders: Array[Dictionary] = []
## Quién espera: {"agent_id": int, "from_level": int, "to_level": int, "order": int}, por orden de llamada.
var calls: Array[Dictionary] = []


func _init(p_elevator_id: int = 0, p_position: float = 0.0) -> void:
	elevator_id = p_elevator_id
	position = p_position


## La planta por la que pasa (redondeada).
func current_level() -> int:
	return roundi(position)


func doors_open() -> bool:
	return door_minutes_left > 0.0
