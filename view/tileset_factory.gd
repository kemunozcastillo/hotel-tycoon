class_name TilesetFactory
extends RefCounted
## Genera por código el TileSet isométrico con arte provisional (sin assets externos).
##
## - Fuente GROUND: un rombo de 64x32 por acabado de suelo del estilo activo (`ArtStyle`), en el
##   orden de `floor_finishes` (el 0, el de por defecto).
## - Fuente WALL: paneles sobre las aristas norte (eje X) y oeste (eje Y) de la celda. Cada
##   arista puede estar en 7 estados visuales: nada, o pared / puerta en cada una de las tres
##   alturas (WallStyle.Height). Una celda posee dos aristas, así que hay un tile por combinación
##   (7 x 7 = 49; la de "nada y nada" no se dibuja: quedan 48). La textura es alta y tiene el
##   rombo de la celda en su centro (con relleno transparente debajo), para que el tile quede
##   alineado sin tocar `texture_origin`.
##
## Las paredes las dibuja WallPainter, con volumen, rellenando columnas de píxeles (fill_rect) y no
## probando cada píxel contra un polígono: con 48 tiles lo segundo tardaría del orden de un segundo
## al arrancar. Los colores salen del estilo activo (ArtStyle).

const GROUND_SOURCE_ID: int = 0
const WALL_SOURCE_ID: int = 1
const TERRAIN_SOURCE_ID: int = 2
## Fuente con un solo rombo: la tierra del sótano que se puede excavar.
const DIRT_SOURCE_ID: int = 3
const DIRT_COORDS: Vector2i = Vector2i(0, 0)

## El acabado por defecto (suelo sin habitación con tipo).
const GROUND_BASIC_COORDS: Vector2i = Vector2i(0, 0)

## Altura completa de una pared (la que usan los fantasmas de construcción y las etiquetas).
const WALL_HEIGHT: int = WallStyle.FULL_PIXELS
## Desplazamiento del punto de ordenación por Y de los tiles de pared (hacia el punto medio de
## sus aristas, que está 8 px por encima del centro de la celda).
const WALL_Y_SORT_ORIGIN: int = -8
## Margen a cada lado del rombo en los tiles de pared: la pared X se alarga un grosor más allá de
## su vértice derecho (ver WallPainter). El rombo queda centrado, así que el tile sigue alineado.
const WALL_MARGIN: int = 8
const WALL_TEXTURE_SIZE: Vector2i = Vector2i(64 + 2 * WALL_MARGIN, 32 + 2 * WALL_HEIGHT)

## Estados visuales de una arista: 0 = nada; 1..3 = pared FULL/LOW/FLAT; 4..6 = puerta FULL/LOW/FLAT.
const EDGE_STATE_COUNT: int = 7
const HEIGHT_COUNT: int = 3

## Atlas de paredes ya dibujados, por estilo (ver _wall_image).
static var _wall_images: Dictionary = {}


## Con un catálogo de terrenos, añade además una fuente con un rombo por terreno (los tiles del
## exterior); sin catálogo no hay fuente de terreno.
static func build(terrain: TerrainCatalog = null) -> TileSet:
	var style: ArtStyle = ArtStyle.current()
	var tile_set := TileSet.new()
	tile_set.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	tile_set.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	tile_set.tile_size = IsoProjection.TILE_SIZE
	tile_set.add_source(_build_ground_source(style), GROUND_SOURCE_ID)
	tile_set.add_source(_build_wall_source(style), WALL_SOURCE_ID)
	if terrain != null and terrain.count() > 1:
		tile_set.add_source(_build_terrain_source(terrain, style), TERRAIN_SOURCE_ID)
	tile_set.add_source(_build_dirt_source(style), DIRT_SOURCE_ID)
	return tile_set


## El rombo de tierra del sótano (un terreno de mentira, solo para dibujarlo).
static func _build_dirt_source(style: ArtStyle) -> TileSetAtlasSource:
	var dirt := TerrainType.new()
	dirt.id = &"basement_dirt"
	dirt.color = style.basement_dirt
	var image: Image = Image.create_empty(IsoProjection.TILE_SIZE.x, IsoProjection.TILE_SIZE.y, false, Image.FORMAT_RGBA8)
	GroundPainter.blit_terrain(image, 0, dirt, style)
	var source: TileSetAtlasSource = _make_source(image, IsoProjection.TILE_SIZE)
	source.create_tile(DIRT_COORDS)
	return source


## Coordenadas de atlas del tile de un acabado de suelo (su índice en `ArtStyle.floor_finishes`).
static func floor_coords(finish_index: int) -> Vector2i:
	return Vector2i(finish_index, 0)


