extends TestCase
## Pruebas de las ganas de ir al baño (GuestNeeds): el huésped alojado se levanta, usa el inodoro y
## el lavabo y vuelve a la cama; baño privado, uno a la vez, baño lejos, sin baño y los casos en que
## pierde el baño, la estancia o la habitación a mitad de camino.

## Otro baño público, más abajo en el vestíbulo (puerta al oeste de (20,2)).
const SECOND_BATH_RECT: Rect2i = Rect2i(Vector2i(20, 2), Vector2i(3, 2))
## Un baño público junto al dormitorio 0 (puerta al oeste de (3,6)). El de HotelFixture queda a unos
## 10 min de camino del dormitorio 0: justo «lejos».
const NEAR_BATH_RECT: Rect2i = Rect2i(Vector2i(3, 6), Vector2i(3, 2))


func _rules() -> GuestRules:
	return GuestRules.load_file(GuestRules.DEFAULT_PATH, false)


func _hotel(bedrooms: int = 1, rules: GuestRules = null, economy: EconomyRules = null) -> GameState:
	var state := HotelFixture.build(bedrooms, 1, false, economy, null, rules if rules != null else _rules())
	state.guests.needs.set_seed(3)
	return state


func _run_until(state: GameState, condition: Callable, max_minutes: float = 300.0) -> bool:
	return HotelFixture.run_until(state, condition, max_minutes) >= 0.0


## Hace llegar a un huésped y lo lleva hasta tumbarse en su cama. La estancia se alarga para que
## no se vaya durante la prueba.
func _staying(state: GameState) -> Guest:
	var guest: Guest = state.guests.arrive(0)
	assert_true(_run_until(state, func() -> bool: return guest.state == Guest.State.STAYING), "se aloja")
	guest.timer_minutes = 2000.0
	return guest


## Le entran ganas en el próximo paso.
func _urge(guest: Guest) -> void:
	guest.urge_minutes_left = 0.05


func _phase_is(guest: Guest, phase: Guest.BathPhase) -> Callable:
	return func() -> bool: return guest.bath_phase == phase


func _cell_of(state: GameState, guest: Guest) -> Vector2i:
	return state.agents.get_agent(guest.agent_id).get_cell()


func _guest_in(state: GameState, room: Room) -> Guest:
	for guest: Guest in state.guests.get_guests():
		if guest.room_id == room.id:
			return guest
	return null


func test_a_staying_guest_gets_an_urge_between_two_and_three_hours() -> void:
	var state := _hotel()
	var guest := _staying(state)
	assert_true(guest.urge_minutes_left >= 119.0 and guest.urge_minutes_left <= 180.0,
			"ganas entre 2 y 3 h: %s" % str(guest.urge_minutes_left))
	assert_eq(guest.urge_minutes, -1.0, "todavía sin ganas")
	assert_eq(guest.bath_phase, Guest.BathPhase.NONE)


func test_the_guest_uses_toilet_then_sink_and_goes_back_to_bed() -> void:
	var state := _hotel()
	var bath: Room = HotelFixture.add_public_bath(state, NEAR_BATH_RECT)
	var guest := _staying(state)
	var bedroom: Room = HotelFixture.bedroom(state, 0)
	var stay_before: float = guest.timer_minutes
	_urge(guest)
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.GOING), 5.0), "se levanta y va al baño")
	assert_eq(guest.bath_room_id, bath.id)
	assert_eq(state.guests.needs.bath_user(bath.id), guest.id, "reserva el baño")
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.TOILET), 30.0), "llega al inodoro")
	assert_eq(_cell_of(state, guest), BathroomFinder.toilet_use_cell(bath, state.grid))
	assert_eq(guest.state, Guest.State.STAYING, "sigue alojado durante el viaje")
	var toilet_start: float = state.clock.total_minutes
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.SINK), 10.0))
	assert_near(state.clock.total_minutes - toilet_start, 5.0, "5 min en el inodoro", 0.25)
	assert_eq(guest.urge_minutes, -1.0, "el inodoro le quita las ganas")
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.NONE), 30.0), "se lava las manos")
	assert_eq(state.guests.needs.bath_user(bath.id), 0, "suelta el baño")
	assert_true(guest.urge_minutes_left >= 119.0 and guest.urge_minutes_left <= 180.0, "nuevas ganas sorteadas")
	var rest: Vector2i = GuestRegistry.bed_rest_cell(bedroom, state.grid)
	assert_true(_run_until(state, func() -> bool: return _cell_of(state, guest) == rest, 30.0), "vuelve a tumbarse")
	assert_true(guest.timer_minutes < stay_before, "la estancia siguió contando")
	assert_false(guest.noted_bath_queue or guest.noted_bath_far or guest.noted_bath_desperate, "sin quejas")


