extends TestCase
## Pruebas del progreso por estrellas (StarProgress): lo que mide cada tipo de meta, el tachado que
## se queda, una estrella por llamada con su premio y sus señales, el reconocimiento sin premios y el
## catálogo desactivado (neutro).


func _levels(levels_json: String) -> StarLevels:
	var levels := StarLevels.parse('{"star_levels": %s}' % levels_json)
	assert_eq(levels.warnings.size(), 0, str(levels.warnings))
	return levels


## Dos estrellas triviales (un huésped atendido) con premios de 100 y 200 €.
func _two_trivial_levels() -> StarLevels:
	return _levels('''[
		{"name": "A", "reward": 100, "goals": [{"kind": "guests_served", "target": 1}]},
		{"name": "B", "reward": 200, "goals": [{"kind": "guests_served", "target": 1}]}]''')


func _goal(data: Dictionary) -> StarGoal:
	var errors: Array[String] = []
	var goal: StarGoal = StarGoal.from_dict(data, errors)
	assert_eq(errors.size(), 0, str(errors))
	return goal


## Un progreso con el catálogo real sobre las piezas de un estado ya hecho (para medir metas).
func _progress_for(state: GameState, levels: StarLevels = null) -> StarProgress:
	return StarProgress.new(levels if levels != null else StarLevels.load_default(), state.rooms,
			state.guests, state.staff, state.reputation, state.ledger, state.clock, state.grid,
			state.guest_rules)


func _review(score: int) -> GuestReview.Result:
	var result := GuestReview.Result.new()
	result.score = score
	return result


func test_disabled_is_neutral() -> void:
	var state := GameState.new()
	assert_false(state.stars.enabled)
	assert_true(state.stars.is_unlocked(5))
	assert_eq(state.stars.get_stars(), 0)
	assert_eq(state.stars.max_stars(), 0)
	assert_true(state.stars.next_level() == null)
	assert_true(state.build.stars_provider.is_null())
	state.guests.total_left_happy = 50
	state.stars.update()
	state.tick(1.0)
	assert_eq(state.stars.get_stars(), 0)
	assert_eq(state.ledger.get_day_total(state.clock.get_day(), Ledger.Category.AWARD), 0)


func test_new_hotel_game_starts_without_stars() -> void:
	var state := GameState.new_hotel_game()
	assert_true(state.stars.enabled)
	assert_eq(state.stars.get_stars(), 0)
	assert_eq(state.stars.max_stars(), 5)
	assert_true(state.stars.is_unlocked(0))
	assert_false(state.stars.is_unlocked(2))
	assert_eq(state.stars.next_level().name, "Primeros pasos")
	var sofa: FurnitureType = state.furniture.get_type(&"sofa")
	assert_eq(state.build.placement_problem(sofa, Vector2i(5, 5), 0, 0), FurniturePlacement.Problem.LOCKED)
	state.stars.debug_set_stars(4)
	assert_true(state.stars.is_unlocked(4))
	assert_true(state.build.placement_problem(sofa, Vector2i(5, 5), 0, 0) != FurniturePlacement.Problem.LOCKED)


## Los modelos de ascensor se desbloquean con las mismas estrellas que los muebles; sin progreso
## por estrellas, todos están disponibles.
func test_elevators_unlock_with_stars() -> void:
	var neutral := GameState.new()
	assert_true(neutral.build.elevator_unlocked.is_null())
	var state := GameState.new_hotel_game()
	var basic: ElevatorType = state.grid.elevator_types.get_type(&"basic")
	var fast: ElevatorType = state.grid.elevator_types.get_type(&"fast")
	assert_true(state.build.is_elevator_unlocked(basic))
	assert_false(state.build.is_elevator_unlocked(fast))
	state.stars.debug_set_stars(fast.required_stars)
	assert_true(state.build.is_elevator_unlocked(fast))


