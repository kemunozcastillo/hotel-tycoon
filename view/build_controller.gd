class_name BuildController
extends Node
## Traduce la entrada del jugador en órdenes de construcción. No toca la vista: llama a
## BuildCommands (sim/) y la vista se actualiza sola por las señales del mapa.
##
## Clic izquierdo coloca, clic derecho quita. Con Suelo y Pared se pinta arrastrando
## (pincel); con Shift pulsado al empezar, el arrastre define un rectángulo (suelo relleno o
## perímetro de paredes). La herramienta Habitación siempre usa un rectángulo y crea suelo y
## paredes a la vez. La herramienta Puerta coloca o quita puertas sobre las aristas. La
## herramienta Tipo asigna a la habitación pulsada el tipo elegido (clic derecho lo quita).
## La herramienta Agente (de desarrollo) selecciona un agente con clic izquierdo, o crea uno si
## la celda está libre; clic derecho lo manda a la celda pulsada y Supr lo elimina.
## La herramienta Muebles coloca el mueble elegido con clic izquierdo (la celda bajo el cursor es su
## origen), quita el mueble bajo el cursor con clic derecho y gira con R.
## La herramienta Ascensores construye una planta del modelo elegido en la planta que se ve (amplía el
## de encima o debajo si es del mismo modelo y giro), quita con clic derecho esa planta del ascensor
## bajo el cursor y gira la puerta con R.
## Esc cancela el arrastre en curso o, si no hay, deselecciona la herramienta.

enum Tool { NONE, FLOOR, WALL, DOOR, ROOM, TYPE, AGENT, FURNITURE, ELEVATOR }

signal tool_changed(new_tool: Tool)
## Se eligió otro tipo de habitación para la herramienta Tipo.
signal room_type_selected(type_id: StringName)
## Cambió el agente seleccionado (0 = ninguno).
signal agent_selected(agent_id: int)
## Se eligió otro mueble para la herramienta Muebles.
signal furniture_selected(type_id: StringName)
## Se eligió otro modelo para la herramienta Ascensores.
signal elevator_selected(type_id: StringName)

var current_tool: Tool = Tool.NONE
## Tipo que asigna la herramienta Tipo.
var selected_type_id: StringName = &""
## Agente seleccionado con la herramienta Agente (0 = ninguno).
var selected_agent_id: int = 0
## Mueble que coloca la herramienta Muebles y su giro (cuartos de vuelta, 0..3).
var selected_furniture_id: StringName = &""
var furniture_rotation: int = 0
## Modelo de ascensor que construye la herramienta Ascensores y hacia dónde da su puerta (0..3).
var selected_elevator_id: StringName = &""
var elevator_rotation: int = 0

var _state: GameState
var _cursor: CellCursor
var _preview: ShapePreview
var _furniture_preview: FurniturePreview
var _level: int = 0
# Botón del ratón con el que empezó el arrastre en curso (0 = ninguno).
var _stroke_button: int = 0
# true si el arrastre en curso define un rectángulo en vez de pintar con pincel.
var _shape_mode: bool = false
var _shape_start: Vector2i = Vector2i.ZERO
var _shape_end: Vector2i = Vector2i.ZERO
# true solo en el instante de pulsar el botón: las herramientas de un solo clic (Agente) no se
# repiten al arrastrar por otras celdas.
var _stroke_fresh: bool = false
# true si el trazo de pincel en curso abrió un grupo del historial (todo el trazo es un paso de
# deshacer).
var _brush_group: bool = false


func setup(state: GameState, cursor: CellCursor, preview: ShapePreview, level: int,
		furniture_preview: FurniturePreview = null) -> void:
	_state = state
	_cursor = cursor
	_preview = preview
	_furniture_preview = furniture_preview
	_level = level
	cursor.hover_changed.connect(_on_hover_changed)
	state.agents.agent_removed.connect(_on_agent_removed)


## La planta en la que se construye (la que se ve). Cancela el arrastre en curso.
func set_level(level: int) -> void:
	if level == _level:
		return
	_level = level
	_cancel_stroke()
	_refresh_furniture_preview()


func get_level() -> int:
	return _level


