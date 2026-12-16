extends TestCase
## Pruebas de las reglas y los tipos de personal (data/staff_types.json).


func _entry(extra: String = "") -> String:
	return '{"id": "x", "name": "Equis", "color": "#112233", "job": "desk", "hire_cost": 10, "hourly_wage": 2, "default_hours": [8, 16], "default_days": [0, 1, 2]' + extra + '}'


func _wrap(entries: Array[String]) -> String:
	return '{"staff_required": true, "max_hours_per_day": 10, "max_hours_per_week": 48, "staff_types": [' + ", ".join(entries) + '], "names": ["A", "B", "C"]}'


func test_default_file_loads_three_types() -> void:
	var rules: StaffRules = StaffRules.load_default()
	assert_eq(rules.warnings, [] as Array[String], "sin avisos")
	assert_eq(rules.get_types().size(), 3)
	assert_eq(rules.get_types()[0].id, &"receptionist")
	assert_true(rules.has_type(&"cleaner"))
	assert_true(rules.has_type(&"handyman"))
	var receptionist: StaffType = rules.get_type(&"receptionist")
	assert_eq(receptionist.hire_cost, 50)
	assert_eq(receptionist.hourly_wage, 6)
	assert_eq(receptionist.job, Job.Kind.DESK)
	assert_eq(receptionist.default_hours, Vector2i(8, 16))
	assert_eq(receptionist.default_days, [0, 1, 2, 3, 4] as Array[int])
	assert_true(rules.staff_required)
	assert_eq(rules.max_hours_per_day, 10)
	assert_eq(rules.max_hours_per_week, 48)


func test_not_required_has_the_same_types() -> void:
	var rules: StaffRules = StaffRules.not_required()
	assert_true(rules.has_type(&"cleaner"))
	assert_false(rules.staff_required)


func test_kind_from_name() -> void:
	assert_eq(Job.kind_from_name("desk"), Job.Kind.DESK)
	assert_eq(Job.kind_from_name("clean"), Job.Kind.CLEAN)
	assert_eq(Job.kind_from_name("haul"), Job.Kind.HAUL)
	assert_eq(Job.kind_from_name("fly"), -1)


func test_valid_entry_parses() -> void:
	var rules: StaffRules = StaffRules.parse(_wrap([_entry()]))
	assert_eq(rules.warnings, [] as Array[String])
	assert_eq(rules.get_types().size(), 1)


func test_bad_entries_are_dropped_with_a_warning() -> void:
	var bad_job: String = _entry().replace('"desk"', '"fly"')
	var bad_wage: String = _entry().replace('"hourly_wage": 2', '"hourly_wage": -1')
	var bad_hours: String = _entry().replace("[8, 16]", "[16, 8]")
	var bad_days: String = _entry().replace("[0, 1, 2]", "[0, 1, 1]")
	var too_long: String = _entry().replace("[8, 16]", "[0, 12]")
	var weekly: String = _entry().replace("[0, 1, 2]", "[0, 1, 2, 3, 4, 5, 6]")
	for bad: String in [bad_job, bad_wage, bad_hours, bad_days, too_long, weekly]:
		var rules: StaffRules = StaffRules.parse(_wrap([bad]))
		assert_eq(rules.get_types().size(), 0, "descartada: " + bad)
		assert_eq(rules.warnings.size(), 1, "un aviso: " + bad)
	# Id repetido: se queda el primero.
	var dup: StaffRules = StaffRules.parse(_wrap([_entry(), _entry()]))
	assert_eq(dup.get_types().size(), 1)
	assert_eq(dup.warnings.size(), 1)


func test_invalid_json_gives_no_types_and_a_warning() -> void:
	var rules: StaffRules = StaffRules.parse("{no es json")
	assert_eq(rules.get_types().size(), 0)
	assert_eq(rules.warnings.size(), 1)
	assert_false(rules.staff_required)


func test_bad_limits_fall_back_with_a_warning() -> void:
	var rules: StaffRules = StaffRules.parse('{"max_hours_per_day": 0, "staff_types": []}')
	assert_eq(rules.max_hours_per_day, 10)
	assert_eq(rules.warnings.size(), 1)


func test_name_for_cycles_the_list() -> void:
	var rules: StaffRules = StaffRules.parse(_wrap([_entry()]))
	assert_eq(rules.name_for(1), "A")
	assert_eq(rules.name_for(3), "C")
	assert_eq(rules.name_for(4), "A")
	var empty: StaffRules = StaffRules.parse("{}")
	assert_eq(empty.name_for(7), "Empleado 7")
