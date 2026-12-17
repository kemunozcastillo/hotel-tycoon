class_name BuildToolbar
extends PanelContainer
## Barra de herramientas de construcción. Solo elige la herramienta del BuildController; no
## conoce la simulación. Los botones de tipo de habitación se generan a partir del catálogo.

const HINT_TEXT: String = "Izq.: construir   Der.: quitar   Mayús+arrastrar: rectángulo   Esc: salir"
const FURNITURE_HINT_TEXT: String = "Izq.: colocar   Der.: quitar   R: girar   Esc: salir"

var _controller: BuildController
var _group: ButtonGroup
var _tool_buttons: Dictionary = {} # BuildController.Tool -> Button
var _type_buttons: Dictionary = {} # StringName (id del tipo) -> Button
var _furniture_buttons: Dictionary = {} # StringName (id del mueble) -> Button
var _furniture_toggle: Button
var _furniture_row: HBoxContainer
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


func setup(controller: BuildController, catalog: RoomTypeCatalog, furniture: FurnitureCatalog = null,
		stars: StarProgress = null) -> void:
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

	if not catalog.get_types().is_empty():
		box.add_child(VSeparator.new())
		for type: RoomType in catalog.get_types():
			_add_type_button(box, _group, type)

	# Muebles: un botón que abre una segunda fila con un botón por mueble.
	if furniture != null and not furniture.get_types().is_empty():
		box.add_child(VSeparator.new())
		_furniture_toggle = _make_button(box, _group, "Muebles")
		_furniture_toggle.toggled.connect(_on_furniture_toggle_toggled)
		_furniture_row = HBoxContainer.new()
		_furniture_row.add_theme_constant_override("separation", 8)
		_furniture_row.visible = false
		_furniture_group = ButtonGroup.new()
		_furniture_group.allow_unpress = true
		rows.add_child(_furniture_row)
		for type: FurnitureType in furniture.get_types():
			_add_furniture_button(_furniture_row, _furniture_group, type)
		refresh_locks()
		if stars != null:
			stars.star_earned.connect(_on_star_earned)

	# Herramienta de desarrollo para crear, seleccionar y mandar agentes.
	box.add_child(VSeparator.new())
	_add_tool_button(box, _group, "Agente", BuildController.Tool.AGENT)

	_hint = Label.new()
	_hint.text = HINT_TEXT
	_hint.modulate = Color(1, 1, 1, 0.7)
	rows.add_child(_hint)

	controller.tool_changed.connect(_on_selection_changed)
	controller.room_type_selected.connect(_on_selection_changed)
	controller.furniture_selected.connect(_on_selection_changed)


func get_tool_button(build_tool: BuildController.Tool) -> Button:
	return _tool_buttons.get(build_tool) as Button


func get_type_button(type_id: StringName) -> Button:
	return _type_buttons.get(type_id) as Button


func get_furniture_button(type_id: StringName) -> Button:
	return _furniture_buttons.get(type_id) as Button


func get_furniture_toggle() -> Button:
	return _furniture_toggle


func _add_furniture_button(parent: Control, group: ButtonGroup, type: FurnitureType) -> void:
	var button: Button = _make_button(parent, group, FurnitureTexts.button_text(type))
	button.tooltip_text = "Colocar: %s" % type.display_name
	button.toggled.connect(_on_furniture_button_toggled.bind(type.id))
	_furniture_buttons[type.id] = button


func _on_star_earned(_stars_now: int) -> void:
	refresh_locks()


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
			button.tooltip_text = "Se desbloquea con %d estrellas" % type.required_stars
		else:
			button.text = FurnitureTexts.button_text(type)
			button.tooltip_text = "Colocar: %s" % type.display_name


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
	button.toggled.connect(_on_tool_button_toggled.bind(build_tool))
	_tool_buttons[build_tool] = button


func _add_type_button(parent: Control, group: ButtonGroup, type: RoomType) -> void:
	var button: Button = _make_button(parent, group, type.display_name)
	button.tooltip_text = "Asignar tipo: %s" % type.display_name
	button.toggled.connect(_on_type_button_toggled.bind(type.id))
	_type_buttons[type.id] = button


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
			and not _another_button_is_pressed():
		_controller.set_tool(BuildController.Tool.NONE)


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
	if tool_now == BuildController.Tool.FURNITURE:
		_furniture_open = true
	elif not _keep_row:
		# Esc, código u otra herramienta: la fila se cierra.
		_furniture_open = false
	if _furniture_toggle != null:
		_furniture_toggle.set_pressed_no_signal(_furniture_open)
	_sync_furniture_row()


## La segunda fila solo se ve con el botón «Muebles» pulsado (o un mueble elegido); la ayuda cambia.
func _sync_furniture_row() -> void:
	if _furniture_toggle == null:
		return
	_furniture_row.visible = _furniture_open
	_hint.text = FURNITURE_HINT_TEXT if _controller.current_tool == BuildController.Tool.FURNITURE else HINT_TEXT
