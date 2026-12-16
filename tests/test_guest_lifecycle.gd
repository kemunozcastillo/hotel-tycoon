extends TestCase
## Pruebas de la llegada de huéspedes, la cola de la recepción y el check-in.
## (La asignación de dormitorio y la estancia se prueban en test_room_assignment.gd.)


# --- Llegada ---------------------------------------------------------------------------------

func test_arrival_creates_a_guest_with_its_agent_at_the_entrance() -> void:
	var state := HotelFixture.build(0)
	var arrived: Array[Guest] = []
	state.guests.guest_arrived.connect(func(guest: Guest) -> void: arrived.append(guest))
	var guest: Guest = state.guests.arrive(0)
	assert_true(guest != null)
	assert_eq(arrived.size(), 1)
	assert_eq(guest.state, Guest.State.ARRIVING)
	assert_eq(guest.entrance_cell, HotelFixture.ENTRANCE)
	assert_eq(guest.reception_room_id, HotelFixture.reception(state).id)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	assert_eq(agent.get_cell(), HotelFixture.ENTRANCE)
	assert_false(agent.wanders, "un huésped no pasea por su cuenta")
	assert_eq(agent.state, Agent.State.WALKING, "ya va hacia la recepción")
	assert_eq(state.guests.get_guest_by_agent(agent.id), guest)
	assert_eq(state.guests.total_arrived, 1)
	assert_eq(guest.ticket, 1)
	assert_eq(state.guests.arrive(0).ticket, 2, "los turnos son correlativos")


func test_arrival_needs_a_valid_entrance() -> void:
	var state := HotelFixture.build(0)
	state.entrances.remove(HotelFixture.ENTRANCE, 0)
	assert_eq(state.guests.arrive(0), null, "sin entrada")
	state.entrances.add(HotelFixture.ENTRANCE, 0)
	state.build.remove_floor(HotelFixture.ENTRANCE, 0)
	assert_eq(state.guests.arrive(0), null, "entrada sin suelo")
	state.build.place_floor(HotelFixture.ENTRANCE, 0)
	assert_true(state.guests.arrive(0) != null, "al volver el suelo, vuelve a funcionar")


func test_arrival_needs_an_operational_reachable_reception() -> void:
	var state := HotelFixture.build(0)
	var reception: Room = HotelFixture.reception(state)

	state.rooms.set_room_type(reception.id, &"")
	assert_eq(state.guests.arrive(0), null, "habitación sin tipo Recepción")
	state.rooms.set_room_type(reception.id, GuestRegistry.RECEPTION_TYPE)
	assert_true(state.guests.arrive(0) != null)

	var closed := HotelFixture.build(0)
	closed.build.clear_edge(Edge.from_side(Vector2i(8, 3), Edge.Side.WEST), 0) # sin puerta
	closed.build.place_wall(Edge.from_side(Vector2i(8, 3), Edge.Side.WEST), 0)
	assert_eq(closed.guests.arrive(0), null, "una recepción sin puerta no es operativa")

	var isolated := HotelFixture.build(0)
	isolated.build.outline_rect_walls(Rect2i(HotelFixture.ENTRANCE, Vector2i.ONE), 0)
	assert_eq(isolated.guests.arrive(0), null, "entrada aislada: la recepción es inalcanzable")


func test_waiting_guests_are_capped() -> void:
	var state := HotelFixture.build(0)
	for i in range(GuestRegistry.MAX_WAITING):
		assert_true(state.guests.arrive(0) != null, "llegada %d" % i)
	assert_eq(state.guests.get_waiting_count(0), GuestRegistry.MAX_WAITING)
	assert_eq(state.guests.arrive(0), null, "ya hay demasiados esperando")
	var first: Guest = state.guests.get_guests()[0]
	state.agents.remove(first.agent_id)
	assert_true(state.guests.arrive(0) != null, "al irse uno, cabe otro")


