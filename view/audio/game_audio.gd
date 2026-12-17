class_name GameAudio
extends Node
## Los sonidos de una partida: escucha las señales de la simulación y pide el efecto que toca a un
## sumidero (`sink.call(id, pitch)`; en el juego, `HotelAudio.play_effect`). No limita nada: un
## rectángulo de 25 celdas pide 25 veces y SoundLimiter deja sonar una. Lo crea `main.gd` en
## `_build()`, así que al cargar una partida se rehace con el estado nuevo.
## Los cambios del mapa solo suenan en la planta que se está viendo (`set_level`, que llama `main.gd`
## al cambiar de planta). El progreso por estrellas suena con `star_earned` y `goal_completed`.

## Una nota así o mejor suena a buena; así o peor, a mala (la de la queja de GuestRules).
const GOOD_REVIEW_MIN: int = 9
const BAD_REVIEW_MAX: int = 4
## Tono del tic de velocidad (índice = GameClock.Speed: pausa, x1, x2, x3).
const SPEED_PITCH: Array[float] = [1.0, 1.0, 1.12, 1.25]

var _state: GameState
var _level: int = 0
var _sink: Callable


## Conecta las señales (con métodos: al liberar el nodo se desconectan solas).
func setup(state: GameState, level: int, sink: Callable) -> void:
	_state = state
	_level = level
	_sink = sink
	state.grid.cell_changed.connect(_on_cell_changed)
	state.grid.edge_changed.connect(_on_edge_changed)
	state.grid.furniture_changed.connect(_on_furniture_changed)
	state.build.funds_insufficient.connect(_on_funds_insufficient)
	state.ledger.transaction_recorded.connect(_on_transaction_recorded)
	state.guests.guest_arrived.connect(_on_guest_arrived)
	state.guests.guest_state_changed.connect(_on_guest_state_changed)
	state.guests.guest_left.connect(_on_guest_left)
	state.guests.guest_reviewed.connect(_on_guest_reviewed)
	state.clock.speed_changed.connect(_on_speed_changed)
	state.staff.staff_hired.connect(_on_staff_hired)
	state.staff.hire_failed.connect(_on_hire_failed)
	state.staff.schedule_rejected.connect(_on_schedule_rejected)
	state.stars.star_earned.connect(_on_star_earned)
	state.stars.goal_completed.connect(_on_goal_completed)


## La planta que se está viendo: solo suenan los cambios del mapa en ella.
func set_level(level: int) -> void:
	_level = level


## Pide un efecto por su id (de SoundStyle). Es el punto de enganche para sonidos nuevos.
func play_event(id: StringName, pitch: float = 1.0) -> void:
	if _sink.is_valid():
		_sink.call(id, pitch)


func _on_cell_changed(cell: Vector2i, level: int) -> void:
	if level != _level:
		return
	var placed: bool = _state.grid.get_floor_type(cell, level) != CellTypes.FloorType.NONE
	play_event(SoundStyle.PLACE_FLOOR if placed else SoundStyle.REMOVE)


func _on_edge_changed(edge: Edge, level: int) -> void:
	if level != _level:
		return
	match _state.grid.get_edge_type(edge, level):
		CellTypes.EdgeType.WALL:
			play_event(SoundStyle.PLACE_WALL)
		CellTypes.EdgeType.DOOR:
			play_event(SoundStyle.PLACE_DOOR)
		_:
			play_event(SoundStyle.REMOVE)


func _on_furniture_changed(item: PlacedFurniture, level: int) -> void:
	if level != _level:
		return
	var placed: bool = _state.grid.get_furniture_by_id(item.id) != null
	play_event(SoundStyle.PLACE_FURNITURE if placed else SoundStyle.REMOVE)


func _on_funds_insufficient(_required_balance: int, _balance: int) -> void:
	play_event(SoundStyle.ERROR)


func _on_transaction_recorded(transaction: Dictionary) -> void:
	var amount: int = transaction["amount"]
	if amount <= 0:
		return
	match transaction["category"]:
		Ledger.Category.STAY_DEPOSIT, Ledger.Category.STAY_FINAL:
			play_event(SoundStyle.CASH)
		Ledger.Category.SALE:
			play_event(SoundStyle.COINS)


func _on_guest_arrived(_guest: Guest) -> void:
	play_event(SoundStyle.GUEST_ARRIVED)


## El timbre suena cuando el huésped llega al mostrador y empieza el check-in (no con
## `guest_checked_in`, que también se emite al darle otro dormitorio a quien perdió el suyo).
func _on_guest_state_changed(guest: Guest) -> void:
	if guest.state == Guest.State.CHECKING_IN:
		play_event(SoundStyle.DESK_BELL)


func _on_guest_left(_guest: Guest) -> void:
	play_event(SoundStyle.GUEST_LEFT)


func _on_guest_reviewed(guest: Guest) -> void:
	if guest.review == null:
		return
	if guest.review.score >= GOOD_REVIEW_MIN:
		play_event(SoundStyle.GOOD_REVIEW)
	elif guest.review.score <= BAD_REVIEW_MAX:
		play_event(SoundStyle.BAD_REVIEW)


func _on_speed_changed(new_speed: GameClock.Speed) -> void:
	if new_speed == GameClock.Speed.PAUSED:
		play_event(SoundStyle.PAUSE)
	else:
		play_event(SoundStyle.SPEED, SPEED_PITCH[new_speed])


func _on_staff_hired(_member: StaffMember) -> void:
	play_event(SoundStyle.HIRED)


func _on_hire_failed(_reason: String) -> void:
	play_event(SoundStyle.ERROR)


func _on_schedule_rejected(_staff_id: int, _reason: String) -> void:
	play_event(SoundStyle.ERROR)


func _on_star_earned(_stars: int) -> void:
	play_event(SoundStyle.STAR_EARNED)


func _on_goal_completed(_star: int, _goal_index: int) -> void:
	play_event(SoundStyle.GOAL_COMPLETED)
