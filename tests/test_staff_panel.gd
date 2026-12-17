extends TestCase
## Pruebas de la lógica del panel de personal y del editor de horario sin ventana (botones
## pulsados por señal y eventos de ratón entregados a la cuadrícula). Los clics reales se
## comprueban en interaction_check.gd.

const RECEPTIONIST: StringName = &"receptionist"


func _hotel() -> GameState:
	var state: GameState = HotelFixture.build(1, 1, false, null, HotelFixture.staffed_rules())
	state.clock.total_minutes = 7.0 * 60.0 # lunes 07:00, antes del turno
	state.staff.sync_clock()
	return state


func _panel(state: GameState) -> StaffPanel:
	var panel := StaffPanel.new()
	panel.setup(state.staff, state.staff_rules, state.clock)
	return panel


func _editor(state: GameState) -> ScheduleEditor:
	var editor := ScheduleEditor.new()
	editor.setup(state.staff, state.staff_rules)
	return editor


## Evento de ratón en el centro de una celda (coordenadas locales de la cuadrícula).
func _cell_center(weekday: int, hour: int) -> Vector2:
	return Vector2(ScheduleEditor.DAY_COLUMN + (hour + 0.5) * ScheduleEditor.CELL.x,
			ScheduleEditor.HEADER_HEIGHT + (weekday + 0.5) * ScheduleEditor.CELL.y)