func test_arrival_picks_the_nearest_operational_reception() -> void:
	var state := HotelFixture.build(0)
	# Una segunda recepción lejos de la entrada.
	var far_rect := Rect2i(Vector2i(20, 2), Vector2i(4, 3))
	state.build.build_room(far_rect, 0)
	state.build.place_door(Edge.from_side(Vector2i(20, 3), Edge.Side.WEST), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(far_rect.position, 0).id, GuestRegistry.RECEPTION_TYPE)
	assert_true(HotelFixture.furnish(state, state.rooms.get_room_at(far_rect.position, 0)), "con su mostrador")
	var guest: Guest = state.guests.arrive(0)
	assert_eq(guest.reception_room_id, HotelFixture.reception(state).id, "la más cercana a la entrada")
	# Si la cercana deja de ser operativa, se usa la otra.
	state.build.clear_edge(Edge.from_side(Vector2i(8, 3), Edge.Side.WEST), 0)
	state.build.place_wall(Edge.from_side(Vector2i(8, 3), Edge.Side.WEST), 0)
	var second: Guest = state.guests.arrive(0)
	assert_eq(second.reception_room_id, state.rooms.get_room_at(far_rect.position, 0).id)


# --- Cola y check-in -------------------------------------------------------------------------

func test_guest_walks_to_reception_queues_and_checks_in_in_three_minutes() -> void:
	var state := HotelFixture.build(0)
	var guest: Guest = state.guests.arrive(0)
	var reception: Room = HotelFixture.reception(state)

	var to_check_in: float = HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.CHECKING_IN)
	assert_true(to_check_in > 0.0, "llega y empieza el check-in (%.1f min)" % to_check_in)
	assert_true(reception.contains(state.agents.get_agent(guest.agent_id).get_cell()), "ya está dentro de la recepción")
	var check_in: float = HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.WAITING_ROOM)
	assert_near(check_in, GuestRegistry.CHECK_IN_MINUTES, "el check-in dura 3 minutos", 0.15)


func test_check_in_is_one_at_a_time_and_in_arrival_order() -> void:
	var state := HotelFixture.build(0)
	var started: Array[int] = []
	state.guests.guest_state_changed.connect(func(guest: Guest) -> void:
		if guest.state == Guest.State.CHECKING_IN:
			started.append(guest.ticket))
	for i in range(3):
		state.guests.arrive(0)
	var most_at_once: int = 0
	for i in range(400): # 40 minutos: de sobra para tres check-ins y antes de que se acabe la paciencia
		state.tick(0.1)
		most_at_once = maxi(most_at_once, state.guests.count_in_state(Guest.State.CHECKING_IN))
	assert_eq(started, [1, 2, 3] as Array[int], "por orden de llegada")
	assert_eq(most_at_once, 1, "nunca dos a la vez")
	assert_eq(state.guests.count_in_state(Guest.State.WAITING_ROOM), 3, "los tres acaban registrados")


func test_each_waiting_guest_has_its_own_spot_in_the_reception() -> void:
	var state := HotelFixture.build(0)
	var guests: Array[Guest] = []
	for i in range(3):
		guests.append(state.guests.arrive(0))
	var targets: Dictionary = {}
	for guest: Guest in guests:
		targets[guest.target_cell] = true
	assert_eq(targets.size(), 3, "tres puestos distintos")
	var reception: Room = HotelFixture.reception(state)
	for guest: Guest in guests:
		assert_true(reception.contains(guest.target_cell), "dentro de la recepción")
	HotelFixture.run(state, 40.0)
	var cells: Dictionary = {}
	for guest: Guest in guests:
		cells[state.agents.get_agent(guest.agent_id).get_cell()] = true
	assert_eq(cells.size(), 3, "y acaban en celdas distintas")


