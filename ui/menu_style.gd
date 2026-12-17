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


const CHECK_SIZE: int = 18
const CHECK_BORDER_COLOR: Color = Color(0.85, 0.87, 0.9)
const CHECK_FILL_COLOR: Color = Color(1.0, 0.85, 0.35)

static var _check_icons: Array[ImageTexture] = []


## Da a una casilla un cuadro claro que se ve sobre el fondo oscuro de los menús (el del tema por
## defecto casi no se distingue): vacío sin marcar y relleno marcado.
static func style_check_box(check: CheckBox) -> void:
	if _check_icons.is_empty():
		_check_icons = [_check_icon(false), _check_icon(true)]
	for state: String in ["unchecked", "unchecked_disabled"]:
		check.add_theme_icon_override(state, _check_icons[0])
	for state: String in ["checked", "checked_disabled"]:
		check.add_theme_icon_override(state, _check_icons[1])


static func _check_icon(checked: bool) -> ImageTexture:
	var image := Image.create(CHECK_SIZE, CHECK_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	image.fill_rect(Rect2i(0, 0, CHECK_SIZE, CHECK_SIZE), CHECK_BORDER_COLOR)
	image.fill_rect(Rect2i(2, 2, CHECK_SIZE - 4, CHECK_SIZE - 4), Color(0.1, 0.11, 0.13))
	if checked:
		image.fill_rect(Rect2i(4, 4, CHECK_SIZE - 8, CHECK_SIZE - 8), CHECK_FILL_COLOR)
	return ImageTexture.create_from_image(image)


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
