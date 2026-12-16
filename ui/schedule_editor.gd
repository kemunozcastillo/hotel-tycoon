class_name ScheduleEditor
extends PanelContainer
## Editor del horario semanal de un empleado: una cuadrícula de 7 filas (Lun-Dom) por 24 columnas
## (horas). Un clic o un arrastre marca o desmarca horas: el estado nuevo lo fija la primera celda
## del arrastre y cada celda llama a `StaffRegistry.set_hours(id, día, h, h + 1, estado)`. Si un
## cambio supera los límites lo rechaza la simulación (main.gd muestra el motivo en un aviso).
## Muestra las horas de cada día y de la semana frente a los máximos, y un botón para copiar el día
## elegido (el último en el que se hizo clic) a todos. Atrapa el ratón para no construir por debajo.

const CELL: Vector2 = Vector2(20, 20)
const DAY_COLUMN: float = 44.0
const TOTAL_COLUMN: float = 46.0
const HEADER_HEIGHT: float = 16.0
const MARGIN: float = 8.0
const REFRESH_SECONDS: float = 0.5
const NO_CELL: Vector2i = Vector2i(-1, -1)
const OFF_COLOR: Color = Color(0.2, 0.22, 0.26)
const GRID_LINE_COLOR: Color = Color(0.07, 0.08, 0.10)
const NOW_COLOR: Color = Color(1.0, 0.92, 0.4)
const TEXT_COLOR: Color = Color(1, 1, 1, 0.75)
const SELECTED_DAY_COLOR: Color = Color(1.0, 0.92, 0.4)
const SMALL_FONT_SIZE: int = 11

var _staff: StaffRegistry
var _rules: StaffRules
var _staff_id: int = 0
var _title: Label
var _grid: Control
var _summary: Label
var _copy_button: Button
var _close_button: Button
## Día al que se refiere «Copiar este día a todos».
var _selected_day: int = 0
var _dragging: bool = false
var _drag_on: bool = false
var _last_cell: Vector2i = NO_CELL
var _since_refresh: float = 0.0


## Alinea el borde superior con el del panel de personal (que se coloca bajo la etiqueta de estado).
func set_top(top: float) -> void:
	offset_top = top


func setup(staff: StaffRegistry, rules: StaffRules) -> void:
	_staff = staff
	_rules = rules
	mouse_filter = Control.MOUSE_FILTER_STOP
	# A la izquierda del panel de personal, a su misma altura.
	anchor_left = 1.0
	anchor_right = 1.0
	offset_right = -MARGIN - StaffPanel.PANEL_WIDTH - MARGIN - MARGIN
	offset_left = offset_right
	offset_top = StaffPanel.TOP_OFFSET
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.07, 0.08, 0.10, 0.95)
	background.set_content_margin_all(12.0)
	background.set_corner_radius_all(6)
	add_theme_stylebox_override("panel", background)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	add_child(content)

	var header := HBoxContainer.new()
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_close_button = _make_button("Cerrar")
	_close_button.pressed.connect(close)
	header.add_child(_close_button)
	content.add_child(header)

	var hint := Label.new()
	hint.text = "Clic o arrastre: marcar o quitar horas"
	hint.modulate = TEXT_COLOR
	content.add_child(hint)

	_grid = Control.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_STOP
	_grid.custom_minimum_size = Vector2(DAY_COLUMN + CELL.x * StaffSchedule.HOURS + TOTAL_COLUMN,
			HEADER_HEIGHT + CELL.y * StaffSchedule.DAYS)
	_grid.draw.connect(_draw_grid)
	_grid.gui_input.connect(_on_grid_input)
	content.add_child(_grid)

	var footer := HBoxContainer.new()
	_summary = Label.new()
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_summary)
	_copy_button = _make_button("")
	_copy_button.pressed.connect(_on_copy_pressed)
	footer.add_child(_copy_button)
	content.add_child(footer)

	staff.staff_fired.connect(_on_staff_fired)
	visible = false


## Abre el editor con el horario de ese empleado (si no existe, no hace nada).
func open(staff_id: int) -> void:
	var member: StaffMember = _staff.get_member(staff_id)
	if member == null:
		return
	_staff_id = staff_id
	_dragging = false
	_selected_day = _staff.get_clock().get_weekday()
	visible = true
	_refresh()


func close() -> void:
	visible = false
	_dragging = false
	_staff_id = 0


func is_open() -> bool:
	return visible


## Id del empleado cuyo horario se edita (0 si está cerrado).
func get_staff_id() -> int:
	return _staff_id


## Rectángulo en pantalla de la celda de ese día y hora (para los clics de las pruebas).
func get_cell_rect(weekday: int, hour: int) -> Rect2:
	return Rect2(_grid.get_global_rect().position + _cell_origin(weekday, hour), CELL)


func get_copy_button() -> Button:
	return _copy_button


func get_close_button() -> Button:
	return _close_button


func get_selected_day() -> int:
	return _selected_day


## Texto de la cabecera y del resumen (para comprobaciones).
func get_plain_text() -> String:
	return "%s\n%s" % [_title.text, _summary.text]


func _process(delta: float) -> void:
	if not visible:
		return
	_since_refresh += delta
	if _since_refresh >= REFRESH_SECONDS:
		_refresh() # la hora actual (marcada en la cuadrícula) avanza sin señal


func _on_staff_fired(member: StaffMember) -> void:
	if member.id == _staff_id:
		close()


func _on_copy_pressed() -> void:
	if _staff.get_member(_staff_id) != null:
		_staff.copy_day_to_all(_staff_id, _selected_day)
		_refresh()


