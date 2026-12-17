extends SceneTree
## Herramienta de verificación visual del arte (NO es un test automático; necesita ventana y GPU):
##   godot --path . --script res://tests/art_showcase.gd -- <carpeta_salida>
## Monta un hotel completo (recepción con mostrador, dormitorios amueblados, baño, almacén, pasillo,
## personal contratado, huéspedes, montones y una galería con cada mueble en sus 4 giros), simula un
## rato sin ventana y guarda varias capturas en la carpeta: vista general en modo Corte y en modo
## Arriba, y primeros planos de los dormitorios, la recepción y la galería de muebles.

const OUTPUT_DEFAULT: String = "user://showcase"
const LEVEL: int = 0

## Galería: cada tipo de mueble en un bloque de 6 x 6 celdas con sus cuatro giros (2 x 2 huecos de
## 3 x 3), cinco bloques por fila.
const GALLERY_ORIGIN: Vector2i = Vector2i(1, 2)
const RECEPTION_RECT: Rect2i = Rect2i(Vector2i(9, 24), Vector2i(8, 5))
const CORRIDOR_RECT: Rect2i = Rect2i(Vector2i(2, 21), Vector2i(28, 3))
const BATHROOM_RECT: Rect2i = Rect2i(Vector2i(22, 18), Vector2i(3, 3))
const STORAGE_RECT: Rect2i = Rect2i(Vector2i(26, 17), Vector2i(4, 4))


func _initialize() -> void:
	# En silencio (Master; los ajustes del jugador van en Music y Effects y no se tocan).
	AudioServer.set_bus_mute(0, true)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var output: String = args[0] if args.size() > 0 else OUTPUT_DEFAULT
	DirAccess.make_dir_recursive_absolute(output)

	var state: GameState = GameState.new_hotel_game(EconomyRules.without_costs(), StaffRules.load_default())
	_build_hotel(state)
	_simulate(state)
	state.clock.set_speed(GameClock.Speed.PAUSED)
	# Montones (después de simular, para que el operario no se los haya llevado aún) de 1, 2 y 3 cajas.
	state.piles.add(Vector2i(4, 22), LEVEL, BuildItem.Kind.FLOOR, BuildItem.Condition.USED, 8)
	state.piles.add(Vector2i(19, 23), LEVEL, BuildItem.Kind.WALL, BuildItem.Condition.USED, 25)
	state.piles.add(Vector2i(24, 22), LEVEL, BuildItem.Kind.DOOR, BuildItem.Condition.USED, 15)

	var main: HotelGame = load("res://view/main.tscn").instantiate() as HotelGame
	main.initial_state = state
	main.autosave_enabled = false
	root.add_child(main)
	await _frames(5)

	var camera: IsoCamera = main.camera
	# El ratón real no debe salir en las capturas (cursor de celda ni paneles de información).
	main.cursor.visible = false
	main.room_info_panel.visible = false
	main.agent_info_panel.visible = false
	var shots: Array = [
		# [nombre, centro (celda), zoom, modo de paredes, HUD visible]
		["overview_cutaway", Vector2(16, 17), 0.9, WallViewMode.Mode.CUTAWAY, true],
		["overview_up", Vector2(16, 17), 0.9, WallViewMode.Mode.UP, false],
		["bedrooms", Vector2(10, 20), 2.2, WallViewMode.Mode.CUTAWAY, false],
		["reception", Vector2(14, 25.5), 2.4, WallViewMode.Mode.CUTAWAY, false],
		["bath_storage", Vector2(25, 20), 2.4, WallViewMode.Mode.CUTAWAY, false],
		["gallery", Vector2(15, 8), 1.3, WallViewMode.Mode.CUTAWAY, false],
		["walls_up_close", Vector2(10, 20), 2.2, WallViewMode.Mode.UP, false],
		["walls_low_close", Vector2(10, 20), 2.2, WallViewMode.Mode.LOW, false],
	]
	for shot: Array in shots:
		camera.position = IsoProjection.grid_to_world(shot[1])
		camera.zoom = Vector2.ONE * float(shot[2])
		main.level_view.set_wall_mode(shot[3])
		main.hud.visible = shot[4]
		await _frames(4)
		var image: Image = root.get_texture().get_image()
		var path: String = "%s/%s.png" % [output, shot[0]]
		image.save_png(path)
		print("captura: %s" % path)
	quit()


func _frames(count: int) -> void:
	for i in range(count):
		await process_frame


