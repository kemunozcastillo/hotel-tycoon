extends TestCase
## Huéspedes en un hotel de varias plantas: dormitorio arriba (sube en ascensor), el más cercano
## contando el viaje, baño en otra planta, notas por esperar al ascensor y por el panorámico, salida
## por la planta baja y textos del panel.

const SHAFT := Vector2i(12, 5) # rellano (12,6), en el vestíbulo del hotel de prueba
const UPPER_BEDROOM := Rect2i(Vector2i(8, 9), Vector2i(3, 2)) # como el dormitorio 1 del hotel de prueba


## El hotel de prueba sin dormitorios en la planta baja, con un dormitorio en `level` y un ascensor
## `type_id` de la 0 a `level`.
func _upstairs_hotel(level: int = 1, type_id: StringName = &"basic", guest_rules: GuestRules = null) -> GameState:
	var state := HotelFixture.build(0, 3, false, null, null, guest_rules)
	HotelFixture.add_upper_bedroom(state, level, UPPER_BEDROOM)
	HotelFixture.add_elevator(state, type_id, SHAFT, 0, 0, level)
	return state


func _arrive(state: GameState) -> Guest:
	var guest: Guest = state.guests.arrive(0)
	assert_true(guest != null, "llega un huésped")
	return guest


## Deja la cabina en la planta de arriba, para que quien llegue abajo tenga que esperarla.
func _cabin_upstairs(state: GameState, level: int = 1) -> void:
	state.elevators.cabin_of(state.grid.get_elevator_at(SHAFT, 0).id).position = float(level)


func test_guest_gets_a_bedroom_upstairs() -> void:
	var state := _upstairs_hotel()
	_cabin_upstairs(state)
	var guest: Guest = _arrive(state)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	assert_eq(agent.profile, TravelProfile.Kind.GUEST)
	var rode: Array[bool] = [false]
	var staying := func() -> bool:
		if agent.state == Agent.State.RIDING:
			rode[0] = true
		return guest.state == Guest.State.STAYING
	assert_true(HotelFixture.run_until(state, staying) >= 0.0, "se aloja")
	assert_true(rode[0], "subió en ascensor")
	assert_eq(agent.level, 1)
	assert_eq(guest.target_level, 1)
	assert_eq(state.rooms.get_room(guest.room_id).level, 1)
	assert_true(guest.elevator_wait_minutes > 0.0, "esperó algo en el rellano")
	assert_eq(guest.elevator_bonus, 0)


func test_nearest_bedroom_counts_the_trip() -> void:
	var state := _upstairs_hotel()
	# Otro dormitorio en la planta baja, lejos de la recepción.
	var far_rect := HotelFixture.bedroom_rect(4)
	state.build.build_room(far_rect, 0)
	state.build.place_door(Edge.from_side(far_rect.position, Edge.Side.NORTH), 0)
	var far: Room = state.rooms.get_room_at(far_rect.position, 0)
	state.rooms.set_room_type(far.id, GuestRegistry.BEDROOM_TYPE)
	assert_true(HotelFixture.furnish(state, state.rooms.get_room_at(far_rect.position, 0)))
	var upper: Room = state.rooms.get_room_at(UPPER_BEDROOM.position, 1)
	var desk: Vector2i = GuestRegistry.desk_guest_cell(HotelFixture.reception(state), state.grid)
	var costs: Dictionary = Pathfinder.route_costs(state.grid, Vector3i(desk.x, desk.y, 0), TravelProfile.of(TravelProfile.Kind.GUEST))
	var upper_use: Vector2i = GuestRegistry.bed_use_cell(upper, state.grid)
	var far_use: Vector2i = GuestRegistry.bed_use_cell(state.rooms.get_room_at(far_rect.position, 0), state.grid)
	assert_true(float(costs[Vector3i(upper_use.x, upper_use.y, 1)]) < float(costs[Vector3i(far_use.x, far_use.y, 0)]),
			"el de arriba está más cerca contando el ascensor")
	var guest: Guest = _arrive(state)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.room_id != 0) >= 0.0)
	assert_eq(guest.room_id, upper.id)


func test_bath_on_another_level() -> void:
	var state := _upstairs_hotel(2, &"fast", GuestRules.load_default())
	HotelFixture.add_public_bath(state) # en la planta baja
	var guest: Guest = _arrive(state)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING) >= 0.0)
	guest.urge_minutes_left = 0.1
	var at_toilet_level: Array[int] = [-9]
	var in_toilet := func() -> bool:
		if guest.bath_phase == Guest.BathPhase.TOILET:
			at_toilet_level[0] = agent.level
		return at_toilet_level[0] != -9 and guest.bath_phase == Guest.BathPhase.NONE \
				and agent.state == Agent.State.IDLE and agent.level == 2
	assert_true(HotelFixture.run_until(state, in_toilet, 120.0) >= 0.0, "va, usa el baño y vuelve")
	assert_eq(at_toilet_level[0], 0, "el baño estaba en la planta baja")
	assert_eq(guest.state, Guest.State.STAYING)


