extends TestCase
## Pruebas de la recepción con personal: sin recepcionista en el mostrador no hay check-in, el
## recepcionista va al mostrador (la celda del empleado del mueble, que ningún huésped ocupa), el
## check-in se para si se va, termina el check-in antes de salir de turno, se cambia a la
## recepción con cola y queda libre si derriban la suya.
## El tablero es el hotel de prueba con personal y el reloj a las 09:00 del lunes (en turno).

const RECEPTIONIST: StringName = &"receptionist"
## Una celda del vestíbulo, fuera de la recepción.
const LOBBY_CELL: Vector2i = Vector2i(10, 7)
## Segunda recepción, más lejos de la entrada que la del hotel de prueba.
const FAR_RECEPTION_RECT: Rect2i = Rect2i(Vector2i(20, 2), Vector2i(4, 3))


func _hotel() -> GameState:
	var state: GameState = HotelFixture.build(1, 1, false, null, HotelFixture.staffed_rules())
	_set_clock(state, 0, 9, 0)
	return state


## Pone el reloj a mano (día 0 = lunes de la primera semana) y sincroniza el devengo.
func _set_clock(state: GameState, day_index: int, hour: int, minute: int) -> void:
	state.clock.total_minutes = float(day_index * 24 * 60 + hour * 60 + minute)
	state.staff.sync_clock()


## Contrata a un recepcionista y espera a que esté en su mostrador.
func _receptionist_at_work(state: GameState) -> StaffMember:
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.WORKING, 30.0)
	assert_true(elapsed >= 0.0, "el recepcionista llega a su mostrador")
	return member


func _agent_cell(state: GameState, agent_id: int) -> Vector2i:
	var agent: Agent = state.agents.get_agent(agent_id)
	return agent.get_cell() if agent != null else Vector2i(-1, -1)


func _build_far_reception(state: GameState) -> Room:
	state.build.build_room(FAR_RECEPTION_RECT, 0)
	state.build.place_door(Edge.from_side(Vector2i(20, 3), Edge.Side.WEST), 0)
	var room: Room = state.rooms.get_room_at(FAR_RECEPTION_RECT.position, 0)
	state.rooms.set_room_type(room.id, GuestRegistry.RECEPTION_TYPE)
	assert_true(HotelFixture.furnish(state, room), "la recepción lejana tiene su mostrador")
	return room


# --- Mostrador -------------------------------------------------------------------------------

func test_desk_cells_come_from_the_desk() -> void:
	var state := _hotel()
	var reception: Room = HotelFixture.reception(state)
	# Mostrador en (10,3) sin girar: el recepcionista detrás, en (10,2), y el huésped delante, en (10,4).
	assert_eq(GuestRegistry.desk_staff_cell(reception, state.grid), Vector2i(10, 2))
	assert_eq(GuestRegistry.desk_guest_cell(reception, state.grid), Vector2i(10, 4))
	state.build.remove_furniture(state.grid.get_furniture_at(HotelFixture.DESK_ORIGIN, 0).id)
	assert_eq(GuestRegistry.desk_staff_cell(reception, state.grid), GuestRegistry.NO_CELL, "sin mostrador")
	assert_eq(GuestRegistry.desk_guest_cell(reception, state.grid), GuestRegistry.NO_CELL)


func test_desk_job_is_behind_desk() -> void:
	var state := _hotel()
	var reception: Room = HotelFixture.reception(state)
	var bedroom: Room = HotelFixture.bedroom(state, 0)
	state.guests.cleanliness.mark_dirty(bedroom.id)
	state.tick(0.1)
	var desk_job: Job = state.jobs.find(Job.Kind.DESK, reception.id)
	assert_true(desk_job != null, "la recepción pone su tarea de mostrador")
	if desk_job != null:
		assert_eq(desk_job.cell, Vector2i(10, 2), "detrás del mostrador (su celda del empleado)")
	var clean_job: Job = state.jobs.find(Job.Kind.CLEAN, bedroom.id)
	assert_true(clean_job != null, "el dormitorio sucio pone su tarea de limpieza")
	if clean_job != null:
		assert_eq(clean_job.cell, GuestRegistry.bed_use_cell(bedroom, state.grid), "junto a la cama")
		assert_eq(clean_job.cell, Vector2i(4, 9))


