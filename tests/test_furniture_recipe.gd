extends TestCase
## Pruebas de las recetas de muebles (FurnitureRecipe): el giro de sus cajas coincide con el de la
## huella de FurnitureType, el lado de uso sigue a los puntos de uso, el reparto en trozos por celda
## y que cada mueble del catálogo dibuja algo en cada celda de su huella.

const ORIGIN := Vector2i(5, 5)


func _catalog() -> FurnitureCatalog:
	return FurnitureCatalog.load_default()


## Las celdas (enteras) que cubre una caja en coordenadas de la cuadrícula.
func _cells_of(box_min: Vector3, box_max: Vector3) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(floori(box_min.y + 0.001), ceili(box_max.y - 0.001)):
		for x in range(floori(box_min.x + 0.001), ceili(box_max.x - 0.001)):
			cells.append(Vector2i(x, y))
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	return cells


func test_rotation_matches_the_footprint() -> void:
	for id: StringName in [&"bed", &"desk"]:
		var type: FurnitureType = _catalog().get_type(id)
		for rotation in range(4):
			var turned: Array[Vector3] = FurnitureRecipe.rotate_box(Vector3.ZERO, Vector3(type.size.x, type.size.y, 5), type.size, rotation)
			var offset := Vector3(ORIGIN.x, ORIGIN.y, 0)
			assert_eq(_cells_of(turned[0] + offset, turned[1] + offset), type.footprint(ORIGIN, rotation),
					"%s girado %d cubre su huella" % [id, rotation])
			assert_near(turned[0].z, 0.0)
			assert_near(turned[1].z, 5.0, "el giro no toca la altura")


func test_box_on_the_use_side_follows_the_use_cells() -> void:
	# Una lámina en el borde +x de la cama sin girar (por donde se usa) queda siempre pegada a las
	# celdas de uso.
	var bed: FurnitureType = _catalog().get_type(&"bed")
	for rotation in range(4):
		var turned: Array[Vector3] = FurnitureRecipe.rotate_box(Vector3(0.9, 0.0, 0.0), Vector3(1.0, 2.0, 1.0), bed.size, rotation)
		var center := Vector2((turned[0].x + turned[1].x) * 0.5, (turned[0].y + turned[1].y) * 0.5) + Vector2(ORIGIN)
		var nearest: float = INF
		for cell: Vector2i in bed.use_cells(ORIGIN, rotation):
			nearest = minf(nearest, center.distance_to(Vector2(cell) + Vector2(0.5, 0.5)))
		assert_true(nearest < 1.0, "giro %d: el lado de uso toca las celdas de uso (a %.2f)" % [rotation, nearest])


func test_pieces_are_clipped_to_their_cell() -> void:
	var recipe := FurnitureRecipe.new()
	recipe.add(Vector3(0.2, 0.3, 0.0), Vector3(0.8, 1.7, 6.0), Color.RED)
	var size := Vector2i(1, 2)
	var total_area: float = 0.0
	for rotation in range(4):
		total_area = 0.0
		var type_cells: Array[Vector2i] = []
		for y in range(size.y):
			for x in range(size.x):
				type_cells.append(ORIGIN + FurnitureType.rotate_offset(Vector2i(x, y), size, rotation))
		for cell: Vector2i in type_cells:
			for piece: FurnitureRecipe.Piece in recipe.pieces_for_cell(ORIGIN, rotation, size, cell):
				assert_true(piece.min_corner.x >= -0.001 and piece.max_corner.x <= 1.001 and piece.min_corner.y >= -0.001 and piece.max_corner.y <= 1.001,
						"giro %d: el trozo de %s cabe en su celda" % [rotation, str(cell)])
				total_area += (piece.max_corner.x - piece.min_corner.x) * (piece.max_corner.y - piece.min_corner.y)
		assert_near(total_area, 0.6 * 1.4, "giro %d: los trozos cubren la caja entera" % rotation, 0.001)


