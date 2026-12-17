class_name MenuStyle
extends RefCounted
## Aspecto común de los menús (inicio y pausa): panel oscuro centrado y botones anchos.

const BUTTON_SIZE: Vector2 = Vector2(460.0, 40.0)
const TITLE_FONT_SIZE: int = 40
const HEADING_FONT_SIZE: int = 22
const MESSAGE_COLOR: Color = Color(1.0, 0.7, 0.55)
## Alto que ocupa la fila de abajo del HUD (Planta, Al quitar, Paredes) con su margen: lo que suben
## los paneles anclados abajo y los avisos.
const BOTTOM_BAR_HEIGHT: float = 52.0
## Margen del HUD con el borde de la pantalla.
const HUD_MARGIN: float = 8.0
const HUD_COLOR: Color = Color(0.07, 0.08, 0.10, 0.78)


## El fondo de los paneles del HUD (barra, bloque de la derecha, fila de abajo): gris oscuro
## semitransparente, para que el texto se lea sobre el mapa.
static func hud_panel() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = HUD_COLOR
	style.set_content_margin_all(6.0)
	style.set_corner_radius_all(6)
	return style


## Panel centrado en la pantalla con fondo casi opaco.
static func centered_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.07, 0.08, 0.10, 0.95)
	background.set_content_margin_all(24.0)
	background.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", background)
	return panel


static func button(text: String) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = BUTTON_SIZE
	result.focus_mode = Control.FOCUS_NONE
	return result


static func label(text: String, font_size: int = 0) -> Label:
	var result := Label.new()
	result.text = text
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if font_size > 0:
		result.add_theme_font_size_override("font_size", font_size)
	return result


## Etiqueta para avisos (errores al cargar, "Guardado en..."). Vacía y oculta al empezar.
static func message_label() -> Label:
	var result := label("")
	result.add_theme_color_override("font_color", MESSAGE_COLOR)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.custom_minimum_size = Vector2(BUTTON_SIZE.x, 0.0)
	result.visible = false
	return result


static func show_message(target: Label, text: String) -> void:
	target.text = text
	target.visible = not text.is_empty()
