extends TestCase
## Pruebas de la limpieza: cada dormitorio sucio pone una tarea `CLEAN` en el tablón, junto a su cama
## (`GuestRegistry.bed_use_cell`); la limpiadora va, trabaja `StaffRegistry.CLEAN_MINUTES` y lo deja
## limpio. Sin limpiadora sigue sucio, la tarea desaparece si deja de ser un dormitorio operativo y
## una limpieza empezada se termina aunque acabe el turno.
## El tablero es el hotel de prueba con personal y el reloj a las 09:00 del lunes (en turno).

const CLEANER: StringName = &"cleaner"
const RECEPTIONIST: StringName = &"receptionist"


func _hotel(bedrooms: int = 1) -> GameState:
	var state: GameState = HotelFixture.build(bedrooms, 1, false, null, HotelFixture.staffed_rules())
	_set_clock(state, 0, 9, 0)
	return state


## Pone el reloj a mano (día 0 = lunes de la primera semana) y sincroniza el devengo.
func _set_clock(state: GameState, day_index: int, hour: int, minute: int) -> void:
	state.clock.total_minutes = float(day_index * 24 * 60 + hour * 60 + minute)
	state.staff.sync_clock()


## Ensucia el primer dormitorio y devuelve su id.
func _dirty_bedroom(state: GameState, index: int = 0) -> int:
	var room_id: int = HotelFixture.bedroom(state, index).id
	state.guests.cleanliness.mark_dirty(room_id)
	return room_id


## Contrata a una limpiadora y espera a que empiece a limpiar.
func _cleaner_at_work(state: GameState) -> StaffMember:
	var member: StaffMember = state.staff.hire(CLEANER)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.WORKING, 40.0)
	assert_true(elapsed >= 0.0, "la limpiadora llega a la cama")
	return member


func _agent_cell(state: GameState, agent_id: int) -> Vector2i:
	var agent: Agent = state.agents.get_agent(agent_id)
	return agent.get_cell() if agent != null else Vector2i(-1, -1)


# --- Tareas y limpieza -------------------------------------------------------------------------

func test_cleaner_walks_to_the_bed_and_cleans_in_20_minutes() -> void:
	var state := _hotel()
	var room: Room = HotelFixture.bedroom(state, 0)
	var room_id: int = _dirty_bedroom(state)
	state.tick(0.1)
	var job: Job = state.jobs.find(Job.Kind.CLEAN, room_id)
	assert_true(job != null, "el dormitorio sucio pone una tarea de limpieza")
	if job == null:
		return
	assert_eq(job.cell, GuestRegistry.bed_use_cell(room, state.grid), "en la cama")
	assert_eq(StaffRegistry.CLEAN_MINUTES, 20.0)
	var member: StaffMember = _cleaner_at_work(state)
	assert_eq(member.job_kind, Job.Kind.CLEAN)
	assert_eq(member.job_ref, room_id)
	assert_eq(_agent_cell(state, member.agent_id), GuestRegistry.bed_use_cell(room, state.grid), "está en la cama")
	HotelFixture.run(state, 19.0)
	assert_true(state.guests.cleanliness.is_dirty(room_id), "a los 19 min sigue sucia")
	assert_eq(member.state, StaffMember.State.WORKING, "sigue limpiando")
	var rest: float = HotelFixture.run_until(state,
			func() -> bool: return not state.guests.cleanliness.is_dirty(room_id), 1.05)
	assert_true(rest > 0.85, "a los 20 min queda limpia (faltaban %.2f min)" % rest)
	assert_eq(member.state, StaffMember.State.IDLE, "vuelve a estar libre")
	assert_false(member.has_job())
	assert_true(state.jobs.find(Job.Kind.CLEAN, room_id) == null, "la tarea desaparece del tablón")
	HotelFixture.run(state, 5.0)
	assert_eq(member.state, StaffMember.State.IDLE, "sin más que limpiar, se queda libre")


func test_the_cleaner_picks_the_nearest_dirty_room_and_then_the_next() -> void:
	var state := _hotel(3)
	var far_id: int = _dirty_bedroom(state, 2)
	var near_id: int = _dirty_bedroom(state, 0)
	var member: StaffMember = _cleaner_at_work(state)
	assert_eq(member.job_ref, near_id, "la más cercana primero")
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return not state.guests.cleanliness.is_dirty(near_id), 25.0) >= 0.0)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return not state.guests.cleanliness.is_dirty(far_id), 40.0) >= 0.0,
			"después limpia la otra")
	assert_eq(state.guests.cleanliness.get_dirty_ids(), [] as Array[int])


func test_a_cleaned_room_is_assigned_to_the_waiting_guest() -> void:
	var state := _hotel()
	var room_id: int = _dirty_bedroom(state)
	var receptionist: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return receptionist.state == StaffMember.State.WORKING, 30.0) >= 0.0)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return guest.state == Guest.State.WAITING_ROOM, 30.0) >= 0.0,
			"tras el check-in espera habitación")
	assert_eq(guest.room_id, 0, "el único dormitorio está sucio")
	var cleaner: StaffMember = _cleaner_at_work(state)
	assert_eq(cleaner.job_ref, room_id)
	assert_eq(guest.state, Guest.State.WAITING_ROOM, "mientras se limpia sigue esperando")
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return guest.state != Guest.State.WAITING_ROOM, 25.0)
	assert_true(elapsed >= 0.0, "deja de esperar")
	assert_eq(guest.state, Guest.State.GOING_TO_ROOM, "va a su dormitorio")
	assert_eq(guest.room_id, room_id)
	assert_false(state.guests.cleanliness.is_dirty(room_id), "ya limpio")
	assert_false(guest.left_unhappy)


