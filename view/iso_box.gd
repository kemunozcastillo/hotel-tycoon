class_name IsoBox
extends RefCounted
## Dibuja una caja isométrica (cara de arriba y las dos de delante) sobre un CanvasItem. Las
## coordenadas son de una celda: x, y en fracciones de celda desde su vértice superior (`cell_top`,
## en coordenadas del lienzo) y z en píxeles sobre el suelo. La usan los muebles y las cajas de los
## montones.

## Cuánto se oscurecen las caras de delante: la del sur (+y, a la izquierda en pantalla) más que la
## del este (+x, a la derecha), con la luz desde arriba a la izquierda.
const SOUTH_SHADE: float = 0.28
const EAST_SHADE: float = 0.15


## Punto del lienzo de (x, y, z) en una celda con su vértice superior en `cell_top`.
static func point(cell_top: Vector2, x: float, y: float, z: float) -> Vector2:
	return cell_top + Vector2((x - y) * IsoProjection.HALF_W, (x + y) * IsoProjection.HALF_H - z)


## Dibuja la caja entre `low` y `high`. `outline` (alfa > 0) traza el contorno exterior, salvo en
## los lados marcados en `cut_sides` (bits de FurnitureRecipe.SIDE_*): ahí sigue otro trozo de la
## misma caja en la celda vecina.
static func draw(canvas: CanvasItem, cell_top: Vector2, low: Vector3, high: Vector3, color: Color,
		outline: Color = Color(0, 0, 0, 0), cut_sides: int = 0) -> void:
	var nw_top: Vector2 = point(cell_top, low.x, low.y, high.z)
	var ne_top: Vector2 = point(cell_top, high.x, low.y, high.z)
	var se_top: Vector2 = point(cell_top, high.x, high.y, high.z)
	var sw_top: Vector2 = point(cell_top, low.x, high.y, high.z)
	var ne_bottom: Vector2 = point(cell_top, high.x, low.y, low.z)
	var se_bottom: Vector2 = point(cell_top, high.x, high.y, low.z)
	var sw_bottom: Vector2 = point(cell_top, low.x, high.y, low.z)
	var tall: bool = high.z - low.z > 0.01
	if tall:
		canvas.draw_colored_polygon(PackedVector2Array([sw_top, se_top, se_bottom, sw_bottom]), color.darkened(SOUTH_SHADE))
		canvas.draw_colored_polygon(PackedVector2Array([se_top, ne_top, ne_bottom, se_bottom]), color.darkened(EAST_SHADE))
	canvas.draw_colored_polygon(PackedVector2Array([nw_top, ne_top, se_top, sw_top]), color)
	if outline.a <= 0.0:
		return
	var south_cut: bool = (cut_sides & FurnitureRecipe.SIDE_SOUTH) != 0
	var east_cut: bool = (cut_sides & FurnitureRecipe.SIDE_EAST) != 0
	var north_cut: bool = (cut_sides & FurnitureRecipe.SIDE_NORTH) != 0
	var west_cut: bool = (cut_sides & FurnitureRecipe.SIDE_WEST) != 0
	# Bordes de la cara de arriba.
	if not north_cut:
		canvas.draw_line(nw_top, ne_top, outline, 1.0)
	if not west_cut:
		canvas.draw_line(nw_top, sw_top, outline, 1.0)
	if not east_cut:
		canvas.draw_line(ne_top, se_top, outline, 1.0)
	if not south_cut:
		canvas.draw_line(sw_top, se_top, outline, 1.0)
	if not tall:
		return
	# Base y aristas verticales de las caras de delante.
	if not south_cut:
		canvas.draw_line(sw_bottom, se_bottom, outline, 1.0)
		if not west_cut:
			canvas.draw_line(sw_top, sw_bottom, outline, 1.0)
	if not east_cut:
		canvas.draw_line(se_bottom, ne_bottom, outline, 1.0)
		if not north_cut:
			canvas.draw_line(ne_top, ne_bottom, outline, 1.0)
	if not south_cut and not east_cut:
		canvas.draw_line(se_top, se_bottom, outline, 1.0)
