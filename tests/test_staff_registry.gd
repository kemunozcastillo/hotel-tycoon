extends TestCase
## Pruebas de los empleados: contratar, despedir, entrar y salir de turno, sin entrada y horario.
## El tablero es el hotel de prueba con personal y el reloj a las 07:30 del lunes. Su recepción no
## tiene tipo, así que no hay tareas y el recepcionista se queda donde llega (las tareas se prueban
## en test_reception_staffing.gd).

const RECEPTIONIST: StringName = &"receptionist"
## Una celda del vestíbulo, lejos de la entrada (1,7).
const LOBBY_CELL: Vector2i = Vector2i(10, 7)


func _hotel(with_reception: bool = false) -> GameState:
	var state: GameState = HotelFixture.build(1, 1, false, null, HotelFixture.staffed_rules())
	if not with_reception:
		state.rooms.set_room_type(HotelFixture.reception(state).id, &"")
	_set_clock(state, 0, 7, 30)
	return state


## Pone el reloj a mano (día 0 = lunes de la primera semana) y sincroniza el devengo.
func _set_clock(state: GameState, day_index: int, hour: int, minute: int) -> void:
	state.clock.total_minutes = float(day_index * 24 * 60 + hour * 60 + minute)
	state.staff.sync_clock()


## Avanza en pasos de 1 minuto de juego (los agentes recorren 2 celdas por paso).
func _advance(state: GameState, minutes: int) -> void:
	for i in range(minutes):
		state.tick(1.0)


func _agent_of(state: GameState, member: StaffMember) -> Agent:
	return state.agents.get_agent(member.agent_id)


func test_hire_off_shift_stays_out_until_eight() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_true(member != null, "se contrata")
	assert_eq(member.name, "Ana", "nombre de la lista")
	assert_eq(member.type_id, RECEPTIONIST)
	assert_eq(member.state, StaffMember.State.OFF_DUTY)
	assert_eq(member.agent_id, 0, "a las 07:30 no tiene agente")
	assert_eq(member.job_kind, -1)
	assert_eq(member.job_ref, 0)
	assert_false(state.staff.is_on_shift(member))
	_advance(state, 29)
	assert_eq(member.agent_id, 0, "a las 07:59 sigue fuera")
	assert_eq(state.agents.get_agents().size(), 0)
	_advance(state, 2)
	assert_true(state.staff.is_on_shift(member), "a las 08:01 está en turno")
	var agent: Agent = _agent_of(state, member)
	assert_true(agent != null, "a las 08:00 aparece")
	if agent == null:
		return
	assert_eq(agent.get_cell(), HotelFixture.ENTRANCE, "en la entrada")
	assert_false(agent.wanders, "no pasea")
	assert_eq(member.entrance_cell, HotelFixture.ENTRANCE)
	assert_true(state.staff.get_member_by_agent(agent.id) == member)
	assert_true(member.state == StaffMember.State.ARRIVING or member.state == StaffMember.State.IDLE)
	assert_eq(state.staff.count_on_duty(RECEPTIONIST), 1)
	assert_eq(state.staff.count_on_duty(&"cleaner"), 0)
	_advance(state, 20)
	assert_eq(member.state, StaffMember.State.IDLE, "sin tareas se queda quieto")
	assert_eq(agent.get_cell(), HotelFixture.ENTRANCE, "no pasea")


func test_without_a_valid_entrance_nobody_arrives() -> void:
	var state := _hotel()
	state.entrances.remove(HotelFixture.ENTRANCE, 0)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	_advance(state, 40)
	assert_true(state.staff.is_on_shift(member))
	assert_eq(member.state, StaffMember.State.OFF_DUTY, "sin entrada sigue fuera")
	assert_eq(member.agent_id, 0)
	assert_eq(state.agents.get_agents().size(), 0)
	assert_eq(state.staff.count_on_duty(RECEPTIONIST), 0)
	state.entrances.add(HotelFixture.ENTRANCE, 0)
	_advance(state, 1)
	assert_true(member.agent_id != 0, "en cuanto hay entrada, llega")


func test_hire_in_shift_arrives_at_once() -> void:
	var state := _hotel()
	_set_clock(state, 0, 9, 0)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_eq(member.state, StaffMember.State.ARRIVING, "aparece enseguida")
	assert_true(_agent_of(state, member) != null)


