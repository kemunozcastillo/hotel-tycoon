extends TestCase
## Pruebas de las ayudas al pasar el ratón (`HelpTexts`).


func test_tool_tips_say_how_to_use_the_mouse() -> void:
	var floor_tip: String = HelpTexts.tool_tip(BuildController.Tool.FLOOR)
	assert_true(floor_tip.begins_with("Suelo"), floor_tip)
	assert_true(floor_tip.contains("Mayús"), floor_tip)
	assert_true(HelpTexts.tool_tip(BuildController.Tool.ROOM).contains("derriba"))
	assert_true(HelpTexts.tool_tip(BuildController.Tool.AGENT).contains("Supr"))


func test_room_type_tip_lists_requirements() -> void:
	var catalog := RoomTypeCatalog.load_default()
	var furniture := FurnitureCatalog.load_default()
	var bedroom: RoomType = catalog.get_type(&"bedroom")
	var tip: String = HelpTexts.room_type_tip(bedroom, furniture)
	assert_true(tip.begins_with("Asignar tipo: Dormitorio"), tip)
	assert_true(tip.contains("%d " % bedroom.min_area) and tip.contains("celdas"), tip)
	assert_true(tip.contains("Cama"), tip)
	var storage: RoomType = catalog.get_type(&"storage")
	assert_false(HelpTexts.room_type_tip(storage, furniture).contains("Muebles"), "el almacén no pide muebles")


func test_furniture_tip_and_locked_one() -> void:
	var furniture := FurnitureCatalog.load_default()
	var bed: FurnitureType = furniture.get_type(&"bed")
	var tip: String = HelpTexts.furniture_tip(bed, true)
	assert_true(tip.contains("Cama"), tip)
	assert_true(tip.contains("1×2"), tip)
	assert_true(tip.contains("%d €" % bed.price), tip)
	assert_true(tip.contains("R: girar"), tip)
	var sofa: FurnitureType = furniture.get_type(&"sofa")
	assert_true(HelpTexts.furniture_tip(sofa, false).contains("Se desbloquea con ★★★★"))


func test_elevator_tip() -> void:
	var basic: ElevatorType = ElevatorCatalog.load_default().get_type(&"basic")
	var tip: String = HelpTexts.elevator_tip(basic, true)
	assert_true(tip.contains("%d personas" % basic.capacity), tip)
	assert_true(tip.contains("€/planta"), tip)
	assert_true(HelpTexts.elevator_tip(basic, false).contains("Se desbloquea"))


func test_undo_tip_with_and_without_history() -> void:
	var nothing := BuildCommands.UndoResult.new()
	nothing.reason = BuildCommands.REASON_NOTHING_TO_UNDO
	assert_eq(HelpTexts.undo_tip(nothing, true), "Deshacer [Ctrl+Z]: nada que deshacer")
	var preview := BuildCommands.UndoResult.new()
	preview.done = true
	preview.description = "3 suelos"
	preview.net_money = 30
	assert_eq(HelpTexts.undo_tip(preview, true), "Deshacer [Ctrl+Z]: 3 suelos (+30 €)")
	preview.net_money = -30
	assert_eq(HelpTexts.undo_tip(preview, false), "Rehacer [Ctrl+Y]: 3 suelos (-30 €)")
	var blocked := BuildCommands.UndoResult.new()
	blocked.description = "1 cama"
	blocked.reason = BuildCommands.REASON_PILE
	assert_eq(HelpTexts.undo_tip(blocked, true), "Deshacer [Ctrl+Z]: 1 cama (hay un montón en medio)")


func test_panel_tip() -> void:
	assert_eq(HelpTexts.panel_tip("Personal", "P"), "Personal [P]")
