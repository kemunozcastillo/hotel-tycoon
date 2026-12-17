extends TestCase
## Pruebas de la fila de muebles de la barra: los botones se accionan con `button_pressed`, que pasa
## por el ButtonGroup igual que un clic (sin ventana).

const FURNITURE_TOOL := BuildController.Tool.FURNITURE


func _toolbar() -> Array:
	var controller := BuildController.new()
	var toolbar := BuildToolbar.new()
	toolbar.setup(controller, RoomTypeCatalog.load_default(), FurnitureCatalog.load_default())
	return [controller, toolbar]


func _row_visible(toolbar: BuildToolbar) -> bool:
	return toolbar.get_furniture_button(&"bed").get_parent().visible


func _free(data: Array) -> void:
	(data[0] as BuildController).free()
	(data[1] as BuildToolbar).free()


func test_toggle_opens_row_without_piece() -> void:
	var data: Array = _toolbar()
	var controller: BuildController = data[0]
	var toolbar: BuildToolbar = data[1]
	assert_false(_row_visible(toolbar), "cerrada al empezar")
	toolbar.get_furniture_toggle().button_pressed = true
	assert_true(_row_visible(toolbar))
	assert_eq(controller.current_tool, BuildController.Tool.NONE, "sin mueble elegido")
	_free(data)


func test_toggle_again_closes_row_with_piece_chosen() -> void:
	var data: Array = _toolbar()
	var controller: BuildController = data[0]
	var toolbar: BuildToolbar = data[1]
	toolbar.get_furniture_toggle().button_pressed = true
	toolbar.get_furniture_button(&"bed").button_pressed = true
	assert_eq(controller.current_tool, FURNITURE_TOOL)
	assert_eq(controller.selected_furniture_id, &"bed")
	assert_true(toolbar.get_furniture_toggle().button_pressed, "Muebles sigue pulsado")
	toolbar.get_furniture_toggle().button_pressed = false
	assert_eq(controller.current_tool, BuildController.Tool.NONE)
	assert_false(_row_visible(toolbar))
	assert_false(toolbar.get_furniture_toggle().button_pressed)
	assert_false(toolbar.get_furniture_button(&"bed").button_pressed)
	_free(data)


func test_pressing_selected_piece_again_deselects_but_keeps_row() -> void:
	var data: Array = _toolbar()
	var controller: BuildController = data[0]
	var toolbar: BuildToolbar = data[1]
	toolbar.get_furniture_toggle().button_pressed = true
	toolbar.get_furniture_button(&"bed").button_pressed = true
	toolbar.get_furniture_button(&"bed").button_pressed = false
	assert_eq(controller.current_tool, BuildController.Tool.NONE)
	assert_true(_row_visible(toolbar))
	assert_true(toolbar.get_furniture_toggle().button_pressed)
	_free(data)


func test_esc_closes_row() -> void:
	var data: Array = _toolbar()
	var controller: BuildController = data[0]
	var toolbar: BuildToolbar = data[1]
	toolbar.get_furniture_toggle().button_pressed = true
	toolbar.get_furniture_button(&"bed").button_pressed = true
	controller.set_tool(BuildController.Tool.NONE)
	assert_false(_row_visible(toolbar))
	assert_false(toolbar.get_furniture_toggle().button_pressed)
	_free(data)


func test_other_tool_closes_row_and_reopening_has_no_piece() -> void:
	var data: Array = _toolbar()
	var controller: BuildController = data[0]
	var toolbar: BuildToolbar = data[1]
	toolbar.get_furniture_toggle().button_pressed = true
	toolbar.get_furniture_button(&"bed").button_pressed = true
	toolbar.get_tool_button(BuildController.Tool.FLOOR).button_pressed = true
	assert_eq(controller.current_tool, BuildController.Tool.FLOOR)
	assert_false(_row_visible(toolbar))
	assert_false(toolbar.get_furniture_toggle().button_pressed)
	toolbar.get_furniture_toggle().button_pressed = true
	assert_true(_row_visible(toolbar))
	assert_eq(controller.current_tool, BuildController.Tool.NONE, "no se reelige el mueble anterior")
	_free(data)


func _star_toolbar(state: GameState) -> Array:
	var controller := BuildController.new()
	var toolbar := BuildToolbar.new()
	toolbar.setup(controller, state.room_types, state.furniture, state.stars)
	return [controller, toolbar]


func test_locked_furniture_buttons_are_disabled() -> void:
	var state := GameState.new_hotel_game()
	var data: Array = _star_toolbar(state)
	var toolbar: BuildToolbar = data[1]
	var sofa: Button = toolbar.get_furniture_button(&"sofa")
	assert_true(sofa.disabled)
	assert_eq(sofa.text, "Sofá ★★★★")
	assert_eq(sofa.tooltip_text, "Se desbloquea con 4 estrellas")
	var bed: Button = toolbar.get_furniture_button(&"bed")
	assert_false(bed.disabled)
	assert_eq(bed.text, FurnitureTexts.button_text(state.furniture.get_type(&"bed")))
	_free(data)


func test_buttons_unlock_when_a_star_is_earned() -> void:
	var state := GameState.new_hotel_game()
	var data: Array = _star_toolbar(state)
	var toolbar: BuildToolbar = data[1]
	state.stars.debug_set_stars(3)
	state.stars.debug_complete_goals()
	state.stars.update()
	assert_eq(state.stars.get_stars(), 4)
	var sofa: Button = toolbar.get_furniture_button(&"sofa")
	assert_false(sofa.disabled, "con 4 estrellas el sofá se puede elegir")
	assert_eq(sofa.text, FurnitureTexts.button_text(state.furniture.get_type(&"sofa")))
	_free(data)


func test_without_stars_nothing_is_locked_in_the_toolbar() -> void:
	var data: Array = _toolbar()
	assert_false((data[1] as BuildToolbar).get_furniture_button(&"sofa").disabled)
	_free(data)


func test_victory_panel_pauses_and_restores_the_clock() -> void:
	var state := GameState.new_hotel_game()
	state.clock.set_speed(GameClock.Speed.X2)
	state.guests.total_left_happy = 12
	var panel := VictoryPanel.new()
	panel.setup(state)
	assert_false(panel.is_open())
	panel.open()
	assert_true(panel.is_open())
	assert_true(state.clock.is_paused(), "el reloj se para mientras se ve")
	assert_true(panel.get_plain_text().contains("¡Hotel de 5 estrellas!"), panel.get_plain_text())
	assert_true(panel.get_plain_text().contains("Huéspedes atendidos: 12"), panel.get_plain_text())
	panel.get_continue_button().pressed.emit()
	assert_false(panel.is_open())
	assert_eq(state.clock.speed, GameClock.Speed.X2, "vuelve a la velocidad de antes")
	state.clock.set_speed(GameClock.Speed.PAUSED)
	panel.open()
	panel.get_continue_button().pressed.emit()
	assert_true(state.clock.is_paused(), "si ya estaba en pausa, sigue")
	panel.free()
