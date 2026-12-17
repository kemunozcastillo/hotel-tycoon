extends SceneTree
## Verificación con ventana (necesita GPU) de la pantalla de inicio y el menú de pausa, con clics
## y teclas inyectados: Nueva partida en una ranura, Esc en cascada, guardar desde la pausa, volver
## al menú, Continuar y Cargar, confirmar al sustituir una ranura, un archivo roto y las Opciones
## (sonido, escala de la interfaz y velocidad de la cámara) en el inicio y en la pausa.
##   godot --path . --script res://tests/menu_check.gd -- inicio.png ranuras.png pausa.png continuar.png
## Usa sus propias partidas (user://test_menu_saves) y las borra al terminar.

const TEST_SAVE_DIR: String = "user://test_menu_saves"
const START_MENU_SCENE: String = "res://ui/start_menu.tscn"
const MARK_CELL: Vector2i = Vector2i(14, 12) # una celda de césped donde se pone un suelo reconocible
## Ajustes de pantalla de prueba: las Opciones no tocan los del jugador.
const TEST_SETTINGS_DIR: String = "user://test_menu_settings"

var _failures: int = 0


func _initialize() -> void:
	_clean_saves()
	# En silencio (Master; los ajustes del jugador van en Music y Effects y no se tocan).
	AudioServer.set_bus_mute(0, true)
	DisplaySettings.set_current(DisplaySettings.load_from(TEST_SETTINGS_DIR))
	var menu: StartMenu = (load(START_MENU_SCENE) as PackedScene).instantiate() as StartMenu
	menu.save_directory = TEST_SAVE_DIR
	root.add_child(menu)
	current_scene = menu
	await _frames(3)

	await _check_empty_menu()
	await _check_new_game()
	await _check_pause_and_save()
	await _check_continue()
	await _check_load_and_replace()
	await _check_broken_save()

	_clean_saves()
	print("")
	print("FALLOS: %d" % _failures if _failures > 0 else "TODO OK")
	quit(1 if _failures > 0 else 0)


func _check_empty_menu() -> void:
	print("== menu sin partidas")
	var menu: StartMenu = _menu()
	_check(menu != null, "la escena actual es la pantalla de inicio")
	_check(menu.get_continue_button().disabled, "sin partidas, Continuar está desactivado")
	_check(menu.get_load_button().disabled, "sin partidas, Cargar está desactivado")
	_check(_sound_boxes(menu).size() == 1, "el menú de inicio tiene el volumen (dentro de Opciones)")
	await _check_options(menu.get_options_button(), menu.get_options_box(), menu.get_new_button())
	var audio: HotelAudio = HotelAudio.ensure(self)
	_check(audio.is_inside_tree() and audio.get_music().is_playing(), "la música ya suena en el menú")
	_save_args(0)
	await _click_button(menu.get_continue_button())
	_check(_menu() != null, "pulsar Continuar desactivado no hace nada")


func _check_new_game() -> void:
	print("== nueva partida")
	var menu: StartMenu = _menu()
	await _click_button(menu.get_new_button())
	var picker: SlotPicker = menu.get_picker()
	_check(picker.visible and picker.get_slot_button(SaveGame.AUTO_SLOT) == null, "Nueva partida muestra las 5 ranuras, sin el autoguardado")
	_check(picker.get_slot_button(SaveSlots.slot_id(2)).text == "Ranura 2 — vacía", "texto de una ranura vacía: '%s'" % picker.get_slot_button(SaveSlots.slot_id(2)).text)
	_save_args(1)
	await _press_key(KEY_ESCAPE)
	_check(not picker.visible and menu.get_new_button().is_visible_in_tree(), "Esc en la lista vuelve al menú")
	await _click_button(menu.get_new_button())
	await _click_button(picker.get_slot_button(SaveSlots.slot_id(2)))
	await _frames(3)
	var game: HotelGame = _game()
	_check(game != null, "elegir una ranura vacía abre la partida")
	if game == null:
		return
	_check(game.current_slot == SaveSlots.slot_id(2), "la partida guarda en la ranura elegida")
	_check(game.save_directory == TEST_SAVE_DIR, "la partida usa la carpeta de partidas del menú")
	_check(game.state.grid.get_terrain_index(MARK_CELL, 0) != 0, "es la partida real (con terreno exterior)")