func test_measures_operational_rooms() -> void:
	var state: GameState = HotelFixture.build(2)
	var progress: StarProgress = _progress_for(state)
	assert_near(progress.goal_value(_goal({"kind": "operational_rooms", "room_type": "bedroom", "target": 1})), 2.0)
	assert_near(progress.goal_value(_goal({"kind": "operational_rooms", "room_type": "reception", "target": 1})), 1.0)
	assert_near(progress.goal_value(_goal({"kind": "operational_rooms", "room_type": "bathroom", "target": 1})), 0.0)
	# Sin cama, el dormitorio deja de ser operativo.
	var bed: PlacedFurniture = state.grid.get_furniture_at(Vector2i(5, 9), 0)
	assert_true(state.build.remove_furniture(bed.id))
	state.rooms.refresh()
	assert_near(progress.goal_value(_goal({"kind": "operational_rooms", "room_type": "bedroom", "target": 1})), 1.0)


## Las habitaciones cuentan en cualquier planta, no solo en la baja.
func test_measures_operational_rooms_on_every_floor() -> void:
	var state := GameState.new()
	state.grid.add_level(1)
	var rect := Rect2i(2, 2, 2, 2)
	state.build.fill_rect_floor(rect, 0)
	state.build.build_room(rect, 1)
	assert_true(state.build.place_door(Edge.between(Vector2i(2, 2), Vector2i(1, 2)), 1))
	state.rooms.refresh()
	var room: Room = state.rooms.get_room_at(Vector2i(2, 2), 1)
	assert_true(room != null)
	assert_true(state.rooms.set_room_type(room.id, &"storage"))
	assert_true(state.rooms.get_status(room).is_operational())
	var goal: StarGoal = _goal({"kind": "operational_rooms", "room_type": "storage", "target": 1})
	assert_near(_progress_for(state).goal_value(goal), 1.0)


func test_measures_reception_reachable() -> void:
	var goal: StarGoal = _goal({"kind": "reception_reachable", "target": 1})
	assert_near(_progress_for(HotelFixture.build(1)).goal_value(goal), 1.0)
	assert_near(_progress_for(GameState.new()).goal_value(goal), 0.0)


func test_measures_staff_count() -> void:
	var state: GameState = HotelFixture.build(1, 1, false, null, HotelFixture.staffed_rules())
	var progress: StarProgress = _progress_for(state)
	var receptionists: StarGoal = _goal({"kind": "staff_count", "staff_type": "receptionist", "target": 1})
	var cleaners: StarGoal = _goal({"kind": "staff_count", "staff_type": "cleaner", "target": 1})
	assert_near(progress.goal_value(receptionists), 0.0)
	assert_true(state.staff.hire(&"receptionist") != null)
	assert_true(state.staff.hire(&"receptionist") != null)
	assert_near(progress.goal_value(receptionists), 2.0, "en turno o no")
	assert_near(progress.goal_value(cleaners), 0.0)


func test_measures_guests_served() -> void:
	var state: GameState = HotelFixture.build(1)
	state.guests.total_left_happy = 3
	assert_near(_progress_for(state).goal_value(_goal({"kind": "guests_served", "target": 1})), 3.0)


func test_measures_reputation() -> void:
	var state: GameState = HotelFixture.build(1, 1, false, null, null, GuestRules.load_default())
	var progress: StarProgress = _progress_for(state)
	var goal: StarGoal = _goal({"kind": "reputation", "target": 6})
	assert_near(progress.goal_value(goal), 5.0, "la inicial")
	for i in range(state.reputation.window_size()):
		state.reputation.add(i + 1, _review(9))
	assert_near(progress.goal_value(goal), 9.0)


func test_measures_comfort_rooms() -> void:
	var state: GameState = HotelFixture.build(2)
	var progress: StarProgress = _progress_for(state)
	var cozy: StarGoal = _goal({"kind": "comfort_rooms", "comfort_level": "Cómoda", "target": 1})
	var luxury: StarGoal = _goal({"kind": "comfort_rooms", "comfort_level": "Lujosa", "target": 1})
	assert_near(progress.goal_value(cozy), 0.0, "solo la cama: básica")
	state.furniture.get_type(&"bed").comfort = 6
	assert_near(progress.goal_value(cozy), 2.0)
	assert_near(progress.goal_value(luxury), 0.0)
	state.furniture.get_type(&"bed").comfort = 13
	assert_near(progress.goal_value(luxury), 2.0)
	assert_near(progress.goal_value(cozy), 2.0, "una Lujosa cuenta como Cómoda")


