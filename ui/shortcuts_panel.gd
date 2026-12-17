class_name ShortcutsPanel
extends PanelContainer
## La ventana de atajos de teclado (F1, `?` o el botón «Ayuda»), centrada: los atajos de
## `ShortcutTexts` por grupos, en tres columnas (cabe entre la barra y la fila de abajo a 1280x720).
## Esc o F1 la cierran. No conoce la partida.

const FONT_SIZE: int = 15
## Qué grupo va en cada columna (por su posición en `ShortcutTexts.groups()`): Cámara y Reloj;
## Construcción; Paneles y Partida.
const COLUMNS: Array[Array] = [[0, 3], [1], [2, 4]]
const KEY_COLOR: Color = Color(1.0, 0.85, 0.35)

var _plain_text: String = ""


func setup() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	mouse_filter = Control.MOUSE_FILTER_STOP
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.07, 0.08, 0.10, 0.95)
	background.set_content_margin_all(16.0)
	background.set_corner_radius_all(8)
	add_theme_stylebox_override("panel", background)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	add_child(content)
	var title := Label.new()
	title.text = "%s  (F1 o Esc para cerrar)" % ShortcutTexts.TITLE
	title.add_theme_font_size_override("font_size", MenuStyle.HEADING_FONT_SIZE)
	content.add_child(title)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 24)
	content.add_child(columns)
	var groups: Array[Dictionary] = ShortcutTexts.groups()
	for indices: Array in COLUMNS:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 2)
		columns.add_child(column)
		for index: int in indices:
			if index < groups.size():
				_add_group(column, groups[index])
	_plain_text = ShortcutTexts.plain_text()
	visible = false


func is_open() -> bool:
	return visible


func set_open(open: bool) -> void:
	visible = open


func toggle() -> void:
	set_open(not visible)


func get_plain_text() -> String:
	return _plain_text


func _add_group(column: VBoxContainer, group: Dictionary) -> void:
	var heading := Label.new()
	heading.text = group["title"]
	heading.add_theme_color_override("font_color", Color(1, 1, 1, 0.65))
	heading.add_theme_font_size_override("font_size", FONT_SIZE)
	column.add_child(heading)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 0)
	column.add_child(grid)
	for row: PackedStringArray in group["rows"]:
		var key := Label.new()
		key.text = row[0]
		key.add_theme_color_override("font_color", KEY_COLOR)
		key.add_theme_font_size_override("font_size", FONT_SIZE)
		grid.add_child(key)
		var what := Label.new()
		what.text = row[1]
		what.add_theme_font_size_override("font_size", FONT_SIZE)
		grid.add_child(what)
