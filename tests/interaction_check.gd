extends SceneTree
## Verificación de entrada con ventana real (no es un test headless; necesita GPU):
##   godot --path . --script res://tests/interaction_check.gd -- <captura.png>
## Inyecta eventos de ratón/teclado en la escena principal y comprueba cámara, cursor y
## construcción de extremo a extremo. Imprime OK / FALLO por cada comprobación.

const TEST_SAVE_DIR: String = "user://test_saves"
const TEST_SETTINGS_DIR: String = "user://test_check_settings"
## Celdas de césped libres para las comprobaciones de deshacer (arriba a la derecha del mapa).
const UNDO_CELLS: Array[Vector2i] = [Vector2i(27, 2), Vector2i(28, 2), Vector2i(29, 2)]

var _main: Node
var _failures: int = 0


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	# En silencio (Master; los ajustes del jugador van en Music y Effects y no se tocan).
	AudioServer.set_bus_mute(0, true)
	# Ajustes de pantalla de prueba (ni se leen ni se escriben los del jugador).
	DisplaySettings.set_current(DisplaySettings.load_from(TEST_SETTINGS_DIR))
	_main = load("res://view/main.tscn").instantiate()
	_main.save_directory = TEST_SAVE_DIR # las pruebas no tocan las partidas del jugador
	root.add_child(_main)
	await _frames(2)
	# Construir cuesta dinero: las comprobaciones largas parten de mucho saldo. Las de economía
	# (al final) lo ajustan a lo que necesiten.
	_main.state.ledger.record(Ledger.Category.SALE, 10000000, "fondos de prueba")
	# Partida nueva: el panel de metas empieza abierto. Después se fijan las 5 estrellas para que las
	# comprobaciones de siempre puedan colocar cualquier mueble (`_check_stars` las baja a mano).
	await _check_stars_guide()
	_main.state.stars.debug_set_stars(5)
	_main.toolbar.refresh_locks()

	await _check_hover()
	await _check_camera()
	await _check_build()
	await _check_shapes()
	await _check_types()
	await _check_agents()
	await _check_furniture()
	await _check_reviews()
	await _check_guests()
	await _check_staff()
	await _check_cleaning()
	await _check_wall_modes()
	await _check_economy()
	await _check_inventory()
	await _check_hauling()
	await _check_exterior()
	await _check_stars()
	await _check_floors()
	await _check_saves()
	await _check_audio()
	await _check_undo()
	await _check_help()
	await _check_layout()
	await _check_ui_scale()
	await _check_clock()

	# Capturas del resaltado: modo celda (args[0]) y modo arista (args[1]).
	_main.cursor.edge_mode = false
	await _move_mouse_to_grid(Vector2(14.5, 12.5))
	_save(args, 1)
	_main.cursor.edge_mode = true
	await _move_mouse_to_grid(Vector2(14.5, 12.08))
	_save(args, 2)
	_clean_saves()
	print("")
	print("%d fallos" % _failures)
	quit(1 if _failures > 0 else 0)


# --- Comprobaciones ---------------------------------------------------------------------

func _check_hover() -> void:
	print("== hover")
	var cursor: CellCursor = _main.cursor
	# Centro de una celda cualquiera.
	var target := Vector2i(13, 11)
	await _move_mouse_to_grid(Vector2(target) + Vector2(0.5, 0.5))
	_check(cursor.is_hovering and cursor.hover_cell == target, "celda bajo el cursor = %s (obtenida %s)" % [str(target), str(cursor.hover_cell)])

	# Cerca de la esquina de otra celda: debe resolver la celda correcta y su arista más cercana.
	await _move_mouse_to_grid(Vector2(13.5, 11.08))
	_check(cursor.hover_cell == Vector2i(13, 11), "celda con el cursor cerca del borde norte")
	_check(cursor.hover_edge.is_equal(Edge.new(Vector2i(13, 11), Edge.Axis.X)), "arista norte de (13,11)")

	await _move_mouse_to_grid(Vector2(13.93, 11.5))
	_check(cursor.hover_edge.is_equal(Edge.new(Vector2i(14, 11), Edge.Axis.Y)), "arista este de (13,11) = oeste de (14,11)")

	# Fuera del mapa.
	await _move_mouse_to_grid(Vector2(-3.5, 4.5))
	_check(not cursor.is_hovering, "fuera del mapa no hay celda señalada")


func _check_camera() -> void:
	print("== camara")
	var camera: IsoCamera = _main.camera
	var vp: Vector2 = root.get_visible_rect().size

	# Zoom con la rueda: el punto del mundo bajo el cursor no se mueve.
	var cursor_pos := Vector2(900, 200)
	await _send_mouse_motion(cursor_pos)
	var world_before: Vector2 = camera.screen_to_world(cursor_pos, vp)
	var zoom_before: float = camera.zoom.x
	await _send_wheel(cursor_pos, MOUSE_BUTTON_WHEEL_UP)
	await _send_wheel(cursor_pos, MOUSE_BUTTON_WHEEL_UP)
	var world_after: Vector2 = camera.screen_to_world(cursor_pos, vp)
	_check(camera.zoom.x > zoom_before, "la rueda arriba aumenta el zoom (%.2f -> %.2f)" % [zoom_before, camera.zoom.x])
	_check(world_before.distance_to(world_after) < 0.5, "el punto bajo el cursor se mantiene al hacer zoom")

	# Arrastre con el botón central.
	var position_before: Vector2 = camera.position
	await _send_mouse_button(MOUSE_BUTTON_MIDDLE, true, Vector2(600, 400))
	await _send_mouse_motion(Vector2(500, 400), Vector2(-100, 0))
	await _send_mouse_button(MOUSE_BUTTON_MIDDLE, false, Vector2(500, 400))
	_check(camera.position.x > position_before.x, "arrastrar a la izquierda mueve la cámara a la derecha")

	# Teclado: mantener D desplaza la cámara.
	position_before = camera.position
	var key := InputEventKey.new()
	key.physical_keycode = KEY_D
	key.pressed = true
	Input.parse_input_event(key)
	await _frames(10)
	key = InputEventKey.new()
	key.physical_keycode = KEY_D
	key.pressed = false
	Input.parse_input_event(key)
	await _frames(1)
	_check(camera.position.x > position_before.x, "mantener D mueve la cámara a la derecha")

	# Con la cámara ya con zoom y desplazada, la conversión pantalla -> celda debe seguir exacta.
	for target: Vector2i in [Vector2i(3, 20), Vector2i(25, 5), Vector2i(16, 16)]:
		await _move_mouse_to_grid(Vector2(target) + Vector2(0.5, 0.5))
		var cursor: CellCursor = _main.cursor
		_check(cursor.is_hovering and cursor.hover_cell == target, "con zoom %.2f: celda %s (obtenida %s)" % [camera.zoom.x, str(target), str(cursor.hover_cell)])

	# Devolver zoom y posición a un estado cómodo para capturas.
	camera.zoom = Vector2.ONE
	camera.position = IsoProjection.grid_to_world(Vector2(_main.state.grid.size) * 0.5)
	await _frames(2)


func _check_build() -> void:
	print("== construccion")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var vp: Vector2 = root.get_visible_rect().size

	# Sin herramienta, un clic no construye.
	await _click_grid(Vector2(10.5, 10.5), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(10, 10), 0) == CellTypes.FloorType.NONE, "sin herramienta el clic no construye")

	# Suelo: clic y arrastre.
	controller.set_tool(BuildController.Tool.FLOOR)
	await _click_grid(Vector2(10.5, 10.5), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(10, 10), 0) == CellTypes.FloorType.BASIC, "clic izquierdo coloca suelo")
	await _drag_grid([Vector2(10.5, 11.5), Vector2(11.5, 11.5), Vector2(12.5, 11.5)], MOUSE_BUTTON_LEFT)
	var painted: bool = true
	for x in range(10, 13):
		painted = painted and state.grid.get_floor_type(Vector2i(x, 11), 0) == CellTypes.FloorType.BASIC
	_check(painted, "arrastrar pinta tres celdas de suelo seguidas")
	_check(state.grid.get_floor_type(Vector2i(13, 11), 0) == CellTypes.FloorType.NONE, "no pinta de más")
	await _click_grid(Vector2(11.5, 11.5), MOUSE_BUTTON_RIGHT)
	_check(state.grid.get_floor_type(Vector2i(11, 11), 0) == CellTypes.FloorType.NONE, "clic derecho quita suelo")
	_check(state.grid.get_floor_type(Vector2i(10, 11), 0) == CellTypes.FloorType.BASIC, "y deja el resto intacto")

	# Esc deselecciona.
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	await _frames(2)
	_check(controller.current_tool == BuildController.Tool.NONE, "Esc deselecciona la herramienta")

	# Un clic sobre la barra de herramientas no construye (la interfaz lo absorbe).
	controller.set_tool(BuildController.Tool.FLOOR)
	var camera: IsoCamera = _main.camera
	var over_toolbar := Vector2(40, 20)
	camera.position = IsoProjection.grid_to_world(Vector2(5.5, 5.5)) - (over_toolbar - vp * 0.5) / camera.zoom.x
	await _send_mouse_motion(over_toolbar)
	_check(not _main.cursor.is_hovering, "sobre la barra no se resalta ninguna celda")
	await _send_mouse_button(MOUSE_BUTTON_LEFT, true, over_toolbar)
	await _send_mouse_button(MOUSE_BUTTON_LEFT, false, over_toolbar)
	_check(state.grid.get_floor_type(Vector2i(5, 5), 0) == CellTypes.FloorType.NONE, "un clic sobre la barra no construye debajo")
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)

	# Paredes: un baño de 2x2 con ocho clics sobre las aristas del perímetro.
	controller.set_tool(BuildController.Tool.WALL)
	var origin := Vector2i(16, 10)
	var clicks: Array[Vector2] = []
	for i in range(2):
		clicks.append(Vector2(origin) + Vector2(i + 0.5, 0.03)) # norte
		clicks.append(Vector2(origin) + Vector2(i + 0.5, 2 - 0.03)) # sur
		clicks.append(Vector2(origin) + Vector2(0.03, i + 0.5)) # oeste
		clicks.append(Vector2(origin) + Vector2(2 - 0.03, i + 0.5)) # este
	for point: Vector2 in clicks:
		await _click_grid(point, MOUSE_BUTTON_LEFT)
	var expected: Array[Edge] = []
	for i in range(2):
		expected.append(Edge.from_side(origin + Vector2i(i, 0), Edge.Side.NORTH))
		expected.append(Edge.from_side(origin + Vector2i(i, 1), Edge.Side.SOUTH))
		expected.append(Edge.from_side(origin + Vector2i(0, i), Edge.Side.WEST))
		expected.append(Edge.from_side(origin + Vector2i(1, i), Edge.Side.EAST))
	var all_present: bool = true
	for edge: Edge in expected:
		all_present = all_present and state.grid.has_wall(edge, 0)
	_check(all_present, "ocho clics colocan las ocho aristas del perímetro del baño 2x2")
	_check(GridTestHelpers.count_walls(state.grid) == 8, "hay exactamente 8 paredes en el mapa (hay %d) %s" % [GridTestHelpers.count_walls(state.grid), _wall_list(state.grid)])
	_check(GridTestHelpers.flood_fill(state.grid, origin).size() == 4, "el baño encierra exactamente 4 celdas")

	# Arrastrar pinta una línea de paredes; clic derecho quita una (la puerta).
	await _drag_grid([Vector2(20.5, 10.03), Vector2(21.5, 10.03), Vector2(22.5, 10.03)], MOUSE_BUTTON_LEFT)
	_check(GridTestHelpers.count_walls(state.grid) == 11, "arrastrar añade tres paredes (hay %d)" % GridTestHelpers.count_walls(state.grid))
	await _click_grid(Vector2(16.5, 10.03), MOUSE_BUTTON_RIGHT)
	_check(GridTestHelpers.count_walls(state.grid) == 10, "clic derecho quita una pared (la puerta)")
	_check(GridTestHelpers.flood_fill(state.grid, origin).size() > 4, "con la puerta abierta la habitación deja de estar cerrada")

	# Capturas del resultado. Se deja la herramienta de paredes para ver la arista resaltada.
	await _move_mouse_to_grid(Vector2(18.5, 12.03))
	_save_args(0)
	controller.set_tool(BuildController.Tool.NONE)


func _check_shapes() -> void:
	print("== formas")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var preview: ShapePreview = _main.shape_preview
	var walls_before: int = GridTestHelpers.count_walls(state.grid)

	# Suelo con Mayús: rectángulo relleno, con vista previa durante el arrastre.
	controller.set_tool(BuildController.Tool.FLOOR)
	await _begin_drag_grid([_center(Vector2i(4, 20)), _center(Vector2i(6, 21))], MOUSE_BUTTON_LEFT, true)
	_check(preview.is_active() and preview.get_rect() == Rect2i(Vector2i(4, 20), Vector2i(3, 2)), "la vista previa muestra el rectángulo 3x2 mientras se arrastra")
	_check(state.grid.get_floor_type(Vector2i(4, 20), 0) == CellTypes.FloorType.NONE, "no se construye hasta soltar")
	await _end_drag_grid(_center(Vector2i(6, 21)), MOUSE_BUTTON_LEFT, true)
	var filled: int = 0
	for cell: Vector2i in GridShapes.rect_cells(Rect2i(Vector2i(4, 20), Vector2i(3, 2))):
		if state.grid.get_floor_type(cell, 0) == CellTypes.FloorType.BASIC:
			filled += 1
	_check(filled == 6, "Mayús+arrastrar rellena 6 celdas de suelo (%d)" % filled)
	_check(not preview.is_active(), "la vista previa desaparece al soltar")
	_check(state.grid.get_floor_type(Vector2i(7, 20), 0) == CellTypes.FloorType.NONE, "no se sale del rectángulo")

	# Clic derecho con Mayús quita el rectángulo.
	await _drag_grid([_center(Vector2i(4, 20)), _center(Vector2i(6, 21))], MOUSE_BUTTON_RIGHT, true)
	_check(state.grid.get_floor_type(Vector2i(5, 20), 0) == CellTypes.FloorType.NONE, "Mayús+clic derecho quita el rectángulo de suelo")

	# Pared con Mayús: perímetro. El arrastre empieza en la esquina contraria (orden inverso).
	controller.set_tool(BuildController.Tool.WALL)
	await _drag_grid([_center(Vector2i(9, 21)), _center(Vector2i(8, 20))], MOUSE_BUTTON_LEFT, true)
	_check(GridTestHelpers.count_walls(state.grid) == walls_before + 8, "Mayús+arrastrar con Pared dibuja el perímetro (8 paredes)")
	_check(GridTestHelpers.flood_fill(state.grid, Vector2i(8, 20)).size() == 4, "el perímetro 2x2 encierra 4 celdas")
	await _drag_grid([_center(Vector2i(9, 21)), _center(Vector2i(8, 20))], MOUSE_BUTTON_RIGHT, true)
	_check(GridTestHelpers.count_walls(state.grid) == walls_before, "Mayús+clic derecho quita el perímetro")

	# Herramienta Habitación: suelo y paredes de un golpe, y vista previa a mitad de arrastre.
	# La cámara se centra en la zona para que las capturas muestren el resultado.
	var camera: IsoCamera = _main.camera
	camera.position = IsoProjection.grid_to_world(Vector2(8, 24))
	await _frames(3)
	controller.set_tool(BuildController.Tool.ROOM)
	await _begin_drag_grid([_center(Vector2i(4, 24)), _center(Vector2i(6, 26))], MOUSE_BUTTON_LEFT)
	_check(preview.is_active() and preview.get_rect().size == Vector2i(3, 3), "la herramienta Habitación previsualiza 3x3 sin necesitar Mayús")
	_save_args(3)
	await _end_drag_grid(_center(Vector2i(6, 26)), MOUSE_BUTTON_LEFT)
	_check(GridTestHelpers.count_walls(state.grid) == walls_before + 12, "la habitación 3x3 añade 12 paredes")
	_check(GridTestHelpers.flood_fill(state.grid, Vector2i(5, 25)).size() == 9, "y encierra 9 celdas")
	var floors_ok: bool = true
	for cell: Vector2i in GridShapes.rect_cells(Rect2i(Vector2i(4, 24), Vector2i(3, 3))):
		floors_ok = floors_ok and state.grid.get_floor_type(cell, 0) == CellTypes.FloorType.BASIC
	_check(floors_ok, "con suelo en todas sus celdas")

	# Esc a mitad de un arrastre cancela sin construir.
	await _begin_drag_grid([_center(Vector2i(12, 24)), _center(Vector2i(14, 26))], MOUSE_BUTTON_LEFT)
	await _press_key(KEY_ESCAPE)
	_check(not preview.is_active(), "Esc cancela la vista previa")
	await _end_drag_grid(_center(Vector2i(14, 26)), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(13, 25), 0) == CellTypes.FloorType.NONE, "el arrastre cancelado no construye")
	_check(controller.current_tool == BuildController.Tool.ROOM, "el primer Esc solo cancela el arrastre, la herramienta sigue")

	# El registro detecta la habitación recién construida y la vista la muestra.
	var overlay: RoomOverlay = _main.room_overlay
	var built_room: Room = state.rooms.get_room_at(Vector2i(5, 25), 0)
	_check(built_room != null and built_room.get_area() == 9 and built_room.is_rectangular(), "se detecta la habitación 3x3 recién construida")
	_check(overlay.get_room_count() == _count_rooms(state) and overlay.get_room_count() >= 1, "la vista de habitaciones refleja el registro (%d)" % overlay.get_room_count())

	# Puertas: la herramienta Puerta sustituye una pared por una puerta transitable.
	controller.set_tool(BuildController.Tool.DOOR)
	var door_edge: Edge = Edge.from_side(Vector2i(5, 26), Edge.Side.SOUTH)
	await _click_grid(Vector2(5.5, 26.97), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_edge_type(door_edge, 0) == CellTypes.EdgeType.DOOR, "clic con Puerta sobre una pared coloca una puerta")
	_check(GridTestHelpers.count_walls(state.grid) == walls_before + 11, "la puerta sustituye a una de las 12 paredes")
	_check(GridTestHelpers.flood_fill(state.grid, Vector2i(5, 25)).size() > 9, "por la puerta se puede salir de la habitación")
	_check(state.grid.is_room_boundary(Vector2i(5, 26), Vector2i(5, 27), 0), "la puerta sigue separando la habitación")
	await _move_mouse_to_grid(Vector2(5.5, 26.97)) # para que la captura muestre la arista de puerta resaltada
	_save_args(4)

	# Reconstruir la habitación (herramienta Habitación) no tapa la puerta.
	controller.set_tool(BuildController.Tool.ROOM)
	await _drag_grid([_center(Vector2i(4, 24)), _center(Vector2i(6, 26))], MOUSE_BUTTON_LEFT)
	_check(state.grid.has_door(door_edge, 0), "reconstruir la habitación respeta la puerta")

	# Clic derecho con Puerta quita la puerta; con Pared no la toca.
	controller.set_tool(BuildController.Tool.WALL)
	await _click_grid(Vector2(5.5, 26.97), MOUSE_BUTTON_RIGHT)
	_check(state.grid.has_door(door_edge, 0), "clic derecho con Pared no quita puertas")
	controller.set_tool(BuildController.Tool.DOOR)
	await _click_grid(Vector2(5.5, 26.97), MOUSE_BUTTON_RIGHT)
	_check(state.grid.get_edge_type(door_edge, 0) == CellTypes.EdgeType.NONE, "clic derecho con Puerta la quita")

	# Una puerta puesta de nuevo se derriba junto con la habitación.
	await _click_grid(Vector2(5.5, 26.97), MOUSE_BUTTON_LEFT)
	_check(state.grid.has_door(door_edge, 0), "(control) puerta colocada otra vez")
	state.rooms.refresh()
	_check(state.rooms.get_room_at(Vector2i(5, 25), 0).doors.size() == 1, "la habitación registra su puerta")
	controller.set_tool(BuildController.Tool.ROOM)

	# Derribar la habitación con clic derecho.
	await _drag_grid([_center(Vector2i(4, 24)), _center(Vector2i(6, 26))], MOUSE_BUTTON_RIGHT)
	_check(GridTestHelpers.count_walls(state.grid) == walls_before, "clic derecho con Habitación derriba paredes")
	_check(GridTestHelpers.count_edges(state.grid, CellTypes.EdgeType.DOOR) == 0, "y puertas")
	state.rooms.refresh()
	_check(state.rooms.get_room_at(Vector2i(5, 25), 0) == null, "la habitación derribada desaparece del registro")
	_check(state.grid.get_floor_type(Vector2i(5, 25), 0) == CellTypes.FloorType.NONE, "y suelo")
	controller.set_tool(BuildController.Tool.NONE)
	camera.position = IsoProjection.grid_to_world(Vector2(_main.state.grid.size) * 0.5)
	await _frames(3)


