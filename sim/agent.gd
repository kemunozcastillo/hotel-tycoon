class_name Agent
extends RefCounted
## Una persona que camina por el edificio (huésped, personal...). Es solo estado: quien lo mueve
## es AgentRegistry. No conoce ninguna vista.

enum State {
	IDLE, ## Quieto, sin destino.
	WALKING, ## Siguiendo una ruta hacia `destination`.
	BLOCKED, ## Tiene destino pero ahora no hay camino; reintenta si el mapa cambia.
	WAITING_ELEVATOR, ## Quieto en el rellano: ha pedido el ascensor (ElevatorSystem lo recogerá).
	RIDING, ## Dentro de la cabina de un ascensor (su posición es el hueco).
}

## Velocidad de paseo por defecto: celdas por minuto de juego (2 celdas por segundo real a x1).
const DEFAULT_SPEED: float = 2.0
## Valor de `level` en AgentRegistry.set_destination que significa «en la planta en la que está».
const CURRENT_LEVEL: int = -9999

var id: int
var level: int
## Posición continua en coordenadas de la cuadrícula: la celda (x, y) tiene su centro en
## (x + 0.5, y + 0.5).
var position: Vector2
var speed: float = DEFAULT_SPEED
var state: State = State.IDLE
## true mientras hay un destino pendiente (WALKING o BLOCKED).
var has_destination: bool = false
var destination: Vector2i = Vector2i.ZERO
## Celdas que quedan por visitar; la primera es el siguiente punto al que se dirige.
var path: Array[Vector2i] = []
## La planta de cada celda de `path` (misma longitud). Dos seguidas de distinta planta son una
## escalera o un ascensor.
var path_levels: Array[int] = []
## La planta de `destination`.
var destination_level: int = 0
## Cómo se mueve entre plantas (TravelProfile.Kind): los huéspedes suben despacio la escalera y no usan
## el montacargas.
var profile: int = TravelProfile.Kind.DEFAULT
## true mientras sube o baja una escalera; `stairs_from` es el extremo por el que entró.
var on_stairs: bool = false
var stairs_from: Vector3i = Vector3i.ZERO
## En la escalera, altura sobre el suelo de `level` en plantas (−0,5..0,5; 0 fuera de ella). La vista
## lo usa para dibujarlo subiendo.
var climb: float = 0.0
## Revisión del mapa con la que se calculó `path` (la usa AgentRegistry para saber si debe
## comprobar que la ruta sigue siendo válida).
var planned_revision: int = -1
## Si el comportamiento de paseo puede mandarlo a pasear cuando está libre.
var wanders: bool = true


func _init(p_id: int, p_level: int, p_position: Vector2) -> void:
	id = p_id
	level = p_level
	position = p_position


## Celda que contiene al agente.
func get_cell() -> Vector2i:
	return Vector2i(floori(position.x), floori(position.y))


## Celda y planta del agente (x, y, planta).
func get_spot() -> Vector3i:
	var cell: Vector2i = get_cell()
	return Vector3i(cell.x, cell.y, level)