func test_line_advances_when_the_head_finishes_check_in() -> void:
	var state := HotelFixture.build(0)
	var first: Guest = state.guests.arrive(0)
	var second: Guest = state.guests.arrive(0)
	var counter_spot: Vector2i = first.target_cell
	assert_true(second.target_cell != counter_spot, "el segundo no está en el mostrador")
	HotelFixture.run_until(state, func() -> bool: return first.state == Guest.State.WAITING_ROOM)
	assert_eq(second.target_cell, counter_spot, "al acabar el primero, el segundo ocupa el mostrador")
	assert_true(first.target_cell != counter_spot, "el que espera habitación se aparta")


func test_removing_a_guests_agent_frees_the_line() -> void:
	var state := HotelFixture.build(0)
	var first: Guest = state.guests.arrive(0)
	var second: Guest = state.guests.arrive(0)
	var counter_spot: Vector2i = first.target_cell
	var left: Array[Guest] = []
	state.guests.guest_left.connect(func(guest: Guest) -> void: left.append(guest))
	state.agents.remove(first.agent_id)
	assert_eq(state.guests.get_guest_count(), 1)
	assert_eq(state.guests.get_guest(first.id), null)
	assert_eq(left.size(), 1)
	assert_eq(second.target_cell, counter_spot, "el siguiente avanza")
	assert_eq(state.guests.total_left_happy + state.guests.total_left_unhappy, 0, "una retirada externa no cuenta como salida")


# --- Paciencia y salida ----------------------------------------------------------------------

func test_guest_without_a_room_loses_patience_and_leaves_unhappy() -> void:
	var state := HotelFixture.build(0) # sin dormitorios
	var guest: Guest = state.guests.arrive(0)
	var left: Array[Guest] = []
	state.guests.guest_left.connect(func(gone: Guest) -> void: left.append(gone))
	HotelFixture.run(state, GuestRegistry.PATIENCE_MINUTES - 2.0)
	assert_eq(guest.state, Guest.State.WAITING_ROOM, "sigue esperando antes de que se acabe la paciencia")
	HotelFixture.run(state, 3.0)
	assert_eq(guest.state, Guest.State.LEAVING)
	assert_true(guest.left_unhappy)
	assert_eq(state.agents.get_agent(guest.agent_id).destination, HotelFixture.ENTRANCE, "se va por la entrada")
	HotelFixture.run_until(state, func() -> bool: return state.guests.get_guest_count() == 0)
	assert_eq(left.size(), 1)
	assert_true(left[0].left_unhappy)
	assert_eq(state.guests.total_left_unhappy, 1)
	assert_eq(state.agents.get_agents().size(), 0, "el agente desaparece al llegar a la entrada")


func test_leaving_without_a_valid_entrance_vanishes_on_the_spot() -> void:
	var state := HotelFixture.build(0)
	var guest: Guest = state.guests.arrive(0)
	HotelFixture.run(state, 20.0)
	state.entrances.remove(HotelFixture.ENTRANCE, 0)
	HotelFixture.run(state, GuestRegistry.PATIENCE_MINUTES - 19.0)
	assert_eq(state.guests.get_guest(guest.id), null, "no hay por dónde salir: desaparece")
	assert_eq(state.guests.total_left_unhappy, 1)
	assert_eq(state.agents.get_agents().size(), 0)


func test_guest_that_cannot_reach_the_reception_eventually_gives_up() -> void:
	var state := HotelFixture.build(0)
	var guest: Guest = state.guests.arrive(0)
	# Se emparedan las celdas junto a la entrada: el huésped queda encerrado.
	state.build.outline_rect_walls(Rect2i(HotelFixture.ENTRANCE, Vector2i.ONE), 0)
	HotelFixture.run(state, GuestRegistry.PATIENCE_MINUTES + 5.0)
	assert_eq(state.guests.get_guest(guest.id), null, "se cansa de esperar")
	assert_eq(state.guests.total_left_unhappy, 1)


# --- Reloj -----------------------------------------------------------------------------------

