extends TestCase
## Pruebas del catálogo de estrellas (data/star_levels.json): carga, descarte de lo mal formado con
## avisos, comprobación contra los demás catálogos y el catálogo desactivado.


func _parse(levels_json: String) -> StarLevels:
	return StarLevels.parse('{"star_levels": %s}' % levels_json)


func test_the_real_file_has_five_levels() -> void:
	var levels: StarLevels = StarLevels.load_default()
	assert_true(levels.enabled)
	assert_eq(levels.warnings.size(), 0, str(levels.warnings))
	assert_eq(levels.count(), 5)
	var rewards: Array[int] = []
	for level: StarLevel in levels.get_levels():
		rewards.append(level.reward)
	assert_eq(rewards, [300, 500, 1000, 1500, 2500] as Array[int])
	var first: StarLevel = levels.get_level(1)
	assert_eq(first.name, "Primeros pasos")
	assert_eq(first.goals.size(), 6)
	assert_eq(first.goals[0].kind, StarGoal.Kind.OPERATIONAL_ROOMS)
	assert_eq(first.goals[0].room_type, &"reception")
	assert_eq(first.goals[0].text, "Recepción operativa")
	assert_eq(first.goals[1].kind, StarGoal.Kind.RECEPTION_REACHABLE)
	assert_eq(first.goals[4].kind, StarGoal.Kind.STAFF_COUNT)
	assert_eq(first.goals[4].staff_type, &"receptionist")
	assert_eq(first.goals[5].kind, StarGoal.Kind.GUESTS_SERVED)
	var third: StarLevel = levels.get_level(3)
	var comfort: StarGoal = third.goals[3]
	assert_eq(comfort.kind, StarGoal.Kind.COMFORT_ROOMS)
	assert_eq(comfort.comfort_level, "Cómoda")
	assert_near(comfort.target, 1.0)
	assert_near(levels.get_level(2).goals[2].target, 5.5, "reputación de la 2.ª")
	assert_true(levels.get_level(0) == null)
	assert_true(levels.get_level(6) == null)
	levels.check_catalogs(RoomTypeCatalog.load_default(), StaffRules.load_default())
	assert_eq(levels.warnings.size(), 0, str(levels.warnings))
	assert_eq(levels.count(), 5)


func test_bad_goals_are_dropped_with_a_warning() -> void:
	var levels: StarLevels = _parse('''[{"name": "A", "reward": 10, "goals": [
		{"kind": "teleport", "target": 1},
		{"kind": "guests_served", "target": 0},
		{"kind": "operational_rooms", "target": 2},
		{"kind": "staff_count", "target": 1},
		{"kind": "comfort_rooms", "target": 1},
		{"kind": "reputation", "target": 11},
		{"kind": "guests_served", "target": 2.5},
		{"kind": "reception_reachable", "target": 2},
		{"kind": "guests_served", "target": 3}]}]''')
	assert_eq(levels.count(), 1)
	assert_eq(levels.get_level(1).goals.size(), 1)
	assert_near(levels.get_level(1).goals[0].target, 3.0)
	assert_eq(levels.warnings.size(), 8, str(levels.warnings))


func test_a_level_without_valid_goals_is_dropped() -> void:
	var levels: StarLevels = _parse('''[
		{"name": "A", "reward": 10, "goals": [{"kind": "nope", "target": 1}]},
		{"name": "B", "reward": 20, "goals": []},
		{"name": "C", "reward": 30, "goals": [{"kind": "reputation", "target": 6.5}]}]''')
	assert_eq(levels.count(), 1)
	assert_eq(levels.get_level(1).name, "C", "las siguientes suben un puesto")
	assert_eq(levels.warnings.size(), 3, str(levels.warnings))


func test_bad_reward_falls_back_to_zero() -> void:
	var levels: StarLevels = _parse('''[
		{"name": "A", "reward": -5, "goals": [{"kind": "guests_served", "target": 1}]},
		{"name": "B", "goals": [{"kind": "guests_served", "target": 2}]}]''')
	assert_eq(levels.count(), 2)
	assert_eq(levels.get_level(1).reward, 0)
	assert_eq(levels.get_level(2).reward, 0, "sin premio: 0, sin aviso")
	assert_eq(levels.warnings.size(), 1, str(levels.warnings))


func test_too_many_levels_are_dropped() -> void:
	var entry: String = '{"name": "X", "reward": 1, "goals": [{"kind": "guests_served", "target": 1}]}'
	var list: PackedStringArray = []
	for i in range(7):
		list.append(entry)
	var levels: StarLevels = _parse("[%s]" % ", ".join(list))
	assert_eq(levels.count(), StarLevels.MAX_STARS)
	assert_eq(levels.warnings.size(), 2, str(levels.warnings))


func test_check_catalogs_drops_unknown_ids() -> void:
	var levels: StarLevels = _parse('''[
		{"name": "A", "reward": 10, "goals": [
			{"kind": "operational_rooms", "room_type": "spa", "target": 1},
			{"kind": "staff_count", "staff_type": "chef", "target": 1},
			{"kind": "comfort_rooms", "comfort_level": "Palaciega", "target": 1},
			{"kind": "operational_rooms", "room_type": "bedroom", "target": 2}]},
		{"name": "B", "reward": 10, "goals": [
			{"kind": "staff_count", "staff_type": "chef", "target": 1}]}]''')
	assert_eq(levels.warnings.size(), 0)
	levels.check_catalogs(RoomTypeCatalog.load_default(), StaffRules.load_default())
	assert_eq(levels.count(), 1, "B se queda sin metas")
	assert_eq(levels.get_level(1).goals.size(), 1)
	assert_eq(levels.get_level(1).goals[0].room_type, &"bedroom")
	assert_eq(levels.warnings.size(), 5, str(levels.warnings)) # 4 metas y el nivel B


func test_disabled_has_no_levels() -> void:
	var levels: StarLevels = StarLevels.disabled()
	assert_false(levels.enabled)
	assert_eq(levels.count(), 0)
	assert_true(levels.get_level(1) == null)


func test_invalid_json_warns() -> void:
	var levels: StarLevels = StarLevels.parse("{ esto no es json")
	assert_eq(levels.count(), 0)
	assert_eq(levels.warnings.size(), 1)
	assert_true(levels.enabled)
	var missing: StarLevels = StarLevels.load_file("res://data/no_existe.json", false)
	assert_eq(missing.count(), 0)
	assert_eq(missing.warnings.size(), 1)


func test_kind_ids() -> void:
	assert_eq(StarGoal.kind_from_id("operational_rooms"), StarGoal.Kind.OPERATIONAL_ROOMS)
	assert_eq(StarGoal.kind_from_id("day_income"), StarGoal.Kind.DAY_INCOME)
	assert_eq(StarGoal.kind_from_id("comfort_rooms"), StarGoal.Kind.COMFORT_ROOMS)
	assert_eq(StarGoal.kind_from_id("x"), -1)
