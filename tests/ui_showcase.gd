extends SceneTree
## Capturas de la interfaz de la partida real (con ventana, necesita GPU), para comparar antes y
## después de cambiar la interfaz:
##   godot --path . --script res://tests/ui_showcase.gd -- <carpeta>
## Guarda una captura por estado: inicio, filas de muebles y ascensores, paneles abiertos, saldo
## grande, paneles de habitación y agente y el menú de pausa.

var _main: HotelGame
var _dir: String = ""


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_dir = args[0] if args.size() > 0 else "user://ui_showcase"
	DirAccess.make_dir_recursive_absolute(_dir)
	AudioServer.set_bus_mute(0, true)
	# Ajustes de pantalla de prueba: ni se leen ni se escriben los del jugador.
	DisplaySettings.set_current(DisplaySettings.load_from("user://test_ui_showcase"))
	_main = load("res://view/main.tscn").instantiate()
	_main.save_directory = "user://test_ui_showcase"
	_main.autosave_enabled = false
	root.add_child(_main)
	await _frames(3)
	await _shot("01_inicio")
	_main.stars_panel.set_open(false)

	_main.toolbar._furniture_toggle.button_pressed = true
	await _shot("02_fila_muebles")
	_main.toolbar._furniture_toggle.button_pressed = false
	_main.toolbar._elevator_toggle.button_pressed = true
	await _shot("03_fila_ascensores")
	_main.toolbar._elevator_toggle.button_pressed = false

	_main.state.ledger.record(Ledger.Category.SALE, 1234567, "prueba")
	await _shot("04_saldo_grande")

	# Un hotel pequeño con huéspedes y personal, para los paneles.
	var state: GameState = _main.state
	state.build.build_room(Rect2i(8, 8, 6, 5), 0)
	for type_id: StringName in [&"receptionist", &"cleaner", &"handyman"]:
		state.staff.hire(type_id)
	_main.toggle_staff_panel()
	await _shot("05_personal")
	var members: Array[StaffMember] = state.staff.get_members()
	if not members.is_empty():
		_main.schedule_editor.open(members[0].id)
		await _shot("06_horario")
	_main.toggle_staff_panel()

	_main.inventory_panel.set_open(true)
	await _shot("07_inventario")
	_main.inventory_panel.set_open(false)
	_main.finance_panel.set_open(true)
	await _shot("08_finanzas")
	_main.finance_panel.set_open(false)
	_main.reputation_panel.toggle()
	await _shot("09_opiniones")
	_main.reputation_panel.toggle()

	# Saldo negativo grande y el panel de habitación.
	state.ledger.record(Ledger.Category.UPKEEP, -99999999, "prueba")
	var room: Room = state.rooms.get_room_at(Vector2i(10, 10), 0)
	_main.room_info_panel.show_room(room)
	await _shot("10_negativo_habitacion")

	_main.toggle_center_panel(_main.shortcuts_panel)
	await _shot("12_atajos")
	_main.toggle_center_panel(_main.shortcuts_panel)
	_main.toolbar.get_types_toggle().button_pressed = true
	await _shot("13_fila_tipos")
	_main.toolbar.get_types_toggle().button_pressed = false

	_main.pause_menu.open()
	await _shot("11_pausa")
	_main.pause_menu.open_options()
	await _shot("14_opciones")
	_main.pause_menu.close()

	print("hecho")
	quit(0)


func _shot(name: String) -> void:
	await _frames(3)
	var path: String = _dir.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("captura: %s" % path)


func _frames(count: int) -> void:
	for i in range(count):
		await process_frame