func test_everything_scales_with_the_clock_and_stops_when_paused() -> void:
	var normal := HotelFixture.build(0)
	var fast := HotelFixture.build(0)
	fast.clock.set_speed(GameClock.Speed.X3)
	var paused := HotelFixture.build(0)
	paused.clock.set_speed(GameClock.Speed.PAUSED)
	var ticks: Dictionary = {}
	for pair: Array in [["normal", normal], ["fast", fast]]:
		var state: GameState = pair[1]
		var guest: Guest = state.guests.arrive(0)
		var count: int = 0
		while guest.state != Guest.State.WAITING_ROOM and count < 3000:
			state.tick(0.1)
			count += 1
		ticks[pair[0]] = count
	assert_true(float(ticks["normal"]) / float(ticks["fast"]) > 2.5 and float(ticks["normal"]) / float(ticks["fast"]) < 3.5,
			"a x3 tarda un tercio (%d frente a %d)" % [ticks["normal"], ticks["fast"]])

	var frozen: Guest = paused.guests.arrive(0)
	var start: Vector2 = paused.agents.get_agent(frozen.agent_id).position
	for i in range(300):
		paused.tick(0.1)
	assert_eq(frozen.state, Guest.State.ARRIVING)
	assert_eq(paused.agents.get_agent(frozen.agent_id).position, start)
	assert_near(frozen.waited_minutes, 0.0)


# --- Muebles: mostrador y cama -----------------------------------------------------------------

## Mostrador del hotel de prueba en (10,3) girado 0: huella (10,3)-(11,3), el huésped en (10,4) y el
## recepcionista en (10,2). Cama del dormitorio 0 en (5,9) girada 2: huella (5,9)-(5,10), puntos de
## uso (4,9) y (4,10).
const DESK_GUEST_CELL: Vector2i = Vector2i(10, 4)
const DESK_STAFF_CELL: Vector2i = Vector2i(10, 2)
const BED_USE_CELL: Vector2i = Vector2i(4, 9)
const BED_REST_CELL: Vector2i = Vector2i(5, 9)


func _agent_cell(state: GameState, guest: Guest) -> Vector2i:
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	return agent.get_cell() if agent != null else Vector2i(-1, -1)


func test_guest_queues_in_front_of_desk() -> void:
	var state := HotelFixture.build(0)
	var reception: Room = HotelFixture.reception(state)
	assert_eq(GuestRegistry.desk_guest_cell(reception, state.grid), DESK_GUEST_CELL, "delante del mostrador")
	assert_eq(GuestRegistry.desk_staff_cell(reception, state.grid), DESK_STAFF_CELL, "detrás del mostrador")
	var first: Guest = state.guests.arrive(0)
	var second: Guest = state.guests.arrive(0)
	assert_eq(first.target_cell, DESK_GUEST_CELL, "el primero de la cola va al punto de uso del mostrador")
	assert_true(second.target_cell != DESK_GUEST_CELL and second.target_cell != DESK_STAFF_CELL,
			"el segundo espera en otra celda, nunca en la del empleado")
	assert_true(HotelFixture.run_until(state, func() -> bool: return first.state == Guest.State.CHECKING_IN) > 0.0)
	assert_eq(_agent_cell(state, first), DESK_GUEST_CELL, "hace el check-in delante del mostrador")

	var staffed := HotelFixture.build(0, 1, false, null, HotelFixture.staffed_rules())
	staffed.clock.total_minutes = 9.0 * 60.0 # lunes a las 09:00, en turno
	staffed.staff.sync_clock()
	var member: StaffMember = staffed.staff.hire(&"receptionist")
	assert_true(HotelFixture.run_until(staffed,
			func() -> bool: return member.state == StaffMember.State.WORKING, 30.0) >= 0.0)
	var agent: Agent = staffed.agents.get_agent(member.agent_id)
	assert_eq(agent.get_cell(), DESK_STAFF_CELL, "el recepcionista trabaja detrás del mostrador")


