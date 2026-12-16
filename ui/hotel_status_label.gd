class_name HotelStatusLabel
extends Label
## Resumen del hotel (huéspedes, espera y dormitorios libres) o, si falta la recepción o no se
## llega a ella desde la calle, un aviso de qué construir. Solo lee GameState.

var _state: GameState
var _level: int = 0


func setup(state: GameState, level: int) -> void:
	_state = state
	_level = level
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	var bedrooms: Vector2i = _state.guests.count_bedrooms(_level)
	var new_text: String = GuestTexts.hotel_summary(
			_state.guests.get_guest_count(),
			_state.guests.get_waiting_count(_level),
			bedrooms.x, bedrooms.y,
			not _state.entrances.get_valid(_level).is_empty(),
			_state.guests.has_operational_reception(_level),
			_state.guests.is_reception_reachable(_level),
			_state.guests.count_dirty_bedrooms(_level))
	if _state.staff_rules.staff_required:
		var warning: String = StaffTexts.coverage_warning(_state)
		if not warning.is_empty():
			new_text += "\n" + warning
	var cleaning: String = StaffTexts.cleaning_warning(_state, _level)
	if not cleaning.is_empty():
		new_text += "\n" + cleaning
	var bath_waiting: Vector2i = _state.guests.count_bath_waiting(_level)
	var no_baths: bool = _state.guest_rules.needs_enabled and bedrooms.y > 0 \
			and not BathroomFinder.has_operational_bath(_state.rooms, _level)
	var baths: String = GuestTexts.bath_warning(bath_waiting.x, bath_waiting.y, no_baths)
	if not baths.is_empty():
		new_text += "\n" + baths
	var piles: String = StaffTexts.piles_waiting_text_of(_state, _level)
	if not piles.is_empty():
		new_text += "\n" + piles
	if new_text != text:
		text = new_text
