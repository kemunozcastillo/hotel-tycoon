extends TestCase
## Pruebas de BathroomFinder: qué baño es privado de un dormitorio, cuál es público, cuál está
## entre dormitorios y qué baños puede usar el huésped de cada dormitorio.

## Dos dormitorios con un baño entre ellos (sobre el hotel de prueba sin dormitorios): el dormitorio
## A en (11,6) 3x2, el baño en (14,6) 2x2 y el dormitorio C en (16,6) 3x2. Cada dormitorio tiene
## puerta al vestíbulo por el norte y el baño una puerta a cada uno.
const ROOM_A_RECT: Rect2i = Rect2i(Vector2i(11, 6), Vector2i(3, 2))
const BETWEEN_BATH_RECT: Rect2i = Rect2i(Vector2i(14, 6), Vector2i(2, 2))
const ROOM_C_RECT: Rect2i = Rect2i(Vector2i(16, 6), Vector2i(3, 2))


func _bedroom_at(state: GameState, rect: Rect2i, door: Edge) -> Room:
	state.build.build_room(rect, 0)
	state.build.place_door(door, 0)
	var room: Room = state.rooms.get_room_at(rect.position, 0)
	state.rooms.set_room_type(room.id, GuestRegistry.BEDROOM_TYPE)
	assert_true(HotelFixture.furnish(state, room), "dormitorio amueblado")
	return state.rooms.get_room_at(rect.position, 0)


func _ids(rooms: Array[Room]) -> Array[int]:
	var ids: Array[int] = []
	for room: Room in rooms:
		ids.append(room.id)
	return ids


func test_a_bath_entered_only_from_one_bedroom_is_private() -> void:
	var state := HotelFixture.build(2)
	var bath: Room = HotelFixture.add_private_bath(state, 0)
	assert_true(bath != null, "el baño se amuebla")
	var d0: Room = HotelFixture.bedroom(state, 0)
	var d1: Room = HotelFixture.bedroom(state, 1)
	assert_eq(BathroomFinder.kind_of(bath, state.rooms), BathroomFinder.Kind.PRIVATE)
	assert_eq(BathroomFinder.private_bath_of(d0, state.rooms), bath)
	assert_eq(BathroomFinder.private_bath_of(d1, state.rooms), null)
	assert_eq(_ids(BathroomFinder.usable_baths_for(d0, state.rooms)), [bath.id] as Array[int])
	assert_eq(_ids(BathroomFinder.usable_baths_for(d1, state.rooms)), [] as Array[int], "el privado de otro no")
	assert_eq(_ids(BathroomFinder.bedrooms_of(bath, state.rooms)), [d0.id] as Array[int])


func test_a_bath_with_a_door_to_the_lobby_is_public() -> void:
	var state := HotelFixture.build(2)
	var bath: Room = HotelFixture.add_public_bath(state)
	assert_true(bath != null)
	assert_eq(BathroomFinder.kind_of(bath, state.rooms), BathroomFinder.Kind.PUBLIC)
	for i in range(2):
		var bedroom: Room = HotelFixture.bedroom(state, i)
		assert_eq(_ids(BathroomFinder.usable_baths_for(bedroom, state.rooms)), [bath.id] as Array[int])
		assert_eq(BathroomFinder.private_bath_of(bedroom, state.rooms), null)


func test_private_bath_wins_and_hides_public_ones() -> void:
	var state := HotelFixture.build(2)
	var public: Room = HotelFixture.add_public_bath(state)
	var private: Room = HotelFixture.add_private_bath(state, 0)
	assert_eq(_ids(BathroomFinder.usable_baths_for(HotelFixture.bedroom(state, 0), state.rooms)), [private.id] as Array[int])
	assert_eq(_ids(BathroomFinder.usable_baths_for(HotelFixture.bedroom(state, 1), state.rooms)), [public.id] as Array[int])


