extends TestCase
## Pruebas de los muebles guardados en el mapa: ocupar celdas, bloquear el paso e ids estables.


func _grid() -> GridMap2D:
	var grid := GridMap2D.new(Vector2i(8, 8), null, FurnitureCatalog.load_file(FurnitureCatalog.DEFAULT_PATH, false))
	for y in range(8):
		for x in range(8):
			grid.set_floor_type(Vector2i(x, y), 0, CellTypes.FloorType.BASIC)
	return grid


func test_add_furniture_occupies_cells_and_blocks_walking() -> void:
	var grid: GridMap2D = _grid()
	var events: Array = []
	grid.furniture_changed.connect(func(item: PlacedFurniture, level: int) -> void: events.append([item, level]))
	var revision_before: int = grid.revision
	var item: PlacedFurniture = grid.add_furniture(grid.furniture.get_type(&"bed"), Vector2i(2, 2), 0, 0)
	assert_true(item != null, "se coloca la cama")
	assert_eq(grid.get_furniture_at(Vector2i(2, 3), 0), item, "la segunda celda es la cama")
	assert_true(grid.get_furniture_at(Vector2i(3, 2), 0) == null, "la vecina está libre")
	assert_false(grid.is_walkable(Vector2i(2, 2), 0))
	assert_false(grid.is_walkable(Vector2i(2, 3), 0))
	assert_true(grid.is_walkable(Vector2i(3, 2), 0))
	assert_true(grid.revision > revision_before, "la revisión sube")
	assert_eq(events.size(), 1, "una sola señal")
	assert_eq(events[0][0], item)
	assert_eq(events[0][1], 0)


func test_rug_does_not_block_and_keeps_walk_cost() -> void:
	var grid: GridMap2D = _grid()
	var rug: PlacedFurniture = grid.add_furniture(grid.furniture.get_type(&"rug"), Vector2i(1, 1), 0, 0)
	assert_true(rug != null)
	assert_true(grid.is_walkable(Vector2i(1, 1), 0))
	assert_eq(grid.get_walk_cost(Vector2i(1, 1), 0), 1.0)
	assert_eq(grid.get_furniture_at(Vector2i(1, 1), 0), rug, "pero la celda cuenta como ocupada")


func test_add_on_occupied_or_out_of_bounds_returns_null() -> void:
	var grid: GridMap2D = _grid()
	var bed: FurnitureType = grid.furniture.get_type(&"bed")
	var first: PlacedFurniture = grid.add_furniture(bed, Vector2i(2, 2), 0, 0)
	assert_true(grid.add_furniture(bed, Vector2i(2, 3), 0, 0) == null, "solapa")
	assert_true(grid.add_furniture(bed, Vector2i(7, 7), 0, 0) == null, "sale del mapa")
	assert_true(grid.add_furniture(bed, Vector2i(5, 5), 0, 0) != null, "otra cama cabe")
	assert_eq(first.id, 1)
	assert_eq(grid.next_furniture_id, 3, "los intentos fallidos no consumen ids")


func test_remove_frees_cells_and_emits() -> void:
	var grid: GridMap2D = _grid()
	var events: Array = []
	grid.furniture_changed.connect(func(item: PlacedFurniture, _level: int) -> void: events.append(item))
	var item: PlacedFurniture = grid.add_furniture(grid.furniture.get_type(&"plant"), Vector2i(4, 4), 0, 0)
	var revision_before: int = grid.revision
	assert_true(grid.remove_furniture(item.id))
	assert_true(grid.is_walkable(Vector2i(4, 4), 0))
	assert_true(grid.get_furniture_at(Vector2i(4, 4), 0) == null)
	assert_true(grid.get_furniture_by_id(item.id) == null)
	assert_true(grid.revision > revision_before)
	assert_eq(events.size(), 2, "al añadir y al quitar")
	assert_false(grid.remove_furniture(item.id), "la segunda vez no hay nada")


func test_ids_are_stable_and_increasing() -> void:
	var grid: GridMap2D = _grid()
	var plant: FurnitureType = grid.furniture.get_type(&"plant")
	var a: PlacedFurniture = grid.add_furniture(plant, Vector2i(0, 0), 0, 0)
	var b: PlacedFurniture = grid.add_furniture(plant, Vector2i(1, 0), 0, 0)
	var c: PlacedFurniture = grid.add_furniture(plant, Vector2i(2, 0), 0, 0)
	assert_eq([a.id, b.id, c.id], [1, 2, 3])
	grid.remove_furniture(b.id)
	var d: PlacedFurniture = grid.add_furniture(plant, Vector2i(3, 0), 0, 0)
	assert_eq(d.id, 4)
	var ids: Array[int] = []
	for item: PlacedFurniture in grid.get_furniture_list(0):
		ids.append(item.id)
	assert_eq(ids, [1, 3, 4] as Array[int])


func test_pathfinder_goes_around_furniture() -> void:
	var grid := GridMap2D.new(Vector2i(5, 1), null, FurnitureCatalog.load_file(FurnitureCatalog.DEFAULT_PATH, false))
	for x in range(5):
		grid.set_floor_type(Vector2i(x, 0), 0, CellTypes.FloorType.BASIC)
	var plant: PlacedFurniture = grid.add_furniture(grid.furniture.get_type(&"plant"), Vector2i(2, 0), 0, 0)
	assert_true(Pathfinder.find_path(grid, 0, Vector2i(0, 0), Vector2i(4, 0)).is_empty(), "el pasillo está cortado")
	grid.remove_furniture(plant.id)
	assert_false(Pathfinder.find_path(grid, 0, Vector2i(0, 0), Vector2i(4, 0)).is_empty(), "sin planta hay camino")