func _press(editor: ScheduleEditor, weekday: int, hour: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = _cell_center(weekday, hour)
	editor._on_grid_input(event)


func _move(editor: ScheduleEditor, weekday: int, hour: int) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _cell_center(weekday, hour)
	editor._on_grid_input(event)


func test_today_text() -> void:
	var schedule := StaffSchedule.new()
	assert_eq(StaffPanel.today_text(schedule, 0), "hoy libre")
	schedule.set_range(0, 8, 16, true)
	assert_eq(StaffPanel.today_text(schedule, 0), "hoy 08-16")
	schedule.set_range(6, 0, 4, true)
	schedule.set_range(6, 20, 24, true)
	assert_eq(StaffPanel.today_text(schedule, 6), "hoy 00-04, 20-24")


func test_hire_button_and_member_rows() -> void:
	var state := _hotel()
	var panel := _panel(state)
	panel.set_open(true)
	assert_true(panel.get_plain_text().contains("Ahora no hay recepcionista en turno"), panel.get_plain_text())
	assert_eq(panel.get_hire_button(RECEPTIONIST).text, "Contratar (80 €, 8 €/h)")
	panel.get_hire_button(RECEPTIONIST).pressed.emit()
	assert_eq(state.staff.get_members().size(), 1)
	var member: StaffMember = state.staff.get_members()[0]
	assert_true(panel.get_fire_button(member.id) != null and panel.get_schedule_button(member.id) != null)
	var text: String = panel.get_plain_text()
	assert_true(text.contains("Ana · Recepcionista") and text.contains("40 h/sem") and text.contains("hoy 08-16"), text)
	panel.free()


func test_fire_needs_a_second_click() -> void:
	var state := _hotel()
	var panel := _panel(state)
	panel.set_open(true)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	var button: Button = panel.get_fire_button(member.id)
	button.pressed.emit()
	assert_eq(button.text, StaffPanel.CONFIRM_TEXT)
	assert_true(state.staff.get_member(member.id) != null, "el primer clic no despide")
	panel._process(StaffPanel.CONFIRM_SECONDS + 0.1)
	assert_eq(button.text, StaffPanel.FIRE_TEXT, "pasado el plazo vuelve a «Despedir»")
	button.pressed.emit()
	button.pressed.emit()
	assert_true(state.staff.get_member(member.id) == null, "el segundo clic despide")
	assert_true(panel.get_fire_button(member.id) == null, "y desaparece de la lista")
	panel.free()


func test_schedule_button_requests_the_editor() -> void:
	var state := _hotel()
	var panel := _panel(state)
	panel.set_open(true)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	var requested: Array[int] = []
	panel.schedule_requested.connect(func(id: int) -> void: requested.append(id))
	panel.get_schedule_button(member.id).pressed.emit()
	assert_eq(requested, [member.id] as Array[int])
	panel.free()


func test_drag_paints_with_the_state_of_the_first_cell() -> void:
	var state := _hotel()
	var editor := _editor(state)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	editor.open(member.id)
	assert_true(editor.is_open() and editor.get_plain_text().contains("Horario de Ana (Recepcionista)"), editor.get_plain_text())
	# Quitar el lunes entero arrastrando de 8 a 15 (la primera celda está marcada: se quita).
	_press(editor, 0, 8, true)
	_move(editor, 0, 11) # el ratón se salta horas: también se quitan
	_move(editor, 0, 15)
	_press(editor, 0, 15, false)
	assert_eq(member.schedule.hours_on(0), 0)
	# Marcar el domingo de 0 a 9 (la primera celda está libre: se marca).
	_press(editor, 6, 0, true)
	for hour: int in range(1, 10):
		_move(editor, 6, hour)
	_press(editor, 6, 9, false)
	assert_eq(member.schedule.hours_on(6), 10)
	assert_true(editor.get_plain_text().contains("Semana: 42 h de 48"), editor.get_plain_text())
	editor.free()


func test_rejected_click_keeps_the_schedule() -> void:
	var state := _hotel()
	var editor := _editor(state)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	var reasons: Array[String] = []
	state.staff.schedule_rejected.connect(func(_id: int, reason: String) -> void: reasons.append(reason))
	editor.open(member.id)
	_press(editor, 0, 16, true) # el lunes pasaría de 8 a 9 h: se acepta
	_press(editor, 0, 16, false)
	_press(editor, 0, 17, true) # 10 h: se acepta
	_press(editor, 0, 17, false)
	_press(editor, 0, 18, true) # 11 h: se rechaza
	_press(editor, 0, 18, false)
	assert_eq(member.schedule.hours_on(0), 10)
	assert_eq(reasons, ["El lunes pasaría de 10 h"] as Array[String])
	editor.free()


func test_copy_day_and_close_on_fire() -> void:
	var state := _hotel()
	var editor := _editor(state)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	member.schedule = StaffSchedule.new()
	editor.open(member.id)
	_press(editor, 2, 9, true) # el miércoles queda elegido
	_press(editor, 2, 9, false)
	assert_eq(editor.get_selected_day(), 2)
	editor.get_copy_button().pressed.emit()
	for weekday: int in range(StaffSchedule.DAYS):
		assert_true(member.schedule.is_on(weekday, 9) and member.schedule.hours_on(weekday) == 1, "día %d" % weekday)
	state.staff.fire(member.id)
	assert_false(editor.is_open(), "al despedirlo se cierra su horario")
	editor.free()


func test_member_list_scrolls_within_viewport() -> void:
	var state := _hotel()
	var panel := _panel(state)
	for i in range(8):
		state.staff.hire(RECEPTIONIST)
	panel.set_open(true)
	var scroll: ScrollContainer = panel.get_scroll()
	var viewport_height: float = 480.0 # más baja que 720 para que 8 empleados también desborden en las fuentes de la prueba
	var top: float = StaffPanel.TOP_OFFSET
	panel.update_layout(viewport_height, top)
	var full_height: float = panel._members_box.get_combined_minimum_size().y
	assert_true(full_height > viewport_height - top, "con 8 empleados la lista no cabe entera")
	assert_true(scroll.custom_minimum_size.y < full_height, "la lista se acota y se desplaza")
	assert_true(top + panel.get_combined_minimum_size().y <= viewport_height, "el panel cabe en la pantalla")
	var first: StaffMember = state.staff.get_members()[0]
	assert_true(panel.get_fire_button(first.id) != null and scroll.is_ancestor_of(panel.get_fire_button(first.id)), "los botones siguen accesibles dentro del scroll")
	panel.free()


func test_max_list_height_never_below_minimum() -> void:
	assert_eq(StaffPanel.max_list_height(100.0, 90.0, 300.0), StaffPanel.MIN_LIST_HEIGHT)
	assert_true(StaffPanel.max_list_height(720.0, 124.0, 200.0) > StaffPanel.MIN_LIST_HEIGHT)


func test_top_follows_update_layout() -> void:
	var state := _hotel()
	var panel := _panel(state)
	var tops: Array[float] = []
	panel.top_changed.connect(func(top: float) -> void: tops.append(top))
	panel.update_layout(720.0, 150.0)
	assert_eq(panel.get_top(), 150.0)
	assert_eq(panel.offset_top, 150.0)
	assert_eq(tops, [150.0] as Array[float])
	panel.free()


## Tras fallar al contratar por falta de dinero, el panel dice cuánto falta y cómo conseguirlo, y lo
## quita en cuanto llega el dinero, se contrata o se cierra el panel.
func test_a_failed_hire_suggests_how_to_get_money() -> void:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	var state: GameState = HotelFixture.build(1, 1, false, rules, HotelFixture.staffed_rules())
	state.ledger.balance = 10
	var panel := StaffPanel.new()
	panel.setup(state.staff, state.staff_rules, state.clock, state.inventory, state.piles)
	panel.set_open(true)
	assert_false(panel.get_plain_text().contains("No llega el dinero"), "antes de intentarlo no dice nada")
	panel.get_hire_button(RECEPTIONIST).pressed.emit()
	panel._process(0.0)
	assert_true(panel.get_plain_text().contains("No llega el dinero (faltan 70 €). Espera a cobrar las estancias"),
			panel.get_plain_text())
	state.piles.add(Vector2i(4, 12), 0, BuildItem.Kind.FLOOR, BuildItem.Condition.NEW, 1)
	panel._process(0.0)
	assert_true(panel.get_plain_text().contains("Vende piezas del inventario o montones (I)"), panel.get_plain_text())
	state.ledger.balance = 30
	panel._process(0.0)
	assert_true(panel.get_plain_text().contains("faltan 50 €"), "sigue la cuenta: " + panel.get_plain_text())
	state.ledger.balance = 1000
	panel._process(0.0)
	assert_false(panel.get_plain_text().contains("No llega el dinero"), "con dinero desaparece")
	state.ledger.balance = 10
	panel.get_hire_button(RECEPTIONIST).pressed.emit()
	panel.set_open(false)
	panel.set_open(true)
	panel._process(0.0)
	assert_false(panel.get_plain_text().contains("No llega el dinero"), "al cerrar el panel se olvida")
	panel.get_hire_button(RECEPTIONIST).pressed.emit()
	state.ledger.balance = 1000
	panel.get_hire_button(&"cleaner").pressed.emit()
	panel._process(0.0)
	assert_false(panel.get_plain_text().contains("No llega el dinero"), "al contratar se olvida")
	panel.free()
