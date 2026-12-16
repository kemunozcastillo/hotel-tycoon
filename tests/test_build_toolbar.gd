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
