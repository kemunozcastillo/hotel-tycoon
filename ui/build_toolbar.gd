class_name BuildToolbar
extends PanelContainer
## Barra de herramientas de construcción. Solo elige la herramienta del BuildController; no
## conoce la simulación. Los botones de tipo de habitación se generan a partir del catálogo.

const HINT_TEXT: String = "Izq.: construir   Der.: quitar   Mayús+arrastrar: rectángulo   Esc: salir"
const FURNITURE_HINT_TEXT: String = "Izq.: colocar   Der.: quitar   R: girar   Esc: salir"
## Ancho máximo de las filas de tipos, muebles y ascensores: más largas saltan de línea, para no
## meterse debajo del bloque de la derecha (saldo y resumen).
const ROW_MAX_WIDTH: float = 700.0

## Se pidió deshacer o rehacer (lo hace main.gd con GameState, que también devuelve los tipos).
signal undo_requested
signal redo_requested
const TYPE_HINT_TEXT: String = "Izq.: asignar el tipo a la habitación   Der.: quitárselo   Esc: salir"
const ELEVATOR_HINT_TEXT: String = "Izq.: construir esta planta   Der.: quitar esta planta   R: girar la puerta   Esc: salir"

var _controller: BuildController
var _group: ButtonGroup
var _tool_buttons: Dictionary = {} # BuildController.Tool -> Button
var _type_buttons: Dictionary = {} # StringName (id del tipo) -> Button
var _furniture_buttons: Dictionary = {} # StringName (id del mueble) -> Button
var _furniture_toggle: Button
var _furniture_row: HFlowContainer
# true mientras la fila de muebles está abierta (botón «Muebles» pulsado).
var _furniture_open: bool = false
# true mientras un cambio de herramienta lo provoca la propia fila de muebles.
var _keep_row: bool = false
# Los botones de mueble tienen su propio grupo: así «Muebles» sigue pulsado mientras se elige uno.
var _furniture_group: ButtonGroup
## Progreso por estrellas (null = nada bloqueado): un mueble que pide más estrellas de las que tiene
## el hotel sale desactivado, con las estrellas que pide en vez del precio.
var _stars: StarProgress = null
var _furniture: FurnitureCatalog = null
var _hint: Label
# La fila de ascensores, como la de muebles.
var _elevator_buttons: Dictionary = {} # StringName (id del modelo) -> Button
var _elevator_types: Dictionary = {} # StringName -> ElevatorType
var _elevator_toggle: Button
var _elevator_row: HFlowContainer
var _elevator_open: bool = false
var _elevator_group: ButtonGroup
## `Callable(type: ElevatorType) -> bool`: si el modelo está desbloqueado (vacío = todos).
var _elevator_unlocked: Callable
# La fila de tipos de habitación, como la de muebles.
var _types_toggle: Button
var _types_row: HFlowContainer
var _types_open: bool = false
var _types_group: ButtonGroup
var _undo_button: Button
var _redo_button: Button
var _history: BuildHistory = null
## `func(undoing: bool) -> String`: la ayuda de Deshacer/Rehacer con lo que harían ahora (la pone
## main.gd; se pide al pasar el ratón y al cambiar el historial). Vacío = ayuda fija.
var undo_preview: Callable = Callable()