func _count_rooms(state: GameState) -> int:
	return state.rooms.get_rooms(0).size()


func _check_types() -> void:
	print("== tipos de habitacion")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var panel: RoomInfoPanel = _main.room_info_panel
	var camera: IsoCamera = _main.camera
	camera.position = IsoProjection.grid_to_world(Vector2(23, 21))
	await _frames(3)

	# Botones de la barra con clics reales: herramienta, des-seleccionar y cambiar de herramienta.
	var floor_button: Button = toolbar.get_tool_button(BuildController.Tool.FLOOR)
	await _click_button(floor_button)
	_check(controller.current_tool == BuildController.Tool.FLOOR and floor_button.button_pressed, "el botón Suelo selecciona la herramienta")
	await _click_button(floor_button)
	_check(controller.current_tool == BuildController.Tool.NONE and not floor_button.button_pressed, "pulsarlo otra vez la deselecciona")
	await _click_button(floor_button)
	# Regresión: cambiar directamente de una herramienta a otra no debe perder la selección.
	var wall_button: Button = toolbar.get_tool_button(BuildController.Tool.WALL)
	await _click_button(wall_button)
	_check(controller.current_tool == BuildController.Tool.WALL and wall_button.button_pressed and not floor_button.button_pressed, "pasar de Suelo a Pared con un clic")
	await _click_button(floor_button)
	_check(controller.current_tool == BuildController.Tool.FLOOR and floor_button.button_pressed, "y de Pared a Suelo")
	# Los tipos están en su fila: «Tipos» la abre sin tipo elegido (y suelta el Suelo).
	await _click_button(toolbar.get_types_toggle())
	var bathroom_button: Button = toolbar.get_type_button(&"bathroom")
	_check(bathroom_button.is_visible_in_tree() and controller.current_tool == BuildController.Tool.NONE,
			"«Tipos» abre la fila de tipos sin ninguno elegido")
	await _click_button(bathroom_button)
	_check(controller.current_tool == BuildController.Tool.TYPE and controller.selected_type_id == &"bathroom", "el botón Baño activa la herramienta Tipo")
	_check(bathroom_button.button_pressed and not floor_button.button_pressed, "y desmarca el botón anterior")

	# Un baño de 2x2 y un dormitorio de 2x3 construidos con la herramienta Habitación.
	controller.set_tool(BuildController.Tool.ROOM)
	await _drag_grid([_center(Vector2i(20, 20)), _center(Vector2i(21, 21))], MOUSE_BUTTON_LEFT)
	await _drag_grid([_center(Vector2i(24, 20)), _center(Vector2i(25, 22))], MOUSE_BUTTON_LEFT)
	state.build.place_door(Edge.from_side(Vector2i(24, 22), Edge.Side.SOUTH), 0)
	await _frames(2)
	_check(state.rooms.get_room_at(Vector2i(20, 20), 0) != null and state.rooms.get_room_at(Vector2i(24, 20), 0) != null, "se detectan el baño y el dormitorio")

	# Asignar el tipo Baño haciendo clic dentro de la habitación.
	await _click_type_button(&"bathroom")
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_LEFT)
	var bathroom: Room = state.rooms.get_room_at(Vector2i(20, 20), 0)
	_check(bathroom.type_id == &"bathroom", "clic con la herramienta Tipo asigna Baño")
	await _move_mouse_to_grid(_center(Vector2i(21, 20)))
	_check(panel.visible, "el panel aparece sobre una habitación")
	var text: String = panel.get_plain_text()
	_check(text.contains("Baño") and text.contains("2×2") and text.contains("Puertas: mínimo 1 (tiene 0)"), "el panel describe el baño y sus requisitos")
	_check(text.contains("No operativa"), "sin puerta el baño no es operativa")
	_check(not state.rooms.get_status(bathroom).is_operational(), "el estado del registro coincide")
	_save_args(5)

	# Con una puerta y sus muebles (inodoro y lavabo) pasa a operativa; el tipo se conserva.
	state.build.place_door(Edge.from_side(Vector2i(20, 20), Edge.Side.NORTH), 0)
	await _frames(3)
	text = panel.get_plain_text()
	_check(text.contains("Puertas: mínimo 1 (tiene 1)") and text.contains("Inodoro: 0/1") and text.contains("No operativa"), "con puerta pero sin muebles sigue sin ser operativa: '%s'" % text)
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(Vector2i(20, 20), 0)), "se amuebla el baño (inodoro y lavabo)")
	await _frames(3)
	text = panel.get_plain_text()
	_check(text.contains("Operativa") and not text.contains("No operativa"), "con puerta y muebles el panel dice Operativa: '%s'" % text)
	_check(state.rooms.get_room_at(Vector2i(20, 20), 0).type_id == &"bathroom", "y el tipo se conserva")

	# Dormitorio: bien asignado al dormitorio, y mal asignado al baño (2x2 es pequeño).
	var bedroom_button: Button = toolbar.get_type_button(&"bedroom")
	await _click_type_button(&"bedroom")
	_check(controller.selected_type_id == &"bedroom" and bedroom_button.button_pressed and not bathroom_button.button_pressed, "cambiar de tipo en la paleta")
	await _click_grid(_center(Vector2i(24, 20)), MOUSE_BUTTON_LEFT)
	_check(state.rooms.get_room_at(Vector2i(24, 20), 0).type_id == &"bedroom", "clic asigna Dormitorio")
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(Vector2i(24, 20), 0)), "se le pone una cama")
	_check(state.rooms.get_status(state.rooms.get_room_at(Vector2i(24, 20), 0)).is_operational(), "el dormitorio de 2x3 con puerta y cama es operativo")
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_LEFT)
	await _frames(2)
	var small_bedroom: Room = state.rooms.get_room_at(Vector2i(20, 20), 0)
	_check(small_bedroom.type_id == &"bedroom" and not state.rooms.get_status(small_bedroom).is_operational(), "un baño de 2x2 como dormitorio no es operativo")
	_check(panel.get_plain_text().contains("Área mínima: 6 celdas (tiene 4)"), "el panel indica el requisito incumplido")
	_save_args(6)

	# Clic derecho quita el tipo; sobre suelo vacío no hace nada.
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_RIGHT)
	_check(state.rooms.get_room_at(Vector2i(20, 20), 0).type_id == &"", "clic derecho quita el tipo")
	await _click_grid(_center(Vector2i(28, 28)), MOUSE_BUTTON_LEFT)
	_check(state.rooms.get_rooms(0).size() == 2, "clic fuera de las habitaciones no hace nada")

	# Esc desmarca la herramienta y el botón.
	await _press_key(KEY_ESCAPE)
	_check(controller.current_tool == BuildController.Tool.NONE and not bedroom_button.button_pressed, "Esc desmarca la herramienta Tipo y su botón")

	# Limpieza para no influir en las comprobaciones siguientes.
	controller.set_tool(BuildController.Tool.ROOM)
	await _drag_grid([_center(Vector2i(20, 20)), _center(Vector2i(21, 21))], MOUSE_BUTTON_RIGHT)
	await _drag_grid([_center(Vector2i(24, 20)), _center(Vector2i(25, 22))], MOUSE_BUTTON_RIGHT)
	controller.set_tool(BuildController.Tool.NONE)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_agents() -> void:
	print("== agentes")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var panel: AgentInfoPanel = _main.agent_info_panel
	var layer: AgentsLayer = _main.agents_layer
	var camera: IsoCamera = _main.camera
	var floor_rect := Rect2i(Vector2i(16, 16), Vector2i(15, 12))
	state.build.fill_rect_floor(floor_rect, 0)
	state.build.build_room(Rect2i(Vector2i(21, 19), Vector2i(4, 3)), 0)
	state.build.place_door(Edge.from_side(Vector2i(22, 21), Edge.Side.SOUTH), 0)
	camera.position = IsoProjection.grid_to_world(Vector2(23, 21))
	await _frames(3)

	# Herramienta Agente: el botón de la barra, crear, seleccionar y no repetir al arrastrar.
	var agent_button: Button = toolbar.get_tool_button(BuildController.Tool.AGENT)
	await _click_button(agent_button)
	_check(controller.current_tool == BuildController.Tool.AGENT and agent_button.button_pressed, "el botón Agente activa la herramienta")
	await _click_grid(_center(Vector2i(18, 17)), MOUSE_BUTTON_LEFT)
	_check(state.agents.get_agents().size() == 1, "clic sobre suelo libre crea un agente")
	var agent: Agent = state.agents.get_agents()[0]
	agent.wanders = false
	_check(controller.selected_agent_id == agent.id and layer.get_view_count() == 1, "queda seleccionado y con su vista")
	_check(panel.visible and panel.get_plain_text().contains("Agente %d" % agent.id) and panel.get_plain_text().contains("Quieto"), "el panel muestra su estado")
	await _click_grid(_center(Vector2i(18, 17)), MOUSE_BUTTON_LEFT)
	_check(state.agents.get_agents().size() == 1, "clic sobre un agente lo selecciona, no crea otro")
	await _drag_grid([_center(Vector2i(18, 17)), _center(Vector2i(19, 17)), _center(Vector2i(20, 17))], MOUSE_BUTTON_LEFT)
	_check(state.agents.get_agents().size() == 1, "arrastrar con la herramienta Agente no crea agentes")
	await _click_grid(_center(Vector2i(28, 17)), MOUSE_BUTTON_LEFT)
	_check(state.agents.get_agents().size() == 2, "otro clic en suelo libre crea un segundo agente")
	var second: Agent = state.agents.get_agents()[1]
	second.wanders = false
	_check(controller.selected_agent_id == second.id, "el nuevo queda seleccionado")
	await _click_grid(_center(Vector2i(18, 17)), MOUSE_BUTTON_LEFT)
	_check(controller.selected_agent_id == agent.id, "volver a pulsar al primero lo selecciona")
	await _click_grid(_center(Vector2i(2, 2)), MOUSE_BUTTON_LEFT)
	_check(state.agents.get_agents().size() == 3, "el césped también se pisa: un clic crea un agente")
	state.agents.remove(state.agents.get_agents()[2].id)
	await _click_grid(_center(Vector2i(18, 17)), MOUSE_BUTTON_LEFT) # vuelve a seleccionar al primero

	# Enviarlo con clic derecho; el reloj a x3 para que no tarde. Se vigila cada fotograma que
	# solo pise suelo y no cruce paredes.
	state.clock.set_speed(GameClock.Speed.X3)
	await _click_grid(_center(Vector2i(28, 25)), MOUSE_BUTTON_RIGHT)
	_check(agent.state == Agent.State.WALKING and agent.destination == Vector2i(28, 25), "clic derecho lo manda a la celda")
	_check(panel.get_plain_text().contains("Camina hacia (28, 25)"), "el panel indica el destino")
	var start_position: Vector2 = agent.position
	await _frames(20)
	_check(agent.position != start_position, "se mueve")
	_save_args(7)
	await _walk_until_idle(agent, 900)
	_check(agent.state == Agent.State.IDLE and agent.get_cell() == Vector2i(28, 25), "llega a su destino")
	_check(panel.get_plain_text().contains("Quieto"), "el panel vuelve a Quieto")

	# Entrar en la habitación solo por su puerta.
	await _click_grid(_center(Vector2i(22, 20)), MOUSE_BUTTON_RIGHT)
	_check(agent.state == Agent.State.WALKING, "se le manda al interior de la habitación")
	await _walk_until_idle(agent, 900)
	_check(agent.get_cell() == Vector2i(22, 20), "llega dentro de la habitación sin atravesar paredes")

	# Una pared nueva en su camino: rodea o, si cierra el paso, queda bloqueado.
	state.build.place_door(Edge.from_side(Vector2i(22, 21), Edge.Side.SOUTH), 0) # sigue abierta
	await _click_grid(_center(Vector2i(16, 16)), MOUSE_BUTTON_RIGHT)
	await _frames(10)
	state.build.place_wall(Edge.from_side(Vector2i(22, 21), Edge.Side.SOUTH), 0) # se cierra la puerta
	await _frames(5)
	_check(agent.state == Agent.State.BLOCKED, "con la puerta cerrada queda bloqueado")
	_check(panel.get_plain_text().contains("Bloqueado"), "y el panel lo dice")
	_save_args(8)
	state.build.place_door(Edge.from_side(Vector2i(22, 21), Edge.Side.SOUTH), 0)
	await _frames(5)
	_check(agent.state == Agent.State.WALKING, "al reabrir la puerta reanuda solo")
	await _walk_until_idle(agent, 900)
	_check(agent.get_cell() == Vector2i(16, 16), "y llega a su destino")

	# Eliminar con Supr.
	var removed_id: int = agent.id
	await _press_key(KEY_DELETE)
	_check(state.agents.get_agent(removed_id) == null and state.agents.get_agents().size() == 1, "Supr elimina al seleccionado")
	_check(layer.get_view_count() == 1 and not panel.visible, "su vista y el panel desaparecen")

	# Ordenación con las paredes: un agente justo detrás de una pared queda tapado y uno justo
	# delante se ve. Se comprueba mirando el color real de los píxeles, con las paredes completas
	# (en el modo Corte las de delante bajan y dejarían ver también al de detrás).
	_main.level_view.set_wall_mode(WallViewMode.Mode.UP)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	state.agents.remove(second.id)
	for x in range(26, 30):
		state.build.place_wall(Edge.new(Vector2i(x, 18), Edge.Axis.X), 0)
	var behind: Agent = state.agents.spawn(Vector2i(26, 17), 0)
	var front: Agent = state.agents.spawn(Vector2i(29, 18), 0)
	behind.wanders = false
	front.wanders = false
	behind.position = Vector2(26.5, 17.8) # 0,2 celdas al norte de la pared: detrás
	front.position = Vector2(29.5, 18.2) # 0,2 celdas al sur: delante
	camera.position = IsoProjection.grid_to_world(Vector2(28, 18))
	await _frames(4)
	var screenshot: Image = root.get_texture().get_image()
	var behind_pixel: Color = _pixel_at_body(screenshot, behind)
	var front_pixel: Color = _pixel_at_body(screenshot, front)
	_check(_close(front_pixel, AgentView.body_color_of(front)), "el agente delante de la pared se ve (%s)" % str(front_pixel))
	_check(_close_any(behind_pixel, ArtStyle.current().wall_colors_x()), "el agente detrás de la pared queda tapado por ella (%s)" % str(behind_pixel))
	_save_args(9)

	# Y al revés, con la pared del lado oeste (eje Y): detrás es "oeste", delante es "este".
	for x in range(26, 30):
		state.build.remove_wall(Edge.new(Vector2i(x, 18), Edge.Axis.X), 0)
	for y in range(18, 22):
		state.build.place_wall(Edge.new(Vector2i(27, y), Edge.Axis.Y), 0)
	behind.position = Vector2(26.8, 19.5) # 0,2 celdas al oeste de la pared: detrás
	front.position = Vector2(27.2, 21.5) # 0,2 celdas al este: delante
	camera.position = IsoProjection.grid_to_world(Vector2(27, 20))
	await _frames(4)
	screenshot = root.get_texture().get_image()
	_check(_close(_pixel_at_body(screenshot, front), AgentView.body_color_of(front)), "pared del eje Y: el agente delante se ve")
	_check(_close_any(_pixel_at_body(screenshot, behind), ArtStyle.current().wall_colors_y()), "pared del eje Y: el agente detrás queda tapado (%s)" % str(_pixel_at_body(screenshot, behind)))
	_save_args(10)

	# Limpieza.
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	for y in range(18, 22):
		state.build.remove_wall(Edge.new(Vector2i(27, y), Edge.Axis.Y), 0)
	controller.set_tool(BuildController.Tool.NONE)
	state.build.clear_rect_floor(floor_rect, 0)
	state.build.demolish_room(Rect2i(Vector2i(21, 19), Vector2i(4, 3)), 0)
	state.clock.set_speed(GameClock.Speed.X1)
	_main.level_view.set_wall_mode(WallViewMode.default_mode())
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_furniture() -> void:
	print("== muebles")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var preview: FurniturePreview = _main.furniture_preview
	var layer: FurnitureLayer = _main.furniture_layer
	var panel: RoomInfoPanel = _main.room_info_panel
	var away := Vector2(40.0, 400.0)
	# Un dormitorio de 3x2 con la puerta al norte de (8,8). La cama irá girada 2 con el origen en
	# (10,8): huella en la columna del este, (10,8)-(10,9), y puntos de uso en la del medio.
	var bedroom_rect := Rect2i(Vector2i(8, 8), Vector2i(3, 2))
	var bed_origin := Vector2i(10, 8)
	var bed_front := Vector2i(10, 9) # la celda de la cama sin almohada, delante en pantalla
	var bed_type: FurnitureType = state.furniture.get_type(GuestRegistry.BED_FURNITURE)
	state.clock.set_speed(GameClock.Speed.PAUSED) # la cama sigue siendo nueva al quitarla
	state.build.build_room(bedroom_rect, 0)
	state.build.place_door(Edge.from_side(bedroom_rect.position, Edge.Side.NORTH), 0)
	var bedroom: Room = state.rooms.get_room_at(bedroom_rect.position, 0)
	state.rooms.set_room_type(bedroom.id, GuestRegistry.BEDROOM_TYPE)
	camera.position = IsoProjection.grid_to_world(Vector2(9.5, 9.0))
	await _frames(3)

	# Sin cama el dormitorio no funciona: el panel y la etiqueta del mapa lo dicen.
	await _move_mouse_to_grid(_center(Vector2i(9, 9)))
	var text: String = panel.get_plain_text()
	_check(panel.visible and text.contains("Cama: 0/1") and text.contains("No operativa"), "sin cama, el panel lo dice: '%s'" % text)
	var lines: Array[String] = RoomTexts.label_lines(bedroom, state.rooms.get_type_of(bedroom), state.rooms.get_status(bedroom))
	_check(lines.has("Falta cama"), "y la etiqueta del mapa avisa «Falta cama» (%s)" % str(lines))

	# «Muebles» abre la fila sin elegir nada; «Cama» elige la herramienta.
	var toggle: Button = toolbar.get_furniture_toggle()
	var bed_button: Button = toolbar.get_furniture_button(GuestRegistry.BED_FURNITURE)
	_check(toggle != null and bed_button != null and not bed_button.is_visible_in_tree(), "la fila de muebles empieza cerrada")
	await _click_button(toggle)
	_check(bed_button.is_visible_in_tree() and toggle.button_pressed and controller.current_tool == BuildController.Tool.NONE, "«Muebles» abre la fila sin elegir mueble")
	_check(bed_button.text == "Cama (120 €)", "el botón de la cama lleva su precio: '%s'" % bed_button.text)
	await _click_button(bed_button)
	_check(controller.current_tool == BuildController.Tool.FURNITURE and controller.selected_furniture_id == GuestRegistry.BED_FURNITURE and bed_button.button_pressed, "«Cama» elige la herramienta de muebles")

	# Vista previa sobre el suelo: verde con el coste; sobre el césped, roja con el motivo.
	await _move_mouse_to_grid(_center(Vector2i(12, 12)))
	_check(preview.is_active() and not preview.is_ok() and preview.get_text() == "Hace falta suelo", "fuera del suelo la vista previa dice por qué: '%s'" % preview.get_text())
	await _move_mouse_to_grid(_center(bed_origin))

	# R gira el mueble (una vuelta de 90° cada vez) hasta dejarlo girado 2.
	var rotation_before: int = controller.furniture_rotation
	await _press_key(KEY_R)
	_check(controller.furniture_rotation == (rotation_before + 1) % 4, "R gira el mueble (%d -> %d)" % [rotation_before, controller.furniture_rotation])
	for i in range(3):
		if controller.furniture_rotation == 2:
			break
		await _press_key(KEY_R)
	_check(preview.is_active() and preview.is_ok() and preview.get_text().contains("120 €"), "girada 2 cabe junto a la pared del este y la vista previa muestra el coste: '%s'" % preview.get_text())

	# Clic izquierdo la coloca: se cobra y la vista tiene un trozo por celda.
	var balance: int = state.ledger.balance
	await _click_grid(_center(bed_origin), MOUSE_BUTTON_LEFT)
	var bed: PlacedFurniture = state.grid.get_furniture_at(bed_origin, 0)
	_check(bed != null and bed.rotation == 2 and bed.cells().has(bed_front), "clic izquierdo coloca la cama girada")
	_check(state.ledger.balance == balance - 120, "se cobran 120 € (%d -> %d)" % [balance, state.ledger.balance])
	_check(layer.get_piece_count() == 2, "la vista dibuja la cama en sus dos celdas (%d)" % layer.get_piece_count())
	text = panel.get_plain_text()
	_check(text.contains("Cama: 1/1") and text.contains("Operativa") and not text.contains("No operativa"), "con la cama el dormitorio pasa a operativo: '%s'" % text)
	_check(text.contains("Confort 1 (muebles 1) · Básica"), "y el panel muestra su confort: '%s'" % text)

	# Otra cama encima: «Ocupado» en rojo, y el clic no coloca nada ni cobra.
	await _move_mouse_to_grid(_center(bed_front))
	_check(preview.is_active() and not preview.is_ok() and preview.get_text() == "Ocupado", "sobre la cama la vista previa dice «Ocupado»: '%s'" % preview.get_text())
	balance = state.ledger.balance
	await _click_grid(_center(bed_front), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_furniture_list(0).size() == 1 and state.ledger.balance == balance, "y el clic no coloca otra ni cobra")

	# Lo que se ve: la cara de arriba de la cama en la celda de los pies (la colcha), de su color. Girada
	# 2, la cabecera (la celda origen sin girar) queda en (10,9) y los pies en (10,8).
	await _send_mouse_motion(away)
	await _frames(3)
	var image: Image = root.get_texture().get_image()
	var bed_foot: Vector2i = bed_origin + FurnitureType.rotate_offset(Vector2i(0, 1), bed_type.size, 2)
	var bed_pixel: Color = image.get_pixelv(Vector2i(_screen_of_world(FurnitureLayer.top_point(bed_foot, bed_type))))
	_check(_close(bed_pixel, bed_type.color), "la cama se ve de su color (%s)" % str(bed_pixel))

	# Clic derecho la quita (en modo Vender, nueva: se recuperan los 120 €).
	balance = state.ledger.balance
	await _click_grid(_center(bed_front), MOUSE_BUTTON_RIGHT)
	_check(state.grid.get_furniture_list(0).is_empty() and layer.get_piece_count() == 0, "clic derecho quita la cama")
	_check(state.ledger.balance == balance + 120, "y se vende por lo que costó (%d -> %d)" % [balance, state.ledger.balance])
	_check(not state.rooms.get_status(state.rooms.get_room_at(bedroom_rect.position, 0)).is_operational(), "el dormitorio vuelve a no ser operativo")

	# La fila: pulsar otra vez el mueble elegido lo suelta pero deja la fila abierta; «Muebles», Esc u
	# otra herramienta la cierran.
	await _click_button(bed_button)
	_check(controller.current_tool == BuildController.Tool.NONE and bed_button.is_visible_in_tree() and not bed_button.button_pressed, "pulsar otra vez «Cama» la suelta y la fila sigue abierta")
	await _click_button(bed_button)
	_check(controller.current_tool == BuildController.Tool.FURNITURE, "se vuelve a elegir la cama")
	await _click_button(toggle)
	_check(controller.current_tool == BuildController.Tool.NONE and not bed_button.is_visible_in_tree() and not toggle.button_pressed, "«Muebles» cierra la fila y suelta la herramienta")
	await _click_button(toggle)
	await _click_button(bed_button)
	await _press_key(KEY_ESCAPE)
	_check(controller.current_tool == BuildController.Tool.NONE and not bed_button.is_visible_in_tree() and not toggle.button_pressed, "Esc suelta el mueble y cierra la fila")
	await _click_button(toggle)
	await _click_button(bed_button)
	var floor_button: Button = toolbar.get_tool_button(BuildController.Tool.FLOOR)
	await _click_button(floor_button)
	_check(controller.current_tool == BuildController.Tool.FLOOR and floor_button.button_pressed and not bed_button.is_visible_in_tree() and not toggle.button_pressed, "otra herramienta cierra la fila")

	# Limpieza.
	controller.set_tool(BuildController.Tool.NONE)
	state.build.demolish_room(bedroom_rect, 0)
	state.clock.set_speed(GameClock.Speed.X1)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