func set_tool(new_tool: Tool) -> void:
	if new_tool == current_tool:
		return
	current_tool = new_tool
	_cancel_stroke()
	if new_tool != Tool.AGENT:
		select_agent(0)
	_refresh_furniture_preview()
	tool_changed.emit(new_tool)


## Selecciona un agente (0 = ninguno).
func select_agent(agent_id: int) -> void:
	if agent_id == selected_agent_id:
		return
	selected_agent_id = agent_id
	agent_selected.emit(agent_id)


func _on_agent_removed(agent: Agent) -> void:
	if agent.id == selected_agent_id:
		select_agent(0)


## Activa la herramienta Tipo con el tipo de habitación indicado.
func select_room_type(type_id: StringName) -> void:
	var changed: bool = type_id != selected_type_id
	selected_type_id = type_id
	if current_tool == Tool.TYPE:
		if changed:
			room_type_selected.emit(type_id)
	else:
		set_tool(Tool.TYPE)
		room_type_selected.emit(type_id)


## Activa la herramienta Muebles con el tipo de mueble indicado.
func select_furniture(type_id: StringName) -> void:
	var changed: bool = type_id != selected_furniture_id
	selected_furniture_id = type_id
	if current_tool == Tool.FURNITURE:
		_refresh_furniture_preview()
		if changed:
			furniture_selected.emit(type_id)
	else:
		set_tool(Tool.FURNITURE)
		furniture_selected.emit(type_id)


## Activa la herramienta Ascensores con el modelo indicado.
func select_elevator(type_id: StringName) -> void:
	var changed: bool = type_id != selected_elevator_id
	selected_elevator_id = type_id
	if current_tool == Tool.ELEVATOR:
		_refresh_furniture_preview()
		if changed:
			elevator_selected.emit(type_id)
	else:
		set_tool(Tool.ELEVATOR)
		elevator_selected.emit(type_id)


## Gira la puerta del ascensor un cuarto de vuelta.
func rotate_elevator() -> void:
	elevator_rotation = (elevator_rotation + 1) % 4
	_refresh_furniture_preview()


## Gira el mueble un cuarto de vuelta (solo con la herramienta Muebles).
func rotate_furniture() -> void:
	furniture_rotation = (furniture_rotation + 1) % 4
	_refresh_furniture_preview()


## Si Esc tiene algo que cancelar: un arrastre en curso o una herramienta elegida.
func has_cancelable_action() -> bool:
	return _stroke_button != 0 or current_tool != Tool.NONE


func is_dragging_shape() -> bool:
	return _stroke_button != 0 and _shape_mode


## true mientras hay un arrastre en curso (de pincel o de forma).
func is_dragging() -> bool:
	return _stroke_button != 0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT and button.button_index != MOUSE_BUTTON_RIGHT:
			return
		if button.pressed:
			if current_tool != Tool.NONE and _stroke_button == 0:
				_begin_stroke(button.button_index, button.shift_pressed)
		elif button.button_index == _stroke_button:
			_end_stroke()
	elif event.is_action_pressed("ui_cancel"):
		if not has_cancelable_action():
			return # Esc no tiene uso aquí: lo atiende el menú de pausa.
		if _stroke_button != 0:
			_cancel_stroke()
		else:
			set_tool(Tool.NONE)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_R \
			and (current_tool == Tool.FURNITURE or current_tool == Tool.ELEVATOR):
		if current_tool == Tool.FURNITURE:
			rotate_furniture()
		else:
			rotate_elevator()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_DELETE:
		if current_tool == Tool.AGENT and selected_agent_id != 0 and not _state.staff.is_staff_agent(selected_agent_id):
			_state.agents.remove(selected_agent_id)


func _process(_delta: float) -> void:
	# Por si el soltado del botón lo consumió la interfaz y nunca llegó aquí: se cancela.
	if _stroke_button != 0 and not Input.is_mouse_button_pressed(_stroke_button as MouseButton):
		_cancel_stroke()
	_update_cursor_mode()


func _on_hover_changed() -> void:
	_refresh_furniture_preview()
	if _stroke_button == 0:
		return
	if _shape_mode:
		if _cursor.is_hovering:
			_shape_end = _cursor.hover_cell
			_update_preview()
	else:
		_apply_brush()


# --- Arrastres ---------------------------------------------------------------------------