func setup(controller: BuildController, catalog: RoomTypeCatalog, furniture: FurnitureCatalog = null,
		stars: StarProgress = null, elevators: ElevatorCatalog = null,
		elevator_unlocked: Callable = Callable(), history: BuildHistory = null) -> void:
	_elevator_unlocked = elevator_unlocked
	_controller = controller
	_stars = stars
	_furniture = furniture
	# Dos filas: los botones y, debajo, la ayuda.
	var rows := VBoxContainer.new()
	add_child(rows)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	rows.add_child(box)

	_group = ButtonGroup.new()
	_group.allow_unpress = true
	_add_tool_button(box, _group, "Suelo", BuildController.Tool.FLOOR)
	_add_tool_button(box, _group, "Pared", BuildController.Tool.WALL)
	_add_tool_button(box, _group, "Puerta", BuildController.Tool.DOOR)
	_add_tool_button(box, _group, "Habitación", BuildController.Tool.ROOM)

	# Tipos de habitación: un botón que abre una fila con un botón por tipo (del catálogo).
	box.add_child(VSeparator.new())
	if not catalog.get_types().is_empty():
		_types_toggle = _make_button(box, _group, "Tipos")
		_types_toggle.tooltip_text = "Tipos de habitación: elige uno y haz clic en una habitación"
		_types_toggle.toggled.connect(_on_types_toggle_toggled)
		_types_row = _make_row()
		_types_row.visible = false
		_types_group = ButtonGroup.new()
		_types_group.allow_unpress = true
		rows.add_child(_types_row)
		for type: RoomType in catalog.get_types():
			_add_type_button(_types_row, _types_group, type)

	# Muebles: un botón que abre una segunda fila con un botón por mueble.
	if furniture != null and not furniture.get_types().is_empty():
		_furniture_toggle = _make_button(box, _group, "Muebles")
		_furniture_toggle.tooltip_text = "Muebles: camas, mostradores, baños, escaleras..."
		_furniture_toggle.toggled.connect(_on_furniture_toggle_toggled)
		_furniture_row = _make_row()
		_furniture_row.visible = false
		_furniture_group = ButtonGroup.new()
		_furniture_group.allow_unpress = true
		rows.add_child(_furniture_row)
		for type: FurnitureType in furniture.get_types():
			_add_furniture_button(_furniture_row, _furniture_group, type)
		refresh_locks()
		if stars != null:
			stars.star_earned.connect(_on_star_earned)

	# Ascensores: un botón que abre una fila con un botón por modelo (los bloqueados, desactivados).
	if elevators != null and elevators.count() > 0:
		_elevator_toggle = _make_button(box, _group, "Ascensores")
		_elevator_toggle.tooltip_text = "Ascensores: se construyen planta a planta"
		_elevator_toggle.toggled.connect(_on_elevator_toggle_toggled)
		_elevator_row = _make_row()
		_elevator_row.visible = false
		_elevator_group = ButtonGroup.new()
		_elevator_group.allow_unpress = true
		rows.add_child(_elevator_row)
		for type: ElevatorType in elevators.get_types():
			var button: Button = _make_button(_elevator_row, _elevator_group, "")
			button.toggled.connect(_on_elevator_button_toggled.bind(type.id))
			_elevator_buttons[type.id] = button
			_elevator_types[type.id] = type
		refresh_elevator_locks()

	# Herramienta de desarrollo para crear, seleccionar y mandar agentes.
	box.add_child(VSeparator.new())
	_add_tool_button(box, _group, "Agente", BuildController.Tool.AGENT)

	# Debajo, la ayuda de la herramienta y, a su derecha, Deshacer y Rehacer (no son herramientas:
	# no entran en el grupo). Van en esta fila para que la de botones no se meta bajo el saldo.
	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 8)
	rows.add_child(hint_row)
	_hint = Label.new()
	_hint.text = HINT_TEXT
	_hint.modulate = Color(1, 1, 1, 0.7)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_row.add_child(_hint)
	_undo_button = _make_action_button(hint_row, "Deshacer")
	_undo_button.pressed.connect(func() -> void: undo_requested.emit())
	_undo_button.mouse_entered.connect(_refresh_history_buttons)
	_redo_button = _make_action_button(hint_row, "Rehacer")
	_redo_button.pressed.connect(func() -> void: redo_requested.emit())
	_redo_button.mouse_entered.connect(_refresh_history_buttons)
	_history = history
	if history != null:
		history.changed.connect(_refresh_history_buttons)
	_refresh_history_buttons()

	controller.tool_changed.connect(_on_selection_changed)
	controller.room_type_selected.connect(_on_selection_changed)
	controller.furniture_selected.connect(_on_selection_changed)
	controller.elevator_selected.connect(_on_selection_changed)


