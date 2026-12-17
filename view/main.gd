class_name HotelGame
extends Node2D
## Escena principal: crea la simulación y la conecta con la vista. Se construye por código.

## La planta de las entradas (la calle); también la que se ve al empezar.
const LEVEL: int = 0
const BACKGROUND_COLOR: Color = Color(0.09, 0.10, 0.12)
const CAMERA_MARGIN: float = 200.0 # cuánto puede salirse la cámara del mapa
const HUD_MARGIN: float = 8.0
const CLOCK_LABEL_WIDTH: float = 240.0
const STATUS_LABEL_WIDTH: float = 520.0
const MONEY_ROW_HEIGHT: float = 30.0 # la fila del saldo, entre el reloj y el resumen del hotel
const MONEY_ROW_SEPARATION: int = 8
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
var staff_panel: StaffPanel
var schedule_editor: ScheduleEditor
var finance_panel: FinancePanel
var notice_label: NoticeLabel
var removal_mode_bar: RemovalModeBar
var inventory_panel: InventoryPanel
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

	hud = CanvasLayer.new()
	add_child(hud)
	toolbar = BuildToolbar.new()
	toolbar.position = Vector2(HUD_MARGIN, HUD_MARGIN)
	hud.add_child(toolbar)
	toolbar.setup(build_controller, state.room_types, state.furniture, state.stars, state.grid.elevator_types,
			state.build.is_elevator_unlocked)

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

	clock_label = ClockLabel.new()
	clock_label.anchor_left = 1.0
	clock_label.anchor_right = 1.0
	clock_label.offset_left = -CLOCK_LABEL_WIDTH - HUD_MARGIN
	clock_label.offset_right = -HUD_MARGIN
	clock_label.offset_top = HUD_MARGIN
	hud.add_child(clock_label)
	clock_label.setup(state.clock)
	# Las estrellas, en la fila del reloj (a su izquierda): en la del saldo no caben.
	stars_button = StarsButton.new()
	stars_button.anchor_left = 1.0
	stars_button.anchor_right = 1.0
	stars_button.offset_right = -CLOCK_LABEL_WIDTH - HUD_MARGIN
	stars_button.offset_left = stars_button.offset_right
	stars_button.offset_top = HUD_MARGIN - 4.0
	stars_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hud.add_child(stars_button)
	stars_button.setup(state.stars)

	hotel_status_label = HotelStatusLabel.new()
	hotel_status_label.anchor_left = 1.0
	hotel_status_label.anchor_right = 1.0
	hotel_status_label.offset_left = -STATUS_LABEL_WIDTH - HUD_MARGIN
	hotel_status_label.offset_right = -HUD_MARGIN
	hotel_status_label.offset_top = HUD_MARGIN + 28.0 + MONEY_ROW_HEIGHT
	hud.add_child(hotel_status_label)
	hotel_status_label.setup(state, LEVEL)

	# La fila del saldo: el botón «Personal» y, a su derecha, el saldo (cada uno de su tamaño).
	var money_row := HBoxContainer.new()
	money_row.anchor_left = 1.0
	money_row.anchor_right = 1.0
	money_row.offset_left = -STATUS_LABEL_WIDTH - HUD_MARGIN
	money_row.offset_right = -HUD_MARGIN
	money_row.offset_top = HUD_MARGIN + 24.0
	money_row.alignment = BoxContainer.ALIGNMENT_END
	money_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	money_row.add_theme_constant_override("separation", MONEY_ROW_SEPARATION)
	hud.add_child(money_row)
	staff_button = Button.new()
	staff_button.text = "Personal [P]"
	staff_button.focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
	staff_button.tooltip_text = "Contratar, despedir y horarios (P)"
	money_row.add_child(staff_button)
	reputation_button = ReputationButton.new()
	money_row.add_child(reputation_button)
	reputation_button.setup(state.reputation)
	money_button = MoneyButton.new()
	money_row.add_child(money_button)
	money_button.setup(state.ledger, state.clock)

	finance_panel = FinancePanel.new()
	hud.add_child(finance_panel)
	finance_panel.setup(state.ledger, state.clock)
	money_button.pressed.connect(finance_panel.toggle)

	reputation_panel = ReputationPanel.new()
	hud.add_child(reputation_panel)
	reputation_panel.setup(state.reputation)
	reputation_button.pressed.connect(reputation_panel.toggle)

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

	wall_mode_bar = WallModeBar.new()
	hud.add_child(wall_mode_bar)
	wall_mode_bar.setup(level_stack.get_wall_mode())
	wall_mode_bar.mode_selected.connect(level_stack.set_wall_mode)
	level_stack.wall_mode_changed.connect(wall_mode_bar.set_mode)

	floor_bar = FloorBar.new()
	hud.add_child(floor_bar)
	floor_bar.setup(level_stack.get_levels(), level_stack.current_level)
	floor_bar.level_selected.connect(set_level)
	level_stack.level_changed.connect(_on_level_changed)
	_autosave_day = state.clock.get_day()

	removal_mode_bar = RemovalModeBar.new()
	hud.add_child(removal_mode_bar)
	removal_mode_bar.setup(state.inventory.removal_mode)
	removal_mode_bar.mode_selected.connect(_on_removal_mode_selected)
	state.inventory.removal_mode_changed.connect(removal_mode_bar.set_mode)

	inventory_panel = InventoryPanel.new()
	hud.add_child(inventory_panel)
	inventory_panel.setup(state.inventory, state.economy, state.rules, state.storage, state.piles, state.staff)

	# Personal: el panel (botón «Personal» o tecla P) y el editor de horario. Los rechazos de la
	# simulación salen como avisos.
	staff_panel = StaffPanel.new()
	hud.add_child(staff_panel)
	staff_panel.setup(state.staff, state.staff_rules, state.clock, state.inventory, state.piles)
	schedule_editor = ScheduleEditor.new()
	hud.add_child(schedule_editor)
	schedule_editor.setup(state.staff, state.staff_rules)
	staff_panel.set_top_anchor(hotel_status_label)
	staff_panel.top_changed.connect(schedule_editor.set_top)
	staff_button.pressed.connect(toggle_staff_panel)
	staff_panel.close_requested.connect(toggle_staff_panel)
	staff_panel.schedule_requested.connect(schedule_editor.open)
	state.staff.hire_failed.connect(_on_hire_failed)
	state.staff.schedule_rejected.connect(_on_schedule_rejected)

	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.setup(self)

	game_audio = GameAudio.new()
	add_child(game_audio)
	game_audio.setup(state, level_stack.current_level, HotelAudio.ensure(get_tree()).play_effect)


func _process(delta: float) -> void:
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
	match key.keycode:
		KEY_F:
			finance_panel.toggle()
		KEY_F5:
			if current_slot.is_empty():
				pause_menu.open_save_picker()
			else:
				save_game(current_slot)
		KEY_F9:
			load_game(SaveGame.AUTO_SLOT if key.shift_pressed else current_slot)
		KEY_I:
			inventory_panel.toggle()
		KEY_P:
			toggle_staff_panel()
		KEY_O:
			reputation_panel.toggle()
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
