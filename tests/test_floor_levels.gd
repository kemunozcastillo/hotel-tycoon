extends TestCase
## Las plantas del hotel: qué niveles existen, el apoyo (suelo arriba solo con suelo debajo, no se
## quita lo que sostiene otra cosa) y el sótano (solo bajo el césped y más caro).

const CELL := Vector2i(5, 5)


func _hotel(rules: EconomyRules = null) -> GameState:
	return GameState.new_hotel_game(rules if rules != null else EconomyRules.without_costs())


func test_new_game_has_only_level_0() -> void:
	assert_eq(GameState.new().grid.get_levels(), [0] as Array[int])


func test_hotel_game_has_basement_and_four_floors() -> void:
	assert_eq(_hotel().grid.get_levels(), [-1, 0, 1, 2, 3, 4] as Array[int])
	assert_eq(GridMap2D.MIN_HOTEL_LEVEL, -1)
	assert_eq(GridMap2D.MAX_HOTEL_LEVEL, 4)


func test_upper_floor_needs_floor_below() -> void:
	var state := _hotel()
	assert_false(state.build.place_floor(CELL, 1), "sin suelo debajo")
	assert_true(state.build.place_floor(CELL, 0))
	assert_true(state.build.place_floor(CELL, 1), "con suelo debajo")
	assert_true(state.build.place_floor(CELL, 2), "sobre la planta 1")


func test_floor_that_supports_another_cannot_be_removed() -> void:
	var state := _hotel()
	state.build.fill_rect_floor(Rect2i(Vector2i(4, 4), Vector2i(3, 3)), 0)
	state.build.place_floor(CELL, 1)
	assert_false(state.build.remove_floor(CELL, 0), "sostiene el de arriba")
	assert_eq(state.build.clear_rect_floor(Rect2i(Vector2i(4, 4), Vector2i(3, 3)), 0), 8)
	assert_true(state.grid.get_floor_type(CELL, 0) != CellTypes.FloorType.NONE)
	assert_true(state.build.remove_floor(CELL, 1))
	assert_true(state.build.remove_floor(CELL, 0), "ya no sostiene nada")


func test_basement_only_under_grass() -> void:
	var state := _hotel()
	var row: int = TerrainGenerator.sidewalk_row_of(state.grid.size)
	assert_true(state.build.place_floor(Vector2i(3, 3), -1), "bajo el césped")
	assert_false(state.build.place_floor(Vector2i(3, row), -1), "bajo la acera")
	assert_false(state.build.place_floor(Vector2i(3, row + 1), -1), "bajo la calle")
	assert_true(state.build.remove_floor(Vector2i(3, 3), -1), "quitar el del sótano siempre se puede")


func test_basement_floor_costs_more() -> void:
	var rules := EconomyRules.load_default()
	var basement: int = rules.basement_floor_price
	var excavation: int = basement - rules.floor_price
	assert_true(excavation > 0, "el suelo del sótano cuesta más")
	assert_eq(EconomyRules.without_costs().basement_floor_price, 0)
	var state := _hotel(rules)
	assert_eq(state.build.quote(state.build.plan_place_floor(Vector2i(3, 3), -1)).cost, basement)
	assert_eq(state.build.quote(state.build.plan_place_floor(Vector2i(3, 3), 0)).cost, rules.floor_price)
	state.inventory.add(BuildItem.Kind.FLOOR, BuildItem.Condition.USED, 1)
	var quote: BuildQuote = state.build.quote(state.build.plan_place_floor(Vector2i(3, 3), -1))
	assert_eq(quote.cost, excavation, "la pieza sale del inventario; la excavación se paga igual")
	assert_eq(quote.from_stock, 1)
	var balance: int = state.ledger.balance
	assert_true(state.build.place_floor(Vector2i(3, 3), -1))
	assert_eq(state.ledger.balance, balance - excavation)


func test_basement_price_is_read_from_json() -> void:
	var rules := EconomyRules.parse('{"build_prices": {"floor": 10, "basement_floor": 40}}')
	assert_eq(rules.basement_floor_price, 40)
	assert_eq(rules.warnings.size(), 0)
	var bad := EconomyRules.parse('{"build_prices": {"basement_floor": -3}}')
	assert_eq(bad.basement_floor_price, 25)
	assert_eq(bad.warnings.size(), 1)


func test_removing_support_removes_unsupported_upper_walls() -> void:
	var state := _hotel()
	state.build.place_floor(Vector2i(5, 5), 0)
	state.build.place_floor(Vector2i(5, 4), 0)
	var edge := Edge.new(Vector2i(5, 5), Edge.Axis.X) # entre (5,4) y (5,5)
	assert_true(state.build.place_wall(edge, 1), "apoyada en el suelo de abajo")
	assert_true(state.build.remove_floor(Vector2i(5, 5), 0))
	assert_true(state.grid.has_wall(edge, 1), "(5,4) aún la sostiene")
	state.build.place_floor(Vector2i(5, 5), 0)
	var plan: Array[BuildOp] = state.build.plan_clear_rect_floor(Rect2i(Vector2i(5, 4), Vector2i(1, 2)), 0)
	assert_eq(plan.size(), 3, "la pared de arriba y los dos suelos")
	assert_false(plan[0].is_floor, "la pared va antes")
	state.inventory.removal_mode = Inventory.RemovalMode.SELL
	assert_eq(state.build.quote(plan).sold, 3)
	assert_eq(state.build.execute(plan), 3)
	assert_false(state.grid.has_wall(edge, 1), "se quedó sin apoyo")


func test_walls_need_support_above_ground() -> void:
	var state := _hotel()
	assert_false(state.build.place_wall(Edge.new(Vector2i(8, 8), Edge.Axis.X), 1))
	assert_false(state.build.place_door(Edge.new(Vector2i(8, 8), Edge.Axis.Y), 2))
