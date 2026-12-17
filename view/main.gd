class_name HotelGame
extends Node2D
## Escena principal: crea la simulación y la conecta con la vista. Se construye por código.

## La planta de las entradas (la calle); también la que se ve al empezar.
const LEVEL: int = 0
const BACKGROUND_COLOR: Color = Color(0.09, 0.10, 0.12)
const CAMERA_MARGIN: float = 200.0 # cuánto puede salirse la cámara del mapa
const HUD_MARGIN: float = MenuStyle.HUD_MARGIN
## Ancho mínimo del reloj, para que las estrellas no bailen al cambiar los minutos.
const CLOCK_MIN_WIDTH: float = 190.0
const HUD_ROW_SEPARATION: int = 8
## Lo que ocupan el margen interior del bloque de la derecha a los dos lados (MenuStyle.hud_panel).
const RIGHT_PANEL_PADDING: float = 12.0
## Cuánto dura el aviso de una estrella ganada.
const STAR_NOTICE_SECONDS: float = 6.0
## Cuánto dura el aviso de una partida cargada con avisos.
const LOAD_NOTICE_SECONDS: float = 8.0

var state: GameState
## Todas las plantas (la actual en color, la de debajo atenuada).
var level_stack: LevelStack
## La LevelView de la planta que se ve (cambia con la planta).
var level_view: LevelView
var camera: IsoCamera
var room_overlay: RoomOverlay
var cursor: CellCursor
var entrance_layer: EntranceLayer
var agents_layer: AgentsLayer
var piles_layer: PilesLayer
var furniture_layer: FurnitureLayer
var agent_info_panel: AgentInfoPanel
var shape_preview: ShapePreview
var furniture_preview: FurniturePreview
var build_controller: BuildController
var hud: CanvasLayer
var toolbar: BuildToolbar
var room_info_panel: RoomInfoPanel
var clock_label: ClockLabel
var hotel_status_label: HotelStatusLabel
var wall_mode_bar: WallModeBar
var floor_bar: FloorBar
var money_button: MoneyButton
var reputation_button: ReputationButton
var reputation_panel: ReputationPanel
var stars_button: StarsButton
var stars_panel: StarsPanel
var victory_panel: VictoryPanel
var staff_button: Button
var inventory_button: Button
## «Ayuda [F1]»: abre la ventana de atajos.
var help_button: Button
## La cámara sigue la escala de la ventana (para que el mapa se vea igual con cualquier escala de la
## interfaz) y la velocidad elegida en Opciones.
func _apply_display() -> void:
	if camera == null or not is_inside_tree():
		return
	camera.set_ui_scale(get_window().content_scale_factor)
	camera.speed_factor = DisplaySettings.current().camera_speed


## El bloque de arriba a la derecha: estrellas y reloj, saldo, botones de los paneles y resumen.
var right_panel: PanelContainer
## La fila de abajo: planta, «Al quitar» y paredes.
var bottom_bar: BottomBar
# La fila de botones de los paneles (Reputación, Personal, Inventario, Ayuda): salta de línea si el
# bloque de la derecha no cabe a lo ancho (escala de la interfaz grande).
var _panels_row: HFlowContainer
var staff_panel: StaffPanel
var schedule_editor: ScheduleEditor
var finance_panel: FinancePanel
var notice_label: NoticeLabel
var removal_mode_bar: RemovalModeBar
var inventory_panel: InventoryPanel
## La ventana de atajos (F1, `?` o el botón «Ayuda»).
var shortcuts_panel: ShortcutsPanel
## Dónde se guardan las partidas (las pruebas lo cambian para no tocar las del jugador).
var save_directory: String = SaveGame.SAVE_DIR
## Si se guarda sola, en la ranura de autoguardado, al empezar cada día de juego.
var autosave_enabled: bool = true
var _autosave_day: int = 0
## Ranura de partida en la que guarda F5 y que carga F9 (la elige la pantalla de inicio). Vacía tras
## cargar el autoguardado desde el menú: entonces F5 abre el menú de pausa para elegir ranura.
var current_slot: StringName = SaveGame.MANUAL_SLOT
## Estado con el que empezar (lo pone la pantalla de inicio al cargar una partida); null = nueva.
var initial_state: GameState = null
## Aviso que mostrar al empezar (los avisos de la partida cargada desde la pantalla de inicio).
var initial_notice: String = ""
var pause_menu: PauseMenu
## Los sonidos de la partida (los reproduce HotelAudio, que vive aparte, en la raíz).
var game_audio: GameAudio


