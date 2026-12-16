extends TestCase
## Pruebas de los dormitorios sucios: solo se ensucian con personal exigido, un dormitorio sucio no
## se asigna hasta que se limpia y la marca sigue al id estable de la habitación.


## Hotel sin exigir personal (el check-in no necesita recepcionista) pero con dormitorios que se
## ensucian, para que los huéspedes se alojen solos.
func _hotel(bedrooms: int = 1, dirties: bool = true) -> GameState:
	var state: GameState = HotelFixture.build(bedrooms, 1, false, null, StaffRules.not_required())
	state.guests.dirties_rooms = dirties
	return state


func _stage(state: GameState, guest: Guest, stage: Guest.State) -> float:
	return HotelFixture.run_until(state, func() -> bool: return guest.state == stage, 600.0)


# --- RoomCleanliness -------------------------------------------------------------------------

func test_cleanliness_marks_and_sorts_ids() -> void:
	var cleanliness := RoomCleanliness.new()
	var changes: Array[int] = [0]
	cleanliness.cleanliness_changed.connect(func() -> void: changes[0] += 1)
	assert_false(cleanliness.is_dirty(5))
	cleanliness.mark_dirty(9)
	cleanliness.mark_dirty(5)
	cleanliness.mark_dirty(5)
	assert_true(cleanliness.is_dirty(5))
	assert_eq(cleanliness.get_dirty_ids(), [5, 9] as Array[int])
	cleanliness.mark_clean(5)
	cleanliness.mark_clean(5)
	cleanliness.forget(9)
	assert_eq(cleanliness.get_dirty_ids(), [] as Array[int])
	assert_eq(changes[0], 4, "solo emite cuando cambia algo")


# --- Reglas del huésped ------------------------------------------------------------------------

func test_a_finished_stay_leaves_the_room_dirty() -> void:
	var state := _hotel()
	var room_id: int = HotelFixture.bedroom(state, 0).id
	var guest: Guest = state.guests.arrive(0)
	_stage(state, guest, Guest.State.STAYING)
	assert_false(state.guests.cleanliness.is_dirty(room_id), "mientras se aloja aún está limpia")
	_stage(state, guest, Guest.State.LEAVING)
	assert_true(state.guests.cleanliness.is_dirty(room_id), "al irse queda sucia")
	assert_eq(state.guests.count_dirty_bedrooms(0), 1)
	assert_eq(state.guests.count_bedrooms(0), Vector2i(0, 1), "sucia: no cuenta como libre")


func test_a_room_lost_while_staying_is_dirty_but_one_lost_on_the_way_is_not() -> void:
	var state := _hotel()
	var first: Guest = state.guests.arrive(0)
	_stage(state, first, Guest.State.GOING_TO_ROOM)
	var on_the_way_id: int = first.room_id
	# Pierde el dormitorio de camino: no llegó a usarlo.
	state.rooms.set_room_type(on_the_way_id, &"")
	state.tick(0.1)
	assert_eq(first.state, Guest.State.WAITING_ROOM, "perdió la habitación")
	assert_false(state.guests.cleanliness.is_dirty(on_the_way_id), "de camino no se ensucia")

	var other := _hotel()
	var second: Guest = other.guests.arrive(0)
	_stage(other, second, Guest.State.STAYING)
	var staying_id: int = second.room_id
	other.rooms.set_room_type(staying_id, &"")
	other.tick(0.1)
	assert_eq(second.state, Guest.State.WAITING_ROOM, "perdió la habitación")
	assert_true(other.guests.cleanliness.is_dirty(staying_id), "alojado: la habitación queda sucia")


func test_dirty_rooms_are_not_assigned_until_cleaned() -> void:
	var state := _hotel()
	var room_id: int = HotelFixture.bedroom(state, 0).id
	state.guests.cleanliness.mark_dirty(room_id)
	var guest: Guest = state.guests.arrive(0)
	_stage(state, guest, Guest.State.WAITING_ROOM)
	HotelFixture.run(state, 5.0)
	assert_eq(guest.state, Guest.State.WAITING_ROOM, "no hay dormitorio limpio")
	assert_eq(guest.room_id, 0)
	state.guests.cleanliness.mark_clean(room_id)
	state.tick(0.1)
	assert_eq(guest.state, Guest.State.GOING_TO_ROOM, "en el siguiente tick va a él")
	assert_eq(guest.room_id, room_id)


func test_demolished_rooms_are_forgotten() -> void:
	var state := _hotel()
	var room_id: int = HotelFixture.bedroom(state, 0).id
	state.guests.cleanliness.mark_dirty(room_id)
	state.build.demolish_room(HotelFixture.bedroom_rect(0), 0)
	state.rooms.refresh()
	assert_false(state.guests.cleanliness.is_dirty(room_id))
	assert_eq(state.guests.cleanliness.get_dirty_ids(), [] as Array[int])


func test_split_keeps_dirty_only_on_the_id_that_survives() -> void:
	var state := _hotel()
	var rect: Rect2i = HotelFixture.bedroom_rect(0)
	var room_id: int = HotelFixture.bedroom(state, 0).id
	state.guests.cleanliness.mark_dirty(room_id)
	# Un tabique tras la primera columna la divide en 1x2 y 2x2.
	state.build.place_wall(Edge.from_side(rect.position, Edge.Side.EAST), 0)
	state.build.place_wall(Edge.from_side(rect.position + Vector2i(0, 1), Edge.Side.EAST), 0)
	state.rooms.refresh()
	var big: Room = state.rooms.get_room_at(rect.position + Vector2i(1, 0), 0)
	var small: Room = state.rooms.get_room_at(rect.position, 0)
	assert_eq(big.id, room_id, "la parte grande conserva el id")
	assert_true(small.id != room_id)
	assert_true(state.guests.cleanliness.is_dirty(big.id))
	assert_false(state.guests.cleanliness.is_dirty(small.id), "la parte nueva sale limpia")


func test_without_staff_rooms_never_get_dirty() -> void:
	var state := _hotel(1, false)
	var room_id: int = HotelFixture.bedroom(state, 0).id
	var guest: Guest = state.guests.arrive(0)
	_stage(state, guest, Guest.State.STAYING)
	_stage(state, guest, Guest.State.LEAVING)
	assert_true(guest.stay_completed)
	assert_false(state.guests.cleanliness.is_dirty(room_id))
	assert_false(GameState.new(Vector2i(8, 8)).guests.dirties_rooms, "por defecto no exige personal")
	var staffed: GameState = HotelFixture.build(1, 1, false, null, HotelFixture.staffed_rules())
	assert_true(staffed.guests.dirties_rooms, "con personal exigido sí")