func test_the_private_bath_is_used_and_others_cannot() -> void:
	var state := _hotel(2)
	var bath: Room = HotelFixture.add_private_bath(state, 0)
	var first := _staying(state)
	var second := _staying(state)
	var own: Guest = _guest_in(state, HotelFixture.bedroom(state, 0))
	var other: Guest = _guest_in(state, HotelFixture.bedroom(state, 1))
	assert_true(own != null and other != null and own != other)
	_urge(own)
	_urge(other)
	assert_true(_run_until(state, _phase_is(own, Guest.BathPhase.TOILET), 30.0), "usa su baño")
	assert_eq(own.bath_room_id, bath.id)
	assert_eq(other.bath_phase, Guest.BathPhase.WAITING, "el otro no tiene baño al que ir")
	assert_eq(state.guests.wait_reason(other), GuestRegistry.WaitReason.NO_BATHROOM)
	assert_false(other.noted_bath_queue, "no es una cola: no hay baño para él")
	assert_true(first != null and second != null)


func test_one_guest_at_a_time_and_the_queue_is_noted() -> void:
	var state := _hotel(2)
	var bath: Room = HotelFixture.add_public_bath(state)
	var a := _staying(state)
	var b := _staying(state)
	_urge(a)
	_urge(b)
	assert_true(_run_until(state, func() -> bool: return a.bath_phase == Guest.BathPhase.GOING \
			or b.bath_phase == Guest.BathPhase.GOING, 5.0))
	HotelFixture.run(state, 0.5)
	var going: Guest = a if a.bath_phase == Guest.BathPhase.GOING else b
	var waiting: Guest = b if going == a else a
	assert_eq(waiting.bath_phase, Guest.BathPhase.WAITING, "el baño está reservado")
	assert_eq(state.guests.wait_reason(waiting), GuestRegistry.WaitReason.BATHROOMS_BUSY)
	assert_true(waiting.noted_bath_queue, "anota que tuvo que esperar")
	assert_false(going.noted_bath_queue)
	assert_eq(state.guests.count_bath_waiting(0), Vector2i(0, 1))
	assert_true(_run_until(state, _phase_is(going, Guest.BathPhase.NONE), 60.0))
	assert_true(_run_until(state, _phase_is(waiting, Guest.BathPhase.TOILET), 60.0), "cuando queda libre, va")
	assert_eq(waiting.bath_room_id, bath.id)


func test_a_far_bath_is_noted() -> void:
	var rules := _rules()
	rules.bath_far_minutes = 2.0
	var state := _hotel(1, rules)
	HotelFixture.add_public_bath(state)
	var guest := _staying(state)
	_urge(guest)
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.TOILET), 30.0))
	assert_true(guest.bath_trip_minutes > 2.0)
	assert_true(guest.noted_bath_far, "más de 2 min de camino")


func test_without_any_bath_the_guest_gets_desperate_and_leaves_early() -> void:
	var money := EconomyRules.new()
	money.start_money = 100000
	var state := _hotel(1, null, money)
	var guest := _staying(state)
	var paid_before: int = state.ledger.balance
	_urge(guest)
	HotelFixture.run(state, 1.0)
	assert_eq(guest.bath_phase, Guest.BathPhase.WAITING)
	assert_eq(state.guests.wait_reason(guest), GuestRegistry.WaitReason.NO_BATHROOM)
	assert_eq(state.guests.count_bath_waiting(0), Vector2i(1, 0))
	HotelFixture.run(state, 30.0)
	assert_true(guest.noted_bath_desperate, "a los 30 min anota que no pudo ir")
	assert_eq(guest.state, Guest.State.STAYING)
	assert_true(_run_until(state, func() -> bool: return guest.state == Guest.State.LEAVING, 31.0), "a los 60 se va")
	assert_true(guest.left_early)
	assert_true(guest.left_unhappy)
	assert_true(guest.review.score <= 3)
	assert_eq(guest.review.items[guest.review.items.size() - 1].motive, GuestReview.Motive.LEFT_NO_BATH)
	assert_eq(state.ledger.balance, paid_before, "ni paga el resto ni recupera el anticipo")
	assert_eq(guest.bath_phase, Guest.BathPhase.NONE)


func test_a_bath_demolished_on_the_way_releases_it_and_keeps_the_urge() -> void:
	var state := _hotel()
	var bath: Room = HotelFixture.add_public_bath(state)
	var guest := _staying(state)
	_urge(guest)
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.GOING), 5.0))
	HotelFixture.run(state, 1.0)
	var urge: float = guest.urge_minutes
	state.build.demolish_room(HotelFixture.PUBLIC_BATH_RECT, 0)
	HotelFixture.run(state, 1.0)
	assert_eq(guest.bath_phase, Guest.BathPhase.WAITING, "sin baño, espera")
	assert_eq(guest.bath_room_id, 0)
	assert_eq(state.guests.needs.bath_user(bath.id), 0)
	assert_true(guest.urge_minutes > urge, "las ganas siguen")
	var second: Room = HotelFixture.add_public_bath(state, SECOND_BATH_RECT)
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.TOILET), 40.0), "va al baño nuevo")
	assert_eq(guest.bath_room_id, second.id)


