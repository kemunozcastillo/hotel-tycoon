class_name HotelStatusLabel
extends Label
## Resumen del hotel (huéspedes, espera y dormitorios libres) o, si falta la recepción o no se
## llega a ella desde la calle, un aviso de qué construir. Cuenta todas las plantas; las entradas son
## las de `level` (la planta baja). Solo lee GameState.

var _state: GameState
var _level: int = 0
var _throttle := RefreshThrottle.new()


func setup(state: GameState, level: int) -> void:
	_state = state
	_level = level
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Lo que cambia el resumen marca el texto para el siguiente fotograma; lo que cambia con el reloj
	# (esperas) se recoge con el refresco periódico.
	var mark: Callable = _throttle.mark_dirty
	state.grid.cell_changed.connect(func(_c: Vector2i, _l: int) -> void: mark.call())
	state.grid.edge_changed.connect(func(_e: Edge, _l: int) -> void: mark.call())
	state.grid.furniture_changed.connect(func(_f: PlacedFurniture, _l: int) -> void: mark.call())
	for room_signal: Signal in [state.rooms.room_created, state.rooms.room_changed, state.rooms.room_removed,
			state.rooms.room_type_changed]:
		room_signal.connect(func(_room: Room) -> void: mark.call())
	for guest_signal: Signal in [state.guests.guest_arrived, state.guests.guest_state_changed, state.guests.guest_left]:
		guest_signal.connect(func(_guest: Guest) -> void: mark.call())
	for staff_signal: Signal in [state.staff.staff_hired, state.staff.staff_fired, state.staff.staff_state_changed]:
		staff_signal.connect(func(_member: StaffMember) -> void: mark.call())
	state.piles.piles_changed.connect(mark)
	state.guests.cleanliness.cleanliness_changed.connect(mark)
	state.guests.needs.bath_reservations_changed.connect(mark)
	state.inventory.stock_changed.connect(mark)
	_refresh()


## Rehace el texto ya (las comprobaciones lo leen al instante).
func refresh_now() -> void:
	_refresh()


func _process(delta: float) -> void:
	if _throttle.should_refresh(delta):
		_refresh()


func _refresh() -> void:
	var bedrooms: Vector2i = _state.guests.count_bedrooms_all()
	var new_text: String = GuestTexts.hotel_summary(
			_state.guests.get_guest_count(),
			_state.guests.get_waiting_count_all(),
			bedrooms.x, bedrooms.y,
			not _state.entrances.get_valid(_level).is_empty(),
			_state.guests.has_operational_reception_anywhere(),
			_state.guests.is_reception_reachable(_level),
			_state.guests.count_dirty_bedrooms_all())
	if _state.staff_rules.staff_required:
		var warning: String = StaffTexts.coverage_warning(_state)
		if not warning.is_empty():
			new_text += "\n" + warning
	var cleaning: String = StaffTexts.cleaning_warning_all(_state)
	if not cleaning.is_empty():
		new_text += "\n" + cleaning
	var bath_waiting: Vector2i = _state.guests.count_bath_waiting_all()
	var no_baths: bool = _state.guest_rules.needs_enabled and bedrooms.y > 0 \
			and not BathroomFinder.has_operational_bath_anywhere(_state.rooms)
	var baths: String = GuestTexts.bath_warning(bath_waiting.x, bath_waiting.y, no_baths)
	if not baths.is_empty():
		new_text += "\n" + baths
	var piles: String = StaffTexts.piles_waiting_text_all(_state)
	if not piles.is_empty():
		new_text += "\n" + piles
	var lifts: String = GuestTexts.elevator_warning(
			_state.guests.count_elevator_waiting(_state.guest_rules.elevator_wait_minutes))
	if not lifts.is_empty():
		new_text += "\n" + lifts
	if new_text != text:
		text = new_text
