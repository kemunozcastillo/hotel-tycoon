class_name WallPainter
extends RefCounted
## Dibuja en el atlas de paredes lo que hay sobre la arista norte (X) u oeste (Y) de una celda: una
## pared o una puerta con volumen, en una de las tres alturas de `WallStyle`.
##
## Geometría: la arista va del vértice superior del rombo al derecho (X) o al izquierdo (Y). La
## pared tiene un grosor `THICKNESS` (fracción de celda) hacia dentro de la celda dueña (+y de la
## cuadrícula para la arista X, +x para la Y), así que se ve su cara de delante desplazada, su
## remate (la cara de arriba) y, en el extremo que mira al jugador, su canto. La pared X se alarga
## `THICKNESS` más allá de su vértice derecho para cerrar la esquina de delante con la pared Y de la
## celda vecina; por eso el atlas tiene un margen a cada lado (`TilesetFactory.WALL_MARGIN`).
##
## Bandas de la cara (desde la base): base oscura, zócalo de madera hasta `WAINSCOT_PX`, moldura
## clara y el color de la pared. Todo en colores planos, por columnas (`fill_convex`).

const THICKNESS: float = 0.12
const BASE_PX: int = 2
const WAINSCOT_PX: int = 12
const RAIL_PX: int = 1
## Puerta: el hueco va de DOOR_START a DOOR_END del largo de la arista y mide DOOR_HEIGHT de alto.
const DOOR_START: float = 0.22
const DOOR_END: float = 0.78
const DOOR_HEIGHT: int = 36
## Ancho del marco (fracción de la arista) y alto del dintel de madera sobre el hueco.
const FRAME_WIDTH: float = 0.05
const LINTEL_PX: int = 4
## Hoja de la puerta, abierta casi de canto junto a la jamba de DOOR_START: cuánto ocupa a lo largo
## de la arista y cuánto sobresale hacia dentro de la celda (en grosores de pared).
const LEAF_LENGTH: float = 0.16
const LEAF_DEPTH: float = 2.4


## Dibuja la arista `axis` del rombo de un tile con su vértice superior en `top` y en el estado
## visual `state` (ver TilesetFactory.edge_state). `other_present` dice si la otra arista del tile
## tiene algo: entonces la cara de esta empieza tras el grosor de aquella (esquina interior).
static func draw_edge(image: Image, top: Vector2, axis: Edge.Axis, state: int, other_present: bool, style: ArtStyle) -> void:
	if state == 0:
		return
	var is_door: bool = state > TilesetFactory.HEIGHT_COUNT
	var height_px: int = WallStyle.pixels(((state - 1) % TilesetFactory.HEIGHT_COUNT) as WallStyle.Height)
	var along: Vector2 = Vector2(32, 16) if axis == Edge.Axis.X else Vector2(-32, 16)
	var into: Vector2 = (Vector2(-32, 16) if axis == Edge.Axis.X else Vector2(32, 16)) * THICKNESS
	var edge := _EdgeFrame.new(top, along, into)
	var t_start: float = 0.0
	var t_end: float = 1.0 + (THICKNESS if axis == Edge.Axis.X else 0.0)
	var face_start: float = THICKNESS if other_present else 0.0
	var colors := _FaceColors.new(style, axis)
	if not is_door:
		_draw_wall_piece(image, edge, t_start, t_end, face_start, 0, height_px, colors, true)
		return
	_draw_door(image, edge, t_end, face_start, height_px, colors, style)


## Rellena un polígono convexo por columnas: en cada columna, el tramo vertical cuyos centros de
## píxel caen dentro del polígono, con un solo `fill_rect`.
static func fill_convex(image: Image, points: PackedVector2Array, color: Color) -> void:
	if points.size() < 3:
		return
	var min_x: float = points[0].x
	var max_x: float = points[0].x
	for p: Vector2 in points:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
	var width: int = image.get_width()
	var height: int = image.get_height()
	for x in range(maxi(ceili(min_x - 0.5), 0), mini(floori(max_x - 0.5), width - 1) + 1):
		var xc: float = x + 0.5
		var y_min: float = INF
		var y_max: float = -INF
		for i in range(points.size()):
			var p: Vector2 = points[i]
			var q: Vector2 = points[(i + 1) % points.size()]
			if is_equal_approx(p.x, q.x):
				continue
			if xc < minf(p.x, q.x) or xc > maxf(p.x, q.x):
				continue
			var y: float = p.y + (xc - p.x) * (q.y - p.y) / (q.x - p.x)
			y_min = minf(y_min, y)
			y_max = maxf(y_max, y)
		if y_min > y_max:
			continue
		var y_first: int = maxi(ceili(y_min - 0.5), 0)
		var y_last: int = mini(floori(y_max - 0.5), height - 1)
		if y_last >= y_first:
			image.fill_rect(Rect2i(x, y_first, 1, y_last - y_first + 1), color)