func _on_grid_input(event: InputEvent) -> void:
	var member: StaffMember = _staff.get_member(_staff_id)
	if member == null:
		return
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		_accept()
		if not button.pressed:
			_dragging = false
			return
		var day: int = _day_at(button.position)
		if day >= 0:
			_selected_day = day
		var cell: Vector2i = _cell_at(button.position)
		if cell != NO_CELL:
			# El estado del arrastre lo fija la primera celda: si estaba marcada, se quita.
			_dragging = true
			_drag_on = not member.schedule.is_on(cell.x, cell.y)
			_last_cell = cell
			_apply(cell)
		_refresh()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		_accept()
		var cell: Vector2i = _cell_at(motion.position)
		if cell == NO_CELL or cell == _last_cell:
			return
		if cell.x == _last_cell.x:
			# En la misma fila se rellenan también las horas que el ratón se saltó.
			var step: int = 1 if cell.y > _last_cell.y else -1
			var hour: int = _last_cell.y + step
			while hour != cell.y + step:
				_apply(Vector2i(cell.x, hour))
				hour += step
		else:
			_apply(cell)
		_last_cell = cell
		_refresh()


## Marca el evento como atendido para que no llegue a la construcción (fuera del árbol, en las
## pruebas headless, no hay viewport al que avisar).
func _accept() -> void:
	if _grid.is_inside_tree():
		_grid.accept_event()


## Pone una celda en el estado del arrastre (si ya lo tiene, no hace nada).
func _apply(cell: Vector2i) -> void:
	var member: StaffMember = _staff.get_member(_staff_id)
	if member == null or member.schedule.is_on(cell.x, cell.y) == _drag_on:
		return
	_staff.set_hours(_staff_id, cell.x, cell.y, cell.y + 1, _drag_on)


func _refresh() -> void:
	_since_refresh = 0.0
	var member: StaffMember = _staff.get_member(_staff_id)
	if member == null:
		close()
		return
	var type: StaffType = _rules.get_type(member.type_id)
	_title.text = "Horario de %s (%s)" % [member.name, type.display_name if type != null else str(member.type_id)]
	_summary.text = "Semana: %d h de %d  ·  Día: máx. %d h" % [
			member.schedule.hours_per_week(), _rules.max_hours_per_week, _rules.max_hours_per_day]
	_copy_button.text = "Copiar el %s a todos" % StaffSchedule.DAY_NAMES[_selected_day]
	_grid.queue_redraw()


func _cell_origin(weekday: int, hour: int) -> Vector2:
	return Vector2(DAY_COLUMN + hour * CELL.x, HEADER_HEIGHT + weekday * CELL.y)


## Día y hora (x, y) de la celda bajo un punto local de la cuadrícula, o NO_CELL.
func _cell_at(local: Vector2) -> Vector2i:
	var hour: int = floori((local.x - DAY_COLUMN) / CELL.x)
	var day: int = _day_at(local)
	if day < 0 or local.x < DAY_COLUMN or hour >= StaffSchedule.HOURS:
		return NO_CELL
	return Vector2i(day, hour)


## Día de la fila bajo un punto local (también sobre su nombre o su total), o -1.
func _day_at(local: Vector2) -> int:
	if local.y < HEADER_HEIGHT:
		return -1
	var day: int = floori((local.y - HEADER_HEIGHT) / CELL.y)
	return day if day < StaffSchedule.DAYS else -1


func _draw_grid() -> void:
	var member: StaffMember = _staff.get_member(_staff_id)
	if member == null:
		return
	var font: Font = ThemeDB.fallback_font
	var type: StaffType = _rules.get_type(member.type_id)
	var on_color: Color = type.color if type != null else Color.WHITE
	var clock: GameClock = _staff.get_clock()
	for hour: int in range(StaffSchedule.HOURS):
		var x: float = DAY_COLUMN + hour * CELL.x
		_grid.draw_string(font, Vector2(x, HEADER_HEIGHT - 4.0), "%02d" % hour,
				HORIZONTAL_ALIGNMENT_CENTER, CELL.x, SMALL_FONT_SIZE, TEXT_COLOR)
	for day: int in range(StaffSchedule.DAYS):
		var y: float = HEADER_HEIGHT + day * CELL.y
		var name_color: Color = SELECTED_DAY_COLOR if day == _selected_day else TEXT_COLOR
		_grid.draw_string(font, Vector2(0.0, y + CELL.y - 5.0), ClockLabel.weekday_short(day),
				HORIZONTAL_ALIGNMENT_LEFT, DAY_COLUMN, 14, name_color)
		for hour: int in range(StaffSchedule.HOURS):
			var rect := Rect2(_cell_origin(day, hour), CELL).grow(-1.0)
			_grid.draw_rect(rect, on_color if member.schedule.is_on(day, hour) else OFF_COLOR)
		var total: String = "%d h" % member.schedule.hours_on(day)
		_grid.draw_string(font, Vector2(DAY_COLUMN + CELL.x * StaffSchedule.HOURS + 6.0, y + CELL.y - 5.0),
				total, HORIZONTAL_ALIGNMENT_LEFT, TOTAL_COLUMN - 6.0, 14, TEXT_COLOR)
	# La hora actual del reloj, recuadrada.
	var now := Rect2(_cell_origin(clock.get_weekday(), clock.get_hour()), CELL)
	_grid.draw_rect(now.grow(-0.5), NOW_COLOR, false, 2.0)
	_grid.draw_rect(Rect2(Vector2(DAY_COLUMN, HEADER_HEIGHT), CELL * Vector2(StaffSchedule.HOURS, StaffSchedule.DAYS)),
			GRID_LINE_COLOR, false, 1.0)


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
	return button