func test_guest_sleeps_on_bed() -> void:
	var state := HotelFixture.build(1)
	var room: Room = HotelFixture.bedroom(state, 0)
	assert_eq(GuestRegistry.bed_use_cell(room, state.grid), BED_USE_CELL)
	assert_eq(GuestRegistry.bed_rest_cell(room, state.grid), BED_REST_CELL)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.GOING_TO_ROOM) > 0.0)
	assert_eq(guest.target_cell, BED_USE_CELL, "va al punto de uso de la cama")
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING) > 0.0)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	assert_eq(agent.get_cell(), BED_REST_CELL, "se tumba en la cama")
	assert_eq(agent.state, Agent.State.IDLE)
	HotelFixture.run(state, 5.0)
	assert_eq(agent.get_cell(), BED_REST_CELL, "y se queda en ella")
	guest.timer_minutes = 0.1 # acaba ya la estancia
	assert_true(HotelFixture.run_until(state, func() -> bool: return state.guests.get_guest_count() == 0) > 0.0,
			"se levanta de la cama y se va por la entrada")
	assert_eq(state.guests.total_left_happy, 1)


func test_guest_moves_to_other_bed_when_his_bed_is_removed() -> void:
	var state := HotelFixture.build(0)
	# Dormitorio de 3x3 en (3,9), puerta al norte de (3,9). Cama A en (5,9) girada 2 (huella x = 5,
	# uso (4,9)/(4,10)); cama B en (3,11) girada 3 (huella (3,11)-(4,11), uso (3,10)/(4,10)).
	var rect := Rect2i(Vector2i(3, 9), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(rect.position, Edge.Side.NORTH), 0)
	assert_true(state.build.place_furniture(GuestRegistry.BED_FURNITURE, Vector2i(5, 9), 2, 0), "cama A")
	assert_true(state.build.place_furniture(GuestRegistry.BED_FURNITURE, Vector2i(3, 11), 3, 0), "cama B")
	var bed_a: PlacedFurniture = state.grid.get_furniture_at(Vector2i(5, 9), 0)
	var room: Room = state.rooms.get_room_at(rect.position, 0)
	state.rooms.set_room_type(room.id, GuestRegistry.BEDROOM_TYPE)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING) > 0.0)
	assert_eq(_agent_cell(state, guest), Vector2i(5, 9), "en la cama A (la de menor id)")

	var timer: float = guest.timer_minutes
	assert_true(state.build.remove_furniture(bed_a.id), "se quita la cama A")
	assert_eq(GuestRegistry.bed_use_cell(room, state.grid), Vector2i(3, 10))
	assert_eq(GuestRegistry.bed_rest_cell(room, state.grid), Vector2i(3, 11))
	var elapsed: float = HotelFixture.run_until(state, func() -> bool:
		var agent: Agent = state.agents.get_agent(guest.agent_id)
		return agent.get_cell() == Vector2i(3, 11) and agent.state == Agent.State.IDLE, 20.0)
	assert_true(elapsed > 0.0, "se levanta, va a la cama B y se tumba en ella")
	assert_eq(guest.state, Guest.State.STAYING, "sigue alojado")
	assert_eq(guest.room_id, room.id, "en la misma habitación")
	assert_near(guest.timer_minutes, timer - elapsed, "la estancia sigue contando", 0.15)


func test_room_without_bed_is_lost_and_deposit_refunded() -> void:
	var rules := EconomyRules.new()
	rules.start_money = 1000000
	var state := HotelFixture.build(1, 1, false, rules)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING, 600.0) > 0.0)
	assert_true(guest.deposit_paid > 0, "pagó el anticipo")
	var paid: int = guest.deposit_paid
	var room: Room = HotelFixture.bedroom(state, 0)
	var bed: PlacedFurniture = state.grid.get_furniture_at(BED_REST_CELL, 0)
	assert_true(state.build.remove_furniture(bed.id), "se quita la única cama")
	HotelFixture.run(state, 0.3)
	assert_false(state.rooms.get_status(room).is_operational(), "sin cama no es operativo")
	assert_eq(guest.state, Guest.State.WAITING_ROOM, "pierde la habitación")
	assert_eq(guest.room_id, 0)
	assert_eq(guest.deposit_paid, 0)
	var refunded: int = 0
	for day: int in state.ledger.get_days():
		refunded += state.ledger.get_day_total(day, Ledger.Category.DEPOSIT_REFUND)
	assert_eq(refunded, -paid, "se le devuelve el anticipo")