## Necesidades y valoraciones: el botón de reputación y el panel de opiniones (tecla O real), un
## dormitorio con baño propio, un huésped que se levanta de la cama para ir al baño (la vista deja de
## dibujarlo tumbado), los paneles del huésped y del baño, y la nota que deja al irse.
func _check_reviews() -> void:
	print("== necesidades y valoraciones")
	var state: GameState = _main.state
	var camera: IsoCamera = _main.camera
	var layer: AgentsLayer = _main.agents_layer
	var agent_panel: AgentInfoPanel = _main.agent_info_panel
	var room_panel: RoomInfoPanel = _main.room_info_panel
	var button: ReputationButton = _main.reputation_button
	var panel: ReputationPanel = _main.reputation_panel
	var reception_rect := Rect2i(Vector2i(4, 4), Vector2i(4, 3))
	# El dormitorio y su baño, como en HotelFixture: la cama girada 2 en la columna del este
	# ((6,9)-(6,10)), sus puntos de uso en la del medio y el baño debajo, con la puerta en (5,11), que
	# da al punto de uso (5,10).
	var bedroom_rect := Rect2i(Vector2i(4, 9), Vector2i(3, 2))
	var bath_rect := Rect2i(Vector2i(4, 11), Vector2i(3, 2))
	state.spawner.enabled = false
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(2)
	_check(state.guest_rules.needs_enabled, "la partida real usa las necesidades")
	_check(button.text == "Reputación 5,0  [O]" and button.tooltip_text.contains("inicial"),
			"el botón muestra la reputación inicial: '%s' / '%s'" % [button.text, button.tooltip_text])
	await _press_key(KEY_O)
	_check(panel.visible and panel.get_plain_text().contains("Todavía no hay opiniones"), "O abre el panel de opiniones: '%s'" % panel.get_plain_text())
	await _press_key(KEY_O)
	_check(not panel.visible, "O lo cierra")

	for rect: Rect2i in [reception_rect, bedroom_rect, bath_rect]:
		state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(4, 5), Edge.Side.WEST), 0)
	state.build.place_door(Edge.from_side(bedroom_rect.position, Edge.Side.NORTH), 0)
	state.build.place_door(Edge.from_side(Vector2i(5, 11), Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(reception_rect.position, 0).id, GuestRegistry.RECEPTION_TYPE)
	state.rooms.set_room_type(state.rooms.get_room_at(bedroom_rect.position, 0).id, GuestRegistry.BEDROOM_TYPE)
	state.rooms.set_room_type(state.rooms.get_room_at(bath_rect.position, 0).id, BathroomFinder.BATHROOM_TYPE)
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(reception_rect.position, 0)), "se pone el mostrador")
	_check(state.build.place_furniture(GuestRegistry.BED_FURNITURE, Vector2i(6, 9), 2, 0), "se pone la cama")
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(bath_rect.position, 0)), "se amuebla el baño")
	var bedroom: Room = state.rooms.get_room_at(bedroom_rect.position, 0)
	var bath: Room = state.rooms.get_room_at(bath_rect.position, 0)
	_check(BathroomFinder.private_bath_of(bedroom, state.rooms) == bath, "es el baño privado del dormitorio")
	camera.position = IsoProjection.grid_to_world(Vector2(6, 9))
	await _frames(3)
	await _move_mouse_to_grid(_center(Vector2i(4, 10)))
	_check(room_panel.visible and room_panel.get_plain_text().contains("Baño propio: sí (+10 €)"), "el panel del dormitorio: '%s'" % room_panel.get_plain_text())

	# Un huésped hasta alojarse (sin recepcionista: aquí el mostrador cuenta como atendido).
	state.guests.desk_staffed = func(_reception_id: int) -> bool: return true
	var guest: Guest = state.guests.arrive(0)
	_check(guest != null, "llega un huésped")
	# Se avanza la simulación a mano (a x1, 0,2 s reales = 0,2 min por paso) y se pausa al acabar.
	state.clock.set_speed(GameClock.Speed.X1)
	for i in range(3000):
		if guest.state == Guest.State.STAYING:
			break
		state.tick(0.2)
	_check(guest.state == Guest.State.STAYING and guest.room_id == bedroom.id, "se aloja en el dormitorio (estado %d)" % guest.state)
	guest.timer_minutes = 500.0
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(3)
	_check(layer.get_view(guest.agent_id) != null and layer.get_view(guest.agent_id).is_lying(), "tumbado en la cama")

	# Le entran ganas: se levanta, va a su baño y lo usa.
	guest.urge_minutes_left = 0.05
	state.clock.set_speed(GameClock.Speed.X1)
	state.tick(0.1)
	_check(guest.bath_phase == Guest.BathPhase.GOING and guest.bath_room_id == bath.id, "se levanta y va a su baño")
	for i in range(300):
		if guest.bath_phase == Guest.BathPhase.TOILET:
			break
		state.tick(0.1)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(3)
	_check(guest.bath_phase == Guest.BathPhase.TOILET, "llega al inodoro")
	_check(not layer.get_view(guest.agent_id).is_lying(), "la vista ya no lo dibuja tumbado")
	agent_panel.show_agent(guest.agent_id)
	await _frames(2)
	var text: String = agent_panel.get_plain_text()
	_check(text.contains("En el baño") and text.contains("Nota prevista: ") and text.contains("Baño propio +1"), "el panel del huésped: '%s'" % text)
	await _move_mouse_to_grid(_center(Vector2i(4, 12)))
	_check(room_panel.get_plain_text().contains("Privado del dormitorio · En uso por el huésped %d" % guest.id), "el panel del baño: '%s'" % room_panel.get_plain_text())

	# Termina la estancia: deja su nota y la reputación ya no es la inicial.
	guest.timer_minutes = 0.05
	state.clock.set_speed(GameClock.Speed.X1)
	for i in range(100):
		if guest.review != null:
			break
		state.tick(0.1)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(3)
	var score: int = guest.review.score if guest.review != null else -1
	_check(score >= 7 and ReviewTexts.motives_text(guest.review).contains("Baño propio +1"), "deja su nota al irse (%d, con el baño propio)" % score)
	_check(button.text == ReviewTexts.reputation_text(state.reputation.get_value(), false) + "  [O]" and not button.text.contains("inicial"), "el botón se actualiza: '%s'" % button.text)
	await _press_key(KEY_O)
	_check(panel.get_plain_text().contains("Huésped %d · %d · " % [guest.id, score]), "el panel lista su opinión: '%s'" % panel.get_plain_text())
	await _send_mouse_motion(Vector2(40.0, 400.0))
	await _frames(2)
	_save_args(30)
	await _press_key(KEY_O)

	# Limpieza.
	agent_panel.show_agent(0)
	state.guests.desk_staffed = state.staff.is_desk_staffed
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	for rect: Rect2i in [reception_rect, bedroom_rect, bath_rect]:
		state.build.demolish_room(rect, 0)
	state.clock.set_speed(GameClock.Speed.X1)
	state.clock.total_minutes = GameClock.START_MINUTES
	state.staff.sync_clock()
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_guests() -> void:
	print("== huespedes")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var layer: AgentsLayer = _main.agents_layer
	var agent_panel: AgentInfoPanel = _main.agent_info_panel
	var room_panel: RoomInfoPanel = _main.room_info_panel
	var status: HotelStatusLabel = _main.hotel_status_label
	var reception_rect := Rect2i(Vector2i(22, 17), Vector2i(4, 3))
	var bedroom_a_rect := Rect2i(Vector2i(18, 23), Vector2i(3, 2))
	var bedroom_b_rect := Rect2i(Vector2i(24, 23), Vector2i(3, 2))

	# Las llegadas se disparan a mano para que la comprobación no dependa del azar. Los huéspedes
	# llegan por la acera (el borde sur del mapa) y entran por las puertas de los edificios.
	state.spawner.enabled = false
	state.clock.set_speed(GameClock.Speed.PAUSED)
	_check(state.entrances.get_valid(0).size() == 2, "el mapa trae sus dos puntos de llegada en la acera")
	# El check-in necesita un recepcionista en el mostrador: se contrata uno (de lunes a viernes de 8
	# a 16, su horario por defecto) con el reloj el lunes a las 9. Llega por la acera enseguida.
	state.clock.total_minutes = GameClock.START_MINUTES + 60.0
	state.staff.sync_clock()
	var receptionist: StaffMember = state.staff.hire(&"receptionist")
	_check(receptionist != null and receptionist.state == StaffMember.State.ARRIVING, "se contrata un recepcionista en turno")
	# Un baño público junto a los dormitorios (puerta al oeste de (18,19), al césped): sin baño, el
	# huésped se iría antes de tiempo.
	var bath_rect := Rect2i(Vector2i(18, 19), Vector2i(2, 2))
	for rect: Rect2i in [reception_rect, bedroom_a_rect, bedroom_b_rect, bath_rect]:
		state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(bath_rect.position, Edge.Side.WEST), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(bath_rect.position, 0).id, BathroomFinder.BATHROOM_TYPE)
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(bath_rect.position, 0)), "se amuebla el baño (inodoro y lavabo)")
	state.build.place_door(Edge.from_side(Vector2i(22, 18), Edge.Side.WEST), 0)
	state.build.place_door(Edge.from_side(bedroom_a_rect.position, Edge.Side.NORTH), 0)
	state.build.place_door(Edge.from_side(bedroom_b_rect.position, Edge.Side.NORTH), 0)
	camera.position = IsoProjection.grid_to_world(Vector2(22, 21))
	await _frames(4)
	_check(status.text.contains("recepción"), "sin recepción, el hotel avisa de que falta: '%s'" % status.text)

	# Tipos de habitación con los botones de la paleta (Recepción y Dormitorio).
	await _click_type_button(&"reception")
	await _click_grid(_center(Vector2i(24, 18)), MOUSE_BUTTON_LEFT)
	await _click_type_button(&"bedroom")
	await _click_grid(_center(Vector2i(19, 23)), MOUSE_BUTTON_LEFT)
	state.rooms.set_room_type(state.rooms.get_room_at(bedroom_b_rect.position, 0).id, GuestRegistry.BEDROOM_TYPE)
	await _frames(3)
	_check(not state.guests.has_operational_reception(0) and status.text.contains("recepción"), "sin mostrador la recepción no funciona: '%s'" % status.text)
	# Muebles: el mostrador de frente (cliente al sur en (24,19), recepcionista detrás en (24,17)) y
	# una cama en cada dormitorio.
	state.build.place_furniture(GuestRegistry.DESK_FURNITURE, Vector2i(24, 18), 0, 0)
	for rect: Rect2i in [bedroom_a_rect, bedroom_b_rect]:
		_check(HotelFixture.furnish(state, state.rooms.get_room_at(rect.position, 0)), "se pone una cama en el dormitorio de %s" % str(rect.position))
	await _frames(3)
	var reception: Room = state.rooms.get_room_at(reception_rect.position, 0)
	_check(GuestRegistry.desk_staff_cell(reception, state.grid) == Vector2i(24, 17) and GuestRegistry.desk_guest_cell(reception, state.grid) == Vector2i(24, 19), "el mostrador: recepcionista detrás y cliente delante")
	_check(state.guests.has_operational_reception(0), "la recepción asignada es operativa")
	_check(status.text == "Huéspedes 0  ·  En espera 0  ·  Dormitorios libres 2/2", "resumen del hotel listo: '%s'" % status.text)

	# Con la recepción encerrada (su única puerta da a otra sala sin salida), no se llega a ella
	# desde la calle y el hotel lo dice.
	var closet_rect := Rect2i(Vector2i(26, 17), Vector2i(2, 3))
	state.build.build_room(closet_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(25, 17), Edge.Side.EAST), 0)
	state.build.place_wall(Edge.from_side(Vector2i(22, 18), Edge.Side.WEST), 0) # sustituye la puerta exterior
	await _frames(3)
	_check(not state.guests.is_reception_reachable(0) and status.text.contains("puerta al exterior"), "sin puerta al exterior, avisa: '%s'" % status.text)
	state.build.place_wall(Edge.from_side(Vector2i(25, 17), Edge.Side.EAST), 0) # cierra la puerta a la otra sala
	state.build.place_door(Edge.from_side(Vector2i(22, 18), Edge.Side.WEST), 0)
	await _frames(3)
	_check(state.guests.is_reception_reachable(0) and status.text.begins_with("Huéspedes"), "al reabrir la puerta vuelve el resumen: '%s'" % status.text)

	# Llega un huésped por la acera (reloj en pausa hasta que esté en la recepción para poder
	# seleccionarlo con un clic).
	await _click_button(toolbar.get_tool_button(BuildController.Tool.AGENT))
	var guest: Guest = state.guests.arrive(0)
	_check(guest != null and guest.state == Guest.State.ARRIVING, "llega un huésped")
	var arrival: Vector2i = state.agents.get_agent(guest.agent_id).get_cell()
	_check(TerrainGenerator.arrival_cells(state.grid.size).has(arrival) and state.grid.get_terrain_type(arrival, 0).id == TerrainGenerator.SIDEWALK, "aparece en la acera (%s)" % str(arrival))
	await _frames(3)
	_check(layer.get_view(guest.agent_id) != null, "con su vista")
	state.clock.set_speed(GameClock.Speed.X3)
	var queued: bool = await _wait_until(func() -> bool: return guest.state == Guest.State.QUEUED or guest.state == Guest.State.CHECKING_IN, 1500)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	_check(queued, "camina desde la calle hasta la recepción por la puerta (estado %d)" % guest.state)
	await _frames(3)
	var guest_cell: Vector2i = state.agents.get_agent(guest.agent_id).get_cell()
	await _click_grid(_center(guest_cell), MOUSE_BUTTON_LEFT)
	_check(controller.selected_agent_id == guest.agent_id, "la herramienta Agente lo selecciona")
	_check(agent_panel.visible and agent_panel.get_plain_text().contains("Huésped %d" % guest.id) and (agent_panel.get_plain_text().contains("Espera su turno") or agent_panel.get_plain_text().contains("check-in")), "el panel muestra su estado de huésped: '%s'" % agent_panel.get_plain_text())
	_check(status.text.contains("Huéspedes 1"), "el resumen cuenta al huésped")

	# Se pone en marcha el reloj: hace check-in y se aloja.
	state.clock.set_speed(GameClock.Speed.X3)
	await _frames(20)
	_save_args(11)
	var arrived_ok: bool = await _wait_until(func() -> bool: return guest.state == Guest.State.STAYING, 1500)
	_check(arrived_ok, "completa check-in y asignación hasta alojarse (estado %d)" % guest.state)
	_check(guest.room_id != 0 and state.guests.occupancy.occupant_of(guest.room_id) == guest.id, "con un dormitorio reservado a su nombre")
	_check(state.guests.count_bedrooms(0) == Vector2i(1, 2), "queda un dormitorio libre de dos")
	await _frames(3)
	_check(status.text == "Huéspedes 1  ·  En espera 0  ·  Dormitorios libres 1/2", "el resumen se actualiza: '%s'" % status.text)
	_check(agent_panel.get_plain_text().contains("Alojado en la habitación %d" % guest.room_id), "el panel del huésped: '%s'" % agent_panel.get_plain_text())

	# Alojado, está tumbado sobre la cama: su agente en la celda de la cama junto al punto de uso y la
	# vista lo dibuja tumbado (el cuerpo, de su color, a la altura de la cama).
	var guest_agent: Agent = state.agents.get_agent(guest.agent_id)
	var guest_room: Room = state.rooms.get_room(guest.room_id)
	var rest_cell: Vector2i = GuestRegistry.bed_rest_cell(guest_room, state.grid)
	var bed: PlacedFurniture = state.grid.get_furniture_at(rest_cell, 0)
	_check(guest_agent.get_cell() == rest_cell and bed != null and bed.type.id == GuestRegistry.BED_FURNITURE, "se tumba en la cama (%s)" % str(guest_agent.get_cell()))
	_check(layer.get_view(guest.agent_id) != null and layer.get_view(guest.agent_id).is_lying(), "la vista lo dibuja tumbado")
	camera.position = IsoProjection.grid_to_world(guest_agent.position)
	await _send_mouse_motion(Vector2(40.0, 400.0))
	await _frames(4)
	var lying_image: Image = root.get_texture().get_image()
	var lying_body: Vector2 = _screen_of_world(layer.get_view(guest.agent_id).lying_body_point())
	var lying_pixel: Color = lying_image.get_pixelv(Vector2i(lying_body))
	_check(_close(lying_pixel, AgentView.body_color_of(guest_agent)), "el cuerpo tumbado se ve sobre la cama (%s)" % str(lying_pixel))
	_save_args(29)
	camera.position = IsoProjection.grid_to_world(Vector2(22, 21))
	await _frames(2)

	# El panel de la habitación indica quién la ocupa y cuál está libre.
	var occupied: Room = state.rooms.get_room(guest.room_id)
	var free_room: Room = state.rooms.get_room_at(bedroom_a_rect.position, 0)
	if free_room.id == occupied.id:
		free_room = state.rooms.get_room_at(bedroom_b_rect.position, 0)
	await _move_mouse_to_grid(_center(occupied.cells[0]))
	_check(room_panel.visible and room_panel.get_plain_text().contains("Ocupado por el huésped %d" % guest.id), "la habitación ocupada lo indica: '%s'" % room_panel.get_plain_text())
	_save_args(12)
	await _move_mouse_to_grid(_center(free_room.cells[0]))
	_check(room_panel.get_plain_text().contains("Libre"), "la otra aparece libre")

	# Se avanza la simulación hasta que termina su estancia y vuelve a la calle (pasos grandes).
	for i in range(400):
		state.tick(2.5)
	await _frames(4)
	_check(state.guests.get_guest_count() == 0 and state.guests.total_left_happy == 1, "termina su estancia, vuelve a la calle y se va contento")
	_check(layer.get_view(guest.agent_id) == null and not agent_panel.visible, "su vista y su panel desaparecen")
	# De madrugada el recepcionista ya se fue: el resumen añade el aviso de cobertura.
	# Con personal exigido, el dormitorio que dejó queda sucio (nadie lo limpia) y no cuenta como libre.
	_check(status.text.begins_with("Huéspedes 0  ·  En espera 0  ·  Dormitorios libres 1/2  ·  1 sucio"), "el dormitorio usado queda sucio: '%s'" % status.text)

	# Limpieza.
	controller.set_tool(BuildController.Tool.NONE)
	state.staff.fire(receptionist.id)
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	for rect: Rect2i in [reception_rect, bedroom_a_rect, bedroom_b_rect, closet_rect, bath_rect]:
		state.build.demolish_room(rect, 0)
	state.clock.set_speed(GameClock.Speed.X1)
	state.clock.total_minutes = GameClock.START_MINUTES # el avance rápido llevó el reloj al día 2
	state.staff.sync_clock()
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_staff() -> void:
	print("== personal")
	var state: GameState = _main.state
	var camera: IsoCamera = _main.camera
	var panel: StaffPanel = _main.staff_panel
	var editor: ScheduleEditor = _main.schedule_editor
	var notice: NoticeLabel = _main.notice_label
	var controller: BuildController = _main.build_controller
	var reception_rect := Rect2i(Vector2i(12, 26), Vector2i(4, 3)) # junto a la acera (fila 29)
	var bedroom_rect := Rect2i(Vector2i(12, 21), Vector2i(3, 2))
	state.spawner.enabled = false
	state.clock.set_speed(GameClock.Speed.PAUSED)
	# Sábado a mediodía: el recepcionista contratado no entra a trabajar mientras se edita su horario.
	state.clock.total_minutes = (5 * 24 + 12) * 60.0
	state.staff.sync_clock()

	# Una recepción operativa con la puerta a la acera y un dormitorio.
	state.build.build_room(reception_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(13, 28), Edge.Side.SOUTH), 0)
	state.build.build_room(bedroom_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(13, 22), Edge.Side.SOUTH), 0)
	var reception: Room = state.rooms.get_room_at(reception_rect.position, 0)
	state.rooms.set_room_type(reception.id, GuestRegistry.RECEPTION_TYPE)
	state.rooms.set_room_type(state.rooms.get_room_at(bedroom_rect.position, 0).id, GuestRegistry.BEDROOM_TYPE)
	# El mostrador de frente a la puerta: el cliente en (13,28) y el recepcionista detrás, en (13,26).
	_check(state.build.place_furniture(GuestRegistry.DESK_FURNITURE, Vector2i(13, 27), 0, 0), "se coloca el mostrador")
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(bedroom_rect.position, 0)), "y una cama en el dormitorio")
	var staff_cell: Vector2i = GuestRegistry.desk_staff_cell(reception, state.grid)
	_check(staff_cell == Vector2i(13, 26), "el puesto del recepcionista está detrás del mostrador (%s)" % str(staff_cell))
	camera.position = IsoProjection.grid_to_world(Vector2(13, 25))
	await _frames(4)
	_check(state.guests.has_operational_reception(0) and state.guests.is_reception_reachable(0), "recepción operativa con puerta a la acera")

	# La tecla P y el botón «Personal» abren y cierran el panel.
	_check(not panel.is_open(), "el panel de personal empieza cerrado")
	await _press_key(KEY_P)
	_check(panel.is_open() and panel.get_plain_text().contains("Ahora no hay recepcionista en turno"), "P abre el panel, con el aviso de cobertura: '%s'" % panel.get_plain_text())
	await _click_button(_main.staff_button)
	_check(not panel.is_open(), "el botón Personal lo cierra")
	await _click_button(_main.staff_button)
	_check(panel.is_open(), "y lo vuelve a abrir")

	# Sin dinero no se contrata y sale un aviso.
	var hire_button: Button = panel.get_hire_button(&"receptionist")
	_check(hire_button != null and hire_button.text == "Contratar (80 €, 8 €/h)", "fila para contratar recepcionista: '%s'" % (hire_button.text if hire_button != null else ""))
	var funds: int = state.ledger.balance
	state.ledger.record(Ledger.Category.UPKEEP, -(funds - 10), "ajuste de la prueba")
	await _click_button(hire_button)
	_check(state.staff.get_members().is_empty(), "con 10 € no se contrata")
	_check(notice.visible and notice.text == "No se puede contratar: hacen falta 80 €", "y avisa: '%s'" % notice.text)
	state.ledger.record(Ledger.Category.SALE, funds - 10, "fondos de prueba")

	# Contratar con un clic real: el saldo baja 80.
	await _click_button(hire_button)
	_check(state.staff.get_members().size() == 1, "un clic en Contratar contrata a un recepcionista")
	_check(state.ledger.balance == funds - 80, "el saldo baja 80 (%d -> %d)" % [funds, state.ledger.balance])
	var member: StaffMember = state.staff.get_members()[0]
	await _frames(2)
	_check(panel.get_plain_text().contains("%s · Recepcionista" % member.name) and panel.get_plain_text().contains("40 h/sem") and panel.get_plain_text().contains("Fuera de turno"), "aparece en la lista: '%s'" % panel.get_plain_text())

	# El horario: se quita el lunes arrastrando (8 h, para no pasar de 48 a la semana) y se marca el
	# domingo de 0 a 9 (10 h, el máximo de un día).
	await _click_button(panel.get_schedule_button(member.id))
	_check(editor.is_open() and editor.get_plain_text().contains("Horario de %s (Recepcionista)" % member.name), "Horario abre el editor: '%s'" % editor.get_plain_text())
	await _drag_cells(editor, 0, [8, 11, 15])
	_check(member.schedule.hours_on(0) == 0, "arrastrar sobre el lunes marcado lo quita (%d h)" % member.schedule.hours_on(0))
	await _drag_cells(editor, 6, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9])
	_check(member.schedule.hours_on(6) == 10 and member.schedule.is_on(6, 0) and member.schedule.is_on(6, 9), "arrastrar sobre el domingo de 0 a 9 lo marca (%d h)" % member.schedule.hours_on(6))
	_check(editor.get_plain_text().contains("Semana: 42 h de 48"), "el editor muestra las horas de la semana: '%s'" % editor.get_plain_text())
	await _drag_cells(editor, 6, [10])
	_check(member.schedule.hours_on(6) == 10 and not member.schedule.is_on(6, 10), "la hora 10 del domingo se rechaza")
	_check(notice.visible and notice.text == "Horario rechazado: el domingo pasaría de 10 h", "con un aviso: '%s'" % notice.text)
	_save_args(26)
	await _click_button(editor.get_copy_button())
	_check(member.schedule.hours_per_week() == 42 and member.schedule.hours_on(0) == 0, "copiar el domingo a todos supera las 48 h: no cambia nada (%d h/sem)" % member.schedule.hours_per_week())
	_check(notice.visible and notice.text.contains("48 h"), "y avisa del límite de 48 h: '%s'" % notice.text)
	await _frames(1)
	_check(panel.get_plain_text().contains("Fuera de turno (entra el Dom a las 00:00)") and panel.get_plain_text().contains("42 h/sem"), "el panel refleja el horario nuevo: '%s'" % panel.get_plain_text())
	await _click_button(editor.get_close_button())
	_check(not editor.is_open(), "el editor se cierra")

	# El panel atrapa el ratón: con la herramienta Suelo, un clic sobre él no construye.
	controller.set_tool(BuildController.Tool.FLOOR)
	var revision: int = state.grid.revision
	var over_panel: Vector2 = panel.get_global_rect().get_center()
	await _send_mouse_motion(over_panel)
	await _send_mouse_button(MOUSE_BUTTON_LEFT, true, over_panel)
	await _send_mouse_button(MOUSE_BUTTON_LEFT, false, over_panel)
	_check(state.grid.revision == revision, "un clic sobre el panel no construye debajo")
	controller.set_tool(BuildController.Tool.NONE)

	# El domingo a las 5 le toca: llega por la acera y se pone en el mostrador.
	state.clock.total_minutes = (6 * 24 + 5) * 60.0
	state.staff.sync_clock()
	state.clock.set_speed(GameClock.Speed.X3)
	var staffed: bool = await _wait_until(func() -> bool: return state.staff.is_desk_staffed(reception.id), 2000)
	_check(staffed, "en su turno llega y atiende el mostrador (estado %d)" % member.state)

	# Un huésped llega y hace el check-in atendido.
	var guest: Guest = state.guests.arrive(0)
	_check(guest != null, "llega un huésped")
	var checked_in: bool = await _wait_until(func() -> bool: return guest.room_id != 0, 2000)
	_check(checked_in and (guest.state == Guest.State.GOING_TO_ROOM or guest.state == Guest.State.STAYING), "el recepcionista le hace el check-in y le da dormitorio (estado %d)" % guest.state)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(1)
	_check(panel.get_plain_text().contains("Atendiendo el mostrador") and not panel.get_plain_text().contains("Ahora no hay recepcionista"), "el panel lo muestra atendiendo: '%s'" % panel.get_plain_text())

	# Detrás del mostrador, con el uniforme: chaleco oscuro en el centro del cuerpo y el color del
	# tipo a los lados.
	var body: Agent = state.agents.get_agent(member.agent_id)
	_check(body.get_cell() == staff_cell, "el recepcionista atiende detrás del mostrador (%s)" % str(body.get_cell()))
	await _send_mouse_motion(Vector2(40.0, 400.0))
	await _frames(3)
	var image: Image = root.get_texture().get_image()
	var type_color: Color = state.staff_rules.get_type(&"receptionist").color
	var center_pixel: Color = _pixel_at_body(image, body)
	var feet: Vector2 = _screen_of_grid(body.position)
	var side_ok: bool = false
	var side_pixels: Array[String] = []
	for dx: float in [-3.5, -3.0, 3.0, 3.5]:
		var pixel: Color = image.get_pixelv(Vector2i(feet + Vector2(dx, -9.5) * camera.zoom.x))
		side_pixels.append(str(pixel))
		side_ok = side_ok or _close(pixel, type_color)
	_check(_close(center_pixel, ArtStyle.current().vest), "el recepcionista lleva chaleco (%s)" % str(center_pixel))
	_check(side_ok, "y la ropa del color de su tipo (%s)" % ", ".join(side_pixels))
	_save_args(25)

	# Despedir pide un segundo clic.
	var fire_button: Button = panel.get_fire_button(member.id)
	await _click_button(fire_button)
	_check(fire_button.text == "¿Seguro?" and state.staff.get_member(member.id) != null, "el primer clic en Despedir pide confirmación")
	await _click_button(fire_button)
	_check(state.staff.get_member(member.id) == null and panel.get_fire_button(member.id) == null, "el segundo lo despide")
	# Con el editor de horario abierto, P cierra también el editor.
	var other: StaffMember = state.staff.hire(&"receptionist")
	await _frames(2)
	await _click_button(panel.get_schedule_button(other.id))
	_check(editor.is_open(), "el editor de horario se vuelve a abrir")
	await _press_key(KEY_P)
	_check(not panel.is_open() and not editor.is_open(), "P cierra el panel y el editor")
	state.staff.fire(other.id)

	# Limpieza.
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	state.build.demolish_room(reception_rect, 0)
	state.build.demolish_room(bedroom_rect, 0)
	state.ledger.record(Ledger.Category.SALE, 10000000, "fondos de prueba")
	state.clock.total_minutes = GameClock.START_MINUTES
	state.staff.sync_clock()
	state.clock.set_speed(GameClock.Speed.X1)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