func test_day_income_counts_only_stays() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state)
	state.ledger.record(Ledger.Category.SALE, 1000, "venta")
	state.ledger.record(Ledger.Category.STAY_DEPOSIT, 100, "anticipo")
	state.ledger.record(Ledger.Category.STAY_FINAL, 150, "liquidación")
	state.ledger.record(Ledger.Category.DEPOSIT_REFUND, -50, "devolución")
	progress.update()
	assert_eq(progress.best_day_income(), 250, "sin ventas y sin restar devoluciones")
	assert_near(progress.goal_value(_goal({"kind": "day_income", "target": 400})), 250.0)


func test_day_income_counts_a_payment_on_a_day_that_just_ended() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state)
	var day: int = state.clock.get_day()
	state.ledger.record(Ledger.Category.STAY_FINAL, 300, "liquidación")
	state.clock.total_minutes += 1440.0 # el cobro queda en el día que termina
	state.ledger.record(Ledger.Category.STAY_DEPOSIT, 80, "anticipo")
	progress.update()
	assert_eq(state.clock.get_day(), day + 1)
	assert_eq(progress.best_day_income(), 300)


func test_best_day_income_does_not_go_down() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state)
	state.ledger.record(Ledger.Category.STAY_FINAL, 300, "liquidación")
	progress.update()
	state.clock.total_minutes += 1440.0
	state.ledger.record(Ledger.Category.STAY_FINAL, 50, "liquidación")
	progress.update()
	assert_eq(progress.best_day_income(), 300)


func test_a_goal_stays_done_when_the_value_drops() -> void:
	var state: GameState = HotelFixture.build(1, 1, false, null, null, GuestRules.load_default())
	var progress: StarProgress = _progress_for(state, _levels('''[{"name": "A", "reward": 0, "goals": [
		{"kind": "reputation", "target": 6}, {"kind": "guests_served", "target": 5}]}]'''))
	for i in range(20):
		state.reputation.add(i + 1, _review(10))
	progress.update()
	assert_true(progress.is_goal_done(0))
	assert_false(progress.is_goal_done(1))
	for i in range(20):
		state.reputation.add(100 + i, _review(0))
	progress.update()
	assert_true(progress.is_goal_done(0), "una mala racha no quita lo conseguido")
	assert_eq(progress.get_stars(), 0)


func test_completing_a_level_earns_one_star_per_tick_and_pays() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state, _two_trivial_levels())
	var events: Array[String] = []
	progress.goal_completed.connect(func(star: int, goal_index: int) -> void: events.append("meta %d.%d" % [star, goal_index]))
	progress.star_earned.connect(func(stars: int) -> void: events.append("estrella %d" % stars))
	var start: int = state.ledger.balance
	progress.update()
	assert_eq(progress.get_stars(), 0, "sin huéspedes atendidos no hay nada")
	state.guests.total_left_happy = 1
	progress.update()
	assert_eq(progress.get_stars(), 1, "una sola estrella por llamada")
	assert_eq(state.ledger.balance, start + 100)
	assert_eq(state.ledger.get_day_total(state.clock.get_day(), Ledger.Category.AWARD), 100)
	assert_eq(state.ledger.get_recent(1)[0]["note"], "Premio: 1 estrella(s)")
	assert_false(progress.is_goal_done(0), "las marcas se limpian para la siguiente")
	progress.update()
	assert_eq(progress.get_stars(), 2)
	assert_eq(state.ledger.balance, start + 300)
	assert_eq(events, ["meta 1.0", "estrella 1", "meta 2.0", "estrella 2"] as Array[String])
	assert_true(progress.is_complete())


func test_zero_reward_records_nothing() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state, _levels('''[
		{"name": "A", "reward": 0, "goals": [{"kind": "guests_served", "target": 1}]}]'''))
	state.guests.total_left_happy = 1
	progress.update()
	assert_eq(progress.get_stars(), 1)
	assert_eq(state.ledger.get_recent(10).size(), 0)


