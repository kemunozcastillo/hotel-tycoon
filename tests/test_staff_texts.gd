extends TestCase
## Pruebas de los textos del personal (estado, horas, próximo cambio y aviso de cobertura).

const RECEPTIONIST: StringName = &"receptionist"


func _hotel() -> GameState:
	var state: GameState = HotelFixture.build(1, 1, false, null, HotelFixture.staffed_rules())
	_set_clock(state, 0, 7, 30)
	return state


func _set_clock(state: GameState, day_index: int, hour: int, minute: int) -> void:
	state.clock.total_minutes = float(day_index * 24 * 60 + hour * 60 + minute)
	state.staff.sync_clock()


func _member(state: GameState) -> StaffMember:
	return state.staff.hire(RECEPTIONIST)


func test_off_duty_text_names_next_shift() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	assert_eq(StaffTexts.state_text(member, state.staff), "Fuera de turno (entra el Lun a las 08:00)")
	_set_clock(state, 4, 17, 0) # viernes tras el turno: el siguiente es el lunes
	assert_eq(StaffTexts.state_text(member, state.staff), "Fuera de turno (entra el Lun a las 08:00)")
	_set_clock(state, 0, 17, 0) # lunes tras el turno: el siguiente es el martes
	assert_eq(StaffTexts.state_text(member, state.staff), "Fuera de turno (entra el Mar a las 08:00)")


func test_one_text_per_working_state() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	member.state = StaffMember.State.ARRIVING
	assert_eq(StaffTexts.state_text(member, state.staff), "Llega al hotel")
	member.state = StaffMember.State.IDLE
	assert_eq(StaffTexts.state_text(member, state.staff), "Sin tarea")
	member.state = StaffMember.State.GOING_TO_JOB
	member.job_kind = Job.Kind.DESK
	assert_eq(StaffTexts.state_text(member, state.staff), "Va al mostrador")
	member.state = StaffMember.State.WORKING
	assert_eq(StaffTexts.state_text(member, state.staff), "Atendiendo el mostrador")
	member.state = StaffMember.State.LEAVING
	assert_eq(StaffTexts.state_text(member, state.staff), "Sale de turno")


func test_generic_texts_without_a_known_job() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	member.state = StaffMember.State.GOING_TO_JOB
	member.job_kind = -1
	assert_eq(StaffTexts.state_text(member, state.staff), "Va a su tarea")
	member.state = StaffMember.State.WORKING
	assert_eq(StaffTexts.state_text(member, state.staff), "Trabajando")
	member.state = StaffMember.State.CARRYING
	assert_eq(StaffTexts.state_text(member, state.staff), "Lleva piezas al almacén", "sin piezas contadas")


## `carrying` con `amount` piezas en una sola casilla (suelos nuevos).
func _carrying(amount: int) -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(Inventory.new().slot_count())
	counts[Inventory.stock_index(BuildItem.Kind.FLOOR, BuildItem.Condition.NEW)] = amount
	return counts


func test_hauling_texts_follow_the_trip() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(&"handyman")
	member.job_kind = Job.Kind.HAUL
	member.job_ref = PiecePiles.key(Vector2i(4, 12), 0)
	member.state = StaffMember.State.GOING_TO_JOB
	assert_eq(StaffTexts.state_text(member, state.staff), "Va a recoger un montón")
	member.state = StaffMember.State.WORKING
	assert_eq(StaffTexts.state_text(member, state.staff), "Recoge piezas", "en el montón, con la tarea")
	# Junta otro montón cercano con piezas del primero en la mano.
	member.carrying = _carrying(3)
	member.state = StaffMember.State.GOING_TO_JOB
	assert_eq(StaffTexts.state_text(member, state.staff), "Va a recoger otro montón (lleva 3 piezas)")
	member.state = StaffMember.State.WORKING
	assert_eq(StaffTexts.state_text(member, state.staff), "Recoge piezas")
	# Recogido: suelta la tarea y lleva las piezas.
	member.job_kind = -1
	member.job_ref = 0
	member.carrying = _carrying(8)
	member.state = StaffMember.State.CARRYING
	assert_eq(StaffTexts.state_text(member, state.staff), "Lleva 8 piezas al almacén")
	assert_true(StaffTexts.describe(member, state.staff, state.staff_rules).contains("Lleva 8 piezas al almacén"))
	member.carrying = _carrying(1)
	assert_eq(StaffTexts.state_text(member, state.staff), "Lleva 1 pieza al almacén")
	member.state = StaffMember.State.WORKING
	assert_eq(StaffTexts.state_text(member, state.staff), "Guarda piezas", "en el almacén, sin tarea y con piezas")
	member.carrying = PackedInt32Array()
	assert_eq(StaffTexts.state_text(member, state.staff), "Trabajando", "sin tarea ni piezas")


func test_cannot_arrive_without_entrance() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	state.entrances.remove(HotelFixture.ENTRANCE, 0)
	_set_clock(state, 0, 9, 0) # en turno, fuera del hotel y sin entrada
	member.state = StaffMember.State.OFF_DUTY
	assert_eq(StaffTexts.state_text(member, state.staff), "No puede llegar: no hay entrada")