func _ready() -> void:
	RenderingServer.set_default_clear_color(BACKGROUND_COLOR)
	var new_game: bool = initial_state == null
	state = initial_state if initial_state != null else GameState.new_hotel_game()
	initial_state = null
	_build()
	# En una partida nueva el panel de metas empieza abierto: es la guía de primeros pasos.
	if new_game and state.stars.enabled:
		stars_panel.set_open(true)
	if not initial_notice.is_empty():
		notice_label.show_notice("Partida cargada (%s)" % initial_notice, LOAD_NOTICE_SECONDS)
		initial_notice = ""


## Crea todo lo visual (y sus conexiones) a partir de `state`. Se llama al empezar y al cargar una
## partida, que sustituye a `state` y lo reconstruye todo (la vista no guarda estado de juego).
func _build() -> void:
	level_stack = LevelStack.new()
	add_child(level_stack)
	level_stack.setup(state)
	entrance_layer = level_stack.get_entrance_layer()
	agents_layer = level_stack.get_agents_layer()
	_sync_level_layers()

	cursor = CellCursor.new()
	add_child(cursor)
	cursor.setup(state.grid, level_stack.current_level)

	shape_preview = ShapePreview.new()
	add_child(shape_preview)

	furniture_preview = FurniturePreview.new()
	add_child(furniture_preview)

	build_controller = BuildController.new()
	add_child(build_controller)
	build_controller.setup(state, cursor, shape_preview, level_stack.current_level, furniture_preview)

	camera = IsoCamera.new()
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	add_child(camera)
	camera.set_bounds(IsoProjection.map_world_bounds(state.grid.size).grow(CAMERA_MARGIN))
	_apply_display()
	if not DisplaySettings.current().changed.is_connected(_apply_display):
		DisplaySettings.current().changed.connect(_apply_display)

	hud = CanvasLayer.new()
	add_child(hud)
	toolbar = BuildToolbar.new()
	toolbar.position = Vector2(HUD_MARGIN, HUD_MARGIN)
	toolbar.add_theme_stylebox_override("panel", MenuStyle.hud_panel())
	hud.add_child(toolbar)
	toolbar.setup(build_controller, state.room_types, state.furniture, state.stars, state.grid.elevator_types,
			state.build.is_elevator_unlocked, state.build.history)
	toolbar.undo_requested.connect(undo_build)
	toolbar.redo_requested.connect(redo_build)

	room_info_panel = RoomInfoPanel.new()
	hud.add_child(room_info_panel)
	room_info_panel.setup(state.rooms, state.guests.occupancy, state.staff, state.guests.cleanliness,
			state.grid, state.guests.needs, state.guest_rules)

	agent_info_panel = AgentInfoPanel.new()
	hud.add_child(agent_info_panel)
	agent_info_panel.setup(state.agents, state.guests, state.staff, state.staff_rules)
	build_controller.agent_selected.connect(_on_agent_selected)

	# La habitación bajo el cursor se resalta y se describe en el panel.
	cursor.hover_changed.connect(_refresh_hovered_room)
	state.rooms.room_created.connect(_on_room_event)
	state.rooms.room_changed.connect(_on_room_event)
	state.rooms.room_removed.connect(_on_room_event)
	state.rooms.room_type_changed.connect(_on_room_event)

	_build_right_panel()

	finance_panel = FinancePanel.new()
	hud.add_child(finance_panel)
	finance_panel.setup(state.ledger, state.clock)
	money_button.pressed.connect(toggle_center_panel.bind(finance_panel))

	reputation_panel = ReputationPanel.new()
	hud.add_child(reputation_panel)
	reputation_panel.setup(state.reputation)
	reputation_button.pressed.connect(toggle_center_panel.bind(reputation_panel))

	stars_panel = StarsPanel.new()
	hud.add_child(stars_panel)
	stars_panel.setup(state.stars, state.furniture, state.room_types, state.staff_rules)
	stars_panel.set_top_anchor(toolbar)
	stars_button.pressed.connect(stars_panel.toggle)

	# La pantalla de final, encima de los paneles (se añade después): sale al ganar la última estrella.
	victory_panel = VictoryPanel.new()
	hud.add_child(victory_panel)
	victory_panel.setup(state)

	notice_label = NoticeLabel.new()
	hud.add_child(notice_label)
	notice_label.setup()
	state.build.funds_insufficient.connect(_on_funds_insufficient)
	state.stars.goal_completed.connect(_on_goal_completed)
	state.stars.star_earned.connect(_on_star_earned)

	# La fila de abajo: planta, «Al quitar» y paredes.
	floor_bar = FloorBar.new()
	floor_bar.setup(level_stack.get_levels(), level_stack.current_level)
	floor_bar.level_selected.connect(set_level)
	level_stack.level_changed.connect(_on_level_changed)
	_autosave_day = state.clock.get_day()

	removal_mode_bar = RemovalModeBar.new()
	removal_mode_bar.setup(state.inventory.removal_mode)
	removal_mode_bar.mode_selected.connect(_on_removal_mode_selected)
	state.inventory.removal_mode_changed.connect(removal_mode_bar.set_mode)

	wall_mode_bar = WallModeBar.new()
	wall_mode_bar.setup(level_stack.get_wall_mode())
	wall_mode_bar.mode_selected.connect(level_stack.set_wall_mode)
	level_stack.wall_mode_changed.connect(wall_mode_bar.set_mode)

	bottom_bar = BottomBar.new()
	hud.add_child(bottom_bar)
	bottom_bar.setup([floor_bar, removal_mode_bar, wall_mode_bar] as Array[Control])

	inventory_panel = InventoryPanel.new()
	hud.add_child(inventory_panel)
	inventory_panel.setup(state.inventory, state.economy, state.rules, state.storage, state.piles, state.staff)
	inventory_button.pressed.connect(toggle_center_panel.bind(inventory_panel))

	# Personal: el panel (botón «Personal» o tecla P) y el editor de horario. Los rechazos de la
	# simulación salen como avisos.
	staff_panel = StaffPanel.new()
	hud.add_child(staff_panel)
	staff_panel.setup(state.staff, state.staff_rules, state.clock, state.inventory, state.piles)
	schedule_editor = ScheduleEditor.new()
	hud.add_child(schedule_editor)
	schedule_editor.setup(state.staff, state.staff_rules)
	staff_panel.set_top_anchor(right_panel)
	staff_panel.top_changed.connect(schedule_editor.set_top)
	staff_button.pressed.connect(toggle_staff_panel)
	staff_panel.close_requested.connect(toggle_staff_panel)
	staff_panel.schedule_requested.connect(schedule_editor.open)
	state.staff.hire_failed.connect(_on_hire_failed)
	state.staff.schedule_rejected.connect(_on_schedule_rejected)

	shortcuts_panel = ShortcutsPanel.new()
	hud.add_child(shortcuts_panel)
	shortcuts_panel.setup()
	help_button.pressed.connect(toggle_center_panel.bind(shortcuts_panel))
	_add_tooltips()

	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.setup(self)

	game_audio = GameAudio.new()
	add_child(game_audio)
	game_audio.setup(state, level_stack.current_level, HotelAudio.ensure(get_tree()).play_effect)


