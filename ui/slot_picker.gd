class_name SlotPicker
extends VBoxContainer
## Lista de ranuras de partida para elegir una: la usan el menú de inicio (Nueva partida, Cargar) y
## el menú de pausa (Guardar). Elegir una ranura ocupada para empezar o guardar encima pide
## confirmación en la propia lista. Solo lee los archivos (SaveSlots); quien la usa decide qué hacer
## con la ranura elegida.

## Para qué se elige la ranura.
enum Purpose {
	NEW_GAME, ## ranuras del jugador; ocupada = confirmar
	LOAD, ## las 5 y el autoguardado; vacías o dañadas desactivadas
	SAVE, ## ranuras del jugador; ocupada por otra partida = confirmar
}

signal slot_chosen(slot: StringName)
signal back_pressed

var purpose: Purpose = Purpose.LOAD
## La ranura de la partida en curso (guardar en ella no pide confirmación).
var current_slot: StringName = &""
var directory: String = SaveGame.SAVE_DIR

var _heading: Label
var _rows: VBoxContainer
var _confirm_box: VBoxContainer
var _confirm_label: Label
var _confirm_button: Button
var _back_button: Button
var _pending_slot: StringName = &""
var _buttons: Dictionary = {} # StringName -> Button


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_heading = MenuStyle.label("", MenuStyle.HEADING_FONT_SIZE)
	add_child(_heading)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	add_child(_rows)

	_confirm_box = VBoxContainer.new()
	_confirm_box.visible = false
	_confirm_label = MenuStyle.label("")
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_label.custom_minimum_size = Vector2(MenuStyle.BUTTON_SIZE.x, 0.0)
	_confirm_box.add_child(_confirm_label)
	var confirm_row := HBoxContainer.new()
	confirm_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_confirm_button = MenuStyle.button("Sí, sustituir")
	_confirm_button.custom_minimum_size.x = MenuStyle.BUTTON_SIZE.x * 0.5 - 4.0
	_confirm_button.pressed.connect(_on_confirmed)
	confirm_row.add_child(_confirm_button)
	var cancel_button := MenuStyle.button("No")
	cancel_button.custom_minimum_size.x = MenuStyle.BUTTON_SIZE.x * 0.5 - 4.0
	cancel_button.pressed.connect(cancel_confirmation)
	confirm_row.add_child(cancel_button)
	_confirm_box.add_child(confirm_row)
	add_child(_confirm_box)

	_back_button = MenuStyle.button("Volver")
	_back_button.pressed.connect(func() -> void: back_pressed.emit())
	add_child(_back_button)


## Rellena la lista leyendo las ranuras del disco.
func open(new_purpose: Purpose, slot_of_current_game: StringName = &"") -> void:
	purpose = new_purpose
	current_slot = slot_of_current_game
	_heading.text = {Purpose.NEW_GAME: "Nueva partida: elige ranura", Purpose.LOAD: "Cargar partida",
			Purpose.SAVE: "Guardar en..."}[purpose]
	cancel_confirmation()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_buttons.clear()
	var offset: int = SaveSlotTexts.local_utc_offset()
	for info: SaveSlots.SlotInfo in SaveSlots.list_all(directory):
		if info.is_auto() and purpose != Purpose.LOAD:
			continue
		var text: String = SaveSlotTexts.slot_line(info, offset)
		if info.id == current_slot and not current_slot.is_empty():
			text += " (esta partida)"
		var button := MenuStyle.button(text)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.disabled = purpose == Purpose.LOAD and not (info.exists and info.valid)
		button.pressed.connect(_on_slot_pressed.bind(info))
		_rows.add_child(button)
		_buttons[info.id] = button


func get_slot_button(slot: StringName) -> Button:
	return _buttons.get(slot) as Button


func get_confirm_button() -> Button:
	return _confirm_button


func get_back_button() -> Button:
	return _back_button


func is_confirming() -> bool:
	return _confirm_box.visible


func cancel_confirmation() -> void:
	_pending_slot = &""
	_confirm_box.visible = false
	_rows.visible = true


func _on_slot_pressed(info: SaveSlots.SlotInfo) -> void:
	var needs_confirmation: bool = purpose != Purpose.LOAD and info.exists and info.id != current_slot
	if not needs_confirmation:
		slot_chosen.emit(info.id)
		return
	_pending_slot = info.id
	var what: String = "empezar aquí una partida nueva" if purpose == Purpose.NEW_GAME else "guardar encima"
	_confirm_label.text = "La %s ya tiene una partida (%s). ¿Quieres %s? La anterior se perderá%s." % [
			SaveSlotTexts.slot_name(info), SaveSlotTexts.detail(info, SaveSlotTexts.local_utc_offset()), what,
			" al guardar" if purpose == Purpose.NEW_GAME else ""]
	_rows.visible = false
	_confirm_box.visible = true


func _on_confirmed() -> void:
	var slot: StringName = _pending_slot
	cancel_confirmation()
	if not slot.is_empty():
		slot_chosen.emit(slot)