func test_on_shift_with_entrance_is_arriving() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	_set_clock(state, 0, 9, 0) # en turno y con entrada, en el instante antes de aparecer
	member.state = StaffMember.State.OFF_DUTY
	assert_eq(StaffTexts.state_text(member, state.staff), "Llega al hotel")
	assert_true(StaffTexts.describe(member, state.staff, state.staff_rules).contains("Sale a las 16:00"))


func test_hours_text() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	assert_eq(StaffTexts.hours_text(member, state.staff_rules), "40 h/sem (máx. 48)")


func test_next_change_text() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	assert_eq(StaffTexts.next_change_text(member, state.clock), "Entra el Lun a las 08:00")
	_set_clock(state, 0, 9, 0)
	assert_eq(StaffTexts.next_change_text(member, state.clock), "Sale a las 16:00")
	member.schedule = StaffSchedule.new()
	assert_eq(StaffTexts.next_change_text(member, state.clock), "Sin horas asignadas")


func test_describe_includes_name_type_state_and_hours() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	_set_clock(state, 0, 9, 0)
	member.state = StaffMember.State.WORKING
	member.job_kind = Job.Kind.DESK
	var text: String = StaffTexts.describe(member, state.staff, state.staff_rules)
	assert_true(text.contains("Ana"), text)
	assert_true(text.contains("Recepcionista"), text)
	assert_true(text.contains("Atendiendo el mostrador"), text)
	assert_true(text.contains("40 h/sem (máx. 48)"), text)
	assert_true(text.contains("Sale a las 16:00"), text)


func test_hire_funds_hint() -> void:
	assert_eq(StaffTexts.hire_funds_hint(0, true), "", "si no falta dinero no dice nada")
	assert_eq(StaffTexts.hire_funds_hint(150, true),
			"No llega el dinero (faltan 150 €). Vende piezas del inventario o montones (I)")
	assert_eq(StaffTexts.hire_funds_hint(1500, false),
			"No llega el dinero (faltan 1.500 €). Espera a cobrar las estancias")


func test_piles_waiting_text_of_counts_handymen_on_duty() -> void:
	var state := _hotel()
	state.piles.add(Vector2i(4, 12), 0, BuildItem.Kind.FLOOR, BuildItem.Condition.NEW, 2)
	assert_eq(StaffTexts.piles_waiting_text_of(state, 0), "2 piezas esperando: no hay operario en turno")
	_set_clock(state, 0, 9, 0)
	state.staff.hire(&"handyman")
	assert_eq(StaffTexts.piles_waiting_text_of(state, 0), "2 piezas esperando al operario")
	state.piles.clear_all()
	assert_eq(StaffTexts.piles_waiting_text_of(state, 0), "")


func test_coverage_warning() -> void:
	var state := _hotel()
	_set_clock(state, 0, 9, 0)
	assert_eq(StaffTexts.coverage_warning(state), "Ahora no hay recepcionista en turno")
	assert_eq(StaffTexts.coverage_warning_of(state.staff), "Ahora no hay recepcionista en turno")
	var member: StaffMember = _member(state)
	assert_true(member != null)
	assert_eq(StaffTexts.coverage_warning(state), "")


func test_cleaning_texts_name_the_room_and_the_minutes_left() -> void:
	var state := _hotel()
	var member: StaffMember = _member(state)
	member.job_kind = Job.Kind.CLEAN
	member.job_ref = 7
	member.state = StaffMember.State.GOING_TO_JOB
	assert_eq(StaffTexts.state_text(member, state.staff), "Va a limpiar la habitación 7")
	member.state = StaffMember.State.WORKING
	member.work_minutes = 0.0
	assert_eq(StaffTexts.state_text(member, state.staff), "Limpiando la habitación 7 (20 min)")
	member.work_minutes = 7.5
	assert_eq(StaffTexts.state_text(member, state.staff), "Limpiando la habitación 7 (13 min)", "redondea hacia arriba")
	member.work_minutes = 19.9
	assert_eq(StaffTexts.state_text(member, state.staff), "Limpiando la habitación 7 (1 min)")
	member.work_minutes = 25.0
	assert_eq(StaffTexts.state_text(member, state.staff), "Limpiando la habitación 7 (0 min)", "nunca negativo")


func test_cleaning_uncovered_warning() -> void:
	var state := _hotel()
	assert_eq(StaffTexts.cleaning_warning(state, 0), "", "sin sucios no avisa")
	var room_id: int = HotelFixture.bedroom(state, 0).id
	state.guests.cleanliness.mark_dirty(room_id)
	assert_eq(StaffTexts.cleaning_warning(state, 0), "Sin limpieza en turno")
	state.staff.hire(&"cleaner")
	_set_clock(state, 0, 9, 0)
	state.tick(0.1)
	var cleaner: StaffMember = state.staff.get_members().back()
	assert_true(state.staff.count_on_duty(&"cleaner") > 0 or cleaner.state != StaffMember.State.OFF_DUTY)
	assert_eq(StaffTexts.cleaning_warning(state, 0), "", "con limpiadora en turno no avisa")