func _begin_stroke(button_index: int, shift_held: bool) -> void:
	var wants_shape: bool = current_tool == Tool.ROOM \
			or (shift_held and (current_tool == Tool.FLOOR or current_tool == Tool.WALL))
	if wants_shape:
		if not _cursor.is_hovering:
			return
		_stroke_button = button_index
		_shape_mode = true
		_shape_start = _cursor.hover_cell
		_shape_end = _shape_start
		_update_preview()
	else:
		_stroke_button = button_index
		_shape_mode = false
		if current_tool == Tool.FLOOR or current_tool == Tool.WALL or current_tool == Tool.DOOR:
			_state.build.begin_group()
			_brush_group = true
		_stroke_fresh = true
		_apply_brush()
		_stroke_fresh = false


func _end_stroke() -> void:
	if _shape_mode:
		_apply_shape()
	_cancel_stroke()


func _cancel_stroke() -> void:
	_stroke_button = 0
	_shape_mode = false
	if _brush_group:
		_brush_group = false
		_state.build.end_group()
	if _preview != null:
		_preview.clear()


# --- Aplicar órdenes ---------------------------------------------------------------------

func _apply_brush() -> void:
	var removing: bool = _stroke_button == MOUSE_BUTTON_RIGHT
	match current_tool:
		Tool.FLOOR:
			if not _cursor.is_hovering:
				return
			if removing:
				_state.build.remove_floor(_cursor.hover_cell, _level)
			else:
				_state.build.place_floor(_cursor.hover_cell, _level)
		Tool.WALL:
			if not _cursor.has_hover_edge:
				return
			if removing:
				_state.build.remove_wall(_cursor.hover_edge, _level)
			else:
				_state.build.place_wall(_cursor.hover_edge, _level)
		Tool.DOOR:
			if not _cursor.has_hover_edge:
				return
			if removing:
				_state.build.remove_door(_cursor.hover_edge, _level)
			else:
				_state.build.place_door(_cursor.hover_edge, _level)
		Tool.TYPE:
			if not _cursor.is_hovering:
				return
			var room: Room = _state.rooms.get_room_at(_cursor.hover_cell, _level)
			if room == null:
				return
			_state.rooms.set_room_type(room.id, &"" if removing else selected_type_id)
		Tool.FURNITURE:
			if not _stroke_fresh or not _cursor.is_hovering:
				return
			if removing:
				var item: PlacedFurniture = _state.grid.get_furniture_at(_cursor.hover_cell, _level)
				if item != null:
					_state.build.remove_furniture(item.id)
			elif selected_furniture_id != &"":
				_state.build.place_furniture(selected_furniture_id, _cursor.hover_cell, furniture_rotation, _level)
			_refresh_furniture_preview()
		Tool.ELEVATOR:
			if not _stroke_fresh or not _cursor.is_hovering:
				return
			if removing:
				_state.build.remove_elevator_at(_cursor.hover_cell, _level)
			elif selected_elevator_id != &"":
				_state.build.place_elevator(selected_elevator_id, _cursor.hover_cell, elevator_rotation, _level)
			_refresh_furniture_preview()
		Tool.AGENT:
			if not _stroke_fresh or not _cursor.is_hovering:
				return
			if removing:
				# Clic derecho: enviar al agente seleccionado a esta celda.
				# El personal lo mueve su registro, no el jugador.
				if selected_agent_id != 0 and not _state.staff.is_staff_agent(selected_agent_id):
					_state.agents.set_destination(selected_agent_id, _cursor.hover_cell, _level)
			else:
				# Clic izquierdo: seleccionar al agente de la celda o, si no hay, crear uno.
				var agent: Agent = _state.agents.get_agent_at(_cursor.hover_cell, _level)
				if agent == null:
					agent = _state.agents.spawn(_cursor.hover_cell, _level)
				if agent != null:
					select_agent(agent.id)


func _apply_shape() -> void:
	var rect: Rect2i = GridShapes.rect_between(_shape_start, _shape_end)
	_state.build.execute(_shape_plan(rect, _stroke_button == MOUSE_BUTTON_RIGHT))


