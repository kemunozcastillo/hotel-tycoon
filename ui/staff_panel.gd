class_name StaffPanel
extends PanelContainer
## Panel de personal (tecla P o el botón «Personal» junto al saldo): arriba el aviso de cobertura,
## una fila por tipo para contratar y la lista de empleados con su puesto, estado, horas por semana
## y los botones «Horario» y «Despedir». Despedir pide un segundo clic («¿Seguro?») durante unos
## segundos reales. Si un contrato falla por falta de dinero, bajo las filas de contratar sale cuánto
## falta y cómo conseguirlo (`StaffTexts.hire_funds_hint`) hasta que llega el dinero, se contrata a
## alguien o se cierra el panel. Solo cambia la simulación con los comandos de StaffRegistry. A diferencia de los
## paneles de información, atrapa el ratón para no construir por debajo.

## Se pulsó «Horario» de un empleado (main.gd abre el editor de horario).
signal schedule_requested(staff_id: int)
## Se pulsó el botón de cerrar.
signal close_requested
## La posición vertical del panel cambió (el editor de horario se alinea con ella).
signal top_changed(top: float)

const PANEL_WIDTH: float = 470.0
const MARGIN: float = 8.0
## Posición vertical por defecto (debajo del reloj, el saldo y el resumen) cuando no hay etiqueta de
## estado a la que anclarse; con ella, el panel se coloca justo bajo su borde inferior.
const TOP_OFFSET: float = 124.0
## Hueco entre la etiqueta de estado y el panel.
const TOP_GAP: float = 4.0
## Margen mínimo entre el panel y el borde inferior de la pantalla.
const BOTTOM_MARGIN: float = 8.0
## Márgenes internos del fondo (arriba + abajo) y alto mínimo de la lista antes de desplazarse.
const BACKGROUND_MARGIN: float = 12.0
const MIN_LIST_HEIGHT: float = 60.0
## Tiempo real que el botón de despedir espera el segundo clic.
const CONFIRM_SECONDS: float = 3.0
const CONFIRM_TEXT: String = "¿Seguro?"
const FIRE_TEXT: String = "Despedir"
const DIM: Color = Color(1, 1, 1, 0.75)
const WARNING_COLOR: Color = Color(1.0, 0.7, 0.55)

var _throttle := RefreshThrottle.new()
var _staff: StaffRegistry
var _rules: StaffRules
var _clock: GameClock
var _content: VBoxContainer
var _coverage_label: Label
## Para la pista de qué vender si no llega el dinero (sin ellos siempre sugiere esperar a cobrar).
var _inventory: Inventory
var _piles: PiecePiles
var _funds_label: Label
## Tipo cuyo contrato falló por falta de dinero (&"" = ninguno): la pista sigue su coste.
var _failed_hire_type: StringName = &""
var _hire_buttons: Dictionary = {} # StringName (tipo) -> Button
var _fire_buttons: Dictionary = {} # id del empleado -> Button
var _schedule_buttons: Dictionary = {} # id del empleado -> Button
var _state_labels: Dictionary = {} # id del empleado -> Label
var _hours_labels: Dictionary = {} # id del empleado -> Label
var _members_box: VBoxContainer
var _scroll: ScrollContainer
## Control (la etiqueta de estado del hotel) bajo el que se coloca el panel; null = TOP_OFFSET fijo.
var _top_anchor: Control = null
var _top: float = TOP_OFFSET
## Empleado cuyo botón de despedir espera el segundo clic (0 = ninguno) y tiempo que le queda.
var _confirming_id: int = 0
var _confirm_left: float = 0.0


func setup(staff: StaffRegistry, rules: StaffRules, clock: GameClock, inventory: Inventory = null,
		piles: PiecePiles = null) -> void:
	_staff = staff
	_rules = rules
	_clock = clock
	_inventory = inventory
	_piles = piles
	mouse_filter = Control.MOUSE_FILTER_STOP
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -PANEL_WIDTH - MARGIN
	offset_right = -MARGIN
	offset_top = _top
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.07, 0.08, 0.10, 0.95)
	background.set_content_margin_all(BACKGROUND_MARGIN)
	background.set_corner_radius_all(6)
	add_theme_stylebox_override("panel", background)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 6)
	add_child(_content)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Personal"
	title.add_theme_font_size_override("font_size", 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := _make_button("Cerrar [P]")
	close.pressed.connect(func() -> void: close_requested.emit())
	header.add_child(close)
	_content.add_child(header)

	_coverage_label = Label.new()
	_coverage_label.add_theme_color_override("font_color", WARNING_COLOR)
	_coverage_label.visible = false
	_content.add_child(_coverage_label)

	for type: StaffType in rules.get_types():
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = type.display_name
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var hire_button := _make_button("Contratar (%s, %s/h)" % [
				MoneyTexts.format(type.hire_cost), MoneyTexts.format(type.hourly_wage)])
		hire_button.pressed.connect(_on_hire_pressed.bind(type.id))
		row.add_child(hire_button)
		_hire_buttons[type.id] = hire_button
		_content.add_child(row)

	_funds_label = Label.new()
	_funds_label.add_theme_color_override("font_color", WARNING_COLOR)
	_funds_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_funds_label.visible = false
	_content.add_child(_funds_label)

	_content.add_child(HSeparator.new())
	# La lista de empleados se desplaza: con muchos empleados el panel no debe salirse de la pantalla.
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content.add_child(_scroll)
	_members_box = VBoxContainer.new()
	_members_box.add_theme_constant_override("separation", 4)
	_members_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_members_box)

	staff.staff_hired.connect(_on_staff_changed)
	staff.staff_hired.connect(_forget_failed_hire)
	staff.staff_fired.connect(_on_staff_changed)
	staff.staff_state_changed.connect(_on_member_state_changed)
	# La pista de «No llega el dinero» depende de lo que hay para vender.
	if inventory != null:
		inventory.stock_changed.connect(_throttle.mark_dirty)
	if piles != null:
		piles.piles_changed.connect(_throttle.mark_dirty)
	visible = false