func test_queue_stays_put_when_desk_disappears() -> void:
	var state := HotelFixture.build(0)
	var first: Guest = state.guests.arrive(0)
	var second: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return first.state == Guest.State.CHECKING_IN) > 0.0)
	var desk: PlacedFurniture = state.grid.get_furniture_at(Vector2i(10, 3), 0)
	assert_true(state.build.remove_furniture(desk.id), "se quita el mostrador")
	var first_target: Vector2i = first.target_cell
	var second_target: Vector2i = second.target_cell
	for i in range(50): # 5 minutos
		state.tick(0.1)
		assert_eq(first.target_cell, first_target, "el primero no se mueve (%d)" % i)
		assert_eq(second.target_cell, second_target, "el segundo no se mueve (%d)" % i)
	assert_eq(second.state, Guest.State.QUEUED, "sin mostrador no empieza otro check-in")
	assert_true(state.build.place_furniture(GuestRegistry.DESK_FURNITURE, Vector2i(10, 3), 0, 0), "se repone")
	state.tick(0.1)
	state.tick(0.1)
	assert_eq(second.target_cell, DESK_GUEST_CELL, "la cola se recoloca: el siguiente va al mostrador")
	assert_true(HotelFixture.run_until(state, func() -> bool: return second.state == Guest.State.CHECKING_IN, 20.0) > 0.0,
			"y hace su check-in")


func test_guest_follows_his_bed_when_it_changes_while_he_walks() -> void:
	var state := HotelFixture.build(1)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.GOING_TO_ROOM) > 0.0)
	assert_eq(guest.target_cell, BED_USE_CELL)
	# Se cambia la cama por otra que tapa el punto de uso al que iba: ya no se puede llegar a él.
	var bed: PlacedFurniture = state.grid.get_furniture_at(BED_REST_CELL, 0)
	assert_true(state.build.remove_furniture(bed.id))
	assert_true(state.build.place_furniture(GuestRegistry.BED_FURNITURE, Vector2i(4, 9), 2, 0), "cama nueva en (4,9)-(4,10)")
	HotelFixture.run(state, 0.1)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	assert_eq(guest.state, Guest.State.GOING_TO_ROOM, "sigue yendo a su dormitorio")
	assert_eq(guest.target_cell, Vector2i(3, 9), "va al punto de uso de la cama nueva")
	assert_true(agent.state != Agent.State.BLOCKED, "no se queda bloqueado")
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING, 20.0) > 0.0)
	assert_eq(agent.get_cell(), Vector2i(4, 9), "se tumba en la cama nueva")


func test_staying_guest_moved_away_goes_back_to_bed() -> void:
	var state := HotelFixture.build(1)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING) > 0.0)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	HotelFixture.run(state, 1.0)
	assert_eq(agent.get_cell(), BED_REST_CELL)
	# Sin cambiar el mapa, alguien lo saca de la cama (la herramienta de desarrollo).
	assert_true(state.agents.set_destination(agent.id, Vector2i(3, 10)))
	assert_true(HotelFixture.run_until(state, func() -> bool: return agent.get_cell() != BED_REST_CELL, 5.0) > 0.0)
	var elapsed: float = HotelFixture.run_until(state, func() -> bool:
		return agent.get_cell() == BED_REST_CELL and agent.state == Agent.State.IDLE, 10.0)
	assert_true(elapsed > 0.0, "vuelve a tumbarse en su cama")
	assert_eq(guest.state, Guest.State.STAYING)