func test_without_receptionist_check_in_never_starts() -> void:
	var state := _hotel()
	var guest: Guest = state.guests.arrive(0)
	assert_true(guest != null, "llega aunque no haya recepcionista")
	if guest == null:
		return
	HotelFixture.run(state, 30.0)
	assert_eq(guest.state, Guest.State.QUEUED, "a los 30 min sigue esperando turno")
	assert_eq(state.guests.total_checked_in, 0)
	HotelFixture.run(state, 31.0)
	assert_eq(guest.state, Guest.State.LEAVING, "a los 60 min se va")
	assert_true(guest.left_unhappy, "enfadado")


func test_receptionist_goes_to_the_counter_and_check_in_happens() -> void:
	var state := _hotel()
	var reception: Room = HotelFixture.reception(state)
	var member: StaffMember = _receptionist_at_work(state)
	var counter: Vector2i = GuestRegistry.desk_staff_cell(reception, state.grid)
	assert_eq(member.job_kind, Job.Kind.DESK)
	assert_eq(member.job_ref, reception.id)
	assert_eq(_agent_cell(state, member.agent_id), counter, "está en el mostrador")
	assert_true(state.staff.is_desk_staffed(reception.id), "la recepción está atendida")
	assert_true(state.staff.receptionist_at(reception.id) == member)
	var job: Job = state.jobs.find(Job.Kind.DESK, reception.id)
	assert_true(job != null and job.cell == counter, "la tarea está en el mostrador")
	var guest: Guest = state.guests.arrive(0)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return guest.state == Guest.State.GOING_TO_ROOM, 30.0)
	assert_true(elapsed > 0.0, "el huésped consigue dormitorio")
	assert_eq(state.guests.total_checked_in, 1)
	assert_eq(member.state, StaffMember.State.WORKING, "sigue en el mostrador")


func test_guests_never_queue_on_the_counter() -> void:
	var state := _hotel()
	var reception: Room = HotelFixture.reception(state)
	var member: StaffMember = _receptionist_at_work(state)
	var counter: Vector2i = GuestRegistry.desk_staff_cell(reception, state.grid)
	for i in range(3):
		assert_true(state.guests.arrive(0) != null, "llegada %d" % i)
	var on_counter: int = 0
	var checked: int = 0
	for i in range(200): # 20 minutos: llegan, esperan y pasan por el check-in
		state.tick(0.1)
		for guest: Guest in state.guests.get_guests():
			if guest.state == Guest.State.GOING_TO_ROOM or guest.state == Guest.State.STAYING \
					or guest.state == Guest.State.LEAVING:
				continue
			checked += 1
			if guest.target_cell == counter or _agent_cell(state, guest.agent_id) == counter:
				on_counter += 1
	assert_true(checked > 0)
	assert_eq(on_counter, 0, "ningún huésped va al mostrador")
	assert_eq(_agent_cell(state, member.agent_id), counter, "el mostrador es del recepcionista")


func test_line_length_counts_arriving_queued_and_checking_in() -> void:
	var state := HotelFixture.build(0)
	var reception: Room = HotelFixture.reception(state)
	assert_eq(state.guests.get_line_length(reception.id), 0)
	var first: Guest = state.guests.arrive(0)
	state.guests.arrive(0)
	assert_eq(state.guests.get_line_length(reception.id), 2, "llegando")
	assert_false(state.guests.is_checking_in_at(reception.id))
	HotelFixture.run_until(state, func() -> bool: return first.state == Guest.State.CHECKING_IN)
	assert_true(state.guests.is_checking_in_at(reception.id))
	assert_eq(state.guests.get_line_length(reception.id), 2)
	HotelFixture.run_until(state, func() -> bool: return first.state == Guest.State.WAITING_ROOM)
	assert_eq(state.guests.get_line_length(reception.id), 1, "quien espera habitación ya no cuenta")


# --- Check-in --------------------------------------------------------------------------------

