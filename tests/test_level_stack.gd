extends TestCase
## La vista por plantas sin ventana: solo se ven la planta actual y, atenuada, la de debajo; los
## agentes cuelgan de su planta (los que van en la cabina no se ven y los de la escalera suben); el
## hueco de la escalera arriba, la tierra del sótano, los huecos de ascensor y el selector de planta.


func _hotel() -> GameState:
	var state := GameState.new_hotel_game(EconomyRules.without_costs())
	state.build.fill_rect_floor(Rect2i(Vector2i(2, 2), Vector2i(10, 10)), 0)
	state.build.fill_rect_floor(Rect2i(Vector2i(2, 2), Vector2i(10, 10)), 1)
	state.build.fill_rect_floor(Rect2i(Vector2i(2, 2), Vector2i(10, 10)), 2)
	return state


func _stack(state: GameState) -> LevelStack:
	var stack := LevelStack.new()
	stack.setup(state)
	return stack


func test_only_current_and_below_are_visible() -> void:
	var state := _hotel()
	var stack: LevelStack = _stack(state)
	assert_eq(stack.current_level, 0)
	stack.set_current_level(2)
	assert_eq(stack.current_level, 2)
	assert_true(stack.get_level_view(2).visible)
	assert_eq(stack.get_level_view(2).modulate, Color.WHITE)
	assert_true(stack.get_level_view(1).visible)
	assert_eq(stack.get_level_view(1).modulate, ArtStyle.current().lower_level_modulate, "la de debajo, atenuada")
	assert_false(stack.get_level_view(0).visible)
	assert_false(stack.get_level_view(3).visible, "las de encima no se ven")
	assert_false(stack.get_level_view(-1).visible)
	stack.set_current_level(0)
	assert_true(stack.get_level_view(-1).visible, "desde la baja se ve el sótano atenuado")
	assert_false(stack.get_level_view(1).visible)
	stack.set_current_level(9)
	assert_eq(stack.current_level, 0, "una planta que no existe no cambia nada")
	stack.free()


func test_walls_of_the_lower_level_are_low() -> void:
	var state := _hotel()
	var stack: LevelStack = _stack(state)
	stack.set_wall_mode(WallViewMode.Mode.UP)
	stack.set_current_level(1)
	assert_eq(stack.get_level_view(1).get_wall_mode(), WallViewMode.Mode.UP, "la actual, con el modo elegido")
	assert_eq(stack.get_level_view(0).get_wall_mode(), WallViewMode.Mode.LOW)
	stack.set_current_level(0)
	assert_eq(stack.get_level_view(0).get_wall_mode(), WallViewMode.Mode.UP)
	assert_eq(stack.get_wall_mode(), WallViewMode.Mode.UP)
	stack.free()


func test_agent_moves_to_the_root_of_its_level() -> void:
	var state := _hotel()
	var stack: LevelStack = _stack(state)
	var agent: Agent = state.agents.spawn(Vector2i(4, 4), 0)
	var view: AgentView = stack.get_agents_layer().get_view(agent.id)
	assert_true(view.get_parent() == stack.get_entities_root(0))
	state.agents.ride_to(agent.id, 2)
	assert_true(view.get_parent() == stack.get_entities_root(2), "sigue a su planta")
	stack.free()


func test_rider_is_hidden_and_climber_rises() -> void:
	var state := _hotel()
	var stack: LevelStack = _stack(state)
	var agent: Agent = state.agents.spawn(Vector2i(4, 4), 0)
	var view: AgentView = stack.get_agents_layer().get_view(agent.id)
	view.sync_with_agent()
	assert_true(view.visible)
	var feet: Vector2 = view.position
	agent.on_stairs = true
	agent.climb = 0.25
	view.sync_with_agent()
	assert_near(view.position.y, feet.y - 0.25 * IsoProjection.LEVEL_HEIGHT)
	agent.on_stairs = false
	agent.climb = 0.0
	state.agents.board(agent.id, Vector2i(4, 4))
	view.sync_with_agent()
	assert_false(view.visible, "dentro de la cabina no se ve")
	stack.free()


func test_upper_part_of_stairs_is_drawn_above() -> void:
	var state := _hotel()
	var stack: LevelStack = _stack(state)
	assert_true(state.build.place_furniture(&"stairs", Vector2i(5, 5), 0, 0))
	assert_true(stack.get_furniture_layer(0).get_piece_node(Vector2i(5, 6)) != null, "la escalera abajo")
	assert_true(stack.get_furniture_layer(1).get_piece_node(Vector2i(5, 6)) != null, "y su hueco arriba")
	stack.free()


func test_basement_dirt_only_under_grass() -> void:
	var state := _hotel()
	var stack: LevelStack = _stack(state)
	var basement: LevelView = stack.get_level_view(-1)
	var row: int = TerrainGenerator.sidewalk_row_of(state.grid.size)
	assert_true(basement.is_dirt(Vector2i(3, 3)), "bajo el césped se excava")
	assert_false(basement.is_dirt(Vector2i(3, row)), "bajo la acera no")
	assert_eq(basement.get_terrain_coords(Vector2i(3, row)), Vector2i(-1, -1))
	state.build.place_floor(Vector2i(3, 3), -1)
	assert_false(basement.is_dirt(Vector2i(3, 3)), "con suelo ya no es tierra")
	assert_eq(basement.get_terrain_coords(Vector2i(3, 3)), Vector2i(-1, -1))
	assert_false(stack.get_level_view(1).is_dirt(Vector2i(3, 3)), "arriba no hay tierra")
	stack.free()


func test_elevator_shafts_are_drawn_on_each_level() -> void:
	var state := _hotel()
	var stack: LevelStack = _stack(state)
	state.build.place_elevator(&"basic", Vector2i(8, 5), 0, 0)
	state.build.place_elevator(&"basic", Vector2i(8, 5), 0, 1)
	assert_eq(stack.get_elevator_layer(0).get_shaft_count(), 1)
	assert_eq(stack.get_elevator_layer(1).get_shaft_count(), 1)
	assert_eq(stack.get_elevator_layer(2).get_shaft_count(), 0)
	assert_true(stack.get_elevator_layer(1).get_shaft_node(Vector2i(8, 5)) != null)
	state.build.remove_elevator_at(Vector2i(8, 5), 1)
	assert_eq(stack.get_elevator_layer(1).get_shaft_count(), 0)
	stack.free()


func test_floor_bar_buttons() -> void:
	var bar := FloorBar.new()
	bar.setup([-1, 0, 1, 2] as Array[int], 0)
	assert_eq(bar.get_level_button(-1).text, "Sótano")
	assert_eq(bar.get_level_button(0).text, "Baja")
	assert_eq(bar.get_level_button(2).text, "2")
	assert_true(bar.get_level_button(0).button_pressed)
	var picked: Array[int] = []
	bar.level_selected.connect(func(level: int) -> void: picked.append(level))
	bar.get_level_button(2).pressed.emit()
	assert_eq(picked, [2] as Array[int])
	bar.set_current(1)
	assert_true(bar.get_level_button(1).button_pressed)
	assert_false(bar.get_level_button(0).button_pressed)
	bar.free()