func _check_pause_and_save() -> void:
	print("== pausa y guardar")
	var game: HotelGame = _game()
	if game == null:
		return
	game.state.build.fill_rect_floor(Rect2i(MARK_CELL, Vector2i.ONE), 0)
	_check(game.state.grid.get_floor_type(MARK_CELL, 0) == CellTypes.FloorType.BASIC, "se construye un suelo de referencia")
	_check(game.state.staff.hire(&"receptionist") != null, "se contrata un recepcionista (la partida guardada tendrá personal)")
	var pause: PauseMenu = game.pause_menu

	# Esc en cascada: primero deselecciona la herramienta, después abre la pausa.
	game.build_controller.set_tool(BuildController.Tool.FLOOR)
	await _press_key(KEY_ESCAPE)
	_check(game.build_controller.current_tool == BuildController.Tool.NONE and not pause.is_open(), "con herramienta, Esc solo la deselecciona")
	await _press_key(KEY_ESCAPE)
	_check(pause.is_open() and paused, "sin herramienta, Esc abre la pausa y para el juego")
	var minutes: float = game.state.clock.total_minutes
	await _frames(10)
	_check(game.state.clock.total_minutes == minutes, "en pausa el reloj no avanza")
	await _click_button(pause.get_options_button())
	var boxes: Array[Node] = _sound_boxes(pause)
	_check(boxes.size() == 1 and (boxes[0] as Control).is_visible_in_tree(), "Opciones de la pausa muestra el volumen")
	await _press_key(KEY_ESCAPE)
	_check(pause.is_open() and pause.get_resume_button().is_visible_in_tree(), "Esc en Opciones vuelve a la pausa")
	var music: MusicPlayer = HotelAudio.ensure(self).get_music()
	_check(music.is_playing(), "la música sigue con el juego en pausa")
	_save_args(2)

	# Guardar en la ranura de esta partida: sin confirmación.
	await _click_button(pause.get_save_button())
	var picker: SlotPicker = pause.get_picker()
	_check(picker.visible and picker.get_slot_button(SaveSlots.slot_id(2)).text.ends_with("(esta partida)"), "la lista marca la ranura de esta partida")
	await _click_button(picker.get_slot_button(SaveSlots.slot_id(2)))
	_check(SaveGame.has_slot(SaveSlots.slot_id(2), TEST_SAVE_DIR), "Guardar escribe la ranura 2")
	_check(pause.get_message() == "Guardado en la Ranura 2", "aviso: '%s'" % pause.get_message())

	# Guardar en otra ranura vacía (un segundo después, para que sea la más reciente).
	await create_timer(1.1, true).timeout
	await _click_button(pause.get_save_button())
	await _click_button(picker.get_slot_button(SaveSlots.slot_id(3)))
	_check(SaveGame.has_slot(SaveSlots.slot_id(3), TEST_SAVE_DIR) and game.current_slot == SaveSlots.slot_id(3), "guardar en la ranura 3 la convierte en la de esta partida")

	# Una ranura ocupada por otra partida pide confirmación; Esc la cancela sin guardar.
	await _click_button(pause.get_save_button())
	await _click_button(picker.get_slot_button(SaveSlots.slot_id(2)))
	_check(picker.is_confirming(), "guardar encima de otra ranura pide confirmación")
	await _press_key(KEY_ESCAPE)
	_check(not picker.is_confirming() and picker.visible, "Esc cancela la confirmación")
	await _press_key(KEY_ESCAPE)
	_check(not picker.visible and pause.is_open(), "Esc vuelve al menú de pausa")
	await _press_key(KEY_ESCAPE)
	_check(not pause.is_open() and not paused, "Esc cierra la pausa y el juego sigue")

	# F5 guarda en la ranura de la partida.
	game.state.ledger.record(Ledger.Category.SALE, 777, "prueba F5")
	await _press_key(KEY_F5)
	var loaded: SaveGame.LoadResult = SaveGame.load_slot(SaveSlots.slot_id(3), game.state.rules, null, TEST_SAVE_DIR)
	_check(loaded.is_ok() and loaded.state.ledger.balance == game.state.ledger.balance, "F5 guarda en la ranura 3")

	await _press_key(KEY_ESCAPE)
	await _click_button(pause.get_menu_button())
	await _frames(3)
	_check(_menu() != null and not paused, "Menú principal vuelve a la pantalla de inicio sin pausa")


