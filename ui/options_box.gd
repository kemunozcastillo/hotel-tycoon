class_name OptionsBox
extends VBoxContainer
## Las opciones del juego en los menús (inicio y pausa): «Sonido» (SoundSettingsBox), «Pantalla»
## (pantalla completa y escala de la interfaz) y «Cámara» (velocidad). Cada cambio se aplica y se
## guarda al momento en el archivo de ajustes, nunca en la partida.

signal back_pressed

const ROW_LABEL_WIDTH: float = 150.0

var _audio: AudioSettings
var _display: DisplaySettings
var _apply_to_window: bool = true
var _sound_box: SoundSettingsBox
var _fullscreen_check: CheckBox
var _scale_buttons: Dictionary = {} # float -> Button
var _speed_buttons: Dictionary = {} # float -> Button
var _back_button: Button


## `apply_to_window` false: solo guarda (los tests no tienen ventana).
func setup(audio: AudioSettings, display: DisplaySettings, apply_to_window: bool = true) -> void:
	_audio = audio
	_display = display
	_apply_to_window = apply_to_window
	add_theme_constant_override("separation", 10)

	add_child(_heading("Sonido"))
	_sound_box = SoundSettingsBox.new()
	add_child(_sound_box)
	_sound_box.setup(audio)

	add_child(_heading("Pantalla"))
	_fullscreen_check = CheckBox.new()
	_fullscreen_check.text = "Pantalla completa"
	_fullscreen_check.focus_mode = Control.FOCUS_NONE
	MenuStyle.style_check_box(_fullscreen_check)
	_fullscreen_check.set_pressed_no_signal(display.fullscreen)
	_fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	add_child(_fullscreen_check)
	var scale_row: HBoxContainer = _row("Escala de la interfaz")
	var scale_group := ButtonGroup.new()
	for scale: float in DisplaySettings.UI_SCALES:
		var button: Button = _choice(scale_row, scale_group, "%d %%" % roundi(scale * 100.0),
				is_equal_approx(scale, display.ui_scale))
		button.toggled.connect(_on_scale_toggled.bind(scale))
		_scale_buttons[scale] = button

	add_child(_heading("Cámara"))
	var speed_row: HBoxContainer = _row("Velocidad (WASD)")
	var speed_group := ButtonGroup.new()
	for i in range(DisplaySettings.CAMERA_SPEEDS.size()):
		var speed: float = DisplaySettings.CAMERA_SPEEDS[i]
		var button: Button = _choice(speed_row, speed_group, DisplaySettings.CAMERA_SPEED_NAMES[i],
				is_equal_approx(speed, display.camera_speed))
		button.toggled.connect(_on_speed_toggled.bind(speed))
		_speed_buttons[speed] = button

	_back_button = MenuStyle.button("Volver")
	_back_button.pressed.connect(func() -> void: back_pressed.emit())
	add_child(_back_button)


func get_sound_box() -> SoundSettingsBox:
	return _sound_box


func get_fullscreen_check() -> CheckBox:
	return _fullscreen_check


func get_scale_button(scale: float) -> Button:
	for key: float in _scale_buttons.keys():
		if is_equal_approx(key, scale):
			return _scale_buttons[key]
	return null


func get_speed_button(speed: float) -> Button:
	for key: float in _speed_buttons.keys():
		if is_equal_approx(key, speed):
			return _speed_buttons[key]
	return null


func get_back_button() -> Button:
	return _back_button


func _on_fullscreen_toggled(pressed: bool) -> void:
	_display.fullscreen = pressed
	_store()


func _on_scale_toggled(pressed: bool, scale: float) -> void:
	if pressed:
		_display.ui_scale = scale
		_store()


func _on_speed_toggled(pressed: bool, speed: float) -> void:
	if pressed:
		_display.camera_speed = speed
		_store()


func _store() -> void:
	if _apply_to_window and is_inside_tree():
		_display.apply(get_window())
	_display.changed.emit()
	var error: Error = _display.save()
	if error != OK:
		push_warning("No se pudieron guardar los ajustes de pantalla (%s)" % error_string(error))


func _heading(text: String) -> Label:
	var label: Label = MenuStyle.label(text, MenuStyle.HEADING_FONT_SIZE - 4)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.modulate = Color(1, 1, 1, 0.7)
	return label


func _row(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	var label: Label = MenuStyle.label(text)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = ROW_LABEL_WIDTH
	row.add_child(label)
	return row


func _choice(row: HBoxContainer, group: ButtonGroup, text: String, pressed: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = group
	button.focus_mode = Control.FOCUS_NONE
	button.set_pressed_no_signal(pressed)
	row.add_child(button)
	return button
