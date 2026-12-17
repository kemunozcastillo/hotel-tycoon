extends TestCase
## Pruebas del TileSet de paredes: estados de arista, combinaciones y dibujo comprobado por píxeles.

## Ancho de un tile del atlas de paredes (el rombo de 64 más un margen a cada lado) y columnas a
## media arista X y media arista Y.
const TILE_W: int = TilesetFactory.WALL_TEXTURE_SIZE.x
const M: int = TilesetFactory.WALL_MARGIN
const X_MID: int = M + 48
const Y_MID: int = M + 16
## Cuánto más abajo queda la base de la cara de delante que la arista (el grosor de la pared).
const FRONT_DROP: float = 32.0 * WallPainter.THICKNESS

var _tile_set: TileSet = TilesetFactory.build()


func _walls_source() -> TileSetAtlasSource:
	return _tile_set.get_source(TilesetFactory.WALL_SOURCE_ID) as TileSetAtlasSource


## Fila del píxel opaco más alto y más bajo de una columna del atlas ((-1, -1) si no hay ninguno).
func _extent(image: Image, x: int) -> Vector2i:
	var top: int = -1
	var bottom: int = -1
	for y in range(image.get_height()):
		if image.get_pixel(x, y).a > 0.5:
			if top < 0:
				top = y
			bottom = y
	return Vector2i(top, bottom)


func _index(state_x: int, state_y: int) -> int:
	return state_x * TilesetFactory.EDGE_STATE_COUNT + state_y


func _close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.08


## Fila (con decimales) de la arista bajo el centro de la columna `x` de un tile: la X baja hacia la
## derecha desde el vértice superior; la Y, hacia la izquierda.
func _edge_row(x: int, axis: Edge.Axis) -> float:
	var top := Vector2(M + 32, TilesetFactory.WALL_TEXTURE_SIZE.y * 0.5 - 16.0)
	var dx: float = (x + 0.5) - top.x
	return top.y + (dx if axis == Edge.Axis.X else -dx) * 0.5


# --- Estados y coordenadas ------------------------------------------------------------------

func test_wall_style_pixel_heights() -> void:
	assert_eq(WallStyle.pixels(WallStyle.Height.FULL), 48)
	assert_eq(WallStyle.pixels(WallStyle.Height.LOW), 14)
	assert_eq(WallStyle.pixels(WallStyle.Height.FLAT), 3)
	assert_eq(TilesetFactory.WALL_HEIGHT, 48, "la altura completa sigue siendo la de siempre")


func test_edge_states() -> void:
	for height: int in [WallStyle.Height.FULL, WallStyle.Height.LOW, WallStyle.Height.FLAT]:
		assert_eq(TilesetFactory.edge_state(CellTypes.EdgeType.NONE, height as WallStyle.Height), 0, "sin nada la altura no importa")
	assert_eq(TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.FULL), 1)
	assert_eq(TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.LOW), 2)
	assert_eq(TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.FLAT), 3)
	assert_eq(TilesetFactory.edge_state(CellTypes.EdgeType.DOOR, WallStyle.Height.FULL), 4)
	assert_eq(TilesetFactory.edge_state(CellTypes.EdgeType.DOOR, WallStyle.Height.LOW), 5)
	assert_eq(TilesetFactory.edge_state(CellTypes.EdgeType.DOOR, WallStyle.Height.FLAT), 6)


func test_wall_coords_are_unique_for_every_visible_combination() -> void:
	var seen: Dictionary = {}
	var types: Array[CellTypes.EdgeType] = [CellTypes.EdgeType.NONE, CellTypes.EdgeType.WALL, CellTypes.EdgeType.DOOR]
	var heights: Array[WallStyle.Height] = [WallStyle.Height.FULL, WallStyle.Height.LOW, WallStyle.Height.FLAT]
	var visible_pairs: Dictionary = {}
	for type_x: CellTypes.EdgeType in types:
		for height_x: WallStyle.Height in heights:
			for type_y: CellTypes.EdgeType in types:
				for height_y: WallStyle.Height in heights:
					var coords: Vector2i = TilesetFactory.wall_coords(type_x, height_x, type_y, height_y)
					var state_x: int = TilesetFactory.edge_state(type_x, height_x)
					var state_y: int = TilesetFactory.edge_state(type_y, height_y)
					if state_x == 0 and state_y == 0:
						assert_eq(coords, Vector2i(-1, -1), "nada y nada no se dibuja")
						continue
					visible_pairs[Vector2i(state_x, state_y)] = coords
					seen[coords] = true
	assert_eq(visible_pairs.size(), 48, "48 combinaciones distintas con algo que dibujar")
	assert_eq(seen.size(), 48, "cada una con sus propias coordenadas")
	for coords: Vector2i in seen.keys():
		assert_true(coords.x >= 1 and coords.x <= 48 and coords.y == 0, "dentro del atlas: %s" % str(coords))