## Las operaciones que haría la herramienta actual sobre el rectángulo. La vista previa y la
## ejecución usan este mismo plan, así que el coste mostrado es el que se cobra.
func _shape_plan(rect: Rect2i, removing: bool) -> Array[BuildOp]:
	match current_tool:
		Tool.FLOOR:
			if removing:
				return _state.build.plan_clear_rect_floor(rect, _level)
			return _state.build.plan_fill_rect_floor(rect, _level)
		Tool.WALL:
			if removing:
				return _state.build.plan_clear_outline_walls(rect, _level)
			return _state.build.plan_outline_rect_walls(rect, _level)
		Tool.ROOM:
			if removing:
				return _state.build.plan_demolish_room(rect, _level)
			return _state.build.plan_build_room(rect, _level)
	return []


# --- Vista previa y cursor ---------------------------------------------------------------

func _update_preview() -> void:
	var kind: ShapePreview.Kind = ShapePreview.Kind.FILL
	match current_tool:
		Tool.WALL:
			kind = ShapePreview.Kind.OUTLINE
		Tool.ROOM:
			kind = ShapePreview.Kind.ROOM
	var rect: Rect2i = GridShapes.rect_between(_shape_start, _shape_end)
	var removing: bool = _stroke_button == MOUSE_BUTTON_RIGHT
	var quote: BuildQuote = _state.build.quote(_shape_plan(rect, removing))
	_preview.show_shape(rect, kind, removing, MoneyTexts.quote_text(quote), quote.affordable)


## Vista previa del mueble (o del ascensor) elegido bajo el cursor: coste si se puede, motivo si no.
func _refresh_furniture_preview() -> void:
	if _furniture_preview == null:
		return
	if current_tool == Tool.ELEVATOR:
		_refresh_elevator_preview()
		return
	if current_tool != Tool.FURNITURE or not _cursor.is_hovering or selected_furniture_id == &"":
		_furniture_preview.clear()
		return
	var type: FurnitureType = _state.furniture.get_type(selected_furniture_id)
	if type == null:
		_furniture_preview.clear()
		return
	var origin: Vector2i = _cursor.hover_cell
	var problem: FurniturePlacement.Problem = _state.build.placement_problem(type, origin, furniture_rotation, _level)
	if problem != FurniturePlacement.Problem.NONE:
		_furniture_preview.show_furniture(type, origin, furniture_rotation, false,
				FurnitureTexts.problem_text(problem, type))
		return
	var quote: BuildQuote = _state.build.quote(_state.build.plan_place_furniture(type, origin, furniture_rotation, _level))
	_furniture_preview.show_furniture(type, origin, furniture_rotation, quote.affordable, MoneyTexts.quote_text(quote))


## Vista previa de una planta de ascensor: el hueco y el rellano, con el coste o el motivo.
func _refresh_elevator_preview() -> void:
	var type: ElevatorType = _state.grid.elevator_types.get_type(selected_elevator_id)
	if not _cursor.is_hovering or type == null:
		_furniture_preview.clear()
		return
	var cell: Vector2i = _cursor.hover_cell
	var landing: Vector2i = Elevator.landing_of(cell, elevator_rotation)
	var problem: ElevatorPlacement.Problem = _state.build.elevator_problem(type, cell, elevator_rotation, _level)
	if problem != ElevatorPlacement.Problem.NONE:
		_furniture_preview.show_cells([cell], [landing], false, ElevatorTexts.problem_text(problem, type),
				ElevatorLayer.SHAFT_HEIGHT)
		return
	var quote: BuildQuote = _state.build.quote(_state.build.plan_place_elevator(type, cell, elevator_rotation, _level))
	_furniture_preview.show_cells([cell], [landing], quote.affordable, MoneyTexts.quote_text(quote), ElevatorLayer.SHAFT_HEIGHT)


## La arista se resalta con Puerta y con Pared en modo pincel; cuando se va a dibujar un
## rectángulo (Shift pulsado o arrastre en curso) se resalta la celda de la esquina.
func _update_cursor_mode() -> void:
	var shape_pending: bool = _shape_mode or Input.is_key_pressed(KEY_SHIFT)
	var wants_edge: bool = current_tool == Tool.DOOR or (current_tool == Tool.WALL and not shape_pending)
	if _cursor.edge_mode != wants_edge:
		_cursor.edge_mode = wants_edge
