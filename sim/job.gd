class_name Job
extends RefCounted
## Tarea de personal: atender un mostrador, limpiar un dormitorio o transportar un montón.
## La crea y reserva el JobBoard.

enum Kind { DESK, CLEAN, HAUL }

var id: int = 0 # lo asigna el tablón; no se guarda ni se usa para desempatar
var kind: Kind = Kind.DESK
var level: int = 0
var ref_id: int = 0 # id de lo que hay que atender (habitación, montón...)
var cell: Vector2i = Vector2i.ZERO # celda a la que hay que ir
var reserved_by: int = 0 # id del empleado que la tiene reservada (0 = libre)
var priority: int = 0 # más alto, antes


## La clase de tarea con ese nombre del JSON ("desk", "clean", "haul"), o -1 si no existe.
static func kind_from_name(name: String) -> int:
	match name:
		"desk":
			return Kind.DESK
		"clean":
			return Kind.CLEAN
		"haul":
			return Kind.HAUL
	return -1