func test_tileset_has_all_wall_tiles_with_the_sort_origin() -> void:
	var source: TileSetAtlasSource = _walls_source()
	assert_eq(source.get_tiles_count(), 48)
	assert_eq(source.texture_region_size, TilesetFactory.WALL_TEXTURE_SIZE)
	for index in range(1, 49):
		var data: TileData = source.get_tile_data(Vector2i(index, 0), 0)
		assert_true(data != null, "existe el tile %d" % index)
		if data != null:
			assert_eq(data.y_sort_origin, TilesetFactory.WALL_Y_SORT_ORIGIN, "orden por Y del tile %d" % index)
	assert_eq(source.texture.get_width(), TILE_W * 49)
	assert_eq(TilesetFactory.WALL_TEXTURE_SIZE, Vector2i(64 + 2 * M, 32 + 2 * TilesetFactory.WALL_HEIGHT))


func test_building_the_tileset_is_fast() -> void:
	var start: int = Time.get_ticks_msec()
	TilesetFactory.build()
	var elapsed: int = Time.get_ticks_msec() - start
	assert_true(elapsed < 2000, "generar el TileSet tarda %d ms (el dibujo por columnas debería ser rápido)" % elapsed)


# --- Dibujo de las paredes ----------------------------------------------------------------------

func test_wall_heights_are_drawn_at_the_expected_rows() -> void:
	var image: Image = _walls_source().texture.get_image()
	for height: int in [WallStyle.Height.FULL, WallStyle.Height.LOW, WallStyle.Height.FLAT]:
		var pixels: int = WallStyle.pixels(height as WallStyle.Height)
		var state: int = TilesetFactory.edge_state(CellTypes.EdgeType.WALL, height as WallStyle.Height)
		for axis: Edge.Axis in [Edge.Axis.X, Edge.Axis.Y]:
			var column: int = X_MID if axis == Edge.Axis.X else Y_MID
			var index: int = _index(state, 0) if axis == Edge.Axis.X else _index(0, state)
			var extent: Vector2i = _extent(image, index * TILE_W + column)
			var edge_row: float = _edge_row(column, axis)
			# Arriba, el borde de atrás del remate; abajo, la base de la cara de delante (la fila del
			# píxel cuyo centro queda justo dentro).
			var top_row: int = ceili(edge_row - pixels - 0.5)
			var bottom_row: int = floori(edge_row + FRONT_DROP - 0.5)
			assert_true(absi(extent.x - top_row) <= 1, "eje %d, altura %d: cima en la fila %d (esperada ~%d)" % [axis, height, extent.x, top_row])
			assert_true(absi(extent.y - bottom_row) <= 1, "eje %d, altura %d: base en la fila %d (esperada ~%d)" % [axis, height, extent.y, bottom_row])


func test_wall_faces_use_the_axis_colors() -> void:
	var image: Image = _walls_source().texture.get_image()
	var style: ArtStyle = ArtStyle.current()
	var full: int = TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.FULL)
	assert_true(_close(image.get_pixel(_index(full, 0) * TILE_W + X_MID, 30), style.wall_face_x), "cara de la arista X")
	assert_true(_close(image.get_pixel(_index(0, full) * TILE_W + Y_MID, 30), style.wall_face_y), "cara de la arista Y")
	# Abajo, el zócalo de madera.
	var row: int = floori(_edge_row(X_MID, Edge.Axis.X) + FRONT_DROP) - 6
	assert_true(_close(image.get_pixel(_index(full, 0) * TILE_W + X_MID, row), style.wall_wainscot_x), "zócalo de la arista X")
	for color: Color in [style.wall_face_x, style.wall_wainscot_x, style.wall_cap]:
		assert_true(style.wall_colors_x().has(color), "los colores de la cara X están en wall_colors_x")


func test_a_tile_draws_both_of_its_edges_with_their_own_heights() -> void:
	var image: Image = _walls_source().texture.get_image()
	var full: int = TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.FULL)
	var low: int = TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.LOW)
	var offset: int = _index(full, low) * TILE_W
	var x_side: Vector2i = _extent(image, offset + X_MID)
	var y_side: Vector2i = _extent(image, offset + Y_MID)
	assert_true(absf(x_side.x - (_edge_row(X_MID, Edge.Axis.X) - 48)) <= 1.0, "la arista X, completa (%d)" % x_side.x)
	assert_true(absf(y_side.x - (_edge_row(Y_MID, Edge.Axis.Y) - 14)) <= 1.0, "la arista Y, baja (%d)" % y_side.x)


func test_x_wall_reaches_past_its_corner_to_close_the_front_corner() -> void:
	# La pared X se alarga un grosor más allá del vértice derecho (x = M + 64): ahí aún hay pared.
	var image: Image = _walls_source().texture.get_image()
	var full: int = TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.FULL)
	assert_true(_extent(image, _index(full, 0) * TILE_W + M + 65).x >= 0, "pasado el vértice derecho hay pared")
	assert_true(_extent(image, _index(0, full) * TILE_W + M - 2).x < 0, "la pared Y no se sale por la izquierda")