## Coloca el panel justo bajo `control` (la etiqueta de estado), siguiéndola cuando cambia de alto.
func set_top_anchor(control: Control) -> void:
	_top_anchor = control


## Posición vertical actual del panel.
func get_top() -> float:
	return _top


## Alto máximo que puede tener la lista de empleados para que el panel quepa en una pantalla de alto
## `viewport_height` con su borde superior en `top` (nunca menos de MIN_LIST_HEIGHT).
static func max_list_height(viewport_height: float, top: float, other_height: float) -> float:
	var available: float = viewport_height - top - BOTTOM_MARGIN - 2.0 * BACKGROUND_MARGIN - other_height
	return maxf(MIN_LIST_HEIGHT, available)


## Recalcula la posición y el alto máximo de la lista. Es pública para poder probarla sin ventana.
func update_layout(viewport_height: float, top: float) -> void:
	if not is_equal_approx(top, _top):
		_top = top
		offset_top = top
		top_changed.emit(top)
	# Lo que ocupa todo salvo la lista.
	var other: float = _content.get_combined_minimum_size().y - _scroll.custom_minimum_size.y
	var wanted: float = _members_box.get_combined_minimum_size().y
	_scroll.custom_minimum_size.y = minf(wanted, max_list_height(viewport_height, top, other))


func is_open() -> bool:
	return visible


func set_open(open: bool) -> void:
	visible = open
	if open:
		_rebuild_members()
	else:
		_cancel_confirm()
		_forget_failed_hire()


func toggle() -> void:
	set_open(not visible)


func get_hire_button(type_id: StringName) -> Button:
	return _hire_buttons.get(type_id) as Button


## El botón de despedir del empleado, o null si no está en la lista (o el panel no se ha abierto).
func get_fire_button(staff_id: int) -> Button:
	return _fire_buttons.get(staff_id) as Button


func get_schedule_button(staff_id: int) -> Button:
	return _schedule_buttons.get(staff_id) as Button


## La lista desplazable de empleados.
func get_scroll() -> ScrollContainer:
	return _scroll


## Todo el texto del panel, botones incluidos, una línea por elemento (para comprobaciones).
func get_plain_text() -> String:
	var parts: Array[String] = []
	_collect_text(_content, parts)
	return "\n".join(parts)


func _collect_text(node: Node, parts: Array[String]) -> void:
	for child in node.get_children():
		if child is Label and (child as Label).visible and not (child as Label).text.is_empty():
			parts.append((child as Label).text)
		elif child is Button:
			parts.append((child as Button).text)
		_collect_text(child, parts)


func _process(delta: float) -> void:
	if not visible:
		return
	if is_inside_tree():
		var top: float = _top
		if _top_anchor != null:
			top = _top_anchor.get_global_rect().end.y + TOP_GAP
		update_layout(get_viewport_rect().size.y, top)
	if _confirming_id != 0:
		_confirm_left -= delta
		if _confirm_left <= 0.0:
			_cancel_confirm()
	# El estado, las horas y la cobertura cambian con el reloj y con el editor de horario, sin
	# señal propia: unas veces por segundo (o al momento si una señal lo marca).
	if _throttle.should_refresh(delta):
		_refresh_texts()


## Rehace los textos ya (las comprobaciones los leen al instante).
func refresh_now() -> void:
	_refresh_texts()


func _on_hire_pressed(type_id: StringName) -> void:
	# Si no hay saldo, main.gd muestra el aviso de `hire_failed` y aquí queda la pista de qué hacer.
	if _staff.hire(type_id) == null and _staff.hire_shortfall(type_id) > 0:
		_failed_hire_type = type_id
		_refresh_texts()