## Arrastre real sobre la cuadrícula del horario: pulsa en la primera hora, pasa por las demás y
## suelta en la última.
func _drag_cells(editor: ScheduleEditor, weekday: int, hours: Array) -> void:
	var first: Vector2 = editor.get_cell_rect(weekday, int(hours[0])).get_center()
	await _send_mouse_motion(first)
	await _send_mouse_button(MOUSE_BUTTON_LEFT, true, first)
	var last: Vector2 = first
	for i in range(1, hours.size()):
		last = editor.get_cell_rect(weekday, int(hours[i])).get_center()
		await _send_mouse_motion(last)
	await _send_mouse_button(MOUSE_BUTTON_LEFT, false, last)


func _check_cleaning() -> void:
	print("== limpieza")
	var state: GameState = _main.state
	var camera: IsoCamera = _main.camera
	var panel: StaffPanel = _main.staff_panel
	var room_panel: RoomInfoPanel = _main.room_info_panel
	var status: HotelStatusLabel = _main.hotel_status_label
	var reception_rect := Rect2i(Vector2i(12, 26), Vector2i(4, 3))
	var bedroom_rect := Rect2i(Vector2i(12, 21), Vector2i(3, 2))
	state.spawner.enabled = false
	state.clock.set_speed(GameClock.Speed.PAUSED)
	# Lunes a las 9: la limpiadora contratada está en turno (08:00-16:00).
	state.clock.total_minutes = 9 * 60.0
	state.staff.sync_clock()
	state.build.build_room(reception_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(13, 28), Edge.Side.SOUTH), 0)
	state.build.build_room(bedroom_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(13, 22), Edge.Side.SOUTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(reception_rect.position, 0).id, GuestRegistry.RECEPTION_TYPE)
	var bedroom: Room = state.rooms.get_room_at(bedroom_rect.position, 0)
	state.rooms.set_room_type(bedroom.id, GuestRegistry.BEDROOM_TYPE)
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(reception_rect.position, 0)) and HotelFixture.furnish(state, bedroom), "se amueblan la recepción y el dormitorio")
	camera.position = IsoProjection.grid_to_world(Vector2(13, 25))
	await _frames(4)
	var cell_over_bedroom: Vector2 = Vector2(bedroom_rect.position) + Vector2(1.5, 1.0)

	# Un dormitorio limpio no avisa de nada.
	await _move_mouse_to_grid(cell_over_bedroom)
	await _frames(2)
	_check(room_panel.get_plain_text().contains("Limpio") and not status.text.contains("sucio"), "un dormitorio limpio: '%s'" % room_panel.get_plain_text())

	# Se ensucia: el panel lo dice y la etiqueta avisa de que no hay limpieza en turno.
	state.guests.cleanliness.mark_dirty(bedroom.id)
	await _frames(3)
	_check(room_panel.get_plain_text().contains("Sucio (esperando limpieza)"), "al pasar el cursor, el dormitorio sale sucio: '%s'" % room_panel.get_plain_text())
	_check(status.text.contains("1 sucio") and status.text.contains("Sin limpieza en turno"), "la etiqueta avisa de 1 sucio sin limpieza: '%s'" % status.text)

	# Contratar a una limpiadora desde el panel.
	await _press_key(KEY_P)
	_check(panel.is_open(), "P abre el panel de personal")
	var hire_button: Button = panel.get_hire_button(&"cleaner")
	_check(hire_button != null and hire_button.text == "Contratar (60 €, 7 €/h)", "fila de la limpiadora: '%s'" % (hire_button.text if hire_button != null else ""))
	await _click_button(hire_button)
	var cleaners: Array[StaffMember] = []
	for member: StaffMember in state.staff.get_members():
		if member.type_id == &"cleaner":
			cleaners.append(member)
	_check(cleaners.size() == 1, "un clic contrata a una limpiadora")
	if cleaners.is_empty():
		return
	var cleaner: StaffMember = cleaners[0]

	# Llega, va a la cama del dormitorio sucio y empieza a limpiar.
	state.clock.set_speed(GameClock.Speed.X3)
	var working: bool = await _wait_until(func() -> bool: return cleaner.state == StaffMember.State.WORKING, 3000)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(2)
	_check(working and cleaner.job_kind == Job.Kind.CLEAN and cleaner.job_ref == bedroom.id, "la limpiadora llega y limpia el dormitorio (estado %d)" % cleaner.state)
	_check(panel.get_plain_text().contains("Limpiando la habitación %d (" % bedroom.id), "el panel lo muestra: '%s'" % panel.get_plain_text())
	_check(state.guests.cleanliness.is_dirty(bedroom.id) and not status.text.contains("Sin limpieza en turno"), "sigue sucio, pero ya no avisa de falta de limpieza: '%s'" % status.text)
	await _send_mouse_motion(Vector2(40.0, 400.0))
	await _move_mouse_to_grid(cell_over_bedroom)
	await _frames(3)
	_check(room_panel.get_plain_text().contains("Sucio (esperando limpieza)"), "mientras limpia, el panel sigue diciendo sucio")
	_save_args(27)

	# El cubo se ve junto a sus pies mientras limpia.
	var body: Agent = state.agents.get_agent(cleaner.agent_id)
	var image: Image = root.get_texture().get_image()
	var feet: Vector2 = _screen_of_grid(body.position)
	var bucket_pixel: Color = image.get_pixelv(Vector2i(feet + AgentView.BUCKET_POINT * camera.zoom.x))
	_check(_close(bucket_pixel, ArtStyle.current().bucket), "el cubo se dibuja junto a la limpiadora (%s)" % str(bucket_pixel))

	# Pasan los 20 minutos y queda limpio.
	state.clock.set_speed(GameClock.Speed.X3)
	var clean: bool = await _wait_until(func() -> bool: return not state.guests.cleanliness.is_dirty(bedroom.id), 3000)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(2)
	_check(clean, "tras 20 min de juego el dormitorio queda limpio")
	await _move_mouse_to_grid(cell_over_bedroom + Vector2(0.3, 0.0))
	await _frames(2)
	_check(room_panel.get_plain_text().contains("Limpio") and not room_panel.get_plain_text().contains("Sucio"), "el panel dice Limpio: '%s'" % room_panel.get_plain_text())
	_check(not status.text.contains("sucio") and not status.text.contains("Sin limpieza"), "y la etiqueta ya no avisa: '%s'" % status.text)
	_check(cleaner.state == StaffMember.State.IDLE and not cleaner.has_job(), "la limpiadora queda libre")

	# Limpieza.
	await _press_key(KEY_P)
	state.staff.fire(cleaner.id)
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	state.build.demolish_room(reception_rect, 0)
	state.build.demolish_room(bedroom_rect, 0)
	state.ledger.record(Ledger.Category.SALE, 10000000, "fondos de prueba")
	state.clock.total_minutes = GameClock.START_MINUTES
	state.staff.sync_clock()
	state.clock.set_speed(GameClock.Speed.X1)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_wall_modes() -> void:
	print("== modo corte de paredes")
	var state: GameState = _main.state
	var camera: IsoCamera = _main.camera
	var view: LevelView = _main.level_view
	var bar: WallModeBar = _main.wall_mode_bar
	var floor_rect := Rect2i(Vector2i(16, 16), Vector2i(15, 12))
	var room_rect := Rect2i(Vector2i(22, 17), Vector2i(4, 3))

	state.spawner.enabled = false
	state.clock.set_speed(GameClock.Speed.PAUSED)
	state.build.fill_rect_floor(floor_rect, 0)
	state.build.build_room(room_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(22, 18), Edge.Side.WEST), 0)
	# Un agente en la fila de la pared sur, justo detrás de ella: con la pared completa queda tapado.
	var agent: Agent = state.agents.spawn(Vector2i(24, 19), 0)
	agent.wanders = false
	camera.position = IsoProjection.grid_to_world(Vector2(23, 19))
	await _frames(4)

	# Modo por defecto y teclado: C rota Corte -> Bajas -> Ocultas -> Arriba -> Corte.
	_check(view.get_wall_mode() == WallViewMode.Mode.CUTAWAY and bar.get_button(WallViewMode.Mode.CUTAWAY).button_pressed, "se arranca en modo Corte, con su botón marcado")
	var expected_cycle: Array[WallViewMode.Mode] = [WallViewMode.Mode.LOW, WallViewMode.Mode.DOWN, WallViewMode.Mode.UP, WallViewMode.Mode.CUTAWAY]
	for expected: WallViewMode.Mode in expected_cycle:
		await _press_key(KEY_C)
		_check(view.get_wall_mode() == expected and bar.get_button(expected).button_pressed, "la tecla C pasa al modo %s" % WallViewMode.label(expected))
	var pressed_count: int = 0
	for mode: WallViewMode.Mode in WallModeBar.ALL_MODES:
		if bar.get_button(mode).button_pressed:
			pressed_count += 1
	_check(pressed_count == 1, "siempre hay un solo botón marcado")

	# Botones con clics reales (también el cambio directo de uno a otro).
	for mode: WallViewMode.Mode in [WallViewMode.Mode.UP, WallViewMode.Mode.DOWN, WallViewMode.Mode.LOW, WallViewMode.Mode.CUTAWAY]:
		await _click_button(bar.get_button(mode))
		_check(view.get_wall_mode() == mode and bar.get_button(mode).button_pressed, "el botón %s activa su modo" % WallViewMode.label(mode))
	await _click_button(bar.get_button(WallViewMode.Mode.CUTAWAY))
	_check(view.get_wall_mode() == WallViewMode.Mode.CUTAWAY and bar.get_button(WallViewMode.Mode.CUTAWAY).button_pressed, "pulsar el modo activo no lo desmarca")

	# Lo que realmente se ve: el agente de detrás de la pared sur, según el modo.
	var screenshot_index: int = 13
	for mode: WallViewMode.Mode in WallModeBar.ALL_MODES:
		view.set_wall_mode(mode)
		await _frames(4)
		var image: Image = root.get_texture().get_image()
		var pixel: Color = _pixel_at_body(image, agent)
		if mode == WallViewMode.Mode.UP:
			_check(_close_any(pixel, ArtStyle.current().wall_colors_x()), "Arriba: la pared sur tapa al agente (%s)" % str(pixel))
		else:
			_check(_close(pixel, AgentView.body_color_of(agent)), "%s: se ve al agente (%s)" % [WallViewMode.label(mode), str(pixel)])
		_save_args(screenshot_index)
		screenshot_index += 1

	# Los cambios de suelo se reflejan solos en el modo Corte.
	view.set_wall_mode(WallViewMode.Mode.CUTAWAY)
	var south_cell := Vector2i(24, 20) # dueña de la pared sur de la celda (24, 19)
	var low_coords: Vector2i = view.get_wall_coords(south_cell)
	state.build.remove_floor(Vector2i(24, 19), 0)
	await _frames(2)
	_check(view.get_wall_coords(south_cell) != low_coords, "al quitar el suelo de detrás, la pared sur vuelve a subir")
	state.build.place_floor(Vector2i(24, 19), 0)
	await _frames(2)
	_check(view.get_wall_coords(south_cell) == low_coords, "y al devolverlo, vuelve a bajar")

	# Limpieza.
	state.agents.remove(agent.id)
	state.build.demolish_room(room_rect, 0)
	state.build.clear_rect_floor(floor_rect, 0)
	state.clock.set_speed(GameClock.Speed.X1)
	view.set_wall_mode(WallViewMode.default_mode())
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_economy() -> void:
	print("== dinero")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var money: MoneyButton = _main.money_button
	var finance: FinancePanel = _main.finance_panel
	var notice: NoticeLabel = _main.notice_label
	var preview: ShapePreview = _main.shape_preview

	# Reloj en pausa (las piezas no envejecen mientras dura la comprobación) y un saldo conocido.
	state.clock.set_speed(GameClock.Speed.PAUSED)
	state.ledger.record(Ledger.Category.UPKEEP, -(state.ledger.balance - 300), "ajuste de la prueba")
	camera.position = IsoProjection.grid_to_world(Vector2(22, 22))
	await _frames(4)

	# El saldo a la vista y el panel de finanzas (botón y tecla F).
	_check(money.text.contains("Dinero 300 €"), "el saldo se ve en pantalla: '%s'" % money.text)
	_check(not finance.is_open(), "el panel de finanzas empieza cerrado")
	await _click_button(money)
	_check(finance.is_open() and finance.get_plain_text().contains("Saldo: 300 €"), "pulsar el saldo abre las finanzas")
	_save_args(19)
	await _press_key(KEY_F)
	_check(not finance.is_open(), "la tecla F lo cierra")
	await _press_key(KEY_F)
	_check(finance.is_open(), "y la vuelve a abrir")
	await _press_key(KEY_F)

	# Construir con fondos: el saldo baja y el botón lo refleja.
	await _click_button(toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_LEFT)
	_check(state.ledger.balance == 285 and state.grid.get_floor_type(Vector2i(20, 20), 0) == CellTypes.FloorType.BASIC, "un suelo cuesta 15")
	await _frames(2)
	_check(money.text.contains("Dinero 285 €"), "el saldo en pantalla baja: '%s'" % money.text)

	# La vista previa de una habitación enseña lo que cuesta, y se cobra al soltar.
	controller.set_tool(BuildController.Tool.ROOM)
	var room_cells: Array[Vector2] = [_center(Vector2i(22, 22)), _center(Vector2i(23, 23))]
	await _begin_drag_grid(room_cells, MOUSE_BUTTON_LEFT)
	_check(preview.get_cost_text() == "-156 €" and preview.is_affordable(), "la vista previa muestra el coste: '%s'" % preview.get_cost_text())
	_save_args(17)
	await _end_drag_grid(room_cells[1], MOUSE_BUTTON_LEFT)
	_check(state.ledger.balance == 285 - 156, "se cobra al soltar")
	_check(state.grid.get_floor_type(Vector2i(22, 22), 0) == CellTypes.FloorType.BASIC, "y la habitación se construye")

	# Sin dinero suficiente: la forma sale en rojo, no se construye nada y avisa.
	var big_cells: Array[Vector2] = [_center(Vector2i(18, 24)), _center(Vector2i(21, 27))] # 4x4: 432
	await _begin_drag_grid(big_cells, MOUSE_BUTTON_LEFT)
	_check(not preview.is_affordable() and preview.get_cost_text().contains("sin fondos"), "sin fondos, la vista previa lo dice: '%s'" % preview.get_cost_text())
	_save_args(18)
	var balance_before: int = state.ledger.balance
	await _end_drag_grid(big_cells[1], MOUSE_BUTTON_LEFT)
	_check(state.ledger.balance == balance_before, "no se cobra nada")
	_check(state.grid.get_floor_type(Vector2i(19, 25), 0) == CellTypes.FloorType.NONE, "y no se construye ni una celda")
	_check(notice.visible and notice.text.contains("Dinero insuficiente"), "aparece el aviso: '%s'" % notice.text)

	# El aviso desaparece solo.
	var gone: bool = await _wait_until(func() -> bool: return not notice.visible, 400)
	_check(gone, "el aviso se desvanece pasados unos segundos")

	# Un pincel sin dinero también se rechaza con aviso.
	state.ledger.record(Ledger.Category.UPKEEP, -(state.ledger.balance - 5), "ajuste de la prueba")
	await _click_button(toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _click_grid(_center(Vector2i(20, 21)), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(20, 21), 0) == CellTypes.FloorType.NONE and state.ledger.balance == 5, "con 5 de saldo no se compra un suelo de 15")
	_check(notice.visible, "y también avisa")
	_check(money.get_theme_color("font_color") == Color(1, 1, 1), "con saldo positivo el texto es normal")
	state.ledger.record(Ledger.Category.UPKEEP, -50, "se deja en negativo")
	await _frames(2)
	_check(money.get_theme_color("font_color").r > 0.9 and money.get_theme_color("font_color").g < 0.7, "en negativo, rojo")

	# Demoler devuelve el dinero: las piezas son nuevas porque el reloj está parado.
	state.ledger.record(Ledger.Category.SALE, 300 - state.ledger.balance, "ajuste de la prueba")
	controller.set_tool(BuildController.Tool.ROOM)
	var room_before: int = state.ledger.balance
	await _begin_drag_grid(room_cells, MOUSE_BUTTON_RIGHT)
	_check(preview.get_cost_text() == "+156 €", "demoler muestra lo que devuelve: '%s'" % preview.get_cost_text())
	await _end_drag_grid(room_cells[1], MOUSE_BUTTON_RIGHT)
	_check(state.ledger.balance == room_before + 156, "se recupera todo lo de las piezas nuevas")
	_check(state.grid.get_floor_type(Vector2i(22, 22), 0) == CellTypes.FloorType.NONE, "y la habitación desaparece")

	# Limpieza.
	controller.set_tool(BuildController.Tool.NONE)
	state.build.remove_floor(Vector2i(20, 20), 0)
	state.ledger.record(Ledger.Category.SALE, 10000000, "fondos de prueba")
	state.clock.set_speed(GameClock.Speed.X1)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_inventory() -> void:
	print("== inventario")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var bar: RemovalModeBar = _main.removal_mode_bar
	var panel: InventoryPanel = _main.inventory_panel
	var inventory: Inventory = state.inventory

	state.clock.set_speed(GameClock.Speed.PAUSED) # las piezas siguen siendo nuevas
	camera.position = IsoProjection.grid_to_world(Vector2(22, 22))
	await _frames(4)

	# Selector Vender / Guardar: botones y tecla V.
	_check(inventory.removal_mode == Inventory.RemovalMode.SELL and bar.get_button(Inventory.RemovalMode.SELL).button_pressed, "empieza en Vender")
	await _click_button(bar.get_button(Inventory.RemovalMode.STORE))
	_check(inventory.removal_mode == Inventory.RemovalMode.STORE, "el botón Guardar cambia el modo")
	await _press_key(KEY_V)
	_check(inventory.removal_mode == Inventory.RemovalMode.SELL and bar.get_button(Inventory.RemovalMode.SELL).button_pressed, "la tecla V vuelve a Vender y marca el botón")
	await _press_key(KEY_V)
	_check(inventory.removal_mode == Inventory.RemovalMode.STORE and bar.get_button(Inventory.RemovalMode.STORE).button_pressed, "y otra vez a Guardar")
	_save_args(20)

	# Sin almacén no cabe nada: en modo Guardar, la pieza quitada se vende.
	await _click_button(toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_LEFT)
	var balance_before_sale: int = state.ledger.balance
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_RIGHT)
	_check(inventory.total_items() == 0 and state.ledger.balance == balance_before_sale + 15, "sin almacén, Guardar vende la pieza")
	await _press_key(KEY_I)
	_check(panel.get_plain_text().contains("Sin almacén"), "el inventario avisa de que falta el almacén: '%s'" % panel.get_plain_text())
	await _press_key(KEY_I)

	# Un almacén 2x2 (con puerta y tipo) da 48 piezas.
	var storage_rect := Rect2i(Vector2i(22, 22), Vector2i(2, 2))
	state.build.build_room(storage_rect, 0)
	state.build.place_door(Edge.from_side(storage_rect.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(storage_rect.position, 0).id, &"storage")
	await _frames(3)
	_check(state.storage.get_capacity() == 48, "el almacén da 48 piezas (%d)" % state.storage.get_capacity())

	# El juego exige personal: lo guardado espera en un montón hasta que un operario lo lleva al
	# almacén. Se contrata uno (lunes a las 9, en su turno) para que llegue al inventario.
	state.clock.total_minutes = 9 * 60.0
	state.staff.sync_clock()
	var handyman: StaffMember = state.staff.hire(&"handyman")
	_check(handyman != null, "se contrata a un operario para llevar lo guardado al almacén")

	# Quitar un suelo recién puesto en modo Guardar: no entra dinero y la pieza llega al inventario.
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_LEFT)
	var balance_built: int = state.ledger.balance
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_RIGHT)
	_check(state.grid.get_floor_type(Vector2i(20, 20), 0) == CellTypes.FloorType.NONE, "el suelo se quita")
	_check(state.ledger.balance == balance_built, "en modo Guardar no entra dinero")
	_check(state.piles.count_at(Vector2i(20, 20), 0) == 1 and inventory.total_items() == 0, "la pieza espera en un montón en su celda")
	var stored: bool = await _run_until(func() -> bool: return inventory.count(BuildItem.Kind.FLOOR, BuildItem.Condition.NEW) == 1, 3000)
	_check(stored, "el operario lleva el suelo nuevo al inventario")

	# Volver a colocarlo sale gratis.
	var balance_reuse: int = state.ledger.balance
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_LEFT)
	_check(state.ledger.balance == balance_reuse and inventory.total_items() == 0, "reutilizar una pieza del inventario no cuesta nada")
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_RIGHT)
	stored = await _run_until(func() -> bool: return inventory.count(BuildItem.Kind.FLOOR, BuildItem.Condition.NEW) == 1, 3000)
	_check(stored, "y al quitarlo otra vez vuelve al inventario")

	# Panel de inventario (tecla I) y venta con su botón.
	_check(not panel.is_open(), "el inventario empieza cerrado")
	await _press_key(KEY_I)
	_check(panel.is_open() and panel.get_plain_text().contains("Suelos nuevos ×1") and panel.get_plain_text().contains("Capacidad: 1 / 48"), "la tecla I abre el inventario con su capacidad: '%s'" % panel.get_plain_text())
	_save_args(21)
	var sell_buttons: Array[Button] = panel.get_sell_buttons()
	_check(sell_buttons.size() == 1, "hay un botón de vender por fila")
	if sell_buttons.size() == 1:
		var balance_sell: int = state.ledger.balance
		await _click_button(sell_buttons[0])
		_check(state.ledger.balance == balance_sell + state.rules.sale_value(BuildItem.Kind.FLOOR, BuildItem.Condition.NEW), "vender entrega el valor de la pieza")
		_check(inventory.total_items() == 0 and panel.get_plain_text().contains("Vacío"), "y el inventario queda vacío: '%s'" % panel.get_plain_text())
	# Derribar el almacén en modo Guardar guarda sus propias piezas (la capacidad se toma al empezar la
	# orden; con personal, en montones, que ya ocupan sitio) y deja lo ocupado por encima de la
	# capacidad: se conservan y el panel lo avisa.
	_check(panel.is_open(), "el panel sigue abierto")
	state.build.demolish_room(storage_rect, 0)
	await _frames(3)
	var kept: int = inventory.occupied_items()
	_check(state.storage.get_capacity() == 0 and kept > 0 and state.piles.total_items() == kept, "sin almacén no hay capacidad y se conservan las piezas en montones (%d)" % kept)
	_check(panel.get_plain_text().contains("%d de más" % kept) and panel.get_plain_text().contains(MoneyTexts.piles_line(kept)), "el panel avisa de las piezas de más: '%s'" % panel.get_plain_text())
	_save_args(22)
	await _press_key(KEY_I)
	_check(not panel.is_open(), "la tecla I lo cierra")
	for kind in range(inventory.kinds.count()):
		for condition: BuildItem.Condition in [BuildItem.Condition.NEW, BuildItem.Condition.USED]:
			state.economy.sell_stock(kind, condition, inventory.count(kind, condition))
	state.economy.sell_piles()
	_check(inventory.occupied_items() == 0, "se vende el resto para dejar el inventario limpio")

	# Limpieza.
	await _press_key(KEY_V)
	_check(inventory.removal_mode == Inventory.RemovalMode.SELL, "se deja en Vender")
	controller.set_tool(BuildController.Tool.NONE)
	state.staff.fire(handyman.id)
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	state.clock.set_speed(GameClock.Speed.X1)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_hauling() -> void:
	print("== montones y operario")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var staff_panel: StaffPanel = _main.staff_panel
	var inventory_panel: InventoryPanel = _main.inventory_panel
	var agent_panel: AgentInfoPanel = _main.agent_info_panel
	var status: HotelStatusLabel = _main.hotel_status_label
	var inventory: Inventory = state.inventory
	var away := Vector2(40.0, 400.0)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	state.clock.total_minutes = 9 * 60.0 # lunes a las 9: el operario está en turno
	state.staff.sync_clock()

	# Un almacén y tres paredes sueltas: la del norte y la del oeste de (15,16) y la del norte de
	# (16,16). Al quitarlas en modo Guardar, cada una va a un montón en la celda de su arista.
	var storage_rect := Rect2i(Vector2i(20, 14), Vector2i(2, 2))
	state.build.build_room(storage_rect, 0)
	state.build.place_door(Edge.from_side(storage_rect.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(storage_rect.position, 0).id, &"storage")
	var pile_cell := Vector2i(15, 16)
	var walls: Array[Edge] = [Edge.from_side(pile_cell, Edge.Side.NORTH), Edge.from_side(pile_cell, Edge.Side.WEST),
			Edge.from_side(Vector2i(16, 16), Edge.Side.NORTH)]
	for edge: Edge in walls:
		state.build.place_wall(edge, 0)
	camera.position = IsoProjection.grid_to_world(Vector2(18, 15.5))
	await _frames(4)
	_check(state.storage.get_capacity() == 48 and state.piles.total_items() == 0, "un almacén operativo y ningún montón")

	# V pasa a «Guardar» y se quitan las tres paredes con clic derecho.
	await _press_key(KEY_V)
	_check(inventory.removal_mode == Inventory.RemovalMode.STORE, "V pasa a Guardar")
	var balance: int = state.ledger.balance
	await _click_button(toolbar.get_tool_button(BuildController.Tool.WALL))
	for point: Vector2 in [Vector2(15.5, 16.03), Vector2(15.03, 16.5), Vector2(16.5, 16.03)]:
		await _click_grid(point, MOUSE_BUTTON_RIGHT)
	controller.set_tool(BuildController.Tool.NONE)
	var all_gone: bool = true
	for edge: Edge in walls:
		all_gone = all_gone and not state.grid.has_wall(edge, 0)
	_check(all_gone, "clic derecho quita las tres paredes")
	_check(state.piles.count_at(pile_cell, 0) == 2 and state.piles.count_at(Vector2i(16, 16), 0) == 1, "quedan en montones en sus celdas (%d y %d)" % [state.piles.count_at(pile_cell, 0), state.piles.count_at(Vector2i(16, 16), 0)])
	_check(inventory.total_items() == 0 and state.ledger.balance == balance, "no están en el inventario ni se venden")
	_check(_main.piles_layer.get_pile_count() == 2, "la vista tiene un montón por celda")
	await _send_mouse_motion(away)
	await _frames(3)
	_check(status.text.contains("3 piezas esperando: no hay operario en turno"), "la etiqueta de estado lo avisa: '%s'" % status.text)
	var image: Image = root.get_texture().get_image()
	var pile_pixel: Color = image.get_pixelv(Vector2i(_screen_of_world(PilesLayer.top_face_point(pile_cell, 2))))
	_check(_close(pile_pixel, ArtStyle.current().crate_top), "el montón se ve en su celda (%s)" % str(pile_pixel))
	await _press_key(KEY_I)
	_check(inventory_panel.get_plain_text().contains("En montones: 3 piezas (esperando al operario)") and inventory_panel.get_plain_text().contains("Capacidad: 3 / 48"), "el inventario cuenta los montones: '%s'" % inventory_panel.get_plain_text())
	await _press_key(KEY_I)

	# Se contrata a un operario desde el panel de personal.
	await _press_key(KEY_P)
	var hire_button: Button = staff_panel.get_hire_button(&"handyman")
	_check(hire_button != null and hire_button.text == "Contratar (80 €, 8 €/h)", "fila del operario: '%s'" % (hire_button.text if hire_button != null else ""))
	var hired: Array[StaffMember] = []
	if hire_button != null:
		await _click_button(hire_button)
	for member: StaffMember in state.staff.get_members():
		if member.type_id == &"handyman":
			hired.append(member)
	await _press_key(KEY_P)
	_check(hired.size() == 1, "un clic contrata a un operario")
	if hired.is_empty():
		return
	var handyman: StaffMember = hired[0]

	# Va a por un montón y lo lleva en una caja al almacén.
	var carrying: bool = await _run_until(func() -> bool: return handyman.state == StaffMember.State.CARRYING, 3000)
	_check(carrying, "el operario recoge un montón y lo lleva al almacén (estado %d)" % handyman.state)
	var body: Agent = state.agents.get_agent(handyman.agent_id)
	await _click_button(toolbar.get_tool_button(BuildController.Tool.AGENT))
	await _click_grid(body.position, MOUSE_BUTTON_LEFT)
	_check(controller.selected_agent_id == handyman.agent_id, "la herramienta Agente lo selecciona")
	var carried_text: String = "Lleva %s al almacén" % MoneyTexts.pieces_text(handyman.carried_items())
	_check(agent_panel.visible and agent_panel.get_plain_text().contains(carried_text), "su panel dice lo que lleva: '%s'" % agent_panel.get_plain_text())
	await _send_mouse_motion(away)
	await _frames(3)
	image = root.get_texture().get_image()
	var crate_point: Vector2 = body.position
	var crate_top: Vector2 = AgentView.CARRIED_CRATE_BASE - Vector2(0.0, PilesLayer.CRATE_HEIGHT * AgentView.CARRIED_CRATE_SCALE)
	var crate_pixel: Color = image.get_pixelv(Vector2i(_screen_of_world(IsoProjection.grid_to_world(crate_point) + crate_top)))
	_check(_close(crate_pixel, ArtStyle.current().crate_top), "lleva una caja en las manos (%s)" % str(crate_pixel))
	_check(handyman.carried_items() == 3 and _main.piles_layer.get_pile_count() == 0, "junta los dos montones vecinos en un viaje y desaparecen de la vista (%d piezas, %d montones)" % [handyman.carried_items(), _main.piles_layer.get_pile_count()])
	_save_args(28)

	# Lo guarda todo en el inventario.
	var done: bool = await _run_until(func() -> bool: return inventory.total_items() == 3 and state.piles.total_items() == 0 and state.staff.carried_items() == 0, 4000)
	_check(done, "el operario lo deja todo en el inventario (%d)" % inventory.total_items())
	_check(inventory.count(BuildItem.Kind.WALL, BuildItem.Condition.NEW) == 3, "tres paredes nuevas")
	await _frames(2)
	_check(not status.text.contains("esperando al operario") and _main.piles_layer.get_pile_count() == 0, "sin montones, ni aviso ni cajas en el suelo")

	# «Vender montones» con otro montón (el reloj en pausa: el operario no llega a recogerlo).
	state.build.place_wall(Edge.from_side(Vector2i(17, 16), Edge.Side.NORTH), 0)
	await _click_button(toolbar.get_tool_button(BuildController.Tool.WALL))
	await _click_grid(Vector2(17.5, 16.03), MOUSE_BUTTON_RIGHT)
	controller.set_tool(BuildController.Tool.NONE)
	_check(state.piles.count_at(Vector2i(17, 16), 0) == 1, "otra pared queda en un montón")
	await _press_key(KEY_I)
	var sell_piles: Button = inventory_panel.get_sell_piles_button()
	_check(sell_piles != null and sell_piles.text == "Vender montones", "el inventario ofrece vender los montones")
	balance = state.ledger.balance
	var stock: int = inventory.total_items() # colocar la pared gastó una de las guardadas
	if sell_piles != null:
		await _click_button(sell_piles)
	_check(state.piles.total_items() == 0 and state.ledger.balance == balance + state.rules.sale_value(BuildItem.Kind.WALL, BuildItem.Condition.NEW), "«Vender montones» los vende (%d -> %d)" % [balance, state.ledger.balance])
	_check(inventory.total_items() == stock and not inventory_panel.get_plain_text().contains("En montones"), "sin tocar el inventario: '%s'" % inventory_panel.get_plain_text())
	await _press_key(KEY_I)

	# Limpieza.
	await _press_key(KEY_V)
	_check(inventory.removal_mode == Inventory.RemovalMode.SELL, "se deja en Vender")
	controller.set_tool(BuildController.Tool.NONE)
	state.staff.fire(handyman.id)
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	state.build.demolish_room(storage_rect, 0)
	state.economy.sell_stock(BuildItem.Kind.WALL, BuildItem.Condition.NEW, inventory.count(BuildItem.Kind.WALL, BuildItem.Condition.NEW))
	state.ledger.record(Ledger.Category.SALE, 10000000, "fondos de prueba")
	state.clock.total_minutes = GameClock.START_MINUTES
	state.staff.sync_clock()
	state.clock.set_speed(GameClock.Speed.X1)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


## Pone el reloj a x3 hasta que se cumpla la condición (o se agoten los fotogramas) y lo vuelve a
## parar. Devuelve si se cumplió.
func _run_until(condition: Callable, max_frames: int) -> bool:
	_main.state.clock.set_speed(GameClock.Speed.X3)
	var ok: bool = await _wait_until(condition, max_frames)
	_main.state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(1)
	return ok


## Espera fotogramas hasta que se cumpla la condición; devuelve false si se agotan.
func _wait_until(condition: Callable, max_frames: int) -> bool:
	for i in range(max_frames):
		if condition.call():
			return true
		await _frames(1)
	return condition.call()


## Avanza fotogramas hasta que el agente deja de caminar, comprobando en cada uno que está sobre
## suelo y que no ha cruzado ninguna pared.
func _walk_until_idle(agent: Agent, max_frames: int) -> void:
	var state: GameState = _main.state
	var previous: Vector2i = agent.get_cell()
	var frames: int = 0
	while agent.state == Agent.State.WALKING and frames < max_frames:
		await _frames(1)
		frames += 1
		var cell: Vector2i = agent.get_cell()
		if not state.grid.is_walkable(cell, 0):
			_check(false, "el agente pisó %s sin suelo" % str(cell))
			return
		if cell != previous:
			if not Pathfinder.is_step_legal(state.grid, 0, previous, cell):
				_check(false, "el agente cruzó una pared: %s -> %s" % [str(previous), str(cell)])
				return
			previous = cell


## Color del píxel en el centro del cuerpo del agente.
func _pixel_at_body(screenshot: Image, agent: Agent) -> Color:
	var feet: Vector2 = _screen_of_grid(agent.position)
	var body_center: Vector2 = feet + AgentView.BODY_CENTER_OFFSET
	return screenshot.get_pixelv(Vector2i(body_center))


func _close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.12


## Si el color se parece a alguno de la lista (p. ej. las bandas de la cara de una pared).
func _close_any(a: Color, colors: Array[Color]) -> bool:
	for color: Color in colors:
		if _close(a, color):
			return true
	return false


## Pulsa con clics reales el botón de un tipo de habitación, abriendo antes la fila «Tipos» si hace falta.
func _click_type_button(type_id: StringName) -> void:
	var toolbar: BuildToolbar = _main.toolbar
	if not toolbar.get_type_button(type_id).is_visible_in_tree():
		await _click_button(toolbar.get_types_toggle())
		await _frames(2)
	await _click_button(toolbar.get_type_button(type_id))


func _click_button(button: Button) -> void:
	# Si el botón está dentro de una lista desplazable (panel de personal), se trae a la vista.
	var parent: Node = button.get_parent()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent()
	if parent != null:
		(parent as ScrollContainer).ensure_control_visible(button)
		await _frames(2)
	var position: Vector2 = button.get_global_rect().get_center()
	await _send_mouse_motion(position)
	await _send_mouse_button(MOUSE_BUTTON_LEFT, true, position)
	await _send_mouse_button(MOUSE_BUTTON_LEFT, false, position)


## Al empezar una partida nueva: el panel de metas está abierto con los primeros pasos y la tecla G
## real lo cierra y lo abre (captura 32.ª: el panel abierto). Se deja cerrado para que no tape el
## mapa en las comprobaciones por píxeles.
func _check_stars_guide() -> void:
	print("== estrellas: guía de primeros pasos")
	var panel: StarsPanel = _main.stars_panel
	var button: StarsButton = _main.stars_button
	await _frames(2)
	_check(panel.is_open() and panel.get_plain_text().contains("Siguiente: ★ Primeros pasos"),
			"en una partida nueva el panel de metas empieza abierto: '%s'" % panel.get_plain_text())
	_check(panel.get_plain_text().contains("○ Recepción operativa: 0/1"), "con las metas de la 1.ª estrella")
	_check(button.visible and button.text == "☆☆☆☆☆  [G]", "el botón de estrellas junto al reloj: '%s'" % button.text)
	await _press_key(KEY_G)
	_check(not panel.is_open(), "G cierra el panel de metas")
	await _press_key(KEY_G)
	_check(panel.is_open(), "G lo vuelve a abrir")
	await _frames(2)
	_save_args(31)
	await _click_button(button)
	_check(not panel.is_open(), "pulsar las estrellas lo cierra")


## Con 1 estrella el sofá está bloqueado (botón desactivado, la vista previa lo dice y un clic real no
## lo coloca); ganar la 2.ª da su premio, avisa y desbloquea la mesilla; ganar la 5.ª saca la pantalla
## de final, que para el reloj hasta pulsar «Seguir jugando» (captura 33.ª). Deja las 5 estrellas.
func _check_stars() -> void:
	print("== estrellas")
	var state: GameState = _main.state
	var stars: StarProgress = state.stars
	var toolbar: BuildToolbar = _main.toolbar
	var controller: BuildController = _main.build_controller
	var preview: FurniturePreview = _main.furniture_preview
	var camera: IsoCamera = _main.camera
	var away := Vector2(40.0, 400.0)
	var cell := Vector2i(27, 7)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	state.build.fill_rect_floor(Rect2i(Vector2i(26, 6), Vector2i(3, 3)), 0)
	camera.position = IsoProjection.grid_to_world(_center(cell))
	stars.debug_set_stars(1)
	toolbar.refresh_locks()
	await _frames(3)

	var sofa_button: Button = toolbar.get_furniture_button(&"sofa")
	_check(sofa_button.disabled and sofa_button.text == "Sofá ★★★★", "con 1 estrella el sofá está bloqueado: '%s'" % sofa_button.text)
	_check(not toolbar.get_furniture_button(&"bed").disabled, "la cama no")
	controller.select_furniture(&"sofa")
	await _move_mouse_to_grid(_center(cell))
	_check(preview.is_active() and not preview.is_ok() and preview.get_text() == "Se desbloquea con ★★★★",
			"la vista previa dice cuándo se desbloquea: '%s'" % preview.get_text())
	await _click_grid(_center(cell), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_furniture_at(cell, 0) == null, "un clic real no coloca el sofá bloqueado")
	controller.set_tool(BuildController.Tool.NONE)
	await _send_mouse_motion(away)

	# Se gana la 2.ª estrella: premio, aviso con lo desbloqueado, botón y mesilla disponible.
	var balance: int = state.ledger.balance
	stars.debug_complete_goals()
	await _frames(3)
	_check(stars.get_stars() == 2, "con las metas cumplidas se gana la 2.ª estrella (%d)" % stars.get_stars())
	_check(_main.stars_button.text == "★★☆☆☆  [G]", "el botón la muestra: '%s'" % _main.stars_button.text)
	_check(_main.notice_label.visible and _main.notice_label.text.contains("Mesilla, Alfombra"),
			"el aviso nombra lo desbloqueado: '%s'" % _main.notice_label.text)
	_check(state.ledger.balance == balance + 500, "y se cobra el premio (%d -> %d)" % [balance, state.ledger.balance])
	_check(not toolbar.get_furniture_button(&"nightstand").disabled, "la mesilla ya se puede elegir")
	_check(sofa_button.disabled, "el sofá sigue bloqueado")

	# La 5.ª: pantalla de final con el reloj parado; «Seguir jugando» la cierra y lo reanuda.
	stars.debug_set_stars(4)
	stars.debug_complete_goals()
	state.clock.set_speed(GameClock.Speed.X2)
	await _frames(3)
	var victory: VictoryPanel = _main.victory_panel
	_check(stars.is_complete() and victory.is_open(), "con 5 estrellas sale la pantalla de final")
	_check(state.clock.is_paused(), "y el reloj se para")
	_check(victory.get_plain_text().contains("¡Hotel de 5 estrellas!"), "'%s'" % victory.get_plain_text())
	_check(not sofa_button.disabled, "el sofá ya está desbloqueado")
	_save_args(32)
	await _click_button(victory.get_continue_button())
	_check(not victory.is_open() and state.clock.speed == GameClock.Speed.X2,
			"«Seguir jugando» la cierra y devuelve la velocidad (%d)" % state.clock.speed)
	state.clock.set_speed(GameClock.Speed.PAUSED)


func _check_undo() -> void:
	print("== deshacer y rehacer")
	var state: GameState = _main.state
	var speed: GameClock.Speed = state.clock.speed
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	state.clock.set_speed(GameClock.Speed.PAUSED)
	state.inventory.removal_mode = Inventory.RemovalMode.SELL
	camera.position = IsoProjection.grid_to_world(Vector2(28.5, 3.0))
	await _frames(3)
	var free: bool = true
	for cell: Vector2i in UNDO_CELLS:
		free = free and state.grid.get_floor_type(cell, 0) == CellTypes.FloorType.NONE
	_check(free, "las celdas de prueba están libres")
	var balance: int = state.ledger.balance
	# El precio sale de las reglas (data/economy.json), así un ajuste de cifras no rompe la comprobación.
	var cost: int = 3 * state.rules.floor_price
	# Un trazo de pincel de tres suelos con clics reales: un solo paso de deshacer.
	await _click_button(toolbar.get_tool_button(BuildController.Tool.FLOOR))
	var points: Array[Vector2] = []
	for cell: Vector2i in UNDO_CELLS:
		points.append(_center(cell))
	await _drag_grid(points, MOUSE_BUTTON_LEFT)
	_check(_count_floors(UNDO_CELLS) == 3 and state.ledger.balance == balance - cost, "se pintan 3 suelos (%d €)" % cost)
	_check(not toolbar.get_undo_button().disabled, "Deshacer se activa")
	toolbar.get_undo_button().mouse_entered.emit()
	_check(toolbar.get_undo_button().tooltip_text == "Deshacer [Ctrl+Z]: 3 suelos (+%d €)" % cost,
			"su ayuda dice qué deshace: '%s'" % toolbar.get_undo_button().tooltip_text)
	await _press_key(KEY_Z, false, true)
	_check(_count_floors(UNDO_CELLS) == 0, "Ctrl+Z deshace el trazo entero")
	_check(state.ledger.balance == balance, "y devuelve el dinero (piezas nuevas)")
	_check(_main.notice_label.text == "Deshecho: 3 suelos (+%d €)" % cost, "aviso: '%s'" % _main.notice_label.text)
	await _press_key(KEY_Y, false, true)
	_check(_count_floors(UNDO_CELLS) == 3 and state.ledger.balance == balance - cost, "Ctrl+Y lo rehace")
	await _click_button(toolbar.get_undo_button())
	_check(_count_floors(UNDO_CELLS) == 0, "el botón Deshacer también deshace")
	await _press_key(KEY_Z, true, true)
	_check(_count_floors(UNDO_CELLS) == 3, "Ctrl+Mayús+Z rehace")
	await _click_button(toolbar.get_undo_button())
	_check(_count_floors(UNDO_CELLS) == 0 and state.ledger.balance == balance, "y vuelve a quedar como al principio")
	_main.build_controller.set_tool(BuildController.Tool.NONE)
	state.clock.set_speed(speed)


func _count_floors(cells: Array[Vector2i]) -> int:
	var count: int = 0
	for cell: Vector2i in cells:
		if _main.state.grid.get_floor_type(cell, 0) != CellTypes.FloorType.NONE:
			count += 1
	return count


func _check_help() -> void:
	print("== ayuda y paneles")
	var shortcuts: ShortcutsPanel = _main.shortcuts_panel
	await _press_key(KEY_F1)
	_check(shortcuts.is_open() and shortcuts.get_plain_text().contains("Ctrl+Z"), "F1 abre la ventana de atajos")
	await _press_key(KEY_F1)
	_check(not shortcuts.is_open(), "F1 la cierra")
	await _click_button(_main.help_button)
	_check(shortcuts.is_open(), "el botón Ayuda la abre")
	await _press_key(KEY_F)
	_check(_main.finance_panel.is_open() and not shortcuts.is_open(), "abrir Finanzas cierra los atajos (paneles del centro excluyentes)")
	await _click_button(_main.inventory_button)
	_check(_main.inventory_panel.is_open() and not _main.finance_panel.is_open(), "el botón Inventario abre el inventario y cierra Finanzas")
	await _press_key(KEY_I)
	_check(not _main.inventory_panel.is_open(), "I lo cierra")
	await _press_key(KEY_F1)
	await _press_key(KEY_ESCAPE)
	_check(not shortcuts.is_open() and not _main.pause_menu.is_open(), "Esc cierra los atajos sin abrir la pausa")
	_check(_main.staff_button.tooltip_text.contains("[P]") and _main.help_button.tooltip_text.contains("[F1]"),
			"los botones dicen su atajo al pasar el ratón")
	_check(_main.toolbar.get_tool_button(BuildController.Tool.FLOOR).tooltip_text.contains("Mayús"),
			"la herramienta Suelo explica el ratón")


## La regla de la disposición a 1280x720: nada fijo del HUD se solapa (con cada fila de la barra
## abierta, un saldo de nueve cifras en negativo y los paneles de habitación y de agente a la vista) y
## cada panel que se abre, de uno en uno, no tapa la barra, el bloque de la derecha ni la fila de abajo.
func _check_layout() -> void:
	print("== disposición")
	var state: GameState = _main.state
	var toolbar: BuildToolbar = _main.toolbar
	var saved_balance: int = state.ledger.balance
	# El panel de habitación, con el ratón sobre una habitación de la planta que se ve; el del agente,
	# eligiendo uno.
	_main.set_level(0)
	var layout_rect := Rect2i(Vector2i(24, 5), Vector2i(3, 3))
	state.build.build_room(layout_rect, 0)
	var room: Room = state.rooms.get_room_at(layout_rect.position, 0)
	if room != null:
		state.rooms.set_room_type(room.id, &"storage")
	var agent: Agent = state.agents.spawn(Vector2i(25, 9), 0)
	state.ledger.record(Ledger.Category.UPKEEP, -state.ledger.balance - 99999999, "prueba de disposición")
	_main.money_button.refresh_now()
	if agent != null:
		_main.build_controller.set_tool(BuildController.Tool.AGENT)
		_main.build_controller.select_agent(agent.id)
	_main.camera.position = IsoProjection.grid_to_world(Vector2(25.5, 6.5))
	await _frames(3)
	await _move_mouse_to_grid(_center(Vector2i(25, 6)) + Vector2(0.1, 0.1))
	await _move_mouse_to_grid(_center(Vector2i(25, 6)))
	await _frames(3)
	_check(_main.room_info_panel.visible and _main.agent_info_panel.visible,
			"los paneles de habitación y de agente se ven (%s, %s; habitación %s, celda %s)" % [_main.room_info_panel.visible,
			_main.agent_info_panel.visible, room != null, _main.cursor.hover_cell])
	var vp: Rect2 = root.get_visible_rect()
	for toggle: Button in [null, toolbar.get_types_toggle(), toolbar.get_furniture_toggle(), toolbar.get_elevator_toggle()]:
		if toggle != null:
			toggle.button_pressed = true
		await _frames(3)
		var label: String = toggle.text if toggle != null else "sin filas"
		var fixed: Array[Control] = _fixed_hud()
		_check(_overlaps(fixed).is_empty(), "%s: nada fijo se solapa %s" % [label, _overlaps(fixed)])
		var inside: bool = true
		for control: Control in fixed:
			inside = inside and vp.encloses(control.get_global_rect())
		_check(inside, "%s: todo cabe en la pantalla" % label)
		if toggle != null:
			toggle.button_pressed = false
	_main.build_controller.set_tool(BuildController.Tool.NONE)
	var frame: Array[Control] = [_main.toolbar, _main.right_panel, _main.bottom_bar]
	var openers: Array[Callable] = [
		func() -> void: _main.stars_panel.set_open(true),
		func() -> void: _main.toggle_staff_panel(),
		func() -> void: _main.toggle_center_panel(_main.finance_panel),
		func() -> void: _main.toggle_center_panel(_main.inventory_panel),
		func() -> void: _main.toggle_center_panel(_main.reputation_panel),
		func() -> void: _main.toggle_center_panel(_main.shortcuts_panel),
	]
	var panels: Array[Control] = [_main.stars_panel, _main.staff_panel, _main.finance_panel, _main.inventory_panel,
			_main.reputation_panel, _main.shortcuts_panel]
	for i in range(panels.size()):
		openers[i].call()
		await _frames(4)
		var rect: Rect2 = panels[i].get_global_rect()
		var clear: bool = true
		for control: Control in frame:
			clear = clear and not rect.intersects(control.get_global_rect())
		_check(panels[i].visible and clear, "%s no tapa la barra, el bloque de la derecha ni la fila de abajo (%s)"
				% [panels[i].get_class() if panels[i].get_script() == null else (panels[i].get_script() as Script).get_global_name(), rect])
		openers[i].call() # lo cierra
		if panels[i] == _main.stars_panel:
			_main.stars_panel.set_open(false)
		await _frames(2)
	state.ledger.record(Ledger.Category.SALE, saved_balance - state.ledger.balance, "fin de la prueba de disposición")
	_save_args(37)


## Los controles fijos del HUD que no deben solaparse.
func _fixed_hud() -> Array[Control]:
	var controls: Array[Control] = [_main.toolbar, _main.right_panel, _main.bottom_bar]
	for panel: Control in [_main.room_info_panel, _main.agent_info_panel]:
		if panel.visible:
			controls.append(panel)
	return controls


## Las parejas de controles que se solapan (vacío si ninguna).
func _overlaps(controls: Array[Control]) -> Array[String]:
	var found: Array[String] = []
	for i in range(controls.size()):
		for j in range(i + 1, controls.size()):
			if controls[i].get_global_rect().intersects(controls[j].get_global_rect()):
				found.append("%s/%s" % [controls[i].name, controls[j].name])
	return found


## Escala de la interfaz al 120 %: lo fijo del HUD sigue sin solaparse y un clic real sobre el mapa pone
## el suelo en la celda que hay bajo el ratón (la cámara compensa la escala).
func _check_ui_scale() -> void:
	print("== escala de la interfaz")
	var state: GameState = _main.state
	var camera: IsoCamera = _main.camera
	var player_zoom: float = camera.get_player_zoom()
	root.content_scale_factor = 1.2
	DisplaySettings.current().changed.emit()
	await _frames(4)
	_check(is_equal_approx(camera.get_player_zoom(), player_zoom) and is_equal_approx(camera.zoom.x * 1.2, player_zoom),
			"la cámara compensa la escala (el mapa se ve igual)")
	_check(_overlaps(_fixed_hud()).is_empty(), "a 120 %% nada fijo se solapa %s" % [_overlaps(_fixed_hud())])
	camera.position = IsoProjection.grid_to_world(Vector2(28.5, 3.0))
	await _frames(3)
	_main.build_controller.set_tool(BuildController.Tool.FLOOR)
	await _click_grid(_center(UNDO_CELLS[1]), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(UNDO_CELLS[1], 0) != CellTypes.FloorType.NONE
			and _count_floors(UNDO_CELLS) == 1, "un clic a 120 % pone el suelo en la celda bajo el ratón")
	_save_args(38)
	await _press_key(KEY_Z, false, true)
	_main.build_controller.set_tool(BuildController.Tool.NONE)
	root.content_scale_factor = 1.0
	DisplaySettings.current().changed.emit()
	await _frames(3)
	_check(is_equal_approx(camera.zoom.x, player_zoom), "al volver a 100 % la cámara recupera su zoom")


func _check_audio() -> void:
	print("== sonido")
	var audios: Array[Node] = []
	audios.assign(root.get_children().filter(func(node: Node) -> bool: return node is HotelAudio))
	_check(audios.size() == 1, "hay un solo HotelAudio en la raíz, también tras cargar (%d)" % audios.size())
	var audio: HotelAudio = HotelAudio.ensure(self)
	_check(audios.has(audio), "ensure devuelve el que ya está")
	var game_audios: Array[Node] = []
	game_audios.assign(_main.get_children().filter(func(node: Node) -> bool: return node is GameAudio))
	_check(game_audios.size() == 1 and game_audios[0] == _main.game_audio, "la partida cargada tiene un solo GameAudio (%d)" % game_audios.size())
	_check(audio.get_music().is_playing(), "suena la música: %s" % audio.get_music().get_current_track())
	_check(AudioServer.is_bus_mute(0), "la comprobación va en silencio (Master)")
	var state: GameState = _main.state
	state.clock.set_speed(GameClock.Speed.PAUSED)

	# Un derribo grande suena una sola vez, con su sonido grave.
	var rect := Rect2i(24, 2, 6, 6)
	state.build.build_room(rect, 0)
	_check(state.grid.get_floor_type(Vector2i(26, 4), 0) == CellTypes.FloorType.BASIC, "se construye una habitación de 6x6")
	await _frames(3)
	var frame: int = Engine.get_process_frames()
	state.build.demolish_room(rect, 0)
	await _frames(3)
	var demolished: Array[StringName] = audio.get_effects().played_since(frame)
	_check(demolished.count(SoundStyle.REMOVE_BIG) == 1 and not demolished.has(SoundStyle.REMOVE),
			"el derribo suena una vez, como derribo grande: %s" % [demolished])

	# Un botón real de la barra hace clic.
	frame = Engine.get_process_frames()
	await _click_button(_main.toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _frames(2)
	_check(audio.get_effects().played_since(frame).has(SoundStyle.CLICK), "pulsar un botón hace clic")
	_main.build_controller.set_tool(BuildController.Tool.NONE)

	# Fondos insuficientes suenan a error.
	var balance: int = state.ledger.balance
	state.ledger.record(Ledger.Category.UPKEEP, -balance, "sin fondos (prueba de sonido)")
	frame = Engine.get_process_frames()
	state.build.place_floor(Vector2i(26, 4), 0)
	await _frames(2)
	_check(audio.get_effects().played_since(frame).has(SoundStyle.ERROR), "sin fondos suena el error")
	state.ledger.record(Ledger.Category.SALE, balance, "fondos devueltos")
	state.clock.set_speed(GameClock.Speed.X1)


func _check_clock() -> void:
	print("== reloj")
	var clock: GameClock = _main.state.clock
	var label: ClockLabel = _main.clock_label
	await _frames(1)
	var started: float = clock.total_minutes
	await _frames(20)
	_check(clock.total_minutes > started, "el reloj avanza con el tiempo real")
	_check(label.text.contains("Día %d" % clock.get_day()) and label.text.contains("[x1]"), "la etiqueta muestra día y velocidad: '%s'" % label.text)

	await _press_key(KEY_SPACE)
	_check(clock.is_paused() and label.text.contains("[Pausa]"), "Espacio pausa: '%s'" % label.text)
	var paused_at: float = clock.total_minutes
	await _frames(20)
	_check(clock.total_minutes == paused_at, "en pausa el tiempo no avanza")

	await _press_key(KEY_3)
	_check(clock.speed == GameClock.Speed.X3 and label.text.contains("[x3]"), "la tecla 3 elige x3")
	await _press_key(KEY_2)
	_check(clock.speed == GameClock.Speed.X2, "la tecla 2 elige x2")
	await _press_key(KEY_1)
	_check(clock.speed == GameClock.Speed.X1, "la tecla 1 elige x1")
	await _press_key(KEY_SPACE)
	await _press_key(KEY_SPACE)
	_check(clock.speed == GameClock.Speed.X1, "pausar y reanudar vuelve a la velocidad anterior")


func _check_exterior() -> void:
	print("== exterior")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var row: int = TerrainGenerator.sidewalk_row_of(state.grid.size)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	camera.position = IsoProjection.grid_to_world(Vector2(14, row - 1))
	await _frames(4)

	# Lo que se ve: el color de cada terreno en el centro de su celda.
	var away := Vector2(40.0, 400.0)
	await _send_mouse_motion(away)
	await _frames(2)
	var image: Image = root.get_texture().get_image()
	for pair: Array in [[Vector2i(10, row - 3), TerrainGenerator.GRASS], [Vector2i(10, row), TerrainGenerator.SIDEWALK], [Vector2i(10, row + 1), TerrainGenerator.STREET]]:
		var type: TerrainType = state.grid.terrain.get_type(pair[1])
		var pixel: Color = _pixel_at_cell(image, pair[0])
		_check(_close(pixel, type.color), "la celda %s se ve como %s (%s)" % [str(pair[0]), type.display_name, str(pixel)])

	# Se construye con clics reales: en el césped sí, en la acera y en la calle no.
	var balance: int = state.ledger.balance
	await _click_button(toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _click_grid(_center(Vector2i(10, row)), MOUSE_BUTTON_LEFT)
	await _click_grid(_center(Vector2i(10, row + 1)), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(10, row), 0) == CellTypes.FloorType.NONE and state.grid.get_floor_type(Vector2i(10, row + 1), 0) == CellTypes.FloorType.NONE, "la acera y la calle no admiten suelo")
	_check(state.ledger.balance == balance, "y no cuestan nada")
	await _click_grid(_center(Vector2i(10, row - 3)), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(10, row - 3), 0) == CellTypes.FloorType.BASIC, "el césped sí")
	await _click_grid(_center(Vector2i(10, row - 3)), MOUSE_BUTTON_RIGHT)

	# Una puerta a la calle: sobre la arista entre el césped y la acera, sí; entre la acera y la calle, no.
	controller.set_tool(BuildController.Tool.ROOM)
	var rect := Rect2i(Vector2i(8, row - 4), Vector2i(4, 3))
	await _drag_grid([_center(rect.position), _center(rect.end - Vector2i.ONE)], MOUSE_BUTTON_LEFT)
	_check(state.rooms.get_room_at(rect.position, 0) != null, "se construye una habitación sobre el césped")
	var door: Edge = Edge.from_side(Vector2i(9, rect.end.y - 1), Edge.Side.SOUTH)
	_check(state.build.place_door(door, 0), "con su puerta hacia la calle")
	_check(not state.build.place_wall(Edge.from_side(Vector2i(9, row), Edge.Side.SOUTH), 0), "pero no se puede levantar una pared entre la acera y la calle")
	await _frames(3)
	_save_args(24)

	# Limpieza.
	await _drag_grid([_center(rect.position), _center(rect.end - Vector2i.ONE)], MOUSE_BUTTON_RIGHT)
	controller.set_tool(BuildController.Tool.NONE)
	state.build.demolish_room(rect, 0)
	state.clock.set_speed(GameClock.Speed.X1)
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_floors() -> void:
	print("== plantas")
	var state: GameState = _main.state
	var controller: BuildController = _main.build_controller
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var stack: LevelStack = _main.level_stack
	var bar: FloorBar = _main.floor_bar
	var layer: AgentsLayer = _main.agents_layer
	var agent_panel: AgentInfoPanel = _main.agent_info_panel
	var row: int = TerrainGenerator.sidewalk_row_of(state.grid.size)
	state.spawner.enabled = false
	state.clock.set_speed(GameClock.Speed.PAUSED)
	camera.zoom = Vector2.ONE
	camera.position = IsoProjection.grid_to_world(Vector2(9, 10))
	await _frames(3)

	# Cambiar de planta con las teclas y con los botones.
	_check(stack.current_level == 0 and bar.get_level_button(0).button_pressed, "se empieza en la planta baja")
	await _press_key(KEY_PAGEUP)
	_check(stack.current_level == 1 and bar.get_level_button(1).button_pressed and stack.get_level_view(1).visible, "RePág sube a la planta 1")
	await _press_key(KEY_PAGEDOWN)
	await _press_key(KEY_PAGEDOWN)
	_check(stack.current_level == -1 and controller.get_level() == -1, "AvPág baja al sótano (y se construye ahí)")
	await _click_button(bar.get_level_button(2))
	_check(stack.current_level == 2 and not stack.get_level_view(0).visible and stack.get_level_view(1).visible, "el botón de la planta 2: se ve ella y, atenuada, la 1")
	await _click_button(bar.get_level_button(0))
	_check(stack.current_level == 0, "y el de la baja vuelve")

	# Suelo arriba solo con apoyo: una sala en la planta baja y, encima, suelo dentro y no fuera.
	var hall := Rect2i(Vector2i(6, 6), Vector2i(5, 5))
	controller.set_tool(BuildController.Tool.ROOM)
	await _drag_grid([_center(hall.position), _center(hall.end - Vector2i.ONE)], MOUSE_BUTTON_LEFT)
	_check(state.rooms.get_room_at(hall.position, 0) != null, "una sala en la planta baja")
	await _click_button(bar.get_level_button(1))
	await _click_button(toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _click_grid(_center(Vector2i(8, 8)), MOUSE_BUTTON_LEFT)
	await _click_grid(_center(Vector2i(14, 8)), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(8, 8), 1) == CellTypes.FloorType.BASIC, "encima de la sala sí hay suelo en la planta 1")
	_check(state.grid.get_floor_type(Vector2i(14, 8), 1) == CellTypes.FloorType.NONE, "sin apoyo debajo, no")
	# La planta de debajo se ve atenuada: la misma celda de la sala cambia de color al subir.
	var dim_cell := Vector2i(9, 9)
	await _send_mouse_motion(Vector2(40.0, 400.0))
	await _frames(3)
	var upper_pixel: Color = _pixel_at_cell(root.get_texture().get_image(), dim_cell)
	await _click_button(bar.get_level_button(0))
	await _send_mouse_motion(Vector2(40.0, 400.0))
	await _frames(3)
	var ground_pixel: Color = _pixel_at_cell(root.get_texture().get_image(), dim_cell)
	_check(not _close(upper_pixel, ground_pixel) and upper_pixel.get_luminance() < ground_pixel.get_luminance(),
			"desde arriba, la sala de abajo se ve atenuada (%s frente a %s)" % [str(upper_pixel), str(ground_pixel)])
	_save_args(33)

	# Sótano: se excava bajo el césped, no bajo la acera.
	await _click_button(bar.get_level_button(-1))
	controller.set_tool(BuildController.Tool.FLOOR)
	await _click_grid(_center(Vector2i(8, 8)), MOUSE_BUTTON_LEFT)
	await _click_grid(_center(Vector2i(8, row)), MOUSE_BUTTON_LEFT)
	_check(state.grid.get_floor_type(Vector2i(8, 8), -1) == CellTypes.FloorType.BASIC, "el sótano bajo el césped")
	_check(state.grid.get_floor_type(Vector2i(8, row), -1) == CellTypes.FloorType.NONE, "bajo la acera no se excava")
	_check(stack.get_level_view(-1).is_dirt(Vector2i(9, 8)), "lo que queda por excavar se ve como tierra")
	await _click_grid(_center(Vector2i(8, 8)), MOUSE_BUTTON_RIGHT)

	# Una escalera de la planta baja a la 1 (con la fila de muebles y clics reales).
	state.build.fill_rect_floor(hall, 1)
	await _click_button(bar.get_level_button(0))
	await _click_button(toolbar.get_furniture_toggle())
	await _click_button(toolbar.get_furniture_button(&"stairs"))
	controller.furniture_rotation = 0
	await _click_grid(_center(Vector2i(8, 8)), MOUSE_BUTTON_LEFT)
	_save_args(35)
	var stairs: PlacedFurniture = state.grid.get_furniture_at(Vector2i(8, 8), 0)
	_check(stairs != null and stairs.has_climb() and state.grid.get_furniture_at(Vector2i(8, 9), 1) == stairs, "la escalera ocupa su hueco en las dos plantas")
	_check(state.grid.link_between(Vector3i(8, 10, 0), Vector3i(8, 7, 1)) != null, "y une la entrada de abajo con la salida de arriba")

	# Un ascensor de tres plantas, una a una con la fila de ascensores.
	state.build.fill_rect_floor(hall, 2)
	await _click_button(toolbar.get_elevator_toggle())
	_check(toolbar.get_elevator_button(&"basic").text == "Ascensor básico (300 €/planta)", "la fila de ascensores con su precio")
	await _click_button(toolbar.get_elevator_button(&"basic"))
	var shaft := Vector2i(6, 6)
	for level in range(0, 3):
		await _click_button(bar.get_level_button(level))
		await _move_mouse_to_grid(_center(shaft))
		_check(_main.furniture_preview.is_active() and _main.furniture_preview.get_text().contains("€"), "vista previa con el coste en la planta %d: '%s'" % [level, _main.furniture_preview.get_text()])
		await _click_grid(_center(shaft), MOUSE_BUTTON_LEFT)
	var elevator: Elevator = state.grid.get_elevator_at(shaft, 0)
	_check(elevator != null and elevator.min_level == 0 and elevator.max_level == 2, "un ascensor de la planta baja a la 2")
	_check(stack.get_elevator_layer(2).get_shaft_node(shaft) != null, "se dibuja su hueco en cada planta")
	await _frames(2)
	_save_args(34)
	controller.set_tool(BuildController.Tool.NONE)
	await _click_button(bar.get_level_button(0))

	# Un huésped con dormitorio en la planta 1 sube en ascensor. Recepción en la baja (con su
	# recepcionista en turno) y el dormitorio arriba, sobre un suelo apoyado en la planta baja.
	state.clock.total_minutes = GameClock.START_MINUTES + 60.0
	state.staff.sync_clock()
	var receptionist: StaffMember = state.staff.hire(&"receptionist")
	var reception_rect := Rect2i(Vector2i(22, 17), Vector2i(4, 3))
	state.build.build_room(reception_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(22, 18), Edge.Side.WEST), 0)
	state.build.place_furniture(GuestRegistry.DESK_FURNITURE, Vector2i(24, 18), 0, 0)
	state.rooms.set_room_type(state.rooms.get_room_at(reception_rect.position, 0).id, GuestRegistry.RECEPTION_TYPE)
	var support := Rect2i(Vector2i(14, 8), Vector2i(8, 8))
	state.build.fill_rect_floor(support, 0)
	state.build.fill_rect_floor(support, 1)
	var bedroom_rect := Rect2i(Vector2i(17, 9), Vector2i(3, 2))
	state.build.build_room(bedroom_rect, 1)
	state.build.place_door(Edge.from_side(bedroom_rect.position, Edge.Side.NORTH), 1)
	state.rooms.set_room_type(state.rooms.get_room_at(bedroom_rect.position, 1).id, GuestRegistry.BEDROOM_TYPE)
	_check(HotelFixture.furnish(state, state.rooms.get_room_at(bedroom_rect.position, 1)), "una cama en el dormitorio de la planta 1")
	var lift_shaft := Vector2i(15, 14)
	for level in range(0, 2):
		state.build.place_elevator(&"basic", lift_shaft, 0, level)
	await _frames(3)
	_check(_main.hotel_status_label.text.contains("Dormitorios libres 1/1"), "el resumen cuenta el dormitorio de arriba: '%s'" % _main.hotel_status_label.text)
	var guest: Guest = state.guests.arrive(0)
	_check(guest != null, "llega un huésped")
	var guest_agent: Agent = state.agents.get_agent(guest.agent_id)
	controller.set_tool(BuildController.Tool.AGENT)
	controller.select_agent(guest.agent_id)
	state.clock.set_speed(GameClock.Speed.X3)
	var riding: bool = await _wait_until(func() -> bool: return guest_agent.state == Agent.State.RIDING, 3000)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	await _frames(2)
	_check(riding and agent_panel.get_plain_text().contains("En el ascensor"), "sube en el ascensor y el panel lo dice: '%s'" % agent_panel.get_plain_text())
	_check(not layer.get_view(guest.agent_id).visible, "dentro de la cabina no se dibuja")
	state.clock.set_speed(GameClock.Speed.X3)
	var stayed: bool = await _wait_until(func() -> bool: return guest.state == Guest.State.STAYING, 2000)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	_check(stayed and guest_agent.level == 1, "se aloja en la planta 1 (estado %d, planta %d)" % [guest.state, guest_agent.level])
	_check(layer.get_view(guest.agent_id).get_parent() == stack.get_entities_root(1), "su vista cuelga de la planta 1")
	await _click_button(bar.get_level_button(1))
	camera.position = IsoProjection.grid_to_world(guest_agent.position)
	await _send_mouse_motion(Vector2(40.0, 400.0))
	await _frames(4)
	var body: Vector2 = _screen_of_world(layer.get_view(guest.agent_id).lying_body_point())
	var body_pixel: Color = root.get_texture().get_image().get_pixelv(Vector2i(body))
	_save_args(36)
	# Si falla, el mensaje dice dónde estaban la cámara y el huésped: un fallo intermitente aquí fue
	# casi seguro la cámara movida por una tecla real (WASD/flechas) con la ventana de la prueba activa.
	_check(_close(body_pixel, AgentView.body_color_of(guest_agent)), "se le ve tumbado en la cama de la planta 1 (%s; cámara %s, esperada %s; huésped en %s, planta %d, tumbado %s)" % [
			str(body_pixel), str(camera.position), str(IsoProjection.grid_to_world(guest_agent.position)),
			str(guest_agent.position), guest_agent.level, str(layer.get_view(guest.agent_id).is_lying())])
	_check(agent_panel.get_plain_text().contains("Alojado"), "el panel del huésped: '%s'" % agent_panel.get_plain_text())

	# Limpieza.
	controller.set_tool(BuildController.Tool.NONE)
	state.staff.fire(receptionist.id)
	for placed in state.agents.get_agents():
		state.agents.remove(placed.id)
	await _click_button(bar.get_level_button(0))
	for level in range(0, 2):
		state.build.remove_elevator_at(lift_shaft, level)
	for level in range(0, 3):
		state.build.remove_elevator_at(shaft, level)
	state.build.remove_furniture(stairs.id)
	state.build.demolish_room(bedroom_rect, 1)
	state.build.clear_rect_floor(support, 1)
	state.build.clear_rect_floor(support, 0)
	for level in [2, 1]:
		state.build.clear_rect_floor(hall, level)
	state.build.demolish_room(hall, 0)
	state.build.demolish_room(reception_rect, 0)
	_check(state.grid.get_elevators().is_empty() and state.grid.get_stairs().is_empty(), "todo recogido")
	state.clock.set_speed(GameClock.Speed.X1)
	state.clock.total_minutes = GameClock.START_MINUTES
	state.staff.sync_clock()
	camera.position = IsoProjection.grid_to_world(Vector2(state.grid.size) * 0.5)
	await _frames(3)