## Un trozo de pared entre las fracciones `t0` y `t1` de la arista y las alturas `z0` y `z1`: la cara
## de delante con sus bandas (desde `face_from`, para no pisar la esquina interior), el remate si
## `z1` es la altura de la pared (`with_cap`) y el canto del extremo `t1`.
static func _draw_wall_piece(image: Image, edge: _EdgeFrame, t0: float, t1: float, face_from: float,
		z0: int, z1: int, colors: _FaceColors, with_cap: bool) -> void:
	if t1 <= t0 or z1 <= z0:
		return
	# Canto del extremo que mira al jugador (se ve si nada lo tapa). Mira hacia donde miran las caras
	# de la otra arista, y en una esquina de delante queda en su mismo plano: lleva sus bandas.
	_draw_bands(image, edge, t1, t1, z0, z1, colors.end_bands, true)
	var f0: float = maxf(t0, face_from)
	if f0 < t1:
		_draw_face_bands(image, edge, f0, t1, z0, z1, colors)
	if with_cap:
		fill_convex(image, edge.quad_top(t0, t1, z1), colors.cap)


## Las bandas de la cara de delante entre `z0` y `z1`.
static func _draw_face_bands(image: Image, edge: _EdgeFrame, t0: float, t1: float, z0: int, z1: int,
		colors: _FaceColors) -> void:
	_draw_bands(image, edge, t0, t1, z0, z1, colors.face_bands, false)


## Rellena las bandas (base, zócalo, moldura, pared: `colors` en ese orden) entre `z0` y `z1` de la
## cara de delante (entre `t0` y `t1`) o, con `on_end`, del canto en `t1`.
static func _draw_bands(image: Image, edge: _EdgeFrame, t0: float, t1: float, z0: int, z1: int,
		colors: Array[Color], on_end: bool) -> void:
	var limits: Array[int] = [0, BASE_PX, WAINSCOT_PX, WAINSCOT_PX + RAIL_PX, 1 << 16]
	for i in range(colors.size()):
		var from_px: int = maxi(z0, limits[i])
		var to_px: int = mini(z1, limits[i + 1])
		if to_px <= from_px:
			continue
		var quad: PackedVector2Array = edge.quad_end(t1, from_px, to_px) if on_end \
				else edge.quad_face(t0, t1, from_px, to_px, 1.0)
		fill_convex(image, quad, colors[i])