func test_public_baths_of_any_level_and_private_on_the_same() -> void:
	var state := _upstairs_hotel(1)
	var public_bath: Room = HotelFixture.add_public_bath(state)
	var bedroom: Room = state.rooms.get_room_at(UPPER_BEDROOM.position, 1)
	assert_eq(BathroomFinder.usable_baths_for(bedroom, state.rooms), [public_bath] as Array[Room])
	assert_true(BathroomFinder.has_operational_bath_anywhere(state.rooms))
	# Un baño propio en la planta 1, debajo del dormitorio, con la puerta al punto de uso de la cama.
	var rect := Rect2i(UPPER_BEDROOM.position + Vector2i(0, 2), Vector2i(3, 2))
	var own: Room = HotelFixture.add_bath_at(state, rect, Edge.from_side(rect.position + Vector2i(1, 0), Edge.Side.NORTH), 1)
	assert_true(own != null)
	bedroom = state.rooms.get_room_at(UPPER_BEDROOM.position, 1)
	assert_eq(BathroomFinder.usable_baths_for(bedroom, state.rooms), [own] as Array[Room])


func test_long_elevator_wait_costs_a_point() -> void:
	var rules := GuestRules.load_default()
	assert_near(rules.elevator_wait_minutes, 5.0)
	assert_eq(rules.points(&"elevator_wait"), -1)
	var guest := Guest.new(1, 1, 0)
	guest.elevator_wait_minutes = 6.0
	var items: Array[GuestReview.Item] = GuestReview.evaluate(guest, null, rules).items
	assert_eq(items.size(), 1)
	assert_eq(items[0].motive, GuestReview.Motive.ELEVATOR_WAIT)
	assert_eq(items[0].points, -1)
	guest.elevator_wait_minutes = 4.0
	assert_eq(GuestReview.evaluate(guest, null, rules).items.size(), 0)
	assert_eq(GuestReview.motive_from_id(&"elevator_wait"), GuestReview.Motive.ELEVATOR_WAIT)
	assert_eq(ReviewTexts.motive_name(GuestReview.Motive.ELEVATOR_WAIT), "Esperó al ascensor")


func test_panoramic_ride_adds_a_point() -> void:
	var rules := GuestRules.load_default()
	var guest := Guest.new(1, 1, 0)
	guest.elevator_bonus = 1
	var result: GuestReview.Result = GuestReview.evaluate(guest, null, rules)
	assert_eq(result.items.size(), 1)
	assert_eq(result.items[0].motive, GuestReview.Motive.ELEVATOR_BONUS)
	assert_eq(result.score, 8)
	assert_eq(ReviewTexts.motive_name(GuestReview.Motive.ELEVATOR_BONUS), "Subió en el ascensor panorámico")
	var state := _upstairs_hotel(1, &"panoramic")
	var rider: Guest = _arrive(state)
	assert_true(HotelFixture.run_until(state, func() -> bool: return rider.state == Guest.State.STAYING) >= 0.0)
	assert_eq(rider.elevator_bonus, 1)


func test_guest_leaves_by_the_ground_floor() -> void:
	var state := _upstairs_hotel()
	var guest: Guest = _arrive(state)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING) >= 0.0)
	guest.timer_minutes = 0.1
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.LEAVING) >= 0.0)
	assert_eq(guest.target_level, 0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return state.guests.get_guest(guest.id) == null) >= 0.0)
	assert_false(guest.left_unhappy, "se fue contento, por la planta baja")


func test_counts_cover_every_level() -> void:
	var state := _upstairs_hotel()
	assert_eq(state.guests.count_bedrooms(0), Vector2i(0, 0))
	assert_eq(state.guests.count_bedrooms_all(), Vector2i(1, 1))
	assert_eq(state.guests.count_dirty_bedrooms_all(), 0)
	assert_eq(state.guests.get_waiting_count_all(), 0)
	assert_eq(state.guests.count_bath_waiting_all(), Vector2i.ZERO)
	assert_eq(state.guests.count_elevator_waiting(0.0), 0)
	_cabin_upstairs(state)
	var guest: Guest = _arrive(state)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	assert_true(HotelFixture.run_until(state, func() -> bool: return agent.state == Agent.State.WAITING_ELEVATOR) >= 0.0)
	HotelFixture.run(state, 0.2)
	assert_eq(state.guests.count_elevator_waiting(0.0), 1)
	assert_eq(state.guests.count_elevator_waiting(1000.0), 0)


func test_travel_texts() -> void:
	var agent := Agent.new(1, 0, Vector2(0.5, 0.5))
	agent.state = Agent.State.WAITING_ELEVATOR
	agent.path = [Vector2i(0, 1)] as Array[Vector2i]
	agent.path_levels = [3] as Array[int]
	assert_eq(GuestTexts.travel_text(agent), "Esperando el ascensor para ir a la planta 3")
	agent.path_levels = [0] as Array[int]
	assert_eq(GuestTexts.travel_text(agent), "Esperando el ascensor para ir a la planta baja")
	agent.state = Agent.State.RIDING
	assert_eq(GuestTexts.travel_text(agent), "En el ascensor")
	agent.state = Agent.State.WALKING
	agent.on_stairs = true
	agent.stairs_from = Vector3i(0, 0, 0)
	agent.path_levels = [1] as Array[int]
	assert_eq(GuestTexts.travel_text(agent), "Subiendo la escalera")
	agent.path_levels = [-1] as Array[int]
	assert_eq(GuestTexts.travel_text(agent), "Bajando la escalera")
	agent.on_stairs = false
	assert_eq(GuestTexts.travel_text(agent), "")
	assert_eq(FloorTexts.level_name(-1), "Sótano")
	assert_eq(FloorTexts.level_name(0), "Planta baja")
	assert_eq(FloorTexts.level_name(3), "Planta 3")
	var guest := Guest.new(1, 1, 0)
	agent.state = Agent.State.RIDING
	var text: String = GuestTexts.describe(guest, GuestRegistry.WaitReason.NONE, null, agent)
	assert_true(text.begins_with("Huésped 1") and text.contains("\nEn el ascensor"), text)