func test_a_bath_between_two_bedrooms_is_shared_by_them_only() -> void:
	var state := HotelFixture.build(1)
	var room_a: Room = _bedroom_at(state, ROOM_A_RECT, Edge.from_side(ROOM_A_RECT.position, Edge.Side.NORTH))
	var room_c: Room = _bedroom_at(state, ROOM_C_RECT, Edge.from_side(ROOM_C_RECT.position + Vector2i(2, 0), Edge.Side.NORTH))
	state.build.build_room(BETWEEN_BATH_RECT, 0)
	state.build.place_door(Edge.from_side(BETWEEN_BATH_RECT.position, Edge.Side.WEST), 0)
	state.build.place_door(Edge.from_side(BETWEEN_BATH_RECT.position + Vector2i(1, 1), Edge.Side.EAST), 0)
	var bath: Room = state.rooms.get_room_at(BETWEEN_BATH_RECT.position, 0)
	state.rooms.set_room_type(bath.id, BathroomFinder.BATHROOM_TYPE)
	assert_true(HotelFixture.furnish(state, bath))
	bath = state.rooms.get_room_at(BETWEEN_BATH_RECT.position, 0)
	room_a = state.rooms.get_room_at(ROOM_A_RECT.position, 0)
	room_c = state.rooms.get_room_at(ROOM_C_RECT.position, 0)
	assert_eq(BathroomFinder.kind_of(bath, state.rooms), BathroomFinder.Kind.BETWEEN_BEDROOMS)
	assert_eq(BathroomFinder.private_bath_of(room_a, state.rooms), null)
	assert_eq(BathroomFinder.private_bath_of(room_c, state.rooms), null)
	assert_eq(_ids(BathroomFinder.usable_baths_for(room_a, state.rooms)), [bath.id] as Array[int])
	assert_eq(_ids(BathroomFinder.usable_baths_for(room_c, state.rooms)), [bath.id] as Array[int])
	assert_eq(_ids(BathroomFinder.usable_baths_for(HotelFixture.bedroom(state, 0), state.rooms)), [] as Array[int],
			"un tercer dormitorio no lo ve")


func test_a_private_bath_with_a_second_door_to_the_lobby_becomes_public() -> void:
	var state := HotelFixture.build(2)
	var bath: Room = HotelFixture.add_private_bath(state, 0)
	state.build.place_door(Edge.from_side(HotelFixture.PRIVATE_BATH_RECT.position + Vector2i(0, 1), Edge.Side.SOUTH), 0)
	bath = state.rooms.get_room_at(HotelFixture.PRIVATE_BATH_RECT.position, 0)
	assert_eq(BathroomFinder.kind_of(bath, state.rooms), BathroomFinder.Kind.PUBLIC)
	assert_eq(BathroomFinder.private_bath_of(HotelFixture.bedroom(state, 0), state.rooms), null)
	assert_eq(_ids(BathroomFinder.usable_baths_for(HotelFixture.bedroom(state, 1), state.rooms)), [bath.id] as Array[int])


func test_a_bath_that_is_not_operational_does_not_count() -> void:
	var state := HotelFixture.build(2)
	var bath: Room = HotelFixture.add_public_bath(state)
	for item: PlacedFurniture in RoomFurniture.furniture_in(bath, state.grid):
		if item.type.id == BathroomFinder.SINK_FURNITURE:
			assert_true(state.build.remove_furniture(item.id))
	bath = state.rooms.get_room_at(HotelFixture.PUBLIC_BATH_RECT.position, 0)
	assert_eq(BathroomFinder.kind_of(bath, state.rooms), BathroomFinder.Kind.NONE)
	assert_eq(_ids(BathroomFinder.usable_baths_for(HotelFixture.bedroom(state, 0), state.rooms)), [] as Array[int])


func test_use_cells_point_at_toilet_and_sink() -> void:
	var state := HotelFixture.build(1)
	var bath: Room = HotelFixture.add_public_bath(state)
	var toilet: Vector2i = BathroomFinder.toilet_use_cell(bath, state.grid)
	var sink: Vector2i = BathroomFinder.sink_use_cell(bath, state.grid)
	for cell: Vector2i in [toilet, sink]:
		assert_true(bath.contains(cell), "dentro del baño: %s" % str(cell))
		assert_true(state.grid.is_walkable(cell, 0), "se pisa: %s" % str(cell))
	var bedroom: Room = HotelFixture.bedroom(state, 0)
	assert_eq(BathroomFinder.toilet_use_cell(bedroom, state.grid), GuestRegistry.NO_CELL, "un dormitorio no tiene inodoro")