## Pared con un hueco de puerta: jambas, dintel (si la pared es más alta que la puerta), marco de
## madera, umbral en el suelo del hueco y la hoja abierta junto a la jamba de DOOR_START.
static func _draw_door(image: Image, edge: _EdgeFrame, t_end: float, face_start: float, height_px: int,
		colors: _FaceColors, style: ArtStyle) -> void:
	var door_top: int = mini(DOOR_HEIGHT, height_px)
	var has_lintel: bool = DOOR_HEIGHT < height_px
	# Umbral: una losa plana en el suelo del hueco, con el grosor de la pared.
	fill_convex(image, edge.quad_top(DOOR_START, DOOR_END, 0), style.threshold)
	fill_convex(image, edge.quad_face(DOOR_START, DOOR_END, 0, 1, 1.0), style.threshold.darkened(0.25))
	# Jamba de atrás (la del principio de la arista), dintel y jamba de delante, en ese orden.
	_draw_wall_piece(image, edge, 0.0, DOOR_START, face_start, 0, height_px, colors, true)
	if has_lintel:
		_draw_wall_piece(image, edge, DOOR_START, DOOR_END, 0.0, DOOR_HEIGHT, height_px, colors, true)
	# Marco: el borde de las jambas que da al hueco y la parte de abajo del dintel.
	fill_convex(image, edge.quad_face(DOOR_START - FRAME_WIDTH, DOOR_START, 0, door_top, 1.0), style.door_frame)
	if has_lintel:
		fill_convex(image, edge.quad_face(DOOR_START, DOOR_END, DOOR_HEIGHT, DOOR_HEIGHT + LINTEL_PX, 1.0), style.door_frame)
	# Hoja abierta: un panel fino casi de canto, que sale hacia dentro de la celda.
	var leaf_top: int = door_top
	if leaf_top > 0:
		var t_leaf: float = DOOR_START + LEAF_LENGTH
		fill_convex(image, edge.quad_face(DOOR_START, t_leaf, 0, leaf_top, LEAF_DEPTH), style.door_leaf)
		fill_convex(image, edge.quad_side(t_leaf, 1.0, LEAF_DEPTH, 0, leaf_top), style.door_leaf_dark)
		if leaf_top >= 6:
			# Pomo.
			var knob: Vector2 = edge.point(t_leaf - 0.04, LEAF_DEPTH, mini(leaf_top - 4, 16))
			image.fill_rect(Rect2i(floori(knob.x), floori(knob.y), 1, 1), style.wood_light)
	_draw_wall_piece(image, edge, DOOR_END, t_end, 0.0, 0, height_px, colors, true)
	fill_convex(image, edge.quad_face(DOOR_END, DOOR_END + FRAME_WIDTH, 0, door_top, 1.0), style.door_frame)
	if height_px == WallStyle.FLAT_PIXELS:
		# Pared plana: el umbral de color marca el hueco.
		fill_convex(image, edge.quad_face(DOOR_START, DOOR_END, 0, BASE_PX, 1.0), style.door_frame)


## Los colores de una arista: la cara del eje X algo más clara que la del Y (luz desde arriba a la
## izquierda). El canto de una arista mira hacia donde miran las caras de la otra, así que lleva las
## bandas de la otra. Bandas: base, zócalo, moldura y pared.
class _FaceColors:
	var face_bands: Array[Color]
	var end_bands: Array[Color]
	var cap: Color

	func _init(style: ArtStyle, axis: Edge.Axis) -> void:
		var x_bands: Array[Color] = [style.wall_base, style.wall_wainscot_x, style.wood_light, style.wall_face_x]
		var y_bands: Array[Color] = [style.wall_base, style.wall_wainscot_y, style.wood_light, style.wall_face_y]
		face_bands = x_bands if axis == Edge.Axis.X else y_bands
		end_bands = y_bands if axis == Edge.Axis.X else x_bands
		cap = style.wall_cap


## Marco de coordenadas de una arista: un punto es `top + t * along + s * into - (0, z)`, con `t`
## a lo largo de la arista (0..1), `s` en grosores de pared hacia dentro de la celda y `z` la altura.
class _EdgeFrame:
	var top: Vector2
	var along: Vector2
	var into: Vector2

	func _init(p_top: Vector2, p_along: Vector2, p_into: Vector2) -> void:
		top = p_top
		along = p_along
		into = p_into

	func point(t: float, s: float, z: float) -> Vector2:
		return top + along * t + into * s - Vector2(0.0, z)

	## Cara vertical paralela a la arista, a `s` grosores, entre `t0..t1` y `z0..z1`.
	func quad_face(t0: float, t1: float, z0: float, z1: float, s: float) -> PackedVector2Array:
		return PackedVector2Array([point(t0, s, z0), point(t1, s, z0), point(t1, s, z1), point(t0, s, z1)])

	## Cara de arriba a la altura `z`, entre `t0..t1` y todo el grosor.
	func quad_top(t0: float, t1: float, z: float) -> PackedVector2Array:
		return PackedVector2Array([point(t0, 0.0, z), point(t1, 0.0, z), point(t1, 1.0, z), point(t0, 1.0, z)])

	## Canto en `t`, entre `z0..z1` y todo el grosor.
	func quad_end(t: float, z0: float, z1: float) -> PackedVector2Array:
		return quad_side(t, 0.0, 1.0, z0, z1)

	## Cara vertical perpendicular a la arista en `t`, entre los grosores `s0..s1`.
	func quad_side(t: float, s0: float, s1: float, z0: float, z1: float) -> PackedVector2Array:
		return PackedVector2Array([point(t, s0, z0), point(t, s1, z0), point(t, s1, z1), point(t, s0, z1)])