func _forget_failed_hire(_member: StaffMember = null) -> void:
	_failed_hire_type = &""
	if _funds_label != null:
		_refresh_texts()


func _on_fire_pressed(staff_id: int) -> void:
	if _confirming_id == staff_id:
		_confirming_id = 0
		_staff.fire(staff_id)
		return
	_cancel_confirm()
	var button: Button = get_fire_button(staff_id)
	if button == null:
		return
	_confirming_id = staff_id
	_confirm_left = CONFIRM_SECONDS
	button.text = CONFIRM_TEXT


func _cancel_confirm() -> void:
	if _confirming_id == 0:
		return
	var button: Button = get_fire_button(_confirming_id)
	if button != null:
		button.text = FIRE_TEXT
	_confirming_id = 0


func _on_staff_changed(_member: StaffMember) -> void:
	_throttle.mark_dirty()
	if visible:
		_rebuild_members()


func _on_member_state_changed(member: StaffMember) -> void:
	_throttle.mark_dirty()
	if visible and _state_labels.has(member.id):
		(_state_labels[member.id] as Label).text = _state_line(member)


## Rehace la lista de empleados (al abrir, contratar o despedir).
func _rebuild_members() -> void:
	_confirming_id = 0
	for child in _members_box.get_children():
		_members_box.remove_child(child)
		child.queue_free()
	_fire_buttons.clear()
	_schedule_buttons.clear()
	_state_labels.clear()
	_hours_labels.clear()
	var members: Array[StaffMember] = _staff.get_members()
	if members.is_empty():
		var empty := Label.new()
		empty.text = "Nadie en plantilla. Contrata a alguien para atender el hotel."
		empty.modulate = DIM
		_members_box.add_child(empty)
	for member: StaffMember in members:
		var type: StaffType = _rules.get_type(member.type_id)
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = "%s · %s" % [member.name, type.display_name if type != null else str(member.type_id)]
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var hours_label := Label.new()
		hours_label.modulate = DIM
		row.add_child(hours_label)
		var schedule_button := _make_button("Horario")
		schedule_button.pressed.connect(func() -> void: schedule_requested.emit(member.id))
		row.add_child(schedule_button)
		var fire_button := _make_button(FIRE_TEXT)
		fire_button.pressed.connect(_on_fire_pressed.bind(member.id))
		row.add_child(fire_button)
		_members_box.add_child(row)
		var state_label := Label.new()
		state_label.modulate = DIM
		_members_box.add_child(state_label)
		_fire_buttons[member.id] = fire_button
		_schedule_buttons[member.id] = schedule_button
		_state_labels[member.id] = state_label
		_hours_labels[member.id] = hours_label
	_refresh_texts()


## Estado, horas y aviso de cobertura: cambian con el reloj y con el horario, sin señal propia.
func _refresh_texts() -> void:
	var warning: String = StaffTexts.coverage_warning_of(_staff) if _rules.staff_required else ""
	if _coverage_label.text != warning:
		_coverage_label.text = warning
		_coverage_label.visible = not warning.is_empty()
	var hint: String = ""
	if _failed_hire_type != &"":
		var sellable: bool = (_inventory != null and _inventory.total_items() > 0) \
				or (_piles != null and _piles.total_items() > 0)
		hint = StaffTexts.hire_funds_hint(_staff.hire_shortfall(_failed_hire_type), sellable)
		if hint.is_empty():
			_failed_hire_type = &"" # ya llega el dinero
	if _funds_label.text != hint:
		_funds_label.text = hint
		_funds_label.visible = not hint.is_empty()
	for member: StaffMember in _staff.get_members():
		var state_label: Label = _state_labels.get(member.id) as Label
		if state_label == null:
			continue
		var state_text: String = _state_line(member)
		if state_label.text != state_text:
			state_label.text = state_text
		var hours_label: Label = _hours_labels[member.id] as Label
		var hours: String = "%d h/sem" % member.schedule.hours_per_week()
		if hours_label.text != hours:
			hours_label.text = hours


## Segunda línea de un empleado: qué hace y su horario de hoy ("   Sin tarea · hoy 08-16").
func _state_line(member: StaffMember) -> String:
	return "   %s · %s" % [StaffTexts.state_text(member, _staff), today_text(member.schedule, _clock.get_weekday())]


## Las horas de un día como tramos ("hoy 08-16", "hoy 00-04, 20-24") o "hoy libre".
static func today_text(schedule: StaffSchedule, weekday: int) -> String:
	var spans: Array[String] = []
	var start: int = -1
	for hour: int in range(StaffSchedule.HOURS + 1):
		var on: bool = hour < StaffSchedule.HOURS and schedule.is_on(weekday, hour)
		if on and start < 0:
			start = hour
		elif not on and start >= 0:
			spans.append("%02d-%02d" % [start, hour])
			start = -1
	if spans.is_empty():
		return "hoy libre"
	return "hoy " + ", ".join(spans)


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
	return button
