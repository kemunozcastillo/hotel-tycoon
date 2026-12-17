class_name FloorBar
extends PanelContainer
## Selector de planta (Sótano, Baja, 1, 2...) abajo en el centro, encima de «Al quitar» y del
## selector de paredes, con `AvPág` y `RePág` para bajar y subir. Solo emite la planta elegida; no
## conoce la vista que la muestra.

## El jugador eligió una planta.
signal level_selected(level: int)

## Distancia desde el borde de abajo: por encima de RemovalModeBar (que está sobre WallModeBar).
const BOTTOM_OFFSET: float = RemovalModeBar.BOTTOM_OFFSET + 46.0

var _buttons: Dictionary = {} # nivel -> Button


func setup(levels: Array[int], current: int) -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_top = -BOTTOM_OFFSET
	offset_bottom = -BOTTOM_OFFSET
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)
	var label := Label.new()
	label.text = "Planta (AvPág/RePág):"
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
