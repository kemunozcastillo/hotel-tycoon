extends TestCase
## Pruebas de RoomComfort: cada tipo de mueble cuenta una vez, el tamaño suma por pasos y el baño
## privado solo cuenta cuando se pide (necesidades activas).

const MAP := Vector2i(30, 14)


func _state_with_room(rect: Rect2i) -> GameState:
	var state := GameState.new(MAP)
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP), 0)
	state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(rect.position, Edge.Side.NORTH), 0)
	return state


func _bedroom_type() -> RoomType:
	return RoomTypeCatalog.load_default().get_type(&"bedroom")


func test_each_furniture_type_counts_once() -> void:
	var state: GameState = _state_with_room(Rect2i(3, 9, 3, 3))
	assert_true(state.build.place_furniture(&"bed", Vector2i(5, 10), 2, 0))
	assert_true(state.build.place_furniture(&"nightstand", Vector2i(5, 9), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(3, 11), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(3, 10), 0, 0))
	var room: Room = state.rooms.get_room_at(Vector2i(3, 9), 0)
	var breakdown: RoomComfort.Breakdown = RoomComfort.evaluate(room, null, state.grid, state.rooms, false)
	assert_eq(breakdown.furniture, 1 + 1 + 2, "cama + planta (una vez) + mesilla")
	assert_eq(breakdown.size, 0, "sin tipo no cuenta el tamaño")
	assert_eq(breakdown.bath, 0)


func test_size_adds_one_per_step_over_min_area() -> void:
	var cases: Array = [[Rect2i(3, 6, 3, 3), 0], [Rect2i(3, 6, 4, 3), 1], [Rect2i(3, 6, 4, 4), 2]]
	for case: Array in cases:
		var rect: Rect2i = case[0]
		var state: GameState = _state_with_room(rect)
		var room: Room = state.rooms.get_room_at(rect.position, 0)
		var breakdown: RoomComfort.Breakdown = RoomComfort.evaluate(room, _bedroom_type(), state.grid,
				state.rooms, false)
		assert_eq(breakdown.size, case[1] as int, "área %d" % room.get_area())


func test_size_without_step_is_zero() -> void:
	var state: GameState = _state_with_room(Rect2i(3, 6, 4, 4))
	var room: Room = state.rooms.get_room_at(Vector2i(3, 6), 0)
	var bathroom: RoomType = RoomTypeCatalog.load_default().get_type(&"bathroom")
	assert_eq(RoomComfort.evaluate(room, bathroom, state.grid, state.rooms, false).size, 0)


func test_private_bath_counts_only_when_asked() -> void:
	var state: GameState = HotelFixture.build(1, 1, false, null, null, GuestRules.load_default())
	HotelFixture.add_private_bath(state, 0)
	var room: Room = HotelFixture.bedroom(state, 0)
	var type: RoomType = state.rooms.get_type_of(room)
	assert_eq(RoomComfort.evaluate(room, type, state.grid, state.rooms, true).bath, 2)
	assert_eq(RoomComfort.evaluate(room, type, state.grid, state.rooms, false).bath, 0)
	var other: GameState = HotelFixture.build(1, 1, false, null, null, GuestRules.load_default())
	var plain: Room = HotelFixture.bedroom(other, 0)
	assert_eq(RoomComfort.evaluate(plain, type, other.grid, other.rooms, true).bath, 0, "sin baño propio")


func test_total_adds_the_three_parts() -> void:
	var state: GameState = HotelFixture.build(1, 1, false, null, null, GuestRules.load_default())
	HotelFixture.add_private_bath(state, 0)
	var room: Room = HotelFixture.bedroom(state, 0)
	var type: RoomType = state.rooms.get_type_of(room)
	var breakdown: RoomComfort.Breakdown = RoomComfort.evaluate(room, type, state.grid, state.rooms, true)
	breakdown.size = 3 # el dormitorio del hotel de prueba es mínimo: se fija a mano para sumar
	assert_eq(breakdown.total(), breakdown.furniture + 3 + 2)
	assert_eq(RoomComfort.of(room, type, state.grid, state.rooms, true), 1 + 0 + 2, "cama + baño")


func test_room_type_reads_the_new_fields() -> void:
	var bedroom: RoomType = _bedroom_type()
	assert_eq(bedroom.comfort_cells_step, 5)
	assert_eq(bedroom.private_bath_comfort, 2)
	assert_eq(bedroom.comfort_levels.size(), 2)
	assert_eq(bedroom.comfort_levels[0].name, "Cómoda")
	assert_eq(bedroom.comfort_levels[0].min_comfort, 6)
	assert_eq(bedroom.comfort_levels[1].name, "Lujosa")
	assert_eq(bedroom.comfort_levels[1].min_comfort, 13)
	var bathroom: RoomType = RoomTypeCatalog.load_default().get_type(&"bathroom")
	assert_eq(bathroom.comfort_cells_step, 0)
	assert_eq(bathroom.private_bath_comfort, 0)
	# Mal formado: como los demás enteros del tipo, un aviso (y el tipo no se carga).
	for key: String in ["comfort_cells_step", "private_bath_comfort"]:
		var errors: Array[String] = []
		var type: RoomType = RoomType.from_dict({"id": "x", "name": "X", key: -1}, errors)
		assert_eq(errors.size(), 1, str(errors))
		assert_true(type == null)
