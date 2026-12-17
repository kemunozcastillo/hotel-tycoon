class_name FurniturePreview
extends Node2D
## Vista previa de un mueble bajo el cursor: su huella, sus puntos de uso y un texto (coste o motivo
## por el que no se puede colocar). Verde si se puede, rojo si no. Solo dibuja lo que le indica el
## BuildController; no toca la simulación.

const OK_COLOR: Color = Color(0.45, 1.0, 0.55)
const BAD_COLOR: Color = Color(1.0, 0.42, 0.42)
const FOOTPRINT_ALPHA: float = 0.35
const SPOT_ALPHA: float = 0.18
const SPOT_SCALE: float = 0.55
const FONT_SIZE: int = 18

var _type: FurnitureType = null
var _origin: Vector2i = Vector2i.ZERO
var _rotation: int = 0
var _ok: bool = true
var _text: String = ""
var _active: bool = false
# Con `show_cells`: las celdas que se pintan (sin mueble) y la altura del texto.
var _cells: Array[Vector2i] = []
var _spots: Array[Vector2i] = []
var _height: float = 0.0


func _ready() -> void:
	z_index = 9


## Lo mismo para algo que no es un mueble (un hueco de ascensor): las celdas que ocupa, las que se
## usan (el rellano) y la altura a la que va el texto.
func show_cells(cells: Array[Vector2i], spots: Array[Vector2i], ok: bool, text: String, height: float) -> void:
	_type = null
	_cells = cells
	_spots = spots
	_height = height
	_ok = ok
	_text = text
	_active = true
	queue_redraw()


func show_furniture(type: FurnitureType, origin: Vector2i, rotation: int, ok: bool, text: String) -> void:
	_type = type
	_origin = origin
	_rotation = rotation
	_ok = ok
	_text = text
	_active = true
	queue_redraw()


func clear() -> void:
	if _active:
		_active = false
		queue_redraw()


func is_active() -> bool:
	return _active


func get_text() -> String:
	return _text


func is_ok() -> bool:
	return _ok


func _draw() -> void:
	if not _active:
		return
	var color: Color = OK_COLOR if _ok else BAD_COLOR
	var footprint: Array[Vector2i] = _cells
	var spots: Array[Vector2i] = _spots
	var height: float = _height
	if _type != null:
		footprint = _type.footprint(_origin, _rotation)
		spots = _type.use_cells(_origin, _rotation)
		if _type.has_staff_spot:
			spots.append(_type.staff_cell(_origin, _rotation))
		if _type.has_climb: # la salida de la escalera, en la planta de encima
			spots.append(_type.exit_cell(_origin, _rotation))
		height = float(_type.height)
	for cell: Vector2i in footprint:
		draw_colored_polygon(IsoProjection.cell_diamond(cell), Color(color, FOOTPRINT_ALPHA))
	for cell: Vector2i in spots:
		var center: Vector2 = IsoProjection.grid_to_world(Vector2(cell) + Vector2(0.5, 0.5))
		var diamond: PackedVector2Array = IsoProjection.cell_diamond(cell)
		var small := PackedVector2Array()
		for point: Vector2 in diamond:
			small.append(center + (point - center) * SPOT_SCALE)
		draw_colored_polygon(small, Color(color, SPOT_ALPHA))
		draw_polyline(small + PackedVector2Array([small[0]]), color, 2.0)
	if _text.is_empty() or footprint.is_empty():
		return
	var sum := Vector2.ZERO
	for cell: Vector2i in footprint:
		sum += Vector2(cell) + Vector2(0.5, 0.5)
	var center_world: Vector2 = IsoProjection.grid_to_world(sum / float(footprint.size()))
	var font: Font = ThemeDB.fallback_font
	var size: Vector2 = font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	var at: Vector2 = center_world - Vector2(size.x * 0.5, 0.0) - Vector2(0, height + 8.0)
	draw_string_outline(font, at, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color(0, 0, 0, 0.85))
	draw_string(font, at, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color.lightened(0.35))
