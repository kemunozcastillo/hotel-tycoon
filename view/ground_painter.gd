class_name GroundPainter
extends RefCounted
## Pinta los rombos de 64x32 de los suelos (según su `FloorFinish`) y de los terrenos exteriores
## en una imagen. Son pocos tiles y pequeños, así que se pintan píxel a píxel.
##
## Los patrones se calculan en coordenadas de la celda (gx, gy en 0..1 a lo largo de los ejes X e Y
## de la cuadrícula) con periodos que dividen la celda, para que casen entre celdas vecinas. Las
## aristas norte y oeste de cada rombo se oscurecen un poco: juntas marcan las celdas sin el
## enrejado grueso.

const SIZE: Vector2i = Vector2i(64, 32)
## Ancho (en fracción de celda) de la junta de las aristas norte y oeste, y cuánto oscurece.
const EDGE_WIDTH: float = 0.03
const EDGE_DARKEN: float = 0.10
## Zona central de un terreno que se deja con su color exacto (la miran las comprobaciones).
const PLAIN_CENTER: float = 0.07

## Rombos ya pintados (pintar uno cuesta unos 3 ms; el TileSet se rehace en cada carga de partida):
## acabado (FloorFinish) -> Image, y "estilo|terreno|color" -> Image.
static var _finish_cache: Dictionary = {}
static var _terrain_cache: Dictionary = {}


## Copia el rombo de un acabado en `image`, con su vértice superior en (offset_x + 32, 0).
static func blit_finish(image: Image, offset_x: int, finish: FloorFinish) -> void:
	var tile: Image = _finish_cache.get(finish) as Image
	if tile == null:
		tile = Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		paint_finish(tile, 0, finish)
		_finish_cache[finish] = tile
	image.blit_rect(tile, Rect2i(Vector2i.ZERO, SIZE), Vector2i(offset_x, 0))


## Copia el rombo de un terreno en `image` (ver paint_terrain).
static func blit_terrain(image: Image, offset_x: int, terrain: TerrainType, style: ArtStyle) -> void:
	var key: String = "%d|%s|%s" % [style.get_instance_id(), terrain.id, terrain.color.to_html()]
	var tile: Image = _terrain_cache.get(key) as Image
	if tile == null:
		tile = Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		paint_terrain(tile, 0, terrain, style)
		_terrain_cache[key] = tile
	image.blit_rect(tile, Rect2i(Vector2i.ZERO, SIZE), Vector2i(offset_x, 0))


## Pinta el rombo de un acabado de suelo con su vértice superior en (offset_x + 32, 0).
static func paint_finish(image: Image, offset_x: int, finish: FloorFinish) -> void:
	for y in range(SIZE.y):
		var span: Vector2i = _row_span(y)
		for x in range(span.x, span.y):
			var g: Vector2 = _cell_coords(x, y)
			if g.x < 0.0 or g.y < 0.0 or g.x >= 1.0 or g.y >= 1.0:
				continue
			var color: Color = _finish_color(finish, g, x, y)
			if g.x < EDGE_WIDTH or g.y < EDGE_WIDTH:
				color = color.darkened(EDGE_DARKEN)
			image.set_pixel(offset_x + x, y, color)


## Pinta el rombo de un terreno exterior. El centro de la celda queda con el color del terreno.
static func paint_terrain(image: Image, offset_x: int, terrain: TerrainType, style: ArtStyle) -> void:
	for y in range(SIZE.y):
		var span: Vector2i = _row_span(y)
		for x in range(span.x, span.y):
			var g: Vector2 = _cell_coords(x, y)
			if g.x < 0.0 or g.y < 0.0 or g.x >= 1.0 or g.y >= 1.0:
				continue
			var color: Color = terrain.color
			if absf(g.x - 0.5) > PLAIN_CENTER or absf(g.y - 0.5) > PLAIN_CENTER:
				color = _terrain_color(terrain, style, g, x, y)
			image.set_pixel(offset_x + x, y, color)
	if terrain.id == &"grass":
		_paint_grass_blades(image, offset_x, terrain.color)


## Coordenadas de la celda (0..1 en cada eje) del centro del píxel (x, y) del rombo: el vértice
## superior (32, 0) es (0, 0) y el inferior (32, 32) es (1, 1).
static func _cell_coords(x: int, y: int) -> Vector2:
	var sx: float = (x + 0.5 - 32.0) / 32.0
	var sy: float = (y + 0.5) / 16.0
	return Vector2((sx + sy) * 0.5, (sy - sx) * 0.5)


## Columnas [desde, hasta) de la fila `y` que pueden caer dentro del rombo (con un píxel de margen).
static func _row_span(y: int) -> Vector2i:
	var half: float = 32.0 * (1.0 - absf(y + 0.5 - 16.0) / 16.0)
	return Vector2i(maxi(floori(32.0 - half) - 1, 0), mini(ceili(32.0 + half) + 1, SIZE.x))


static func _hash(a: int, b: int) -> int:
	var h: int = (a * 73856093) ^ (b * 19349663) ^ 0x5bd1e995
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))