func test_doors_leave_a_gap_at_every_height() -> void:
	var image: Image = _walls_source().texture.get_image()
	var style: ArtStyle = ArtStyle.current()
	var base_row: float = _edge_row(X_MID, Edge.Axis.X)
	var full_door: int = TilesetFactory.edge_state(CellTypes.EdgeType.DOOR, WallStyle.Height.FULL)
	var offset: int = _index(full_door, 0) * TILE_W
	assert_true(image.get_pixel(offset + X_MID, 40).a < 0.1, "hueco de la puerta completa")
	assert_true(image.get_pixel(offset + X_MID, 12).a > 0.5, "con dintel encima")
	assert_true(image.get_pixel(offset + M + 35, 40).a > 0.5, "y jamba a un lado")
	assert_true(image.get_pixel(offset + X_MID, floori(base_row) + 1).a > 0.5, "con umbral en el suelo del hueco")

	var low_door: int = TilesetFactory.edge_state(CellTypes.EdgeType.DOOR, WallStyle.Height.LOW)
	offset = _index(low_door, 0) * TILE_W
	assert_true(image.get_pixel(offset + X_MID, 50).a < 0.1, "hueco de la puerta baja, sin dintel")
	var above: Vector2i = _extent(image, offset + X_MID)
	assert_true(above.x >= floori(base_row) - 1, "en el centro del hueco solo está el umbral (desde la fila %d)" % above.x)
	assert_true(image.get_pixel(offset + M + 35, 50).a > 0.5, "con jamba baja a un lado")

	var flat_door: int = TilesetFactory.edge_state(CellTypes.EdgeType.DOOR, WallStyle.Height.FLAT)
	offset = _index(flat_door, 0) * TILE_W
	var front_row: int = floori(base_row + FRONT_DROP) - 1
	assert_true(_close(image.get_pixel(offset + X_MID, front_row), style.door_frame), "la puerta plana marca el hueco en madera (%s)" % str(image.get_pixel(offset + X_MID, front_row)))
	assert_true(image.get_pixel(offset + X_MID, 50).a < 0.1, "y no tiene nada más")


func test_door_has_an_open_leaf_by_its_first_jamb() -> void:
	var image: Image = _walls_source().texture.get_image()
	var style: ArtStyle = ArtStyle.current()
	var full_door: int = TilesetFactory.edge_state(CellTypes.EdgeType.DOOR, WallStyle.Height.FULL)
	var offset: int = _index(full_door, 0) * TILE_W
	var found: bool = false
	for x in range(M + 32, X_MID):
		for y in range(20, 60):
			if _close(image.get_pixel(offset + x, y), style.door_leaf):
				found = true
	assert_true(found, "la hoja, de su color, entre la primera jamba y el centro del hueco")


func test_fill_convex_fills_a_diamond() -> void:
	var image: Image = Image.create_empty(64, 32, false, Image.FORMAT_RGBA8)
	WallPainter.fill_convex(image, PackedVector2Array([Vector2(32, 0), Vector2(64, 16), Vector2(32, 32), Vector2(0, 16)]), Color.RED)
	assert_eq(image.get_pixel(32, 16), Color.RED, "el centro")
	assert_eq(image.get_pixel(1, 1).a, 0.0, "la esquina no")
	assert_eq(image.get_pixel(62, 16), Color.RED, "cerca del vértice derecho")


func test_wall_end_uses_the_bands_of_the_faces_it_lines_up_with() -> void:
	# El canto del extremo de delante de una pared X mira hacia +x, como las caras de las paredes Y (en
	# una esquina de delante queda en su mismo plano): lleva sus bandas, con zócalo abajo, y no una
	# franja lisa.
	var image: Image = _walls_source().texture.get_image()
	var style: ArtStyle = ArtStyle.current()
	var full: int = TilesetFactory.edge_state(CellTypes.EdgeType.WALL, WallStyle.Height.FULL)
	var top := Vector2(M + 32, TilesetFactory.WALL_TEXTURE_SIZE.y * 0.5 - 16.0)
	var t_end: float = 1.0 + WallPainter.THICKNESS
	var outer: Vector2 = top + Vector2(32, 16) * t_end
	var inner: Vector2 = outer + Vector2(-32, 16) * WallPainter.THICKNESS
	var x: int = floori((outer.x + inner.x) * 0.5)
	var base: float = lerpf(outer.y, inner.y, (outer.x - (x + 0.5)) / (outer.x - inner.x))
	var pixel: Color = image.get_pixel(_index(full, 0) * TILE_W + x, floori(base - 6.0))
	assert_true(_close(pixel, style.wall_wainscot_y), "el canto lleva el zócalo de las caras Y (%s)" % str(pixel))
	var high: Color = image.get_pixel(_index(full, 0) * TILE_W + x, floori(base - 30.0))
	assert_true(_close(high, style.wall_face_y), "y arriba, el color de la cara Y (%s)" % str(high))