func _check_continue() -> void:
	print("== continuar")
	var menu: StartMenu = _menu()
	if menu == null:
		return
	var continue_button: Button = menu.get_continue_button()
	_check(not continue_button.disabled and continue_button.text.begins_with("Continuar — Ranura 3"), "Continuar ofrece la más reciente: '%s'" % continue_button.text)
	await _click_button(continue_button)
	await _frames(3)
	var game: HotelGame = _game()
	_check(game != null, "Continuar abre la partida")
	if game == null:
		return
	_check(game.state.grid.get_floor_type(MARK_CELL, 0) == CellTypes.FloorType.BASIC, "con lo construido antes de guardar")
	_check(game.current_slot == SaveSlots.slot_id(3), "y sigue guardando en su ranura")
	_check(game.state.staff_rules.staff_required, "la partida cargada desde el menú sigue exigiendo personal")
	_check(game.state.guest_rules.needs_enabled and game.state.guest_rules.complaints_enabled, "y con las necesidades y la reputación de los huéspedes")
	_check(game.state.staff.get_members().size() == 1, "y conserva al recepcionista contratado")
	await _frames(2)
	_save_args(3)
	await _press_key(KEY_ESCAPE)
	await _click_button(game.pause_menu.get_menu_button())
	await _frames(3)


func _check_load_and_replace() -> void:
	print("== cargar y sustituir")
	var menu: StartMenu = _menu()
	if menu == null:
		return
	await _click_button(menu.get_load_button())
	var picker: SlotPicker = menu.get_picker()
	_check(picker.get_slot_button(SaveGame.AUTO_SLOT) != null and picker.get_slot_button(SaveGame.AUTO_SLOT).disabled, "Cargar lista el autoguardado (desactivado si no existe)")
	_check(picker.get_slot_button(SaveSlots.slot_id(1)).disabled, "las ranuras vacías no se pueden cargar")
	await _click_button(picker.get_slot_button(SaveSlots.slot_id(2)))
	await _frames(3)
	var game: HotelGame = _game()
	_check(game != null and game.current_slot == SaveSlots.slot_id(2), "Cargar abre la ranura elegida")
	if game == null:
		return
	await _press_key(KEY_ESCAPE)
	await _click_button(game.pause_menu.get_menu_button())
	await _frames(3)

	# Empezar una partida nueva en una ranura ocupada pide confirmación.
	menu = _menu()
	await _click_button(menu.get_new_button())
	picker = menu.get_picker()
	await _click_button(picker.get_slot_button(SaveSlots.slot_id(2)))
	_check(picker.is_confirming() and _menu() != null, "Nueva partida en una ranura ocupada pide confirmación")
	await _click_button(picker.get_confirm_button())
	await _frames(3)
	game = _game()
	_check(game != null and game.current_slot == SaveSlots.slot_id(2), "al confirmar empieza la partida en esa ranura")
	if game == null:
		return
	_check(game.state.grid.get_floor_type(MARK_CELL, 0) == CellTypes.FloorType.NONE, "y es una partida nueva")
	_check(SaveGame.has_slot(SaveSlots.slot_id(2), TEST_SAVE_DIR), "la partida anterior sigue en disco hasta que se guarde")
	await _press_key(KEY_ESCAPE)
	await _click_button(game.pause_menu.get_menu_button())
	await _frames(3)


func _check_broken_save() -> void:
	print("== partida rota")
	# Un archivo con reloj y saldo (parece bueno en la lista) pero sin mapa: falla al cargar.
	await create_timer(1.1, true).timeout
	var file: FileAccess = FileAccess.open(SaveGame.slot_path(SaveSlots.slot_id(5), TEST_SAVE_DIR), FileAccess.WRITE)
	file.store_string(JSON.stringify({"game": SaveGame.GAME_ID, "version": SaveGame.VERSION,
			"clock": {"total_minutes": SaveReader.float_data(30.0)}, "ledger": {"balance": 5}}))
	file.close()
	var menu: StartMenu = _menu()
	menu.refresh()
	_check(menu.get_continue_button().text.begins_with("Continuar — Ranura 5"), "Continuar ofrece la ranura 5")
	await _click_button(menu.get_continue_button())
	await _frames(3)
	_check(_menu() != null, "si la partida no se puede cargar se queda en el menú")
	_check(menu.get_message().begins_with("No se pudo cargar"), "y avisa: '%s'" % menu.get_message())


