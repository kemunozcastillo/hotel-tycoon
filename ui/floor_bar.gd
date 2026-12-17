class_name FloorBar
extends PanelContainer
## Selector de planta (Sótano, Baja, 1, 2...), en la fila de abajo (`BottomBar`), con `AvPág` y
## `RePág` para bajar y subir. Solo emite la planta elegida; no conoce la vista que la muestra.

## El jugador eligió una planta.
signal level_selected(level: int)

var _buttons: Dictionary = {} # nivel -> Button


func setup(levels: Array[int], current: int) -> void:
	add_theme_stylebox_override("panel", MenuStyle.hud_panel())
	tooltip_text = "Planta que se ve y en la que se construye [RePág] sube, [AvPág] baja"
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)
	var label := Label.new()
	label.text = "Planta:"
	label.modulate = Color(1, 1, 1, 0.75)
	box.add_child(label)
	var group := ButtonGroup.new() # siempre hay una elegida
	for level: int in levels:
		var button := Button.new()
		button.text = FloorTexts.short_name(level)
		button.tooltip_text = FloorTexts.level_name(level)
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
		button.pressed.connect(_on_button_pressed.bind(level))
		box.add_child(button)
		_buttons[level] = button
	set_current(current)


## Marca el botón de la planta sin emitir la señal (para seguir un cambio hecho desde fuera).
func set_current(level: int) -> void:
	for button_level: int in _buttons.keys():
		(_buttons[button_level] as Button).set_pressed_no_signal(button_level == level)


func get_level_button(level: int) -> Button:
	return _buttons.get(level) as Button


func _on_button_pressed(level: int) -> void:
	level_selected.emit(level)