## El bloque de arriba a la derecha (crece hacia la izquierda, filas alineadas a la derecha):
## estrellas y reloj; saldo; Reputación, Personal, Inventario y Ayuda; y el resumen del hotel.
func _build_right_panel() -> void:
	right_panel = PanelContainer.new()
	right_panel.anchor_left = 1.0
	right_panel.anchor_right = 1.0
	right_panel.offset_left = -HUD_MARGIN
	right_panel.offset_right = -HUD_MARGIN
	right_panel.offset_top = HUD_MARGIN
	right_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE # el mapa de debajo sigue recibiendo clics
	right_panel.add_theme_stylebox_override("panel", MenuStyle.hud_panel())
	hud.add_child(right_panel)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 0)
	right_panel.add_child(rows)

	var top_row: HBoxContainer = _hud_row(rows)
	stars_button = StarsButton.new()
	top_row.add_child(stars_button)
	stars_button.setup(state.stars)
	clock_label = ClockLabel.new()
	clock_label.custom_minimum_size.x = CLOCK_MIN_WIDTH
	clock_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(clock_label)
	clock_label.setup(state.clock)

	var money_row: HBoxContainer = _hud_row(rows)
	money_button = MoneyButton.new()
	money_row.add_child(money_button)
	money_button.setup(state.ledger, state.clock)

	var panels_row := HFlowContainer.new()
	panels_row.alignment = FlowContainer.ALIGNMENT_END
	panels_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panels_row.add_theme_constant_override("h_separation", HUD_ROW_SEPARATION)
	rows.add_child(panels_row)
	_panels_row = panels_row
	reputation_button = ReputationButton.new()
	panels_row.add_child(reputation_button)
	reputation_button.setup(state.reputation)
	staff_button = _hud_button(panels_row, "Personal [P]")
	inventory_button = _hud_button(panels_row, "Inventario [I]")
	help_button = _hud_button(panels_row, "Ayuda [F1]")

	hotel_status_label = HotelStatusLabel.new()
	# Las líneas largas se parten al ancho del bloque (el de las filas de botones), así el bloque no
	# crece hacia la barra de herramientas.
	hotel_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(hotel_status_label)
	hotel_status_label.setup(state, LEVEL)