func _check_saves() -> void:
	print("== partidas")
	_clean_saves()
	var state: GameState = _main.state
	var toolbar: BuildToolbar = _main.toolbar
	var camera: IsoCamera = _main.camera
	var away := Vector2(40.0, 400.0) # un punto sin nada, para que el cursor no tape las celdas
	state.clock.set_speed(GameClock.Speed.PAUSED)
	camera.position = IsoProjection.grid_to_world(Vector2(22, 22))
	await _frames(4)

	# Algo reconocible que guardar: un suelo, piezas en el inventario y un saldo.
	await _click_button(toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _click_grid(_center(Vector2i(20, 20)), MOUSE_BUTTON_LEFT)
	_main.build_controller.set_tool(BuildController.Tool.NONE)
	state.inventory.add(BuildItem.Kind.WALL, BuildItem.Condition.USED, 4)
	var saved_balance: int = state.ledger.balance
	var saved_camera: Vector2 = camera.position
	_check(not SaveGame.has_slot(SaveGame.MANUAL_SLOT, TEST_SAVE_DIR), "todavía no hay partida guardada")
	await _press_key(KEY_F5)
	_check(SaveGame.has_slot(SaveGame.MANUAL_SLOT, TEST_SAVE_DIR), "F5 guarda la partida")
	_check(_main.notice_label.visible and _main.notice_label.text == "Partida guardada", "y avisa: '%s'" % _main.notice_label.text)

	# Cambios posteriores que cargar tiene que deshacer.
	_main.build_controller.set_tool(BuildController.Tool.FLOOR)
	await _click_grid(_center(Vector2i(21, 20)), MOUSE_BUTTON_LEFT)
	_main.build_controller.set_tool(BuildController.Tool.NONE)
	state.ledger.record(Ledger.Category.UPKEEP, -123, "cambio posterior")
	state.inventory.add(BuildItem.Kind.DOOR, BuildItem.Condition.NEW, 2)
	await _send_mouse_motion(away)
	await _frames(3)
	var before: Image = root.get_texture().get_image()
	var empty_pixel: Color = _pixel_at_cell(before, Vector2i(26, 20))
	_check(not _close(_pixel_at_cell(before, Vector2i(21, 20)), empty_pixel), "antes de cargar se ve el segundo suelo")

	await _press_key(KEY_F9)
	var loaded: GameState = _main.state
	_check(loaded != state, "F9 sustituye la partida por la guardada")
	_check(loaded.ledger.balance == saved_balance, "el saldo vuelve a %d (%d)" % [saved_balance, loaded.ledger.balance])
	_check(loaded.grid.get_floor_type(Vector2i(20, 20), 0) == CellTypes.FloorType.BASIC, "el primer suelo está")
	_check(loaded.grid.get_floor_type(Vector2i(21, 20), 0) == CellTypes.FloorType.NONE, "el segundo suelo ya no")
	_check(loaded.inventory.total_items() == 4, "el inventario vuelve a tener 4 piezas (%d)" % loaded.inventory.total_items())
	_check(_main.money_button.text.contains(MoneyTexts.format(saved_balance)), "el saldo en pantalla se actualiza: '%s'" % _main.money_button.text)
	_check(_main.notice_label.visible and _main.notice_label.text == "Partida cargada", "avisa: '%s'" % _main.notice_label.text)
	_check(_main.camera.position.is_equal_approx(saved_camera), "la cámara se conserva")
	await _send_mouse_motion(away)
	await _frames(4)
	var after: Image = root.get_texture().get_image()
	_check(_close(_pixel_at_cell(after, Vector2i(21, 20)), empty_pixel), "en pantalla ya no se ve el segundo suelo")
	_check(not _close(_pixel_at_cell(after, Vector2i(20, 20)), empty_pixel), "y sí el primero")
	_save_args(23)

	# La partida cargada sigue funcionando: el reloj corre y se puede construir.
	loaded.clock.set_speed(GameClock.Speed.X1)
	var minutes: float = loaded.clock.total_minutes
	await _frames(10)
	_check(loaded.clock.total_minutes > minutes, "el reloj de la partida cargada avanza")
	loaded.clock.set_speed(GameClock.Speed.PAUSED)
	await _click_button(_main.toolbar.get_tool_button(BuildController.Tool.FLOOR))
	await _click_grid(_center(Vector2i(21, 20)), MOUSE_BUTTON_LEFT)
	_check(loaded.grid.get_floor_type(Vector2i(21, 20), 0) == CellTypes.FloorType.BASIC, "se puede construir con la vista nueva")
	_main.build_controller.set_tool(BuildController.Tool.NONE)

	# Sin autoguardado, Mayús+F9 avisa y no cambia nada.
	await _press_key(KEY_F9, true)
	_check(_main.state == loaded and _main.notice_label.text.begins_with("No se pudo cargar"), "sin autoguardado no carga: '%s'" % _main.notice_label.text)

	# Un archivo roto tampoco cambia nada.
	var file: FileAccess = FileAccess.open(SaveGame.slot_path(SaveGame.MANUAL_SLOT, TEST_SAVE_DIR), FileAccess.WRITE)
	file.store_string("{ esto está roto")
	file.close()
	var balance_now: int = loaded.ledger.balance
	await _press_key(KEY_F9)
	_check(_main.state == loaded and loaded.ledger.balance == balance_now, "un archivo roto no estropea la partida")
	_check(_main.notice_label.text.begins_with("No se pudo cargar"), "y lo dice: '%s'" % _main.notice_label.text)

	# Autoguardado al empezar un día.
	_check(not SaveGame.has_slot(SaveGame.AUTO_SLOT, TEST_SAVE_DIR), "todavía no hay autoguardado")
	loaded.clock.total_minutes += 1440.0
	await _frames(3)
	_check(SaveGame.has_slot(SaveGame.AUTO_SLOT, TEST_SAVE_DIR), "al empezar un día se autoguarda")
	var auto_balance: int = loaded.ledger.balance
	loaded.ledger.record(Ledger.Category.UPKEEP, -50, "cambio posterior")
	await _press_key(KEY_F9, true)
	_check(_main.state != loaded and _main.state.ledger.balance == auto_balance, "Mayús+F9 carga el autoguardado")
	_check(_main.notice_label.text == "Autoguardado cargado", "y avisa: '%s'" % _main.notice_label.text)

	# Limpieza.
	_clean_saves()
	_main.state.clock.set_speed(GameClock.Speed.X1)
	_main.camera.position = IsoProjection.grid_to_world(Vector2(_main.state.grid.size) * 0.5)
	await _frames(3)


func _clean_saves() -> void:
	var settings_file: String = TEST_SETTINGS_DIR.path_join(DisplaySettings.FILE_NAME)
	if FileAccess.file_exists(settings_file):
		DirAccess.remove_absolute(settings_file)
	if DirAccess.dir_exists_absolute(TEST_SAVE_DIR):
		for file_name: String in DirAccess.get_files_at(TEST_SAVE_DIR):
			DirAccess.remove_absolute(TEST_SAVE_DIR + "/" + file_name)
		DirAccess.remove_absolute(TEST_SAVE_DIR)


func _pixel_at_cell(image: Image, cell: Vector2i) -> Color:
	return image.get_pixelv(Vector2i(_screen_of_grid(Vector2(cell) + Vector2(0.5, 0.5))))


func _press_key(keycode: Key, shift: bool = false, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.pressed = true
	Input.parse_input_event(event)
	await _frames(2)
	event = InputEventKey.new()
	event.keycode = keycode
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.pressed = false
	Input.parse_input_event(event)
	await _frames(1)


# --- Utilidades -------------------------------------------------------------------------

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  OK    %s" % message)
	else:
		_failures += 1
		print("  FALLO %s" % message)


func _save_args(index: int) -> void:
	_save(OS.get_cmdline_user_args(), index)


func _click_grid(grid_pos: Vector2, button: MouseButton) -> void:
	await _move_mouse_to_grid(grid_pos)
	var screen: Vector2 = _screen_of_grid(grid_pos)
	await _send_mouse_button(button, true, screen)
	await _send_mouse_button(button, false, screen)


## Mantiene el botón pulsado mientras el ratón pasa por los puntos indicados.
func _drag_grid(points: Array[Vector2], button: MouseButton, shift: bool = false) -> void:
	await _begin_drag_grid(points, button, shift)
	await _end_drag_grid(points[points.size() - 1], button, shift)


## Pulsa y mueve por los puntos sin soltar (para poder comprobar cosas a mitad del arrastre).
func _begin_drag_grid(points: Array[Vector2], button: MouseButton, shift: bool = false) -> void:
	await _move_mouse_to_grid(points[0])
	await _send_mouse_button(button, true, _screen_of_grid(points[0]), shift)
	for i in range(1, points.size()):
		await _move_mouse_to_grid(points[i])


func _end_drag_grid(end_point: Vector2, button: MouseButton, shift: bool = false) -> void:
	await _send_mouse_button(button, false, _screen_of_grid(end_point), shift)


func _center(cell: Vector2i) -> Vector2:
	return Vector2(cell) + Vector2(0.5, 0.5)


func _save(args: PackedStringArray, index: int) -> void:
	if args.size() <= index:
		return
	root.get_texture().get_image().save_png(args[index])
	print("captura: %s" % args[index])


func _frames(count: int) -> void:
	for i in range(count):
		await process_frame


## Posición de pantalla correspondiente a un punto fraccionario de la cuadrícula.
func _screen_of_grid(grid_pos: Vector2) -> Vector2:
	return _screen_of_world(IsoProjection.grid_to_world(grid_pos))


## Posición de pantalla de un punto del mundo.
func _screen_of_world(world: Vector2) -> Vector2:
	var camera: IsoCamera = _main.camera
	var vp: Vector2 = root.get_visible_rect().size
	return (world - camera.position) * camera.zoom.x + vp * 0.5


func _move_mouse_to_grid(grid_pos: Vector2) -> void:
	await _send_mouse_motion(_screen_of_grid(grid_pos))


func _send_mouse_motion(screen_pos: Vector2, relative: Vector2 = Vector2.ZERO) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _to_window(screen_pos)
	event.global_position = event.position
	event.relative = relative
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		event.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	Input.parse_input_event(event)
	await _frames(2)


func _send_mouse_button(button: MouseButton, pressed: bool, screen_pos: Vector2, shift: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.shift_pressed = shift
	event.button_index = button
	event.pressed = pressed
	event.position = _to_window(screen_pos)
	event.global_position = event.position
	Input.parse_input_event(event)
	await _frames(2)


func _send_wheel(screen_pos: Vector2, button: MouseButton) -> void:
	await _send_mouse_button(button, true, screen_pos)
	await _send_mouse_button(button, false, screen_pos)


func _wall_list(grid: GridMap2D) -> String:
	var parts: Array[String] = []
	for y in range(grid.size.y + 1):
		for x in range(grid.size.x + 1):
			for axis: Edge.Axis in [Edge.Axis.X, Edge.Axis.Y]:
				var edge := Edge.new(Vector2i(x, y), axis)
				if grid.is_edge_valid(edge, 0) and grid.has_wall(edge, 0):
					parts.append("(%d,%d,%d)" % [x, y, axis])
	return " ".join(parts)


## Los eventos inyectados van en píxeles de la ventana; las posiciones de los controles y del mapa, en
## los de la vista (lógicos). Con la escala de la interfaz distinta de 100 % no coinciden.
func _to_window(logical: Vector2) -> Vector2:
	return logical * (Vector2(root.size) / root.get_visible_rect().size)