func test_cut_sides_mark_only_the_cuts() -> void:
	var recipe := FurnitureRecipe.new()
	recipe.add(Vector3(0.2, 0.3, 0.0), Vector3(0.8, 1.7, 6.0), Color.RED)
	var top: Array = recipe.pieces_for_cell(ORIGIN, 0, Vector2i(1, 2), ORIGIN)
	var bottom: Array = recipe.pieces_for_cell(ORIGIN, 0, Vector2i(1, 2), ORIGIN + Vector2i(0, 1))
	assert_eq(top.size(), 1)
	assert_eq(bottom.size(), 1)
	assert_eq((top[0] as FurnitureRecipe.Piece).cut_sides, FurnitureRecipe.SIDE_SOUTH, "el trozo de arriba está cortado por el sur")
	assert_eq((bottom[0] as FurnitureRecipe.Piece).cut_sides, FurnitureRecipe.SIDE_NORTH, "y el de abajo, por el norte")


func test_every_catalog_type_draws_something_in_every_cell() -> void:
	var style: ArtStyle = ArtStyle.current()
	for type: FurnitureType in _catalog().get_types():
		var recipe: FurnitureRecipe = style.furniture_recipe(type)
		assert_true(recipe != null, "%s tiene receta (propia o por defecto)" % type.id)
		for rotation in range(4):
			for cell: Vector2i in type.footprint(ORIGIN, rotation):
				assert_true(recipe.pieces_for_cell(ORIGIN, rotation, type.size, cell).size() > 0,
						"%s girado %d dibuja algo en %s" % [type.id, rotation, str(cell)])


func test_unknown_type_uses_the_default_box() -> void:
	var type := FurnitureType.new()
	type.id = &"jukebox"
	type.size = Vector2i(1, 1)
	type.height = 20
	type.color = Color(0.2, 0.4, 0.6)
	var recipe: FurnitureRecipe = ArtStyle.current().furniture_recipe(type)
	var pieces: Array = recipe.pieces_for_cell(ORIGIN, 0, type.size, ORIGIN)
	assert_eq(pieces.size(), 1, "una caja")
	var piece: FurnitureRecipe.Piece = pieces[0]
	assert_near(piece.max_corner.z, 20.0, "de su altura")
	assert_eq(piece.color, type.color, "y de su color")


func test_bed_top_at_the_foot_cell_is_the_blanket() -> void:
	var bed: FurnitureType = _catalog().get_type(&"bed")
	var recipe: FurnitureRecipe = ArtStyle.current().furniture_recipe(bed)
	for rotation in range(4):
		var foot: Vector2i = ORIGIN + FurnitureType.rotate_offset(Vector2i(0, 1), bed.size, rotation)
		var highest: FurnitureRecipe.Piece = null
		for piece: FurnitureRecipe.Piece in recipe.pieces_for_cell(ORIGIN, rotation, bed.size, foot):
			if piece.min_corner.x <= 0.5 and piece.max_corner.x >= 0.5 and piece.min_corner.y <= 0.5 and piece.max_corner.y >= 0.5:
				if highest == null or piece.max_corner.z > highest.max_corner.z:
					highest = piece
		assert_true(highest != null, "giro %d: hay cama en el centro de la celda de pies" % rotation)
		if highest != null:
			assert_near(highest.max_corner.z, float(bed.height), "giro %d: a la altura de la cama" % rotation)
			assert_eq(highest.color, bed.color, "giro %d: la colcha, del color de la cama" % rotation)


func test_pieces_are_drawn_from_back_to_front() -> void:
	# Una caja apoyada sobre otra va después; de dos cajas en el suelo, la de atrás va antes.
	var recipe := FurnitureRecipe.new()
	recipe.add(Vector3(0.0, 0.0, 4.0), Vector3(1.0, 1.0, 6.0), Color.BLUE) # encima
	recipe.add(Vector3(0.0, 0.5, 0.0), Vector3(1.0, 1.0, 4.0), Color.GREEN) # delante, en el suelo
	recipe.add(Vector3(0.0, 0.0, 0.0), Vector3(1.0, 0.5, 4.0), Color.RED) # detrás, en el suelo
	var pieces: Array = recipe.pieces_for_cell(ORIGIN, 0, Vector2i(1, 1), ORIGIN)
	var order: Array[Color] = []
	for piece: FurnitureRecipe.Piece in pieces:
		order.append(piece.color)
	assert_eq(order, [Color.RED, Color.GREEN, Color.BLUE] as Array[Color])