func test_at_sixteen_they_walk_out_and_disappear() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	var changes: Array[int] = [0]
	state.staff.staff_state_changed.connect(func(_m: StaffMember) -> void: changes[0] += 1)
	_advance(state, 31)
	var agent_id: int = member.agent_id
	assert_true(agent_id != 0)
	state.agents.set_destination(agent_id, LOBBY_CELL)
	_advance(state, 10)
	assert_eq(state.agents.get_agent(agent_id).get_cell(), LOBBY_CELL, "se aleja de la entrada")
	_set_clock(state, 0, 15, 59)
	_advance(state, 2)
	assert_eq(member.state, StaffMember.State.LEAVING, "a las 16:00 se va")
	assert_true(member.has_target)
	assert_eq(member.target_cell, HotelFixture.ENTRANCE)
	assert_true(state.agents.get_agent(agent_id) != null, "sale andando")
	assert_true(state.staff.is_staff_agent(agent_id))
	assert_eq(state.staff.count_on_duty(RECEPTIONIST), 0, "quien se va ya no cuenta")
	var elapsed: float = HotelFixture.run_until(state, func() -> bool: return member.state == StaffMember.State.OFF_DUTY, 30.0)
	assert_true(elapsed > 0.0, "tarda en llegar a la entrada")
	assert_eq(member.state, StaffMember.State.OFF_DUTY)
	assert_eq(member.agent_id, 0)
	assert_true(state.agents.get_agent(agent_id) == null, "su agente desaparece")
	assert_false(state.staff.is_staff_agent(agent_id))
	assert_true(state.staff.get_member(member.id) == member, "sigue contratado")
	assert_true(changes[0] >= 4, "ARRIVING, IDLE, LEAVING, OFF_DUTY emiten señal")


func test_a_leaving_member_whose_shift_starts_again_stays() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	_advance(state, 31)
	var agent_id: int = member.agent_id
	state.agents.set_destination(agent_id, LOBBY_CELL)
	_advance(state, 10)
	_set_clock(state, 0, 15, 59)
	_advance(state, 2)
	assert_eq(member.state, StaffMember.State.LEAVING)
	_set_clock(state, 0, 15, 0) # vuelve a ser su hora antes de llegar a la salida
	_advance(state, 1)
	assert_true(member.state == StaffMember.State.ARRIVING or member.state == StaffMember.State.IDLE, "se queda")
	assert_eq(member.agent_id, agent_id, "con el mismo agente")
	assert_false(member.has_target)
	_advance(state, 5)
	assert_eq(member.state, StaffMember.State.IDLE)
	assert_true(state.agents.get_agent(agent_id) != null)


func test_a_shift_across_midnight_does_not_leave_at_midnight() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_true(state.staff.set_hours(member.id, 0, 8, 16, false))
	assert_true(state.staff.set_hours(member.id, 0, 22, 24, true))
	assert_true(state.staff.set_hours(member.id, 1, 8, 16, false))
	assert_true(state.staff.set_hours(member.id, 1, 0, 6, true))
	_set_clock(state, 0, 21, 50)
	_advance(state, 11)
	var agent_id: int = member.agent_id
	assert_true(agent_id != 0, "a las 22:00 del lunes llega")
	_advance(state, 150) # 00:31 del martes
	assert_eq(state.clock.get_weekday(), 1)
	assert_eq(member.agent_id, agent_id, "a medianoche no se va ni vuelve a entrar: el mismo agente")
	assert_eq(member.state, StaffMember.State.IDLE)
	_advance(state, 360) # 06:31 del martes
	assert_eq(member.state, StaffMember.State.OFF_DUTY, "a las 06:00 acaba")
	assert_eq(member.agent_id, 0)


func test_schedule_over_the_limits_is_rejected() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	var before: PackedInt32Array = member.schedule.days.duplicate()
	var rejected: Array = []
	state.staff.schedule_rejected.connect(func(staff_id: int, reason: String) -> void: rejected.append([staff_id, reason]))
	assert_false(state.staff.set_hours(member.id, 0, 0, 11, true), "11 h en un día")
	assert_eq(rejected.size(), 1)
	if rejected.size() == 1:
		assert_eq(rejected[0][0], member.id)
		assert_eq(rejected[0][1], "El lunes pasaría de 10 h")
	assert_eq(member.schedule.days, before, "no cambia nada")
	# 40 h más 9 h el sábado pasan de 48 h a la semana.
	assert_false(state.staff.set_hours(member.id, 5, 8, 17, true))
	assert_eq(member.schedule.days, before)
	if rejected.size() == 2:
		assert_eq(rejected[1][1], "La semana pasaría de 48 h")
	# Copiar un día vacío a todos es válido.
	assert_true(state.staff.copy_day_to_all(member.id, 6))
	assert_eq(member.schedule.hours_per_week(), 0)
	# Lo válido se aplica.
	assert_true(state.staff.set_hours(member.id, 2, 6, 14, true))
	assert_eq(member.schedule.hours_on(2), 8)
	assert_true(state.staff.copy_day_to_all(member.id, 2) == false, "7 x 8 h pasa de 48 h")
	assert_eq(member.schedule.hours_per_week(), 8)
	assert_eq(rejected.size(), 3)
	assert_false(state.staff.set_hours(999, 0, 8, 9, true), "empleado que no existe")