## Una fila que salta de línea al llegar a ROW_MAX_WIDTH.
static func _make_row() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 4)
	row.custom_minimum_size.x = ROW_MAX_WIDTH
	row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return row


func get_tool_button(build_tool: BuildController.Tool) -> Button:
	return _tool_buttons.get(build_tool) as Button


func get_type_button(type_id: StringName) -> Button:
	return _type_buttons.get(type_id) as Button


func get_furniture_button(type_id: StringName) -> Button:
	return _furniture_buttons.get(type_id) as Button


func get_types_toggle() -> Button:
	return _types_toggle


func get_undo_button() -> Button:
	return _undo_button


func get_redo_button() -> Button:
	return _redo_button


## Activa Deshacer y Rehacer según el historial (sin historial, los dos desactivados).
func _refresh_history_buttons() -> void:
	_undo_button.disabled = _history == null or not _history.can_undo()
	_redo_button.disabled = _history == null or not _history.can_redo()
	if undo_preview.is_null():
		_undo_button.tooltip_text = "Deshacer la última construcción [Ctrl+Z]"
		_redo_button.tooltip_text = "Rehacer [Ctrl+Y]"
	else:
		_undo_button.tooltip_text = undo_preview.call(true)
		_redo_button.tooltip_text = undo_preview.call(false)


## «Tipos» abre o cierra su fila, como «Muebles».
func _on_types_toggle_toggled(pressed: bool) -> void:
	if pressed:
		_types_open = true
		_change_tool_keeping_row(BuildController.Tool.NONE)
	else:
		_types_open = false
		if _another_button_is_pressed():
			_types_row.visible = false
			return
		if _controller.current_tool == BuildController.Tool.TYPE:
			_controller.set_tool(BuildController.Tool.NONE)
		_on_selection_changed()


func get_furniture_toggle() -> Button:
	return _furniture_toggle


func get_elevator_button(type_id: StringName) -> Button:
	return _elevator_buttons.get(type_id) as Button


func get_elevator_toggle() -> Button:
	return _elevator_toggle


## Pone al día el texto y si se puede pulsar cada modelo (se llama al abrir la fila: el progreso del
## hotel puede haber desbloqueado alguno).
func refresh_elevator_locks() -> void:
	for type_id: StringName in _elevator_buttons.keys():
		var type: ElevatorType = _elevator_types[type_id]
		var unlocked: bool = _elevator_unlocked.is_null() or bool(_elevator_unlocked.call(type))
		var button: Button = _elevator_buttons[type_id]
		button.text = ElevatorTexts.button_text(type, unlocked)
		button.disabled = not unlocked
		button.tooltip_text = HelpTexts.elevator_tip(type, unlocked)


## «Ascensores» abre o cierra su fila, como «Muebles».
func _on_elevator_toggle_toggled(pressed: bool) -> void:
	if pressed:
		_elevator_open = true
		refresh_elevator_locks()
		_change_tool_keeping_row(BuildController.Tool.NONE)
	else:
		_elevator_open = false
		if _another_button_is_pressed():
			_elevator_row.visible = false
			return
		if _controller.current_tool == BuildController.Tool.ELEVATOR:
			_controller.set_tool(BuildController.Tool.NONE)
		_on_selection_changed()


func _on_elevator_button_toggled(pressed: bool, type_id: StringName) -> void:
	if pressed:
		_controller.select_elevator(type_id)
	elif _controller.current_tool == BuildController.Tool.ELEVATOR and _controller.selected_elevator_id == type_id \
			and _elevator_group.get_pressed_button() == null:
		_change_tool_keeping_row(BuildController.Tool.NONE)


