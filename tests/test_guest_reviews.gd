extends TestCase
## Pruebas de las notas que dejan los huéspedes al irse y de cómo alimentan la reputación del hotel
## (sin necesidades: los baños se prueban en test_guest_needs.gd).


## Reglas con todos los efectos de la reputación pero sin ganas de ir al baño.
func _rules() -> GuestRules:
	var rules := GuestRules.new()
	rules.needs_enabled = false
	return rules


func _hotel(bedrooms: int = 1) -> GameState:
	return HotelFixture.build(bedrooms, 1, false, null, null, _rules())


func _until(state: GameState, guest: Guest, stage: Guest.State, max_minutes: float = 600.0) -> float:
	return HotelFixture.run_until(state, func() -> bool: return guest.state == stage, max_minutes)


## Lleva al huésped hasta alojarse y le acorta la estancia para que se vaya enseguida.
func _stay_briefly(state: GameState, guest: Guest) -> void:
	assert_true(_until(state, guest, Guest.State.STAYING) >= 0.0, "llega a alojarse")
	guest.timer_minutes = 1.0
	assert_true(_until(state, guest, Guest.State.LEAVING) >= 0.0, "se va")


func test_a_finished_stay_leaves_a_review_and_feeds_the_reputation() -> void:
	var state := _hotel()
	var reviewed: Array[Guest] = []
	state.guests.guest_reviewed.connect(func(guest: Guest) -> void: reviewed.append(guest))
	var guest: Guest = state.guests.arrive(0)
	_stay_briefly(state, guest)
	assert_true(guest.review != null, "deja nota al irse")
	assert_eq(guest.review.score, 7)
	assert_eq(reviewed.size(), 1)
	assert_eq(state.reputation.total_reviews, 1)
	assert_near(state.reputation.get_value(), (19.0 * 5.0 + 7.0) / 20.0)


func test_waiting_before_the_room_is_counted() -> void:
	var state := _hotel()
	var bedroom: Room = HotelFixture.bedroom(state, 0)
	state.rooms.set_room_type(bedroom.id, &"")
	var guest: Guest = state.guests.arrive(0)
	HotelFixture.run(state, 20.0)
	assert_eq(guest.state, Guest.State.WAITING_ROOM, "sin dormitorio, espera")
	state.rooms.set_room_type(bedroom.id, GuestRegistry.BEDROOM_TYPE)
	assert_true(_until(state, guest, Guest.State.STAYING) >= 0.0)
	var waited: float = guest.wait_total_minutes
	assert_true(waited >= 20.0 and waited < 30.0, "esperó entre 20 y 30 min: %s" % str(waited))
	assert_true(guest.first_room_assigned)
	HotelFixture.run(state, 10.0)
	assert_eq(guest.wait_total_minutes, waited, "alojado ya no suma espera")
	guest.timer_minutes = 1.0
	_until(state, guest, Guest.State.LEAVING)
	assert_eq(guest.review.score, 6)
	assert_eq(guest.review.items[0].motive, GuestReview.Motive.WAIT_MEDIUM)


func test_an_angry_guest_without_room_scores_one() -> void:
	var state := _hotel(0)
	var guest: Guest = state.guests.arrive(0)
	assert_true(_until(state, guest, Guest.State.LEAVING, 120.0) >= 0.0, "se cansa de esperar")
	assert_true(guest.left_unhappy)
	assert_eq(guest.review.score, 1)
	assert_eq(guest.review.items[0].motive, GuestReview.Motive.LEFT_NO_ROOM)
	assert_eq(state.reputation.total_reviews, 1)


func test_losing_the_room_is_noted() -> void:
	var state := _hotel()
	var bedroom: Room = HotelFixture.bedroom(state, 0)
	var guest: Guest = state.guests.arrive(0)
	assert_true(_until(state, guest, Guest.State.STAYING) >= 0.0)
	state.rooms.set_room_type(bedroom.id, &"")
	HotelFixture.run(state, 1.0)
	assert_eq(guest.rooms_lost, 1, "pierde la habitación")
	state.rooms.set_room_type(bedroom.id, GuestRegistry.BEDROOM_TYPE)
	_stay_briefly(state, guest)
	assert_eq(guest.review.score, 5)
	assert_eq(guest.review.items[0].motive, GuestReview.Motive.ROOM_LOST)
	assert_eq(guest.review.items[0].points, -2)


func test_comfort_is_read_when_leaving() -> void:
	var state := _hotel()
	# Cama (1) + mesilla (4 en este estado) + alfombra (1, no tapa el paso) = 6: Cómoda (el dormitorio
	# es mínimo y no tiene baño propio). (3,9) es la de la puerta.
	state.furniture.get_type(&"nightstand").comfort = 4
	assert_true(state.build.place_furniture(&"nightstand", Vector2i(3, 10), 0, 0))
	assert_true(state.build.place_furniture(&"rug", Vector2i(4, 10), 0, 0))
	var guest: Guest = state.guests.arrive(0)
	_stay_briefly(state, guest)
	assert_eq(guest.review.score, 8)
	assert_eq(guest.review.items[0].motive, GuestReview.Motive.COMFORT)
	assert_eq(guest.review.items[0].label, "Cómoda")


func test_game_state_new_is_neutral() -> void:
	var state := GameState.new()
	assert_false(state.guest_rules.needs_enabled)
	assert_false(state.guest_rules.complaints_enabled)
	var bad := GuestReview.Result.new()
	for i in range(state.reputation.window_size()):
		state.reputation.add(i + 1, bad)
	assert_near(state.reputation.get_value(), 0.0)
	assert_near(state.reputation.arrival_factor(), 1.0, "las notas no cambian las llegadas")
	var hotel := GameState.new_hotel_game()
	assert_true(hotel.guest_rules.needs_enabled, "la partida real sí las usa")
	assert_true(hotel.guest_rules.complaints_enabled)