func test_recognize_existing_cascades_without_rewards_or_signals() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state, _two_trivial_levels())
	var events: Array[int] = []
	progress.goal_completed.connect(func(_star: int, _goal_index: int) -> void: events.append(0))
	progress.star_earned.connect(func(_stars: int) -> void: events.append(1))
	assert_eq(progress.recognize_existing(), 0)
	state.guests.total_left_happy = 1
	var start: int = state.ledger.balance
	assert_eq(progress.recognize_existing(), 2)
	assert_eq(progress.get_stars(), 2)
	assert_eq(state.ledger.balance, start, "sin premios")
	assert_eq(events.size(), 0, "sin señales")


func test_recognize_existing_keeps_the_done_goals_of_the_next_star() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state, _levels('''[
		{"name": "A", "reward": 10, "goals": [{"kind": "guests_served", "target": 1}]},
		{"name": "B", "reward": 10, "goals": [{"kind": "guests_served", "target": 1}, {"kind": "guests_served", "target": 9}]}]'''))
	state.guests.total_left_happy = 1
	assert_eq(progress.recognize_existing(), 1)
	assert_true(progress.is_goal_done(0))
	assert_false(progress.is_goal_done(1))


func test_complete_progress_stops() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state, _two_trivial_levels())
	progress.debug_set_stars(2)
	assert_true(progress.is_complete())
	assert_true(progress.next_level() == null)
	assert_false(progress.is_goal_done(0))
	state.guests.total_left_happy = 5
	var start: int = state.ledger.balance
	progress.update()
	assert_eq(progress.get_stars(), 2)
	assert_eq(state.ledger.balance, start)


func test_debug_complete_goals_earns_the_next_star_on_update() -> void:
	var state: GameState = HotelFixture.build(1)
	var progress: StarProgress = _progress_for(state, _two_trivial_levels())
	progress.debug_complete_goals()
	assert_true(progress.is_goal_done(0))
	progress.update()
	assert_eq(progress.get_stars(), 1)


func test_game_state_tick_updates_the_progress() -> void:
	var state := GameState.new(HotelFixture.MAP_SIZE, null, null, null, null, null, null, _two_trivial_levels())
	assert_true(state.stars.enabled)
	assert_false(state.build.stars_provider.is_null())
	state.guests.total_left_happy = 1
	state.tick(0.0)
	assert_eq(state.stars.get_stars(), 1)
	assert_eq(state.build.stars_provider.call(), 1)


func test_game_state_checks_the_catalogs() -> void:
	var levels: StarLevels = _levels('''[
		{"name": "A", "reward": 10, "goals": [{"kind": "staff_count", "staff_type": "chef", "target": 1}]}]''')
	var state := GameState.new(HotelFixture.MAP_SIZE, null, null, null, null, null, null, levels)
	assert_eq(state.stars.max_stars(), 0)
	assert_eq(levels.warnings.size(), 2)


func test_a_shorter_catalog_does_not_lock_furniture_forever() -> void:
	var state := GameState.new(HotelFixture.MAP_SIZE, null, null, null, null, null, null, _levels('''[
		{"name": "A", "reward": 0, "goals": [{"kind": "guests_served", "target": 1}]}]'''))
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, HotelFixture.MAP_SIZE), 0)
	var sofa: FurnitureType = state.furniture.get_type(&"sofa")
	assert_false(state.stars.is_unlocked(4), "sin la única estrella, bloqueado")
	assert_eq(state.build.placement_problem(sofa, Vector2i(5, 5), 0, 0), FurniturePlacement.Problem.LOCKED)
	state.guests.total_left_happy = 1
	state.tick(0.0)
	assert_true(state.stars.is_complete())
	assert_true(state.stars.is_unlocked(4), "con todas las estrellas del catálogo, todo desbloqueado")
	assert_eq(state.build.placement_problem(sofa, Vector2i(5, 5), 0, 0), FurniturePlacement.Problem.NONE)
	var empty := GameState.new(HotelFixture.MAP_SIZE, null, null, null, null, null, null, StarLevels.parse("{ roto"))
	assert_true(empty.stars.is_unlocked(5), "un catálogo vacío no bloquea nada")
