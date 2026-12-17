class_name Guest
extends RefCounted
## Un huésped: la parte "de hotel" de una persona. Su cuerpo es un Agent (que es quien camina);
## el Guest guarda en qué punto del ciclo de estancia está. Lo mueve GuestRegistry.

enum State {
	ARRIVING, ## Aparece en la entrada y camina a su puesto en la recepción.
	QUEUED, ## Esperando su turno de check-in (en un puesto de la recepción).
	CHECKING_IN, ## Haciendo el check-in (de uno en uno).
	WAITING_ROOM, ## Ya registrado, pero sin dormitorio libre: espera.
	GOING_TO_ROOM, ## Camina hacia su dormitorio.
	STAYING, ## Alojado en su dormitorio.
	LEAVING, ## Camina hacia la entrada para irse.
}

## En qué punto de una visita al baño está un huésped alojado (siempre en STAYING; la lleva
## GuestNeeds).
enum BathPhase {
	NONE, ## En su dormitorio (en la cama o volviendo a ella).
	WAITING, ## Tiene ganas, pero no hay baño libre al que llegar: espera en la cama.
	GOING, ## Camina hacia el inodoro del baño que tiene reservado.
	TOILET, ## Usando el inodoro.
	SINK, ## Camina hacia el lavabo y se lava las manos.
}

var id: int
var agent_id: int
var level: int
var state: State = State.ARRIVING
## Número de llegada: manda en el orden de la cola.
var ticket: int = 0
## Entrada por la que llegó y por la que se irá.
var entrance_cell: Vector2i = Vector2i.ZERO
## Recepción en la que hace el check-in (id de habitación).
var reception_room_id: int = 0
## Dormitorio asignado (id de habitación; 0 = ninguno).
var room_id: int = 0
## Celda a la que se dirige ahora (puesto de la cola, dormitorio o entrada); solo vale si
## `has_target`.
var target_cell: Vector2i = Vector2i.ZERO
## La planta de `target_cell`.
var target_level: int = 0
var has_target: bool = false
## Minutos de juego esperando sin que le atiendan ni le den habitación (su paciencia).
var waited_minutes: float = 0.0
## Minutos de juego que lleva sin poder avanzar porque no hay camino.
var blocked_minutes: float = 0.0
## Minutos que quedan de check-in o de estancia.
var timer_minutes: float = 0.0
## true si se va sin haber sido alojado (se cansó de esperar o perdió su habitación).
var left_unhappy: bool = false
## Precio de la estancia, fijado al asignarle dormitorio (lo rellena Economy).
var stay_price: int = 0
## Anticipo cobrado al hacer el check-in; 0 si no ha pagado o ya se le devolvió.
var deposit_paid: int = 0
## true cuando terminó su estancia (ya pagó el resto).
var stay_completed: bool = false

# --- Necesidades (GuestNeeds) ---
## Minutos de estancia que faltan para tener ganas de ir al baño (se sortean al tumbarse).
var urge_minutes_left: float = 0.0
## Minutos que lleva con ganas de ir al baño (-1 = sin ganas).
var urge_minutes: float = -1.0
var bath_phase: BathPhase = BathPhase.NONE
## Baño que tiene reservado (id de habitación; 0 = ninguno).
var bath_room_id: int = 0
## Minutos de uso del inodoro o del lavabo que quedan.
var bath_timer: float = 0.0
## Minutos desde que se levantó hasta llegar al inodoro (para saber si el baño le queda lejos).
var bath_trip_minutes: float = 0.0

# --- Lo que cuenta para su nota (GuestReview) ---
## Minutos esperando desde que llegó hasta tener su primer dormitorio (cola, check-in y espera).
var wait_total_minutes: float = 0.0
## true desde que se le asignó dormitorio por primera vez (deja de sumar `wait_total_minutes`).
var first_room_assigned: bool = false
## Cuántas veces perdió la habitación.
var rooms_lost: int = 0
## Tuvo que esperar a que quedara libre un baño.
var noted_bath_queue: bool = false
## Tardó demasiado en llegar al baño.
var noted_bath_far: bool = false
## Pasó demasiado tiempo con ganas sin poder ir.
var noted_bath_desperate: bool = false
## true si se fue antes de tiempo por no poder ir al baño.
var left_early: bool = false
## Minutos que ha pasado en total esperando el ascensor en un rellano (cuenta para su nota).
var elevator_wait_minutes: float = 0.0
## Los puntos de nota del mejor ascensor en el que ha viajado (`ElevatorType.review_bonus`: el
## panorámico).
var elevator_bonus: int = 0
## La nota que dejó al irse (null hasta entonces).
var review: GuestReview.Result = null


func _init(p_id: int, p_agent_id: int, p_level: int) -> void:
	id = p_id
	agent_id = p_agent_id
	level = p_level