func _add_furniture_button(parent: Control, group: ButtonGroup, type: FurnitureType) -> void:
	var button: Button = _make_button(parent, group, FurnitureTexts.button_text(type))
	button.tooltip_text = HelpTexts.furniture_tip(type, true)
	button.toggled.connect(_on_furniture_button_toggled.bind(type.id))
	_furniture_buttons[type.id] = button


func _on_star_earned(_stars_now: int) -> void:
	refresh_locks()
	refresh_elevator_locks()


## Desactiva los muebles bloqueados («Sofá ★★★★») y deja los demás con su precio. Se llama sola al
## ganar una estrella; las pruebas con ventana la llaman tras fijar las estrellas a mano.
func refresh_locks() -> void:
	if _furniture == null:
		return
	for type: FurnitureType in _furniture.get_types():
		var button: Button = _furniture_buttons.get(type.id) as Button
		if button == null:
			continue
		var locked: bool = _stars != null and not _stars.is_unlocked(type.required_stars)
		button.disabled = locked
		if locked:
			button.text = "%s %s" % [type.display_name, FurnitureTexts.stars_text(type.required_stars)]
		else:
			button.text = FurnitureTexts.button_text(type)
		button.tooltip_text = HelpTexts.furniture_tip(type, not locked)


## «Muebles» abre o cierra la fila. Al abrirla no hay mueble elegido; al cerrarla se suelta la herramienta.
func _on_furniture_toggle_toggled(pressed: bool) -> void:
	if pressed:
		_furniture_open = true
		_change_tool_keeping_row(BuildController.Tool.NONE)
	else:
		_furniture_open = false
		# Si otro botón del grupo principal se acaba de pulsar, él decide la herramienta (y no hay que
		# sincronizar ahora: desmarcaría el botón nuevo antes de que avise).
		if _another_button_is_pressed():
			_furniture_row.visible = false
			return
		if _controller.current_tool == BuildController.Tool.FURNITURE:
			_controller.set_tool(BuildController.Tool.NONE)
		_on_selection_changed()


func _on_furniture_button_toggled(pressed: bool, type_id: StringName) -> void:
	if pressed:
		_controller.select_furniture(type_id)
	elif _controller.current_tool == BuildController.Tool.FURNITURE and _controller.selected_furniture_id == type_id \
			and _furniture_group.get_pressed_button() == null:
		# Pulsar otra vez el mueble elegido lo suelta, pero la fila sigue abierta.
		_change_tool_keeping_row(BuildController.Tool.NONE)


## Cambia la herramienta sin que la sincronización cierre la fila de muebles.
func _change_tool_keeping_row(new_tool: BuildController.Tool) -> void:
	_keep_row = true
	_controller.set_tool(new_tool)
	_on_selection_changed()
	_keep_row = false


func _add_tool_button(parent: Control, group: ButtonGroup, label: String, build_tool: BuildController.Tool) -> void:
	var button: Button = _make_button(parent, group, label)
	button.tooltip_text = HelpTexts.tool_tip(build_tool)
	button.toggled.connect(_on_tool_button_toggled.bind(build_tool))
	_tool_buttons[build_tool] = button


func _add_type_button(parent: Control, group: ButtonGroup, type: RoomType) -> void:
	var button: Button = _make_button(parent, group, type.display_name)
	button.tooltip_text = HelpTexts.room_type_tip(type, _furniture)
	button.toggled.connect(_on_type_button_toggled.bind(type.id))
	_type_buttons[type.id] = button