func test_fire_removes_the_member_and_its_agent_walks_out() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	var fired: Array[StaffMember] = []
	state.staff.staff_fired.connect(func(m: StaffMember) -> void: fired.append(m))
	_advance(state, 31)
	var agent_id: int = member.agent_id
	state.agents.set_destination(agent_id, LOBBY_CELL)
	_advance(state, 10)
	assert_true(state.staff.fire(member.id))
	assert_eq(fired.size(), 1)
	assert_true(state.staff.get_member(member.id) == null, "ya no es empleado")
	assert_eq(state.staff.get_members().size(), 0)
	assert_true(state.staff.get_member_by_agent(agent_id) == null)
	assert_eq(state.staff.count_on_duty(RECEPTIONIST), 0)
	var agent: Agent = state.agents.get_agent(agent_id)
	assert_true(agent != null, "su agente sale andando")
	assert_true(state.staff.is_staff_agent(agent_id), "sigue siendo personal mientras sale")
	assert_false(state.staff.fire(member.id), "no se despide dos veces")
	var elapsed: float = HotelFixture.run_until(state, func() -> bool: return state.agents.get_agents().is_empty(), 30.0)
	assert_true(elapsed > 0.0, "tarda en salir")
	assert_false(state.staff.is_staff_agent(agent_id))


func test_fire_off_duty_has_no_agent_to_walk() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_true(state.staff.fire(member.id))
	assert_eq(state.agents.get_agents().size(), 0)
	_advance(state, 40)
	assert_eq(state.agents.get_agents().size(), 0, "el despedido no vuelve")


func test_staff_agents_are_not_guests() -> void:
	var state := _hotel(true) # con recepción, para que pueda llegar un huésped
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	_advance(state, 31)
	var agent_id: int = member.agent_id
	assert_true(state.staff.is_staff_agent(agent_id))
	assert_true(state.guests.get_guest_by_agent(agent_id) == null)
	assert_eq(state.guests.get_guest_count(), 0)
	var guest: Guest = state.guests.arrive(0)
	assert_true(guest != null, "llega un huésped")
	if guest != null:
		assert_false(state.staff.is_staff_agent(guest.agent_id))
		assert_true(state.staff.get_member_by_agent(guest.agent_id) == null)
	assert_false(state.staff.is_staff_agent(0))


func test_removing_the_agent_from_outside_sends_it_off_duty() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	_advance(state, 31)
	var agent_id: int = member.agent_id
	state.agents.remove(agent_id)
	assert_eq(member.state, StaffMember.State.OFF_DUTY)
	assert_eq(member.agent_id, 0)
	assert_false(state.staff.is_staff_agent(agent_id))
	_advance(state, 1)
	assert_true(member.agent_id != 0 and member.agent_id != agent_id, "en turno, vuelve a llegar con otro agente")


func test_members_are_sorted_by_id_and_hire_unknown_type_fails() -> void:
	var state := _hotel()
	var failures: Array[String] = []
	state.staff.hire_failed.connect(func(reason: String) -> void: failures.append(reason))
	var hired: Array[StaffMember] = []
	state.staff.staff_hired.connect(func(m: StaffMember) -> void: hired.append(m))
	var a: StaffMember = state.staff.hire(&"cleaner")
	var b: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_eq(hired.size(), 2)
	assert_eq(b.name, "Luis")
	var ids: Array[int] = []
	for m: StaffMember in state.staff.get_members():
		ids.append(m.id)
	assert_eq(ids, [a.id, b.id] as Array[int])
	assert_true(state.staff.hire(&"astronaut") == null)
	assert_eq(failures.size(), 1)