func test_check_in_pauses_when_the_receptionist_is_away() -> void:
	var state := _hotel()
	var reception: Room = HotelFixture.reception(state)
	var member: StaffMember = _receptionist_at_work(state)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.CHECKING_IN, 30.0) > 0.0)
	HotelFixture.run(state, 1.0)
	state.agents.set_destination(member.agent_id, LOBBY_CELL) # se lo llevan del mostrador
	HotelFixture.run(state, 0.5)
	assert_false(state.staff.is_desk_staffed(reception.id), "fuera del mostrador no atiende")
	var timer: float = guest.timer_minutes
	assert_true(timer > 0.0 and timer < GuestRegistry.CHECK_IN_MINUTES)
	HotelFixture.run(state, 1.0)
	assert_eq(guest.state, Guest.State.CHECKING_IN, "el check-in sigue a medias")
	assert_near(guest.timer_minutes, timer, "la cuenta atrás se para")
	var back: float = HotelFixture.run_until(state, func() -> bool: return state.staff.is_desk_staffed(reception.id), 30.0)
	assert_true(back > 0.0, "vuelve solo a su mostrador")
	assert_eq(member.state, StaffMember.State.WORKING)
	var rest: float = HotelFixture.run_until(state, func() -> bool: return guest.state != Guest.State.CHECKING_IN, 10.0)
	assert_near(rest, timer, "termina lo que faltaba", 0.15)
	assert_eq(guest.state, Guest.State.GOING_TO_ROOM)


func test_receptionist_finishes_a_check_in_before_leaving() -> void:
	var state := _hotel()
	var member: StaffMember = _receptionist_at_work(state)
	_set_clock(state, 0, 15, 50)
	var first: Guest = state.guests.arrive(0)
	var second: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return first.state == Guest.State.CHECKING_IN, 30.0) > 0.0)
	_set_clock(state, 0, 15, 59)
	HotelFixture.run(state, 1.5) # 16:00 y medio: el turno acabó a mitad del check-in
	assert_false(state.staff.is_on_shift(member))
	assert_eq(first.state, Guest.State.CHECKING_IN)
	assert_eq(member.state, StaffMember.State.WORKING, "no se va a mitad del check-in")
	var rest: float = HotelFixture.run_until(state, func() -> bool: return first.state != Guest.State.CHECKING_IN, 10.0)
	assert_true(rest > 0.0, "el check-in termina")
	assert_eq(first.state, Guest.State.GOING_TO_ROOM)
	HotelFixture.run(state, 0.2)
	assert_eq(member.state, StaffMember.State.LEAVING, "al terminarlo, se va")
	assert_eq(second.state, Guest.State.QUEUED, "fuera de turno no empieza otro check-in")


func test_a_displaced_receptionist_returns_to_finish_the_check_in_before_leaving() -> void:
	var state := _hotel()
	var reception: Room = HotelFixture.reception(state)
	var member: StaffMember = _receptionist_at_work(state)
	_set_clock(state, 0, 15, 50)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.CHECKING_IN, 30.0) > 0.0)
	HotelFixture.run(state, 1.0)
	state.agents.set_destination(member.agent_id, LOBBY_CELL) # se lo llevan del mostrador
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.GOING_TO_JOB, 10.0) >= 0.0, "vuelve a su mostrador")
	_set_clock(state, 0, 16, 0) # el turno acaba mientras vuelve
	HotelFixture.run(state, 0.5)
	assert_false(state.staff.is_on_shift(member))
	assert_eq(guest.state, Guest.State.CHECKING_IN, "el check-in sigue a medias")
	assert_true(member.state == StaffMember.State.GOING_TO_JOB or member.state == StaffMember.State.WORKING,
			"no se va con el check-in a medias (estado %d)" % member.state)
	assert_eq(member.job_ref, reception.id)
	var rest: float = HotelFixture.run_until(state, func() -> bool: return guest.state != Guest.State.CHECKING_IN, 20.0)
	assert_true(rest > 0.0, "vuelve al mostrador y termina el check-in")
	assert_eq(guest.state, Guest.State.GOING_TO_ROOM)
	HotelFixture.run(state, 0.2)
	assert_eq(member.state, StaffMember.State.LEAVING, "al terminarlo, se va")


# --- Cambio de mostrador y tareas que desaparecen ---------------------------------------------