## Un botón que hace algo al pulsarlo (no elige herramienta).
func _make_action_button(parent: Control, label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	parent.add_child(button)
	return button


func _make_button(parent: Control, group: ButtonGroup, label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.toggle_mode = true
	button.button_group = group
	button.focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
	parent.add_child(button)
	return button


func _on_tool_button_toggled(pressed: bool, build_tool: BuildController.Tool) -> void:
	if pressed:
		_controller.set_tool(build_tool)
	elif _controller.current_tool == build_tool and not _another_button_is_pressed():
		_controller.set_tool(BuildController.Tool.NONE)


func _on_type_button_toggled(pressed: bool, type_id: StringName) -> void:
	if pressed:
		_controller.select_room_type(type_id)
	elif _controller.current_tool == BuildController.Tool.TYPE and _controller.selected_type_id == type_id \
			and _types_group.get_pressed_button() == null:
		# Pulsar otra vez el tipo elegido lo suelta, pero la fila sigue abierta.
		_change_tool_keeping_row(BuildController.Tool.NONE)


## Al pasar de un botón a otro del grupo, Godot avisa primero de que el anterior se soltó cuando
## el nuevo ya está pulsado. Si se deseleccionara la herramienta en ese momento, la
## sincronización de botones desmarcaría el que se acaba de pulsar y la selección se perdería.
func _another_button_is_pressed() -> bool:
	return _group.get_pressed_button() != null


## Mantiene los botones sincronizados cuando la selección cambia desde fuera (Esc, código).
func _on_selection_changed(_value: Variant = null) -> void:
	var tool_now: BuildController.Tool = _controller.current_tool
	for build_tool: BuildController.Tool in _tool_buttons.keys():
		(_tool_buttons[build_tool] as Button).set_pressed_no_signal(build_tool == tool_now)
	for type_id: StringName in _type_buttons.keys():
		var selected: bool = tool_now == BuildController.Tool.TYPE and _controller.selected_type_id == type_id
		(_type_buttons[type_id] as Button).set_pressed_no_signal(selected)
	for furniture_id: StringName in _furniture_buttons.keys():
		var picked: bool = tool_now == BuildController.Tool.FURNITURE and _controller.selected_furniture_id == furniture_id
		(_furniture_buttons[furniture_id] as Button).set_pressed_no_signal(picked)
	for elevator_id: StringName in _elevator_buttons.keys():
		var chosen: bool = tool_now == BuildController.Tool.ELEVATOR and _controller.selected_elevator_id == elevator_id
		(_elevator_buttons[elevator_id] as Button).set_pressed_no_signal(chosen)
	if tool_now == BuildController.Tool.FURNITURE:
		_furniture_open = true
		_elevator_open = false
		_types_open = false
	elif tool_now == BuildController.Tool.ELEVATOR:
		_elevator_open = true
		_furniture_open = false
		_types_open = false
	elif tool_now == BuildController.Tool.TYPE:
		_types_open = true
		_furniture_open = false
		_elevator_open = false
	elif not _keep_row:
		# Esc, código u otra herramienta: las filas se cierran.
		_furniture_open = false
		_elevator_open = false
		_types_open = false
	if _types_toggle != null:
		_types_toggle.set_pressed_no_signal(_types_open)
	if _furniture_toggle != null:
		_furniture_toggle.set_pressed_no_signal(_furniture_open)
	if _elevator_toggle != null:
		_elevator_toggle.set_pressed_no_signal(_elevator_open)
	_sync_furniture_row()


## La segunda fila solo se ve con el botón «Muebles» pulsado (o un mueble elegido); la ayuda cambia.
func _sync_furniture_row() -> void:
	if _furniture_toggle != null:
		_furniture_row.visible = _furniture_open
	if _elevator_toggle != null:
		_elevator_row.visible = _elevator_open
	if _types_toggle != null:
		_types_row.visible = _types_open
	match _controller.current_tool:
		BuildController.Tool.TYPE:
			_hint.text = TYPE_HINT_TEXT
		BuildController.Tool.FURNITURE:
			_hint.text = FURNITURE_HINT_TEXT
		BuildController.Tool.ELEVATOR:
			_hint.text = ELEVATOR_HINT_TEXT
		_:
			_hint.text = HINT_TEXT