func _hud_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", HUD_ROW_SEPARATION)
	parent.add_child(row)
	return row


func _hud_button(parent: Control, text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
	parent.add_child(button)
	return button


## Abre o cierra uno de los paneles del centro (finanzas, inventario, opiniones, atajos): abrir uno
## cierra los demás, que se taparían entre sí.
func toggle_center_panel(panel: Control) -> void:
	var opening: bool = not panel.visible
	for other: Control in _center_panels():
		if other != panel and other.visible:
			other.call("set_open", false)
	panel.call("set_open", opening)


func _center_panels() -> Array[Control]:
	var panels: Array[Control] = [finance_panel, inventory_panel, reputation_panel, shortcuts_panel]
	return panels


## Deshace la última orden de construcción (Ctrl+Z o el botón) y lo cuenta en un aviso. No hace nada
## a mitad de un arrastre.
func undo_build() -> void:
	if build_controller.is_dragging():
		return
	notice_label.show_notice(UndoTexts.result_notice(state.undo_build(), true))


## Rehace la última orden deshecha (Ctrl+Y, Ctrl+Mayús+Z o el botón).
func redo_build() -> void:
	if build_controller.is_dragging():
		return
	notice_label.show_notice(UndoTexts.result_notice(state.redo_build(), false))


## Las ayudas al pasar el ratón que dependen de la partida (las de cada panel las pone el panel).
func _add_tooltips() -> void:
	staff_button.tooltip_text = HelpTexts.panel_tip("Contratar, despedir y horarios", "P")
	inventory_button.tooltip_text = HelpTexts.panel_tip("Inventario de piezas", "I")
	help_button.tooltip_text = HelpTexts.panel_tip("Atajos de teclado", "F1")
	clock_label.mouse_filter = Control.MOUSE_FILTER_PASS
	clock_label.tooltip_text = "Día y hora del juego\n[Espacio] pausa   [1] [2] [3] velocidad"
	toolbar.undo_preview = _undo_tip


## La ayuda de Deshacer o Rehacer con lo que haría ahora (la pide la barra al pasar el ratón).
func _undo_tip(undoing: bool) -> String:
	var preview: BuildCommands.UndoResult = state.build.preview_undo() if undoing else state.build.preview_redo()
	return HelpTexts.undo_tip(preview, undoing)


## Encaja el HUD en el tamaño de la vista: el bloque de la derecha no llega a la barra (su fila de
## botones salta de línea si hace falta) y los paneles del centro se centran en el hueco libre entre
## lo de arriba y la fila de abajo.
func _layout_hud() -> void:
	var view: Vector2 = get_viewport().get_visible_rect().size
	var natural: float = 0.0
	var buttons: Array[Node] = _panels_row.get_children()
	for button: Node in buttons:
		natural += (button as Control).get_combined_minimum_size().x
	natural += HUD_ROW_SEPARATION * maxi(buttons.size() - 1, 0)
	var available: float = view.x - toolbar.size.x - HUD_MARGIN * 3.0 - RIGHT_PANEL_PADDING
	var width: float = clampf(available, 0.0, natural)
	if not is_equal_approx(_panels_row.custom_minimum_size.x, width):
		_panels_row.custom_minimum_size.x = width
	var top: float = maxf(toolbar.get_global_rect().end.y, right_panel.get_global_rect().end.y) + HUD_MARGIN
	var bottom: float = bottom_bar.get_global_rect().position.y - HUD_MARGIN
	var shift: float = (top + bottom - view.y) * 0.5
	for panel: Control in _center_panels():
		if panel.visible and not is_equal_approx(panel.offset_top, shift):
			panel.offset_top = shift
			panel.offset_bottom = shift


func _process(delta: float) -> void:
	_layout_hud()
	state.tick(delta)
	var day: int = state.clock.get_day()
	if day != _autosave_day:
		_autosave_day = day
		if autosave_enabled:
			var error: String = SaveGame.save_slot(state, SaveGame.AUTO_SLOT, save_directory)
			if not error.is_empty():
				notice_label.show_notice("No se pudo autoguardar: %s" % error)


## Guarda la partida en una ranura. Devuelve true si fue bien.
func save_game(slot: StringName = SaveGame.MANUAL_SLOT) -> bool:
	var error: String = SaveGame.save_slot(state, slot, save_directory)
	if error.is_empty():
		notice_label.show_notice("Partida guardada")
		return true
	notice_label.show_notice("No se pudo guardar: %s" % error)
	return false


## Carga una ranura: construye el estado aparte y, solo si es válido, sustituye al actual y rehace
## la vista. Se conservan la cámara y el modo de paredes. Devuelve true si cargó.
func load_game(slot: StringName = SaveGame.MANUAL_SLOT) -> bool:
	var result: SaveGame.LoadResult = SaveGame.load_slot(slot, state.rules, state.room_types, save_directory,
			state.staff_rules, null, state.guest_rules)
	if not result.is_ok():
		notice_label.show_notice("No se pudo cargar: %s" % result.errors[0], 5.0)
		return false
	var camera_position: Vector2 = camera.position
	var camera_zoom: Vector2 = camera.zoom
	var wall_mode: WallViewMode.Mode = level_stack.get_wall_mode()
	var level: int = level_stack.current_level
	for child in get_children():
		remove_child(child)
		child.queue_free()
	state = result.state
	_build()
	camera.position = camera_position
	camera.zoom = camera_zoom
	level_stack.set_wall_mode(wall_mode)
	set_level(level)
	var message: String = "Partida cargada" if slot == SaveGame.MANUAL_SLOT else "Autoguardado cargado"
	if not result.warnings.is_empty():
		message += " (%s)" % SaveSlotTexts.load_warnings_text(result.warnings)
	notice_label.show_notice(message)
	return true


## Abre o cierra el panel de personal; al cerrarlo se cierra también el editor de horario.
func toggle_staff_panel() -> void:
	staff_panel.toggle()
	if not staff_panel.is_open():
		schedule_editor.close()


func _on_hire_failed(reason: String) -> void:
	notice_label.show_notice("No se puede contratar: %s" % _lower_first(reason))


func _on_schedule_rejected(_staff_id: int, reason: String) -> void:
	notice_label.show_notice("Horario rechazado: %s" % _lower_first(reason))


static func _lower_first(text: String) -> String:
	return text.substr(0, 1).to_lower() + text.substr(1)


func _on_removal_mode_selected(mode: Inventory.RemovalMode) -> void:
	state.inventory.removal_mode = mode


func _on_funds_insufficient(required_balance: int, balance: int) -> void:
	notice_label.show_notice(MoneyTexts.insufficient_text(required_balance, balance))


func _on_goal_completed(star: int, goal_index: int) -> void:
	var level: StarLevel = state.stars.get_levels().get_level(star)
	if level == null or goal_index < 0 or goal_index >= level.goals.size():
		return
	notice_label.show_notice(StarTexts.goal_completed_notice(level.goals[goal_index], state.room_types,
			state.staff_rules))


func _on_star_earned(stars: int) -> void:
	var level: StarLevel = state.stars.get_levels().get_level(stars)
	var reward: int = level.reward if level != null else 0
	notice_label.show_notice(StarTexts.star_earned_notice(stars, StarTexts.unlocked_by(stars, state.furniture),
			reward, state.stars.max_stars()), STAR_NOTICE_SECONDS)
	if state.stars.is_complete():
		victory_panel.open()


func _on_agent_selected(agent_id: int) -> void:
	agents_layer.set_selected(agent_id)
	agent_info_panel.show_agent(agent_id)


func _on_room_event(_room: Room) -> void:
	_refresh_hovered_room()


## Muestra otra planta (si existe): la vista, el cursor y la construcción pasan a ella.
func set_level(level: int) -> void:
	level_stack.set_current_level(level)


## La planta de encima (`step` 1) o de debajo (−1) de la actual que exista, o la actual.
func _neighbour_level(step: int) -> int:
	var levels: Array[int] = level_stack.get_levels()
	var index: int = levels.find(level_stack.current_level) + step
	return levels[clampi(index, 0, levels.size() - 1)]


func _on_level_changed(level: int) -> void:
	_sync_level_layers()
	cursor.set_level(level)
	build_controller.set_level(level)
	floor_bar.set_current(level)
	if game_audio != null:
		game_audio.set_level(level)
	_refresh_hovered_room()


## Las capas de la planta actual (las que usan los paneles y las comprobaciones).
func _sync_level_layers() -> void:
	var level: int = level_stack.current_level
	level_view = level_stack.get_level_view(level)
	room_overlay = level_stack.get_room_overlay()
	piles_layer = level_stack.get_piles_layer(level)
	furniture_layer = level_stack.get_furniture_layer(level)


func _refresh_hovered_room() -> void:
	var room: Room = null
	var elevator_text: String = ""
	if cursor.is_hovering:
		room = state.rooms.get_room_at(cursor.hover_cell, level_stack.current_level)
		var elevator: Elevator = state.grid.get_elevator_at(cursor.hover_cell, level_stack.current_level)
		if elevator != null:
			elevator_text = ElevatorTexts.describe(elevator, state.elevators)
	room_overlay.set_hovered_room(room)
	room_info_panel.show_room(room, elevator_text)


## Atajos: Espacio pausa/reanuda el reloj; 1, 2 y 3 eligen la velocidad; C cambia el modo de
## visualización de las paredes; RePág y AvPág suben y bajan de planta; F abre y cierra las finanzas;
## I el inventario; P el personal; O las opiniones de los huéspedes; G las metas de la siguiente
## estrella;
## V alterna entre vender y guardar lo que se quita; F5 guarda la partida en su ranura, F9 la carga
## y Mayús+F9 carga el autoguardado. Esc (cuando no cancela nada de la construcción) lo atiende
## PauseMenu.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	# `?` (según el teclado, con Mayús): la ventana de atajos, como F1.
	if key.unicode == "?".unicode_at(0):
		toggle_center_panel(shortcuts_panel)
		return
	if key.ctrl_pressed and (key.keycode == KEY_Z or key.keycode == KEY_Y):
		if key.keycode == KEY_Y or key.shift_pressed:
			redo_build()
		else:
			undo_build()
		return
	match key.keycode:
		KEY_F1:
			toggle_center_panel(shortcuts_panel)
		KEY_F:
			toggle_center_panel(finance_panel)
		KEY_F5:
			if current_slot.is_empty():
				pause_menu.open_save_picker()
			else:
				save_game(current_slot)
		KEY_F9:
			load_game(SaveGame.AUTO_SLOT if key.shift_pressed else current_slot)
		KEY_I:
			toggle_center_panel(inventory_panel)
		KEY_P:
			toggle_staff_panel()
		KEY_O:
			toggle_center_panel(reputation_panel)
		KEY_G:
			stars_panel.toggle()
		KEY_V:
			if not key.ctrl_pressed:
				state.inventory.removal_mode = (Inventory.RemovalMode.STORE
						if state.inventory.removal_mode == Inventory.RemovalMode.SELL
						else Inventory.RemovalMode.SELL)
		KEY_C:
			if not key.ctrl_pressed:
				level_stack.set_wall_mode(WallViewMode.next(level_stack.get_wall_mode()))
		KEY_PAGEUP:
			set_level(_neighbour_level(1))
		KEY_PAGEDOWN:
			set_level(_neighbour_level(-1))
		KEY_SPACE:
			state.clock.toggle_pause()
		KEY_1:
			state.clock.set_speed(GameClock.Speed.X1)
		KEY_2:
			state.clock.set_speed(GameClock.Speed.X2)
		KEY_3:
			state.clock.set_speed(GameClock.Speed.X3)
