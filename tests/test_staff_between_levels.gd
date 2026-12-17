extends TestCase
## El personal en un hotel de varias plantas: limpia arriba, lleva montones al almacén del sótano
## (en montacargas si le sale más a cuenta), atiende un mostrador de otra planta y entra y sale por la
## planta baja.

const STAIRS_ORIGIN := Vector2i(20, 9) # entrada (20,11) abajo; salida (20,8) arriba
const SHAFT := Vector2i(24, 5) # rellano (24,6)
const UPPER_BEDROOM := Rect2i(Vector2i(8, 9), Vector2i(3, 2))
const PILE_CELL := Vector2i(14, 12)


func _rules() -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	rules.limited_storage = true
	return rules


## El hotel de prueba sin dormitorios, con personal exigido y el reloj el lunes a las 9:00 (en turno).
func _hotel() -> GameState:
	var state: GameState = HotelFixture.build(0, 1, false, _rules(), HotelFixture.staffed_rules())
	state.clock.total_minutes = 9.0 * 60.0
	state.staff.sync_clock()
	return state


func _agent(state: GameState, member: StaffMember) -> Agent:
	return state.agents.get_agent(member.agent_id)


func test_cleaner_goes_upstairs() -> void:
	var state := _hotel()
	var bedroom: Room = HotelFixture.add_upper_bedroom(state, 1, UPPER_BEDROOM)
	HotelFixture.add_stairs(state, STAIRS_ORIGIN, 0)
	state.guests.cleanliness.mark_dirty(bedroom.id)
	var cleaner: StaffMember = state.staff.hire(&"cleaner")
	assert_true(HotelFixture.run_until(state, func() -> bool: return not state.guests.cleanliness.is_dirty(bedroom.id), 120.0) >= 0.0,
			"sube y lo limpia")
	assert_eq(_agent(state, cleaner).level, 1)
	assert_eq(_agent(state, cleaner).profile, TravelProfile.Kind.STAFF)


func test_handyman_carries_piles_to_a_basement_storage() -> void:
	var state := _hotel()
	HotelFixture.add_level(state, -1)
	var storage_rect := Rect2i(Vector2i(14, 4), Vector2i(2, 2))
	state.build.build_room(storage_rect, -1)
	state.build.place_door(Edge.from_side(storage_rect.position, Edge.Side.NORTH), -1)
	state.rooms.set_room_type(state.rooms.get_room_at(storage_rect.position, -1).id, &"storage")
	HotelFixture.add_stairs(state, STAIRS_ORIGIN, -1)
	state.piles.add(PILE_CELL, 0, BuildItem.Kind.FLOOR, BuildItem.Condition.USED, 3)
	var handyman: StaffMember = state.staff.hire(&"handyman")
	assert_true(HotelFixture.run_until(state, func() -> bool: return state.inventory.total_items() == 3, 120.0) >= 0.0,
			"las baja al almacén del sótano")
	assert_eq(_agent(state, handyman).level, -1)
	assert_true(storage_rect.has_point(_agent(state, handyman).get_cell()))


func test_handyman_uses_the_service_elevator() -> void:
	var state := _hotel()
	HotelFixture.add_level(state, -1)
	var storage_rect := Rect2i(Vector2i(24, 8), Vector2i(2, 2))
	state.build.build_room(storage_rect, -1)
	state.build.place_door(Edge.from_side(storage_rect.position, Edge.Side.NORTH), -1)
	state.rooms.set_room_type(state.rooms.get_room_at(storage_rect.position, -1).id, &"storage")
	HotelFixture.add_elevator(state, &"service", SHAFT, 0, -1, 0)
	state.piles.add(PILE_CELL, 0, BuildItem.Kind.WALL, BuildItem.Condition.NEW, 2)
	var handyman: StaffMember = state.staff.hire(&"handyman")
	var rode: Array[bool] = [false]
	var delivered := func() -> bool:
		var agent: Agent = state.agents.get_agent(handyman.agent_id)
		if agent != null and agent.state == Agent.State.RIDING:
			rode[0] = true
		return state.inventory.total_items() == 2
	assert_true(HotelFixture.run_until(state, delivered, 120.0) >= 0.0)
	assert_true(rode[0], "viajó en el montacargas")


func test_receptionist_goes_to_a_desk_on_another_level() -> void:
	var state := _hotel()
	HotelFixture.add_stairs(state, STAIRS_ORIGIN, 0)
	var rect := Rect2i(Vector2i(14, 2), Vector2i(4, 3))
	state.build.build_room(rect, 1)
	state.build.place_door(Edge.from_side(rect.position, Edge.Side.WEST), 1)
	var reception: Room = state.rooms.get_room_at(rect.position, 1)
	state.rooms.set_room_type(reception.id, GuestRegistry.RECEPTION_TYPE)
	assert_true(HotelFixture.furnish(state, reception))
	# La de la planta baja deja de ser recepción: solo queda la de arriba.
	state.rooms.set_room_type(HotelFixture.reception(state).id, &"")
	reception = state.rooms.get_room_at(rect.position, 1)
	var desk: Vector2i = GuestRegistry.desk_staff_cell(reception, state.grid)
	var receptionist: StaffMember = state.staff.hire(&"receptionist")
	var at_desk := func() -> bool:
		var agent: Agent = state.agents.get_agent(receptionist.agent_id)
		return agent != null and agent.get_spot() == Vector3i(desk.x, desk.y, 1) \
				and receptionist.state == StaffMember.State.WORKING
	assert_true(HotelFixture.run_until(state, at_desk, 60.0) >= 0.0, "sube a su mostrador")
	assert_true(state.staff.is_desk_staffed(reception.id))


func test_staff_arrive_and_leave_on_the_ground_floor() -> void:
	var state := _hotel()
	var bedroom: Room = HotelFixture.add_upper_bedroom(state, 1, UPPER_BEDROOM)
	HotelFixture.add_stairs(state, STAIRS_ORIGIN, 0)
	state.guests.cleanliness.mark_dirty(bedroom.id)
	var cleaner: StaffMember = state.staff.hire(&"cleaner")
	HotelFixture.run(state, 0.5)
	assert_eq(_agent(state, cleaner).level, 0, "aparece en la planta baja")
	assert_true(HotelFixture.run_until(state, func() -> bool: return _agent(state, cleaner).level == 1, 60.0) >= 0.0)
	# Fin del turno: se va por la entrada de la planta baja.
	state.clock.total_minutes = 16.0 * 60.0 + 1.0
	state.staff.sync_clock()
	assert_true(HotelFixture.run_until(state, func() -> bool: return cleaner.state == StaffMember.State.OFF_DUTY, 120.0) >= 0.0)
	assert_eq(cleaner.target_level, 0)


func test_warning_texts_count_every_level() -> void:
	var state := _hotel()
	var bedroom: Room = HotelFixture.add_upper_bedroom(state, 1, UPPER_BEDROOM)
	state.guests.cleanliness.mark_dirty(bedroom.id)
	assert_eq(StaffTexts.cleaning_warning(state, 0), "", "en la planta baja no hay sucios")
	assert_true(not StaffTexts.cleaning_warning_all(state).is_empty())
	state.piles.add(PILE_CELL, 1, BuildItem.Kind.FLOOR, BuildItem.Condition.USED, 2)
	assert_eq(StaffTexts.piles_waiting_text_of(state, 0), "", "en la planta baja no hay montones")
	assert_true(not StaffTexts.piles_waiting_text_all(state).is_empty())
