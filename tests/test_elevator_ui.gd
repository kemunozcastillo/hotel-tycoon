extends TestCase
## La herramienta de ascensores sin ventana: la fila de la barra (bloqueados con ★), construir y
## quitar en la planta que se ve, la vista previa con el coste o el motivo y los textos del panel.

const SHAFT := Vector2i(8, 5)


func _toolbar(unlocked: Callable = Callable()) -> Array:
	var controller := BuildController.new()
	var toolbar := BuildToolbar.new()
	toolbar.setup(controller, RoomTypeCatalog.load_default(), FurnitureCatalog.load_default(), null,
			ElevatorCatalog.load_default(), unlocked)
	return [controller, toolbar]


func _free(data: Array) -> void:
	(data[0] as BuildController).free()
	(data[1] as BuildToolbar).free()


func test_toolbar_has_an_elevator_row() -> void:
	var data: Array = _toolbar(func(type: ElevatorType) -> bool: return type.required_stars <= 0)
	var controller: BuildController = data[0]
	var toolbar: BuildToolbar = data[1]
	var basic: Button = toolbar.get_elevator_button(&"basic")
	assert_false(basic.get_parent().visible, "cerrada al empezar")
	toolbar.get_elevator_toggle().button_pressed = true
	assert_true(basic.get_parent().visible)
	assert_eq(basic.text, "Ascensor básico (300 €/planta)")
	assert_false(basic.disabled)
	var fast: Button = toolbar.get_elevator_button(&"fast")
	assert_true(fast.disabled, "bloqueado")
	assert_eq(fast.text, "Ascensor rápido ★3")
	basic.button_pressed = true
	assert_eq(controller.current_tool, BuildController.Tool.ELEVATOR)
	assert_eq(controller.selected_elevator_id, &"basic")
	assert_true(toolbar.get_elevator_toggle().button_pressed, "Ascensores sigue pulsado")
	toolbar.get_elevator_toggle().button_pressed = false
	assert_eq(controller.current_tool, BuildController.Tool.NONE)
	assert_false(basic.get_parent().visible)
	_free(data)


func test_rows_close_each_other() -> void:
	var data: Array = _toolbar()
	var toolbar: BuildToolbar = data[1]
	toolbar.get_elevator_toggle().button_pressed = true
	toolbar.get_furniture_toggle().button_pressed = true
	assert_false(toolbar.get_elevator_button(&"basic").get_parent().visible)
	assert_true(toolbar.get_furniture_button(&"bed").get_parent().visible)
	_free(data)


## Un controlador sobre un hotel de 3 plantas, con el cursor puesto a mano en `SHAFT`.
func _controller(state: GameState) -> Array:
	var cursor := CellCursor.new()
	cursor.is_hovering = true
	cursor.hover_cell = SHAFT
	var preview := FurniturePreview.new()
	var controller := BuildController.new()
	var shapes := ShapePreview.new()
	controller.setup(state, cursor, shapes, 0, preview)
	return [controller, cursor, preview, shapes]


func _click(controller: BuildController, button: MouseButton) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = button
	press.pressed = true
	controller._unhandled_input(press)
	var release := InputEventMouseButton.new()
	release.button_index = button
	release.pressed = false
	controller._unhandled_input(release)


func _tower() -> GameState:
	var state := GameState.new(Vector2i(16, 16))
	for level in range(1, 3):
		state.grid.add_level(level)
	for level in range(0, 3):
		state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), level)
	return state


func test_controller_builds_on_the_current_level() -> void:
	var state := _tower()
	var parts: Array = _controller(state)
	var controller: BuildController = parts[0]
	controller.select_elevator(&"basic")
	controller.set_level(1)
	_click(controller, MOUSE_BUTTON_LEFT)
	assert_true(state.grid.get_elevator_at(SHAFT, 1) != null, "construye en la planta que se ve")
	assert_true(state.grid.get_elevator_at(SHAFT, 0) == null)
	controller.set_level(2)
	_click(controller, MOUSE_BUTTON_LEFT)
	assert_eq(state.grid.get_elevator_at(SHAFT, 2).max_level, 2, "y amplía el de debajo")
	controller.rotate_elevator()
	assert_eq(controller.elevator_rotation, 1)
	_click(controller, MOUSE_BUTTON_RIGHT)
	assert_true(state.grid.get_elevator_at(SHAFT, 2) == null, "clic derecho quita esa planta")
	assert_true(state.grid.get_elevator_at(SHAFT, 1) != null)
	for part: Object in parts:
		(part as Node).free()


func test_preview_shows_cost_or_reason() -> void:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	var state := GameState.new(Vector2i(16, 16), null, rules)
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), 0)
	var parts: Array = _controller(state)
	var controller: BuildController = parts[0]
	var preview: FurniturePreview = parts[2]
	controller.select_elevator(&"basic")
	assert_true(preview.is_active())
	assert_true(preview.is_ok())
	var basic: ElevatorType = state.grid.elevator_types.get_type(&"basic")
	assert_eq(preview.get_text(), MoneyTexts.quote_text(state.build.quote(state.build.plan_place_elevator(basic, SHAFT, 0, 0))))
	state.build.place_furniture(&"plant", SHAFT, 0, 0)
	controller.rotate_elevator()
	assert_false(preview.is_ok())
	assert_eq(preview.get_text(), "Ocupado")
	for part: Object in parts:
		(part as Node).free()


func test_info_texts() -> void:
	var state := _tower()
	for level in range(0, 3):
		state.build.place_elevator(&"basic", SHAFT, 0, level)
	var elevator: Elevator = state.grid.get_elevator_at(SHAFT, 0)
	var waiting: Agent = state.agents.spawn(Vector2i(8, 6), 2)
	state.elevators.cabin_of(elevator.id).position = 0.0
	state.agents.set_destination(waiting.id, Vector2i(8, 6), 0)
	state.agents.tick(0.05)
	assert_eq(ElevatorTexts.describe(elevator, state.elevators),
			"Ascensor básico: planta baja a planta 2\nOcupación 0/4 · esperan 1 (planta 2)")
	var single: Elevator = Elevator.new(9, elevator.type, Vector2i(2, 2), 0, 1, 1)
	assert_eq(ElevatorTexts.describe(single, state.elevators),
			"Ascensor básico: solo la planta 1 (amplíalo a otra planta)\nOcupación 0/4")
	var service := Elevator.new(10, state.grid.elevator_types.get_type(&"service"), Vector2i(3, 3), 0, -1, 0)
	assert_true(ElevatorTexts.describe(service, state.elevators).contains("solo personal"))
	assert_eq(ElevatorTexts.button_text(elevator.type, true), "Ascensor básico (300 €/planta)")
