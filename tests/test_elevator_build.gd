extends TestCase
## Construir ascensores planta a planta: ampliar, unir, recortar y partir; reglas de colocación,
## dinero (no pasa por el inventario) y mantenimiento.

const CELL := Vector2i(5, 5) # hueco; con giro 0 el rellano es (5,6)
const LANDING := Vector2i(5, 6)


## Cuatro plantas (0..3) con suelo en un rectángulo de 10x10.
func _tower(rules: EconomyRules = null) -> GameState:
	var state := GameState.new(Vector2i(16, 16), null, rules)
	for level in range(1, 4):
		state.grid.add_level(level)
	for level in range(0, 4):
		state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), level)
	return state


func _elevator(state: GameState, level: int) -> Elevator:
	return state.grid.get_elevator_at(CELL, level)


func test_elevator_geometry() -> void:
	var type: ElevatorType = ElevatorCatalog.load_default().get_type(&"basic")
	var elevator := Elevator.new(7, type, CELL, 0, 0, 2)
	assert_eq(elevator.landing_cell(), CELL + Vector2i(0, 1))
	assert_eq(Elevator.new(7, type, CELL, 1, 0, 2).landing_cell(), CELL + Vector2i(-1, 0))
	assert_eq(Elevator.new(7, type, CELL, 2, 0, 2).landing_cell(), CELL + Vector2i(0, -1))
	assert_eq(Elevator.new(7, type, CELL, 3, 0, 2).landing_cell(), CELL + Vector2i(1, 0))
	assert_true(elevator.serves(1) and not elevator.serves(3))
	assert_eq(elevator.level_count(), 3)
	# Espera prevista (2 plantas de recorrido / 1 por minuto + 0,5 de puertas) más el viaje (2).
	assert_near(elevator.travel_estimate(0, 2), 2.0 + 0.5 + 2.0)


func test_one_floor_creates_an_elevator_of_one_level() -> void:
	var state := _tower()
	assert_true(state.build.place_elevator(&"basic", CELL, 0, 1))
	var elevator: Elevator = _elevator(state, 1)
	assert_true(elevator != null)
	assert_eq([elevator.min_level, elevator.max_level], [1, 1])
	assert_eq(state.grid.get_elevators(), [elevator] as Array[Elevator])
	assert_false(state.build.place_elevator(&"basic", CELL, 0, 1), "ya está")


func test_building_above_extends_it() -> void:
	var state := _tower()
	state.build.place_elevator(&"basic", CELL, 0, 0)
	var id: int = _elevator(state, 0).id
	var changed: Array[int] = []
	state.grid.elevator_changed.connect(func(elevator_id: int) -> void: changed.append(elevator_id))
	assert_true(state.build.place_elevator(&"basic", CELL, 0, 1))
	var elevator: Elevator = _elevator(state, 1)
	assert_eq(elevator.id, id)
	assert_eq([elevator.min_level, elevator.max_level], [0, 1])
	assert_true(_elevator(state, 0) == elevator)
	assert_true(changed.has(id))


func test_building_between_two_merges_them() -> void:
	var state := _tower()
	state.build.place_elevator(&"basic", CELL, 0, 0)
	state.build.place_elevator(&"basic", CELL, 0, 2)
	var low: int = _elevator(state, 0).id
	var high: int = _elevator(state, 2).id
	assert_true(low != high)
	state.build.place_elevator(&"basic", CELL, 0, 1)
	var elevator: Elevator = _elevator(state, 2)
	assert_eq(elevator.id, low, "conserva el id del de abajo")
	assert_eq([elevator.min_level, elevator.max_level], [0, 2])
	assert_true(state.grid.get_elevator_by_id(high) == null)
	assert_eq(state.grid.get_elevators().size(), 1)


