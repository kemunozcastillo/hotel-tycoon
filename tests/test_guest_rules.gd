extends TestCase
## Pruebas de las reglas de huéspedes (data/guest_rules.json): necesidades, nota, reputación y
## queja. También el bonus de baño privado de los tipos de habitación.


func _assert_defaults(rules: GuestRules, label: String) -> void:
	assert_true(rules.needs_enabled, label)
	assert_true(rules.reputation_affects_arrivals, label)
	assert_true(rules.complaints_enabled, label)
	assert_eq(rules.urge_interval_min, 120.0, label)
	assert_eq(rules.urge_interval_max, 180.0, label)
	assert_eq(rules.toilet_minutes, 5.0, label)
	assert_eq(rules.sink_minutes, 2.0, label)
	assert_eq(rules.bath_far_minutes, 10.0, label)
	assert_eq(rules.desperate_minutes, 30.0, label)
	assert_eq(rules.give_up_minutes, 60.0, label)
	assert_eq(rules.base_score, 7, label)
	assert_eq(rules.wait_medium_minutes, 15.0, label)
	assert_eq(rules.wait_long_minutes, 30.0, label)
	assert_eq(rules.points(&"comfort_level"), 1, label)
	assert_eq(rules.points(&"private_bath"), 1, label)
	assert_eq(rules.points(&"wait_medium"), -1, label)
	assert_eq(rules.points(&"wait_long"), -2, label)
	assert_eq(rules.points(&"bath_queue"), -1, label)
	assert_eq(rules.points(&"bath_far"), -1, label)
	assert_eq(rules.points(&"bath_desperate"), -3, label)
	assert_eq(rules.points(&"room_lost"), -2, label)
	assert_eq(rules.left_no_room_score, 1, label)
	assert_eq(rules.left_no_bath_max_score, 3, label)
	assert_eq(rules.reputation_window, 20, label)
	assert_eq(rules.initial_reputation, 5.0, label)
	assert_eq(rules.arrival_points, [Vector2(0, 3.0), Vector2(5, 1.0), Vector2(10, 0.6)] as Array[Vector2], label)
	assert_eq(rules.complaint_max_score, 4, label)
	assert_eq(rules.complaint_discount_percent, 50, label)


func test_defaults_match_the_data_file() -> void:
	var loaded: GuestRules = GuestRules.load_file(GuestRules.DEFAULT_PATH, false)
	assert_eq(loaded.warnings, [] as Array[String])
	_assert_defaults(loaded, "archivo")
	_assert_defaults(GuestRules.new(), "código")


func test_bad_values_fall_back_with_a_warning() -> void:
	var rules: GuestRules = GuestRules.parse('{"toilet_minutes": -3, "base_score": "x", "motives": {"bath_far": "y"}, "arrival_factor": {"a": 1}}')
	assert_eq(rules.warnings.size(), 4, str(rules.warnings))
	_assert_defaults(rules, "mal formados")

	var broken: GuestRules = GuestRules.parse("{ no es json")
	assert_eq(broken.warnings.size(), 1)
	_assert_defaults(broken, "JSON inválido")

	var swapped: GuestRules = GuestRules.parse('{"urge_interval_min": 200, "urge_interval_max": 100}')
	assert_eq(swapped.warnings.size(), 1, str(swapped.warnings))
	assert_eq(swapped.urge_interval_min, 120.0)
	assert_eq(swapped.urge_interval_max, 180.0)


func test_disabled_turns_every_effect_off() -> void:
	var rules: GuestRules = GuestRules.disabled()
	assert_false(rules.needs_enabled)
	assert_false(rules.reputation_affects_arrivals)
	assert_false(rules.complaints_enabled)
	assert_eq(rules.base_score, 7, "las cifras de la nota siguen")
	assert_eq(rules.points(&"bath_desperate"), -3)


func test_arrival_factor_interpolates() -> void:
	var rules := GuestRules.new()
	assert_near(rules.arrival_factor_for(5.0), 1.0)
	assert_near(rules.arrival_factor_for(10.0), 0.6)
	assert_near(rules.arrival_factor_for(0.0), 3.0)
	assert_near(rules.arrival_factor_for(2.5), 2.0)
	assert_near(rules.arrival_factor_for(7.5), 0.8)
	assert_near(rules.arrival_factor_for(-1.0), 3.0, "por debajo, el extremo")
	assert_near(rules.arrival_factor_for(11.0), 0.6, "por encima, el extremo")


func test_room_type_reads_the_private_bath_bonus() -> void:
	var catalog: RoomTypeCatalog = RoomTypeCatalog.load_default()
	assert_eq(catalog.get_type(&"bedroom").private_bath_bonus, 15)
	assert_eq(catalog.get_type(&"bathroom").private_bath_bonus, 0)
	var errors: Array[String] = []
	RoomType.from_dict({"id": "x", "name": "X", "private_bath_bonus": -5}, errors)
	assert_eq(errors.size(), 1, str(errors))