func test_without_a_cleaner_the_room_stays_dirty() -> void:
	var state := _hotel()
	var room_id: int = _dirty_bedroom(state)
	var receptionist: StaffMember = state.staff.hire(RECEPTIONIST)
	HotelFixture.run(state, 120.0)
	assert_true(state.guests.cleanliness.is_dirty(room_id), "nadie la limpia")
	var job: Job = state.jobs.find(Job.Kind.CLEAN, room_id)
	assert_true(job != null and job.reserved_by == 0, "la tarea sigue libre en el tablón")
	assert_eq(receptionist.job_kind, Job.Kind.DESK, "la recepcionista no limpia")


func test_a_dirty_room_that_loses_its_type_has_no_job_until_it_is_a_bedroom_again() -> void:
	var state := _hotel()
	var room_id: int = _dirty_bedroom(state)
	var member: StaffMember = _cleaner_at_work(state)
	HotelFixture.run(state, 5.0)
	state.rooms.set_room_type(room_id, &"")
	state.tick(0.1)
	assert_true(state.jobs.find(Job.Kind.CLEAN, room_id) == null, "sin tipo no hay tarea")
	assert_eq(member.state, StaffMember.State.IDLE, "la limpiadora la suelta")
	assert_false(member.has_job())
	HotelFixture.run(state, 30.0)
	assert_true(state.guests.cleanliness.is_dirty(room_id), "sigue sucia")
	state.rooms.set_room_type(room_id, GuestRegistry.BEDROOM_TYPE)
	state.tick(0.1)
	assert_true(state.jobs.find(Job.Kind.CLEAN, room_id) != null, "vuelve a ser dormitorio: vuelve la tarea")
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.WORKING, 10.0) >= 0.0)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return not state.guests.cleanliness.is_dirty(room_id), 25.0)
	assert_true(elapsed > 19.0, "empieza de cero: 20 min (%.1f)" % elapsed)


func test_a_dirty_room_that_stops_being_operational_has_no_job() -> void:
	var state := _hotel()
	var rect: Rect2i = HotelFixture.bedroom_rect(0)
	var room_id: int = _dirty_bedroom(state)
	state.tick(0.1)
	assert_true(state.jobs.find(Job.Kind.CLEAN, room_id) != null)
	var hole: Vector2i = rect.position + Vector2i(1, 1)
	state.build.remove_floor(hole, 0) # suelo incompleto: deja de estar operativo
	state.tick(0.1)
	assert_true(state.jobs.find(Job.Kind.CLEAN, room_id) == null, "no operativo: sin tarea")
	assert_true(state.guests.cleanliness.is_dirty(room_id), "sigue sucio")
	state.build.place_floor(hole, 0)
	state.tick(0.1)
	assert_true(state.jobs.find(Job.Kind.CLEAN, room_id) != null, "operativo otra vez: vuelve la tarea")
	state.build.demolish_room(rect, 0)
	state.tick(0.1)
	assert_true(state.jobs.find(Job.Kind.CLEAN, room_id) == null, "derribado: sin tarea")
	assert_false(state.guests.cleanliness.is_dirty(room_id))


# --- Turnos ------------------------------------------------------------------------------------

func test_the_cleaner_finishes_before_leaving_her_shift() -> void:
	var state := _hotel()
	_set_clock(state, 0, 15, 30)
	var room_id: int = _dirty_bedroom(state)
	var member: StaffMember = _cleaner_at_work(state)
	HotelFixture.run(state, 5.0)
	_set_clock(state, 0, 15, 59)
	HotelFixture.run(state, 1.5) # 16:00 y medio: el turno acabó a mitad de la limpieza
	assert_false(state.staff.is_on_shift(member))
	assert_eq(member.state, StaffMember.State.WORKING, "no se va a mitad de la limpieza")
	assert_true(state.guests.cleanliness.is_dirty(room_id))
	var rest: float = HotelFixture.run_until(state,
			func() -> bool: return not state.guests.cleanliness.is_dirty(room_id), 15.0)
	assert_true(rest > 13.0, "termina sus 20 min (faltaban %.1f)" % rest)
	assert_eq(member.state, StaffMember.State.LEAVING, "al terminarla, se va")
	assert_false(member.has_job())


func test_a_cleaner_on_her_way_leaves_when_her_shift_ends() -> void:
	var state := _hotel()
	_set_clock(state, 0, 15, 59)
	var room_id: int = _dirty_bedroom(state)
	var member: StaffMember = state.staff.hire(CLEANER)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.GOING_TO_JOB, 5.0) >= 0.0)
	HotelFixture.run(state, 1.5)
	assert_eq(member.state, StaffMember.State.LEAVING, "sin haber empezado, se va")
	assert_true(state.guests.cleanliness.is_dirty(room_id))
	var job: Job = state.jobs.find(Job.Kind.CLEAN, room_id)
	assert_true(job != null and job.reserved_by == 0, "la tarea queda libre")


func test_an_off_shift_cleaner_who_drops_a_job_does_not_take_another() -> void:
	var state := _hotel(2)
	var first_id: int = _dirty_bedroom(state, 0)
	_dirty_bedroom(state, 1)
	var member: StaffMember = _cleaner_at_work(state)
	assert_eq(member.job_ref, first_id)
	# Acaba el turno a mitad de la limpieza y la tarea desaparece (ya está limpio).
	_set_clock(state, 0, 17, 0)
	state.guests.cleanliness.mark_clean(first_id)
	state.tick(0.1)
	assert_false(member.state == StaffMember.State.GOING_TO_JOB, "fuera de turno no coge otra tarea")
	assert_false(member.has_job(), "sin tarea")