static func _finish_color(finish: FloorFinish, g: Vector2, x: int, y: int) -> Color:
	var base: Color = finish.base
	var accent: Color = finish.accent
	match finish.pattern:
		FloorFinish.Pattern.PLANKS:
			# Cuatro tablas por celda a lo largo del eje X, con un tono por tabla y juntas a tope
			# escalonadas.
			var board: int = floori(g.y * 4.0)
			if fposmod(g.y * 4.0, 1.0) < 0.12:
				return accent.darkened(0.15)
			var joint: float = fposmod(board * 0.37 + 0.1, 1.0)
			if fposmod(g.x - joint, 1.0) < 0.03:
				return accent.darkened(0.15)
			var tone: Color = base.lerp(accent, 0.25 * float(_hash(board, 7) % 3))
			if _hash(x, y) % 9 == 0:
				return tone.darkened(0.06)
			return tone
		FloorFinish.Pattern.CARPET:
			# Grano fino y un rombito de otro color en una retícula de dos por celda.
			var motif: float = absf(fposmod(g.x, 0.5) - 0.25) + absf(fposmod(g.y, 0.5) - 0.25)
			if motif < 0.06:
				return accent
			if motif < 0.09:
				return base.darkened(0.12)
			var grain: int = _hash(x, y) % 6
			if grain == 0:
				return base.darkened(0.06)
			if grain == 1:
				return base.lightened(0.05)
			return base
		FloorFinish.Pattern.TILES:
			if fposmod(g.x * 2.0, 1.0) < 0.07 or fposmod(g.y * 2.0, 1.0) < 0.07:
				return base.darkened(0.22)
			return base if (floori(g.x * 2.0) + floori(g.y * 2.0)) % 2 == 0 else accent
		FloorFinish.Pattern.PARQUET:
			# Cesta: bloques de medio lado con tres tiras, alternando la dirección.
			var block_x: int = floori(g.x * 2.0)
			var block_y: int = floori(g.y * 2.0)
			var along_x: bool = (block_x + block_y) % 2 == 0
			var across: float = fposmod(g.y if along_x else g.x, 0.5) * 2.0
			var lengthwise: float = fposmod(g.x if along_x else g.y, 0.5) * 2.0
			if lengthwise < 0.06:
				return accent.darkened(0.2)
			var strip: float = across * 3.0
			if fposmod(strip, 1.0) < 0.14:
				return accent.darkened(0.12)
			return base if floori(strip) % 2 == 0 else base.lerp(accent, 0.55)
		FloorFinish.Pattern.CONCRETE:
			var speck: int = _hash(x, y) % 11
			if speck == 0:
				return accent
			if speck == 1:
				return base.lightened(0.06)
			return base
	return base


static func _terrain_color(terrain: TerrainType, style: ArtStyle, g: Vector2, x: int, y: int) -> Color:
	var color: Color = terrain.color
	match terrain.id:
		&"grass":
			var bucket: int = _hash(x, y) % 13
			if bucket == 0:
				color = color.lightened(0.10)
			elif bucket == 1:
				color = color.darkened(0.08)
			if g.x < EDGE_WIDTH or g.y < EDGE_WIDTH:
				color = color.darkened(0.06)
		&"sidewalk":
			# Bordillo en el lado de la calle (el sur de la acera) y losas de medio lado.
			if g.y > 0.96:
				return style.curb_shadow
			if g.y > 0.86:
				return style.curb
			if fposmod(g.x * 2.0 + 0.5, 1.0) < 0.06 or fposmod(g.y * 2.0 + 0.5, 1.0) < 0.06:
				return color.darkened(0.14)
			var slab: int = _hash(floori(g.x * 2.0 + 0.5), floori(g.y * 2.0 + 0.5)) % 3
			color = color.lightened(0.03 * slab)
			if g.x < EDGE_WIDTH or g.y < EDGE_WIDTH:
				color = color.darkened(0.14)
		&"street":
			# Asfalto con grano y una línea discontinua en la arista norte de cada fila de calle
			# (junto al bordillo y entre los dos carriles).
			if g.y < 0.05 and fposmod(g.x, 1.0) > 0.15 and fposmod(g.x, 1.0) < 0.6:
				return style.street_marking
			var grain: int = _hash(x, y) % 7
			if grain == 0:
				color = color.lightened(0.07)
			elif grain == 1:
				color = color.darkened(0.08)
		_:
			if _hash(x, y) % 17 == 0:
				color = color.lightened(0.06)
	return color


## Briznas de hierba: trazos verticales de dos píxeles, más oscuros o más claros.
static func _paint_grass_blades(image: Image, offset_x: int, color: Color) -> void:
	for y in range(2, SIZE.y):
		var span: Vector2i = _row_span(y)
		for x in range(span.x, span.y):
			var h: int = _hash(x * 3 + 1, y * 5 + 2) % 23
			if h > 1:
				continue
			var g: Vector2 = _cell_coords(x, y)
			var top: Vector2 = _cell_coords(x, y - 1)
			if top.x < 0.06 or top.y < 0.06 or g.x >= 1.0 or g.y >= 1.0:
				continue
			if absf(g.x - 0.5) <= PLAIN_CENTER + 0.06 and absf(g.y - 0.5) <= PLAIN_CENTER + 0.06:
				continue
			var blade: Color = color.darkened(0.16) if h == 0 else color.lightened(0.14)
			image.set_pixel(offset_x + x, y, blade)
			image.set_pixel(offset_x + x, y - 1, blade)