func test_other_model_or_rotation_does_not_merge() -> void:
	var state := _tower()
	state.build.place_elevator(&"basic", CELL, 0, 0)
	state.build.place_elevator(&"fast", CELL, 0, 1)
	state.build.place_elevator(&"fast", CELL, 1, 2)
	assert_eq(state.grid.get_elevators().size(), 3)


func test_removing_an_end_shrinks_and_the_middle_splits() -> void:
	var state := _tower()
	for level in range(0, 4):
		state.build.place_elevator(&"basic", CELL, 0, level)
	var id: int = _elevator(state, 0).id
	assert_true(state.build.remove_elevator_at(CELL, 3))
	assert_eq(_elevator(state, 2).id, id)
	assert_eq([_elevator(state, 0).min_level, _elevator(state, 0).max_level], [0, 2])
	assert_true(_elevator(state, 3) == null)
	assert_true(state.build.remove_elevator_at(CELL, 1))
	assert_eq(_elevator(state, 0).id, id, "la parte de abajo conserva el id")
	assert_eq(_elevator(state, 0).max_level, 0)
	assert_true(_elevator(state, 2).id != id, "la de arriba es otro ascensor")
	assert_eq([_elevator(state, 2).min_level, _elevator(state, 2).max_level], [2, 2])
	assert_false(state.build.remove_elevator_at(CELL, 1), "ya no hay nada")


func test_shaft_is_not_walkable() -> void:
	var state := _tower()
	state.build.place_elevator(&"basic", CELL, 0, 0)
	assert_false(state.grid.is_walkable(CELL, 0))
	assert_true(state.grid.is_walkable(LANDING, 0))
	assert_true(state.grid.is_walkable(CELL, 1), "en otra planta no hay hueco")


func test_placement_problems() -> void:
	var state := _tower()
	var basic: ElevatorType = state.grid.elevator_types.get_type(&"basic")
	var fast: ElevatorType = state.grid.elevator_types.get_type(&"fast")
	assert_eq(state.build.elevator_problem(basic, CELL, 0, 0), ElevatorPlacement.Problem.NONE)
	assert_eq(state.build.elevator_problem(basic, Vector2i(40, 40), 0, 0), ElevatorPlacement.Problem.OUT_OF_BOUNDS)
	assert_eq(state.build.elevator_problem(basic, Vector2i(13, 13), 0, 0), ElevatorPlacement.Problem.NO_FLOOR)
	state.build.place_furniture(&"plant", CELL, 0, 1)
	assert_eq(state.build.elevator_problem(basic, CELL, 0, 1), ElevatorPlacement.Problem.OCCUPIED)
	state.piles.add(CELL, 2, BuildItem.Kind.FLOOR, BuildItem.Condition.USED)
	assert_eq(state.build.elevator_problem(basic, CELL, 0, 2), ElevatorPlacement.Problem.PILE)
	state.build.place_furniture(&"wardrobe", LANDING, 0, 3)
	assert_eq(state.build.elevator_problem(basic, CELL, 0, 3), ElevatorPlacement.Problem.LANDING_BLOCKED)
	state.build.place_wall(Edge.new(LANDING, Edge.Axis.X), 0) # entre el hueco y el rellano
	assert_eq(state.build.elevator_problem(basic, CELL, 0, 0), ElevatorPlacement.Problem.LANDING_BLOCKED)
	state.build.place_door(Edge.new(LANDING, Edge.Axis.X), 0)
	assert_eq(state.build.elevator_problem(basic, CELL, 0, 0), ElevatorPlacement.Problem.NONE, "una puerta vale")
	state.build.elevator_unlocked = func(stars: int) -> bool: return stars <= 0
	assert_eq(state.build.elevator_problem(fast, CELL, 0, 0), ElevatorPlacement.Problem.LOCKED)
	assert_false(state.build.place_elevator(&"fast", CELL, 0, 0))
	assert_eq(state.build.elevator_problem(basic, CELL, 0, 0), ElevatorPlacement.Problem.NONE)
	assert_false(state.build.place_elevator(&"nope", CELL, 0, 0), "modelo desconocido")


