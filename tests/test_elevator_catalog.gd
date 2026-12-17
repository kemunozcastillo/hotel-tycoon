extends TestCase
## El catálogo de modelos de ascensor (data/elevator_types.json).


func test_default_catalog_has_the_four_models() -> void:
	var catalog := ElevatorCatalog.load_default()
	assert_eq(catalog.warnings.size(), 0, str(catalog.warnings))
	assert_eq(catalog.count(), 4)
	var ids: Array[StringName] = []
	for type: ElevatorType in catalog.get_types():
		ids.append(type.id)
	assert_eq(ids, [&"basic", &"service", &"fast", &"panoramic"] as Array[StringName])
	var expected: Dictionary = {
		&"basic": [4, 1.0, false, 0, 300, 5, 0],
		&"service": [6, 1.0, true, 0, 350, 5, 1],
		&"fast": [6, 3.0, false, 0, 600, 10, 3],
		&"panoramic": [8, 3.0, false, 1, 1000, 15, 5],
	}
	for id: StringName in expected.keys():
		var type: ElevatorType = catalog.get_type(id)
		var values: Array = expected[id]
		assert_eq(type.capacity, values[0], str(id))
		assert_near(type.speed, values[1], str(id))
		assert_eq(type.staff_only, values[2], str(id))
		assert_eq(type.review_bonus, values[3], str(id))
		assert_eq(type.price_per_level, values[4], str(id))
		assert_eq(type.daily_upkeep, values[5], str(id))
		assert_eq(type.required_stars, values[6], str(id))
		assert_near(type.door_minutes, 0.5, str(id))
	assert_eq(catalog.get_type(&"basic").display_name, "Ascensor básico")
	assert_eq(catalog.get_type(&"fast").index, 2)


func test_bad_entries_are_dropped_with_a_warning() -> void:
	var catalog := ElevatorCatalog.parse(JSON.stringify({"elevator_types": [
		{"id": "a", "name": "A", "capacity": 0, "speed": 1, "price_per_level": 1},
		{"id": "b", "name": "B", "capacity": 2, "speed": -1, "price_per_level": 1},
		{"id": "c", "name": "C", "capacity": 2, "speed": 2, "price_per_level": 1, "required_stars": 9},
		{"id": "c", "name": "C otra vez", "capacity": 2, "speed": 2, "price_per_level": 1},
		"no es un objeto",
	]}))
	assert_eq(catalog.count(), 1, "solo queda c")
	assert_eq(catalog.get_type(&"c").required_stars, 0, "las estrellas fuera de rango caen a 0")
	assert_eq(catalog.warnings.size(), 5, str(catalog.warnings))
	assert_true(ElevatorCatalog.parse("{roto").warnings.size() == 1)
