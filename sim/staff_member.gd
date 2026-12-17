class_name StaffMember
extends RefCounted
## Un empleado: la parte "de hotel" de una persona del personal. Cuando está en el hotel su cuerpo
## es un Agent (que es quien camina); fuera de turno no tiene agente. Lo mueve StaffRegistry.

enum State {
	OFF_DUTY, ## Fuera de turno: no tiene agente ni está en el mapa.
	ARRIVING, ## Recién aparecido en un punto de llegada, buscando tarea.
	IDLE, ## En turno y sin tarea: se queda donde está (no pasea).
	GOING_TO_JOB, ## Camina hacia su tarea.
	WORKING, ## En su tarea (en el mostrador, limpiando...).
	CARRYING, ## Lleva piezas al almacén (lo usa el operario).
	LEAVING, ## Terminó su turno: camina hacia un punto de llegada para irse.
}

var id: int
## Tipo de empleado (id de data/staff_types.json).
var type_id: StringName
var name: String = ""
var schedule: StaffSchedule
var state: State = State.OFF_DUTY
var level: int = 0
## Id de su agente; 0 cuando está fuera del hotel.
var agent_id: int = 0
## Tarea reservada: clase (`Job.Kind`, -1 = ninguna) y referencia (0 = ninguna).
var job_kind: int = -1
var job_ref: int = 0
## Entrada por la que llegó y por la que se irá.
var entrance_cell: Vector2i = Vector2i.ZERO
## Celda a la que se dirige ahora; solo vale si `has_target`.
var target_cell: Vector2i = Vector2i.ZERO
## La planta de `target_cell`.
var target_level: int = 0
var has_target: bool = false
## Minutos que lleva trabajando en la tarea actual.
var work_minutes: float = 0.0
## Minutos de juego que lleva sin poder avanzar porque no hay camino.
var blocked_minutes: float = 0.0
## Sueldo devengado y aún sin cobrar (se cobra al cambiar de día o al despedir).
var accrued_wages: int = 0
## Piezas que lleva en la mano, con el mismo índice que `Inventory` (vacío salvo el operario).
var carrying: PackedInt32Array = PackedInt32Array()


func _init(p_id: int, p_type_id: StringName, p_name: String, p_schedule: StaffSchedule, p_level: int) -> void:
	id = p_id
	type_id = p_type_id
	name = p_name
	schedule = p_schedule
	level = p_level


## true si tiene una tarea reservada.
func has_job() -> bool:
	return job_kind >= 0


## Cuántas piezas lleva en la mano.
func carried_items() -> int:
	var total: int = 0
	for amount: int in carrying:
		total += amount
	return total