## Coordenadas de atlas del tile de un terreno (su índice del catálogo menos 1: el 0 es "sin
## terreno" y no se dibuja). (-1, -1) si no hay nada que dibujar.
static func terrain_coords(index: int) -> Vector2i:
	if index <= 0:
		return Vector2i(-1, -1)
	return Vector2i(index - 1, 0)


## Estado visual de una arista según lo que hay sobre ella y la altura con que se dibuja.
static func edge_state(type: CellTypes.EdgeType, height: WallStyle.Height) -> int:
	match type:
		CellTypes.EdgeType.WALL:
			return 1 + height
		CellTypes.EdgeType.DOOR:
			return 1 + HEIGHT_COUNT + height
		_:
			return 0


## Coordenadas de atlas del tile de una celda según sus dos aristas: la norte (X) y la oeste (Y),
## cada una con su tipo y su altura. Devuelve (-1, -1) si no hay nada que dibujar.
static func wall_coords(type_x: CellTypes.EdgeType, height_x: WallStyle.Height,
		type_y: CellTypes.EdgeType, height_y: WallStyle.Height) -> Vector2i:
	var index: int = edge_state(type_x, height_x) * EDGE_STATE_COUNT + edge_state(type_y, height_y)
	if index == 0:
		return Vector2i(-1, -1)
	return Vector2i(index, 0)


static func _build_ground_source(style: ArtStyle) -> TileSetAtlasSource:
	var size: Vector2i = IsoProjection.TILE_SIZE
	var count: int = style.floor_finishes.size()
	var image: Image = Image.create_empty(size.x * count, size.y, false, Image.FORMAT_RGBA8)
	for i in range(count):
		GroundPainter.blit_finish(image, i * size.x, style.floor_finishes[i])
	var source := _make_source(image, size)
	for i in range(count):
		source.create_tile(floor_coords(i))
	return source


## Un rombo por terreno del catálogo, en fila (ver GroundPainter.paint_terrain).
static func _build_terrain_source(terrain: TerrainCatalog, style: ArtStyle) -> TileSetAtlasSource:
	var size: Vector2i = IsoProjection.TILE_SIZE
	var types: Array[TerrainType] = terrain.get_types()
	var image: Image = Image.create_empty(size.x * types.size(), size.y, false, Image.FORMAT_RGBA8)
	for i in range(types.size()):
		GroundPainter.blit_terrain(image, i * size.x, types[i], style)
	var source: TileSetAtlasSource = _make_source(image, size)
	for i in range(types.size()):
		source.create_tile(Vector2i(i, 0))
	return source


## El atlas de paredes de un estilo (dibujarlo cuesta unos 20 ms; se guarda, porque el TileSet se
## rehace en cada carga de partida).
static func _wall_image(style: ArtStyle) -> Image:
	var cached: Image = _wall_images.get(style) as Image
	if cached != null:
		return cached
	var size: Vector2i = WALL_TEXTURE_SIZE
	var image: Image = Image.create_empty(size.x * EDGE_STATE_COUNT * EDGE_STATE_COUNT, size.y, false, Image.FORMAT_RGBA8)
	for state_x in range(EDGE_STATE_COUNT):
		for state_y in range(EDGE_STATE_COUNT):
			var index: int = state_x * EDGE_STATE_COUNT + state_y
			if index == 0:
				continue
			# Rombo de la celda centrado en la textura: su vértice superior queda en
			# (margen + 32, mitad - 16). Primero la arista X y luego la Y.
			var top := Vector2(index * size.x + WALL_MARGIN + 32, size.y * 0.5 - 16.0)
			WallPainter.draw_edge(image, top, Edge.Axis.X, state_x, state_y != 0, style)
			WallPainter.draw_edge(image, top, Edge.Axis.Y, state_y, state_x != 0, style)
	_wall_images[style] = image
	return image


static func _build_wall_source(style: ArtStyle) -> TileSetAtlasSource:
	var size: Vector2i = WALL_TEXTURE_SIZE
	var combos: int = EDGE_STATE_COUNT * EDGE_STATE_COUNT
	var source: TileSetAtlasSource = _make_source(_wall_image(style), size)
	for index in range(1, combos):
		var coords := Vector2i(index, 0)
		source.create_tile(coords)
		# Las aristas norte y oeste de una celda están 8 px por encima de su centro: ordenar
		# las paredes por ese punto las coloca bien frente a los agentes (cuyo punto es el de
		# sus pies) tanto si están dentro de la celda como al otro lado de la pared.
		source.get_tile_data(coords, 0).y_sort_origin = WALL_Y_SORT_ORIGIN
	return source


static func _make_source(image: Image, region_size: Vector2i) -> TileSetAtlasSource:
	var source := TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(image)
	source.texture_region_size = region_size
	return source