func test_receptionist_moves_to_the_reception_with_a_queue() -> void:
	var state := _hotel()
	var near: Room = HotelFixture.reception(state)
	var far: Room = _build_far_reception(state)
	state.rooms.set_room_type(near.id, &"") # al principio solo hay un mostrador: el lejano
	var member: StaffMember = _receptionist_at_work(state)
	assert_eq(member.job_ref, far.id)
	assert_eq(_agent_cell(state, member.agent_id), GuestRegistry.desk_staff_cell(far, state.grid))
	state.rooms.set_room_type(near.id, GuestRegistry.RECEPTION_TYPE)
	HotelFixture.run(state, 2.0)
	assert_eq(member.job_ref, far.id, "sin cola en ninguna, no se mueve")
	assert_eq(member.state, StaffMember.State.WORKING)
	var guest: Guest = state.guests.arrive(0)
	assert_eq(guest.reception_room_id, near.id, "el huésped va a la cercana")
	assert_eq(state.jobs.find(Job.Kind.DESK, near.id).priority, 0, "la prioridad se fija en el tick")
	HotelFixture.run(state, 0.1)
	assert_eq(state.jobs.find(Job.Kind.DESK, near.id).priority, 1, "la recepción con cola tiene prioridad")
	assert_eq(member.job_ref, near.id, "se cambia a la recepción con cola")
	assert_eq(member.state, StaffMember.State.GOING_TO_JOB)
	assert_eq(state.jobs.find(Job.Kind.DESK, far.id).reserved_by, 0, "suelta la otra")
	var elapsed: float = HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.GOING_TO_ROOM, 40.0)
	assert_true(elapsed > 0.0, "y atiende al huésped")
	assert_eq(_agent_cell(state, member.agent_id), GuestRegistry.desk_staff_cell(near, state.grid))


func test_demolishing_the_reception_frees_the_receptionist() -> void:
	var state := _hotel()
	var reception_id: int = HotelFixture.reception(state).id
	var member: StaffMember = _receptionist_at_work(state)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.CHECKING_IN, 30.0) > 0.0)
	state.build.demolish_room(HotelFixture.RECEPTION_RECT, 0)
	HotelFixture.run(state, 0.5)
	assert_eq(member.state, StaffMember.State.IDLE, "el recepcionista queda libre")
	assert_eq(member.job_kind, -1)
	assert_eq(member.job_ref, 0)
	assert_true(state.jobs.get_jobs(Job.Kind.DESK).is_empty(), "ya no hay mostrador")
	assert_false(state.staff.is_desk_staffed(reception_id))
	assert_true(state.staff.receptionist_at(reception_id) == null)
	assert_false(bool(state.guests.desk_staffed.call(reception_id)))
	var elapsed: float = HotelFixture.run_until(state, func() -> bool: return state.guests.get_guest(guest.id) == null, 80.0)
	assert_true(elapsed > 0.0, "el huésped no se queda para siempre en el check-in")
	assert_eq(state.guests.total_left_unhappy, 1, "se va enfadado")
	assert_eq(state.guests.total_checked_in, 0)


func test_not_required_means_check_in_without_staff() -> void:
	var state := HotelFixture.build(1)
	assert_true(state.guests.desk_staffed.is_null(), "sin personal exigido no hay gancho")
	var guest: Guest = state.guests.arrive(0)
	var elapsed: float = HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.GOING_TO_ROOM, 30.0)
	assert_true(elapsed > 0.0, "check-in sin recepcionista")
	assert_eq(state.staff.get_members().size(), 0)


# --- Hotel cerrado ---------------------------------------------------------------------------

## Con personal exigido y nadie en el mostrador, las llegadas automáticas se pierden: el hotel está
## «cerrado» (si no, esperarían 60 min y se irían con un 1). Llamar a `arrive` a mano sigue trayendo
## al huésped, que espera en la cola como siempre.
func test_nobody_arrives_while_the_desk_is_unstaffed() -> void:
	var state := _hotel()
	state.spawner.enabled = true
	HotelFixture.run(state, GuestSpawner.MAX_INTERVAL_MINUTES * 3.0)
	assert_eq(state.guests.total_arrived, 0, "sin recepcionista no llega nadie")
	assert_true(state.guests.arrive(0) != null, "a mano sí llega")

	var open := _hotel()
	open.spawner.enabled = true
	_receptionist_at_work(open)
	HotelFixture.run(open, GuestSpawner.MAX_INTERVAL_MINUTES * 3.0)
	assert_true(open.guests.total_arrived > 0, "con el mostrador atendido llegan (%d)" % open.guests.total_arrived)


func test_without_required_staff_the_desk_never_closes() -> void:
	var state: GameState = HotelFixture.build(1, 1, true)
	HotelFixture.run(state, GuestSpawner.MAX_INTERVAL_MINUTES * 3.0)
	assert_true(state.guests.total_arrived > 0, "sin personal exigido llegan igual")