## Opciones con clics reales: se abre, la escala cambia la ventana y la cámara, la velocidad se guarda
## y Volver regresa. Deja todo como estaba (100 %, Normal).
func _check_options(open_button: Button, box: OptionsBox, main_button: Button) -> void:
	print("== opciones")
	await _click_button(open_button)
	_check(box.is_visible_in_tree() and not main_button.is_visible_in_tree(), "Opciones sustituye a los botones del menú")
	_check(box.get_sound_box().is_visible_in_tree(), "con el volumen dentro")
	_check(box.get_fullscreen_check().is_visible_in_tree() and not box.get_fullscreen_check().button_pressed,
			"la casilla de pantalla completa se ve (sin marcar)")
	await _click_button(box.get_scale_button(1.1))
	await _frames(2)
	_check(is_equal_approx(root.content_scale_factor, 1.1), "110 %% agranda la interfaz (%.2f)" % root.content_scale_factor)
	_check(is_equal_approx(DisplaySettings.load_from(TEST_SETTINGS_DIR).ui_scale, 1.1), "y se guarda")
	await _click_button(box.get_scale_button(1.0))
	await _frames(2)
	_check(is_equal_approx(root.content_scale_factor, 1.0), "100 % la deja como estaba")
	await _click_button(box.get_speed_button(1.5))
	_check(is_equal_approx(DisplaySettings.current().camera_speed, 1.5), "la velocidad de la cámara se elige y se guarda")
	await _click_button(box.get_speed_button(1.0))
	await _click_button(box.get_back_button())
	_check(main_button.is_visible_in_tree() and not box.is_visible_in_tree(), "Volver regresa al menú")


# --- Utilidades -------------------------------------------------------------------------------

func _sound_boxes(node: Node) -> Array[Node]:
	var boxes: Array[Node] = []
	boxes.assign(node.find_children("*", "", true, false).filter(func(child: Node) -> bool: return child is SoundSettingsBox))
	return boxes


func _menu() -> StartMenu:
	return current_scene as StartMenu


func _game() -> HotelGame:
	return current_scene as HotelGame


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  OK    %s" % message)
	else:
		_failures += 1
		print("  FALLO %s" % message)


func _clean_saves() -> void:
	var settings_file: String = TEST_SETTINGS_DIR.path_join(DisplaySettings.FILE_NAME)
	if FileAccess.file_exists(settings_file):
		DirAccess.remove_absolute(settings_file)
	if DirAccess.dir_exists_absolute(TEST_SAVE_DIR):
		for file_name: String in DirAccess.get_files_at(TEST_SAVE_DIR):
			DirAccess.remove_absolute(TEST_SAVE_DIR + "/" + file_name)
		DirAccess.remove_absolute(TEST_SAVE_DIR)


func _save_args(index: int) -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() <= index:
		return
	root.get_texture().get_image().save_png(args[index])
	print("captura: %s" % args[index])


func _frames(count: int) -> void:
	for i in range(count):
		await process_frame


func _click_button(button: Button) -> void:
	var position: Vector2 = button.get_global_rect().get_center()
	await _send_mouse_motion(position)
	await _send_mouse_button(true, position)
	await _send_mouse_button(false, position)


func _send_mouse_motion(screen_pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _to_window(screen_pos)
	event.global_position = event.position
	Input.parse_input_event(event)
	await _frames(2)


func _send_mouse_button(pressed: bool, screen_pos: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = _to_window(screen_pos)
	event.global_position = event.position
	Input.parse_input_event(event)
	await _frames(2)


func _press_key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	Input.parse_input_event(event)
	await _frames(2)
	event = InputEventKey.new()
	event.keycode = keycode
	event.pressed = false
	Input.parse_input_event(event)
	await _frames(1)


## Los eventos inyectados van en píxeles de la ventana; las posiciones de los controles y del mapa, en
## los de la vista (lógicos). Con la escala de la interfaz distinta de 100 % no coinciden.
func _to_window(logical: Vector2) -> Vector2:
	return logical * (Vector2(root.size) / root.get_visible_rect().size)
