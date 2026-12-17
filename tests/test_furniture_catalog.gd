extends TestCase
## Pruebas del catálogo de muebles: carga, giro de huella y puntos de uso, y entradas mal formadas.


func test_default_catalog_loads_nine_types_without_warnings() -> void:
	var catalog := FurnitureCatalog.load_file(FurnitureCatalog.DEFAULT_PATH, false)
	assert_eq(catalog.warnings, [] as Array[String])
	assert_eq(catalog.count(), 10)
	var bed: FurnitureType = catalog.get_type(&"bed")
	assert_eq(bed.size, Vector2i(1, 2)); assert_eq(bed.price, 120); assert_eq(bed.comfort, 1)
	assert_true(bed.blocks); assert_eq(bed.display_name, "Cama"); assert_true(bed.feminine)
	assert_false(catalog.get_type(&"rug").blocks)
	assert_eq(catalog.index_of(&"bed"), 0); assert_eq(catalog.get_by_index(0), bed)


func test_rotation_quarter_turn_formula() -> void:
	# Un cuarto de vuelta lleva (x, y) de un marco ancho x alto a (alto - 1 - y, x).
	assert_eq(FurnitureType.rotate_offset(Vector2i(1, 0), Vector2i(1, 2), 1), Vector2i(1, 1))
	# Media vuelta de un marco 1x2: (1, 0) pasa a (-1, 1) y (1, 1) a (-1, 0).
	assert_eq(FurnitureType.rotate_offset(Vector2i(1, 0), Vector2i(1, 2), 2), Vector2i(-1, 1))
	assert_eq(FurnitureType.rotate_offset(Vector2i(1, 1), Vector2i(1, 2), 2), Vector2i(-1, 0))
	assert_eq(FurnitureType.rotate_offset(Vector2i(0, -1), Vector2i(2, 1), 0), Vector2i(0, -1))


func test_bed_footprint_and_use_cells_in_all_rotations() -> void:
	var bed: FurnitureType = FurnitureCatalog.load_file(FurnitureCatalog.DEFAULT_PATH, false).get_type(&"bed")
	var o := Vector2i(5, 9)
	assert_eq(bed.footprint(o, 0), [Vector2i(5, 9), Vector2i(5, 10)] as Array[Vector2i])
	assert_eq(bed.use_cells(o, 0), [Vector2i(6, 9), Vector2i(6, 10)] as Array[Vector2i])
	assert_eq(bed.footprint(o, 1), [Vector2i(5, 9), Vector2i(6, 9)] as Array[Vector2i])
	assert_eq(bed.use_cells(o, 1), [Vector2i(5, 10), Vector2i(6, 10)] as Array[Vector2i])
	assert_eq(bed.footprint(o, 2), [Vector2i(5, 9), Vector2i(5, 10)] as Array[Vector2i])
	assert_eq(bed.use_cells(o, 2), [Vector2i(4, 9), Vector2i(4, 10)] as Array[Vector2i])
	assert_eq(bed.rotated_size(3), Vector2i(2, 1))


func test_desk_has_guest_front_and_staff_behind() -> void:
	var desk: FurnitureType = FurnitureCatalog.load_file(FurnitureCatalog.DEFAULT_PATH, false).get_type(&"desk")
	assert_eq(desk.footprint(Vector2i(10, 3), 0), [Vector2i(10, 3), Vector2i(11, 3)] as Array[Vector2i])
	assert_eq(desk.use_cells(Vector2i(10, 3), 0), [Vector2i(10, 4)] as Array[Vector2i])
	assert_true(desk.has_staff_spot)
	assert_eq(desk.staff_cell(Vector2i(10, 3), 0), Vector2i(10, 2))


func test_malformed_entries_are_dropped_with_warnings() -> void:
	var text := '{"furniture_types": [{"id": "a", "name": "A", "size": [5, 1], "price": 1},' \
		+ '{"id": "b", "name": "B", "size": [1, 1], "use_spots": [[0, 0]], "price": 1},' \
		+ '{"id": "c", "name": "C", "size": [1, 1], "price": -3},' \
		+ '{"id": "d", "name": "D", "size": [1, 1], "price": 2}, {"id": "d", "name": "D2", "size": [1, 1], "price": 2}]}'
	var catalog := FurnitureCatalog.parse(text)
	assert_eq(catalog.count(), 1)
	assert_eq(catalog.warnings.size(), 4)


func test_required_stars_from_json() -> void:
	var catalog: FurnitureCatalog = FurnitureCatalog.load_default()
	var expected: Dictionary = {&"bed": 0, &"desk": 0, &"toilet": 0, &"sink": 0, &"plant": 0,
			&"nightstand": 2, &"rug": 2, &"wardrobe": 3, &"sofa": 4}
	for id: StringName in expected:
		assert_eq(catalog.get_type(id).required_stars, expected[id] as int, str(id))
	var bad := FurnitureCatalog.parse('{"furniture_types": [' \
			+ '{"id": "a", "name": "A", "size": [1, 1], "required_stars": 9},' \
			+ '{"id": "b", "name": "B", "size": [1, 1], "required_stars": 1.5},' \
			+ '{"id": "c", "name": "C", "size": [1, 1], "required_stars": 5}]}')
	assert_eq(bad.count(), 1, "solo vale 0..5")
	assert_eq(bad.get_type(&"c").required_stars, 5)
	assert_eq(bad.warnings.size(), 2, str(bad.warnings))