func _build_hotel(state: GameState) -> void:
	var build: BuildCommands = state.build
	# Galería de muebles sobre un suelo abierto (no es una habitación).
	build.fill_rect_floor(Rect2i(Vector2i(0, 1), Vector2i(32, 14)), LEVEL)
	var types: Array[FurnitureType] = state.grid.furniture.get_types()
	for i in range(types.size()):
		var block: Vector2i = GALLERY_ORIGIN + Vector2i((i % 5) * 6, (i / 5) * 6)
		for rotation in range(4):
			# A pelo: la galería no respeta los puntos de uso (solo es para verlos).
			var slot := Vector2i((rotation % 2) * 3, (rotation / 2) * 3)
			state.grid.add_furniture(types[i], block + slot, rotation, LEVEL)

	# Pasillo y recepción con puerta a la acera y al pasillo.
	build.fill_rect_floor(CORRIDOR_RECT, LEVEL)
	build.build_room(RECEPTION_RECT, LEVEL)
	build.place_door(Edge.from_side(Vector2i(12, 28), Edge.Side.SOUTH), LEVEL)
	build.place_door(Edge.from_side(Vector2i(15, 24), Edge.Side.NORTH), LEVEL)
	build.place_furniture(&"desk", Vector2i(12, 25), 0, LEVEL)
	build.place_furniture(&"plant", Vector2i(9, 24), 0, LEVEL)
	build.place_furniture(&"plant", Vector2i(16, 28), 0, LEVEL)
	build.place_furniture(&"sofa", Vector2i(16, 25), 2, LEVEL)
	build.place_furniture(&"rug", Vector2i(14, 27), 0, LEVEL)
	state.rooms.set_room_type(state.rooms.get_room_at(RECEPTION_RECT.position, LEVEL).id, &"reception")

	# Cuatro dormitorios con la puerta al pasillo, amueblados de formas distintas.
	for i in range(4):
		var origin := Vector2i(2 + i * 5, 17)
		build.build_room(Rect2i(origin, Vector2i(4, 4)), LEVEL)
		build.place_door(Edge.from_side(origin + Vector2i(1, 3), Edge.Side.SOUTH), LEVEL)
		build.place_furniture(&"bed", origin, 0, LEVEL)
		build.place_furniture(&"nightstand", origin + Vector2i(0, 2), 0, LEVEL)
		build.place_furniture(&"wardrobe", origin + Vector2i(3, 0), 0, LEVEL)
		if i % 2 == 0:
			build.place_furniture(&"sofa", origin + Vector2i(3, 1), 0, LEVEL)
		else:
			build.place_furniture(&"plant", origin + Vector2i(3, 3), 0, LEVEL)
		build.place_furniture(&"rug", origin + Vector2i(2, 2), 0, LEVEL)
		state.rooms.set_room_type(state.rooms.get_room_at(origin, LEVEL).id, &"bedroom")

	# Baño y almacén.
	build.build_room(BATHROOM_RECT, LEVEL)
	build.place_door(Edge.from_side(BATHROOM_RECT.position + Vector2i(1, BATHROOM_RECT.size.y - 1), Edge.Side.SOUTH), LEVEL)
	var bathroom: Room = state.rooms.get_room_at(BATHROOM_RECT.position, LEVEL)
	state.rooms.set_room_type(bathroom.id, &"bathroom")
	HotelFixture.furnish(state, bathroom)
	build.build_room(STORAGE_RECT, LEVEL)
	build.place_door(Edge.from_side(STORAGE_RECT.position + Vector2i(1, 3), Edge.Side.SOUTH), LEVEL)
	state.rooms.set_room_type(state.rooms.get_room_at(STORAGE_RECT.position, LEVEL).id, &"storage")
	state.rooms.refresh()

	# Un dormitorio sucio para la limpiadora y unos montones para que el operario lleve uno.
	state.guests.cleanliness.mark_dirty(state.rooms.get_room_at(Vector2i(17, 17), LEVEL).id)
	state.piles.add(Vector2i(2, 23), LEVEL, BuildItem.Kind.WALL, BuildItem.Condition.USED, 40)

	state.staff.sync_clock()
	for type_id: StringName in [&"receptionist", &"cleaner", &"handyman"]:
		state.staff.hire(type_id)
	state.guests.set_seed(3)
	state.wander.set_seed(3)
	state.spawner.enabled = false


## Simula un rato para que el personal llegue a sus puestos, los primeros huéspedes se alojen y
## otros estén llegando.
func _simulate(state: GameState) -> void:
	for step in range(1500): # 150 minutos de juego
		if step % 300 == 0:
			state.guests.arrive(LEVEL)
		if step == 1400:
			state.guests.arrive(LEVEL)
		state.tick(0.1)