func test_each_level_costs_its_price() -> void:
	var rules := EconomyRules.new()
	rules.start_money = 5000
	var state := _tower(rules)
	var balance: int = state.ledger.balance
	assert_true(state.build.place_elevator(&"basic", CELL, 0, 0))
	assert_eq(state.ledger.balance, balance - 300)
	assert_eq(state.inventory.total_items(), 0)
	assert_true(state.build.remove_elevator_at(CELL, 0))
	assert_eq(state.ledger.balance, balance, "recién puesta se vende al 100%")
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	state.build.place_elevator(&"basic", CELL, 0, 0)
	state.build.place_elevator(&"basic", CELL, 0, 1)
	state.clock.total_minutes += 61.0
	assert_eq(state.build.quote(state.build.plan_remove_elevator(CELL, 1)).income, 255)
	assert_true(state.build.remove_elevator_at(CELL, 1))
	assert_eq(state.ledger.balance, balance - 600 + 255)
	assert_eq(state.inventory.total_items(), 0, "un ascensor nunca va al almacén")
	assert_eq(state.build.quote(state.build.plan_place_elevator(
			state.grid.elevator_types.get_type(&"fast"), CELL, 0, 1)).cost, 600)


func test_removing_floor_under_a_shaft_removes_that_level() -> void:
	var state := _tower()
	state.build.place_elevator(&"basic", CELL, 0, 2)
	state.build.place_elevator(&"basic", CELL, 0, 3)
	var plan: Array[BuildOp] = state.build.plan_remove_floor(CELL, 3)
	assert_eq(plan.size(), 2)
	assert_true(plan[0].is_elevator and plan[0].removes_elevator)
	state.build.execute(plan)
	assert_eq(_elevator(state, 2).max_level, 2)
	assert_true(_elevator(state, 3) == null)


func test_furniture_cannot_cover_a_landing() -> void:
	var state := _tower()
	state.build.place_elevator(&"basic", CELL, 0, 0)
	var wardrobe: FurnitureType = state.furniture.get_type(&"wardrobe")
	assert_eq(state.build.placement_problem(wardrobe, LANDING, 0, 0), FurniturePlacement.Problem.COVERS_SPOT)
	assert_eq(state.build.placement_problem(wardrobe, CELL, 0, 0), FurniturePlacement.Problem.OCCUPIED)
	assert_eq(state.build.placement_problem(state.furniture.get_type(&"rug"), LANDING, 0, 0),
			FurniturePlacement.Problem.NONE)


func test_daily_upkeep_counts_elevators() -> void:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	var state := _tower(rules)
	var before: int = state.economy.daily_upkeep()
	for level in range(0, 3):
		state.build.place_elevator(&"basic", CELL, 0, level)
	assert_eq(state.economy.daily_upkeep(), before + 15)


func test_problem_texts() -> void:
	var fast: ElevatorType = ElevatorCatalog.load_default().get_type(&"fast")
	assert_eq(ElevatorTexts.problem_text(ElevatorPlacement.Problem.NO_FLOOR, fast), "Hace falta suelo")
	assert_eq(ElevatorTexts.problem_text(ElevatorPlacement.Problem.OCCUPIED, fast), "Ocupado")
	assert_eq(ElevatorTexts.problem_text(ElevatorPlacement.Problem.PILE, fast), "Hay piezas en el suelo")
	assert_eq(ElevatorTexts.problem_text(ElevatorPlacement.Problem.LANDING_BLOCKED, fast), "El rellano está tapado")
	assert_eq(ElevatorTexts.problem_text(ElevatorPlacement.Problem.LOCKED, fast), "Se desbloquea con 3 estrellas")
	assert_eq(ElevatorTexts.problem_text(ElevatorPlacement.Problem.NONE, fast), "")