func test_the_stay_ending_during_a_trip_frees_the_bath() -> void:
	var state := _hotel()
	var bath: Room = HotelFixture.add_public_bath(state)
	var guest := _staying(state)
	_urge(guest)
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.TOILET), 30.0))
	guest.timer_minutes = 0.05
	HotelFixture.run(state, 0.5)
	assert_eq(guest.state, Guest.State.LEAVING)
	assert_eq(guest.bath_phase, Guest.BathPhase.NONE)
	assert_eq(state.guests.needs.bath_user(bath.id), 0)
	assert_false(guest.left_early, "terminó su estancia normalmente")


func test_losing_the_room_during_a_trip_frees_the_bath() -> void:
	var state := _hotel()
	var bath: Room = HotelFixture.add_public_bath(state)
	var guest := _staying(state)
	_urge(guest)
	assert_true(_run_until(state, _phase_is(guest, Guest.BathPhase.GOING), 5.0))
	state.rooms.set_room_type(HotelFixture.bedroom(state, 0).id, &"")
	HotelFixture.run(state, 0.5)
	assert_eq(guest.state, Guest.State.WAITING_ROOM)
	assert_eq(guest.bath_phase, Guest.BathPhase.NONE)
	assert_eq(guest.urge_minutes, -1.0, "las ganas solo existen alojado")
	assert_eq(state.guests.needs.bath_user(bath.id), 0)
	assert_eq(guest.rooms_lost, 1)


func test_needs_are_off_with_disabled_rules() -> void:
	var state := _hotel(1, GuestRules.disabled())
	HotelFixture.add_public_bath(state)
	var guest := _staying(state)
	var rest: Vector2i = GuestRegistry.bed_rest_cell(HotelFixture.bedroom(state, 0), state.grid)
	for i in range(36): # 6 h
		HotelFixture.run(state, 10.0)
		assert_eq(guest.bath_phase, Guest.BathPhase.NONE)
		assert_eq(_cell_of(state, guest), rest)


func test_the_guest_who_waited_longest_gets_the_bath_first() -> void:
	var state := _hotel(3)
	var bath: Room = HotelFixture.add_public_bath(state, NEAR_BATH_RECT)
	var early_id := _staying(state) # el de id más bajo: tendrá ganas el último
	var patient := _staying(state)
	var user := _staying(state)
	_urge(user)
	assert_true(_run_until(state, _phase_is(user, Guest.BathPhase.TOILET), 30.0))
	_urge(patient)
	HotelFixture.run(state, 2.0)
	_urge(early_id)
	HotelFixture.run(state, 0.5)
	assert_eq(patient.bath_phase, Guest.BathPhase.WAITING)
	assert_eq(early_id.bath_phase, Guest.BathPhase.WAITING)
	assert_true(patient.urge_minutes > early_id.urge_minutes, "el paciente lleva más con ganas")
	assert_true(_run_until(state, func() -> bool: return state.guests.needs.bath_user(bath.id) != user.id \
			and state.guests.needs.bath_user(bath.id) != 0, 30.0))
	assert_eq(state.guests.needs.bath_user(bath.id), patient.id, "entra primero quien lleva más tiempo esperando")


func test_the_wait_reason_is_known_right_after_loading() -> void:
	var state := _hotel(2)
	HotelFixture.add_public_bath(state, NEAR_BATH_RECT)
	var a := _staying(state)
	var b := _staying(state)
	_urge(a)
	_urge(b)
	HotelFixture.run(state, 1.0)
	var waiting: Guest = a if a.bath_phase == Guest.BathPhase.WAITING else b
	assert_eq(state.guests.wait_reason(waiting), GuestRegistry.WaitReason.BATHROOMS_BUSY)
	var data: Dictionary = SaveGame.parse_text(SaveGame.to_text(SaveGame.serialize(state)), [] as Array[String])
	var loaded: GameState = SaveGame.restore(data, EconomyRules.without_costs(), null, null, null, state.guest_rules).state
	var copy: Guest = loaded.guests.get_guest(waiting.id)
	assert_eq(loaded.guests.wait_reason(copy), GuestRegistry.WaitReason.BATHROOMS_BUSY, "sin esperar al primer paso")
	assert_eq(loaded.guests.count_bath_waiting(0), Vector2i(0, 1))
	assert_eq(SaveGame.to_text(SaveGame.serialize(loaded)), SaveGame.to_text(SaveGame.serialize(state)),
			"preguntarlo no cambia la partida")
