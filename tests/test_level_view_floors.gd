extends TestCase
## Pruebas del suelo de LevelView según el tipo de habitación: cada celda con suelo muestra el
## acabado que el estilo da al tipo de su habitación (o el de por defecto), y se actualiza al cambiar
## el tipo o la forma de la habitación. También el tinte suave de RoomOverlay para las habitaciones
## con tipo que funcionan.

const MAP_SIZE := Vector2i(12, 12)


func _view_for(state: GameState, with_rooms: bool = true) -> LevelView:
	var view := LevelView.new()
	view.setup(state.grid, 0, state.rooms if with_rooms else null)
	return view


func _finish(type_id: StringName) -> Vector2i:
	return TilesetFactory.floor_coords(ArtStyle.current().floor_index_for(type_id))


func _room_at(state: GameState, cell: Vector2i) -> Room:
	state.rooms.refresh()
	return state.rooms.get_room_at(cell, 0)


func _cells(rect: Rect2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			cells.append(Vector2i(x, y))
	return cells


func test_floor_without_room_uses_the_corridor_finish() -> void:
	var state := GameState.new(MAP_SIZE)
	state.build.place_floor(Vector2i(1, 1), 0)
	var view: LevelView = _view_for(state)
	assert_eq(view.get_floor_coords(Vector2i(1, 1)), TilesetFactory.floor_coords(0))
	assert_eq(view.get_floor_coords(Vector2i(2, 2)), Vector2i(-1, -1), "sin suelo, sin tile")
	view.free()


func test_typed_room_uses_its_finish() -> void:
	var state := GameState.new(MAP_SIZE)
	var view: LevelView = _view_for(state)
	var rect := Rect2i(Vector2i(2, 2), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	state.rooms.set_room_type(_room_at(state, rect.position).id, &"bedroom")
	assert_true(_finish(&"bedroom") != TilesetFactory.floor_coords(0), "el dormitorio tiene un acabado propio")
	for cell: Vector2i in _cells(rect):
		assert_eq(view.get_floor_coords(cell), _finish(&"bedroom"), "la celda %s con el acabado del dormitorio" % str(cell))
	view.free()


func test_removing_the_type_restores_the_default() -> void:
	var state := GameState.new(MAP_SIZE)
	var view: LevelView = _view_for(state)
	var rect := Rect2i(Vector2i(2, 2), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	var room: Room = _room_at(state, rect.position)
	state.rooms.set_room_type(room.id, &"bathroom")
	assert_eq(view.get_floor_coords(Vector2i(3, 3)), _finish(&"bathroom"))
	state.rooms.set_room_type(room.id, &"")
	assert_eq(view.get_floor_coords(Vector2i(3, 3)), TilesetFactory.floor_coords(0), "sin tipo, el de por defecto")
	view.free()


func test_cells_leaving_a_room_go_back_to_the_default() -> void:
	var state := GameState.new(MAP_SIZE)
	var view: LevelView = _view_for(state)
	var rect := Rect2i(Vector2i(2, 2), Vector2i(4, 3))
	state.build.build_room(rect, 0)
	state.rooms.set_room_type(_room_at(state, rect.position).id, &"bedroom")
	# Una pared parte el dormitorio en dos: 3 columnas al oeste (conservan el id) y 1 al este.
	for y in range(2, 5):
		state.build.place_wall(Edge.from_side(Vector2i(5, y), Edge.Side.WEST), 0)
	state.rooms.refresh()
	assert_eq(view.get_floor_coords(Vector2i(2, 3)), _finish(&"bedroom"), "la parte que conserva el id sigue con moqueta")
	assert_eq(view.get_floor_coords(Vector2i(5, 3)), TilesetFactory.floor_coords(0), "la parte nueva, sin tipo, vuelve al de por defecto")
	state.build.demolish_room(Rect2i(Vector2i(2, 2), Vector2i(3, 3)), 0)
	state.rooms.refresh()
	assert_eq(view.get_floor_coords(Vector2i(3, 3)), Vector2i(-1, -1), "derribada, sin suelo")
	view.free()


func test_floor_placed_inside_a_typed_room_gets_its_finish() -> void:
	var state := GameState.new(MAP_SIZE)
	var view: LevelView = _view_for(state)
	var rect := Rect2i(Vector2i(2, 2), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	state.rooms.set_room_type(_room_at(state, rect.position).id, &"storage")
	state.build.remove_floor(Vector2i(3, 3), 0)
	state.rooms.refresh()
	state.build.place_floor(Vector2i(3, 3), 0)
	state.rooms.refresh()
	assert_eq(view.get_floor_coords(Vector2i(3, 3)), _finish(&"storage"), "el suelo repuesto vuelve con el acabado del almacén")
	view.free()


func test_without_registry_everything_is_default() -> void:
	var state := GameState.new(MAP_SIZE)
	var rect := Rect2i(Vector2i(2, 2), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	state.rooms.set_room_type(_room_at(state, rect.position).id, &"bedroom")
	var view: LevelView = _view_for(state, false)
	assert_eq(view.get_floor_coords(Vector2i(3, 3)), TilesetFactory.floor_coords(0))
	view.free()


func test_setup_after_rooms_exist_paints_finishes() -> void:
	# Como al cargar una partida: las habitaciones ya tienen tipo cuando se crea la vista.
	var state := GameState.new(MAP_SIZE)
	var rect := Rect2i(Vector2i(2, 2), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	state.rooms.set_room_type(_room_at(state, rect.position).id, &"reception")
	var view: LevelView = _view_for(state)
	assert_eq(view.get_floor_coords(Vector2i(4, 4)), _finish(&"reception"))
	view.free()


func test_operational_typed_room_tint_is_faint() -> void:
	var state := GameState.new(MAP_SIZE)
	var rect := Rect2i(Vector2i(2, 2), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(3, 2), Edge.Side.NORTH), 0)
	var room: Room = _room_at(state, rect.position)
	state.rooms.set_room_type(room.id, &"storage")
	var type: RoomType = state.rooms.get_type_of(room)
	var status: RoomStatus = state.rooms.get_status(room)
	assert_true(status.is_operational(), "el almacén con puerta funciona")
	assert_near(RoomOverlay.tint_of(room, type, status).a, RoomOverlay.OPERATIONAL_TINT_ALPHA)
	# Un almacén de 1 x 3 (lado corto 1) no cumple: sigue en naranja.
	var narrow := Rect2i(Vector2i(7, 2), Vector2i(1, 3))
	state.build.build_room(narrow, 0)
	state.build.place_door(Edge.from_side(Vector2i(7, 2), Edge.Side.NORTH), 0)
	var narrow_room: Room = _room_at(state, narrow.position)
	state.rooms.set_room_type(narrow_room.id, &"storage")
	assert_eq(RoomOverlay.tint_of(narrow_room, type, state.rooms.get_status(narrow_room)), RoomOverlay.INCOMPLETE_TINT, "si no cumple, naranja")
