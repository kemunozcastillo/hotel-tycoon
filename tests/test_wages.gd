extends TestCase
## Pruebas de los sueldos y la contratación: devengo por hora programada, cobro al cambiar de día,
## cobro al despedir y coste de contratar. El reloj empieza a las 07:30 del lunes.

const RECEPTIONIST: StringName = &"receptionist"

## Cifras de data/staff_types.json (salen del archivo para que estas pruebas no dependan del
## equilibrio del juego).
var _staff_rules: StaffRules = StaffRules.load_default()
var HIRE: int = _staff_rules.get_type(RECEPTIONIST).hire_cost
var WAGE: int = _staff_rules.get_type(RECEPTIONIST).hourly_wage
var CLEANER_WAGE: int = _staff_rules.get_type(&"cleaner").hourly_wage


func _rules() -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	return rules


func _hotel(rules: EconomyRules = null) -> GameState:
	var state: GameState = HotelFixture.build(1, 1, false, rules if rules != null else _rules(), HotelFixture.staffed_rules())
	state.clock.total_minutes = 7.0 * 60.0 + 30.0
	state.staff.sync_clock()
	return state


## Avanza en pasos de 10 minutos de juego.
func _advance(state: GameState, minutes: int) -> void:
	for i in range(roundi(minutes / 10.0)):
		state.tick(10.0)


func _transactions(state: GameState, category: Ledger.Category) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for transaction: Dictionary in state.ledger.get_recent(Ledger.MAX_TRANSACTIONS):
		if transaction["category"] == category:
			result.append(transaction)
	result.reverse() # del más antiguo al más reciente
	return result


func test_hire_charges_the_hiring_cost() -> void:
	var state := _hotel()
	var before: int = state.ledger.balance
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_true(member != null)
	assert_eq(state.ledger.balance, before - HIRE)
	var hiring: Array[Dictionary] = _transactions(state, Ledger.Category.HIRING)
	assert_eq(hiring.size(), 1)
	if hiring.size() == 1:
		assert_eq(hiring[0]["amount"], -HIRE)
	assert_eq(state.ledger.get_day_total(1, Ledger.Category.HIRING), -HIRE)


func test_hire_fails_without_money() -> void:
	var state := _hotel()
	state.ledger.balance = 10
	var reasons: Array[String] = []
	state.staff.hire_failed.connect(func(reason: String) -> void: reasons.append(reason))
	assert_true(state.staff.hire(RECEPTIONIST) == null)
	assert_eq(reasons, ["Hacen falta %d €" % HIRE] as Array[String])
	assert_eq(state.ledger.balance, 10, "no se cobra nada")
	assert_eq(state.staff.get_members().size(), 0)
	state.ledger.balance = HIRE
	assert_true(state.staff.hire(RECEPTIONIST) != null, "con lo justo sí")
	assert_eq(state.ledger.balance, 0)


func test_hire_shortfall_says_how_much_money_is_missing() -> void:
	var state := _hotel()
	state.ledger.balance = 10
	assert_eq(state.staff.hire_shortfall(RECEPTIONIST), HIRE - 10)
	state.ledger.balance = -20
	assert_eq(state.staff.hire_shortfall(RECEPTIONIST), HIRE + 20, "con saldo negativo falta también lo que se debe")
	state.ledger.balance = HIRE
	assert_eq(state.staff.hire_shortfall(RECEPTIONIST), 0, "con lo justo no falta nada")
	assert_eq(state.staff.hire_shortfall(&"chef"), 0, "un tipo que no existe no es cosa de dinero")
	var free := _hotel(EconomyRules.without_costs())
	free.ledger.balance = 0
	assert_eq(free.staff.hire_shortfall(RECEPTIONIST), 0, "sin cobros contratar no cuesta")


func test_wages_are_paid_at_day_change_for_scheduled_hours() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	_advance(state, 16 * 60) # 23:30 del lunes
	assert_eq(state.clock.get_day(), 1)
	assert_eq(member.accrued_wages, 8 * WAGE, "8 h por el sueldo")
	assert_eq(_transactions(state, Ledger.Category.WAGES).size(), 0, "aún no se paga")
	_advance(state, 40) # 00:10 del martes
	var wages: Array[Dictionary] = _transactions(state, Ledger.Category.WAGES)
	assert_eq(wages.size(), 1, "un solo movimiento")
	if wages.size() == 1:
		assert_eq(wages[0]["amount"], -8 * WAGE)
		assert_eq(wages[0]["day"], 1, "archivado en el día que acaba")
		assert_eq(wages[0]["note"], "Sueldos del día 1")
	assert_eq(state.ledger.get_day_total(1, Ledger.Category.WAGES), -8 * WAGE)
	assert_eq(member.accrued_wages, 0, "se pone a 0")


func test_hours_are_paid_even_if_absent() -> void:
	var state := _hotel()
	state.entrances.remove(HotelFixture.ENTRANCE, 0)
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	_advance(state, 16 * 60 + 40)
	assert_eq(member.agent_id, 0, "nunca llegó")
	assert_eq(state.ledger.get_day_total(1, Ledger.Category.WAGES), -8 * WAGE)


func test_wages_of_several_members_are_one_movement() -> void:
	var state := _hotel()
	state.staff.hire(RECEPTIONIST)
	state.staff.hire(&"cleaner")
	_advance(state, 16 * 60 + 40)
	var wages: Array[Dictionary] = _transactions(state, Ledger.Category.WAGES)
	assert_eq(wages.size(), 1)
	assert_eq(state.ledger.get_day_total(1, Ledger.Category.WAGES), -8 * (WAGE + CLEANER_WAGE))


func test_firing_pays_the_accrued_wages_now() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	_advance(state, 3 * 60) # 10:30: horas 8, 9 y 10
	assert_eq(member.accrued_wages, 3 * WAGE)
	var before: int = state.ledger.balance
	assert_true(state.staff.fire(member.id))
	assert_eq(state.ledger.balance, before - 3 * WAGE)
	var wages: Array[Dictionary] = _transactions(state, Ledger.Category.WAGES)
	assert_eq(wages.size(), 1)
	if wages.size() == 1:
		assert_eq(wages[0]["amount"], -3 * WAGE)
		assert_eq(wages[0]["note"], "Sueldo de Ana (despido)")
	_advance(state, 14 * 60)
	assert_eq(_transactions(state, Ledger.Category.WAGES).size(), 1, "al cambiar de día no hay más")
	assert_eq(state.ledger.get_day_total(1, Ledger.Category.WAGES), -3 * WAGE)


func test_a_big_tick_accrues_every_hour_and_pays_each_day() -> void:
	var state := _hotel()
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	state.tick(3000.0) # de las 07:30 del lunes a las 09:30 del miércoles
	assert_eq(state.clock.get_day(), 3)
	assert_eq(state.clock.get_hour(), 9)
	var wages: Array[Dictionary] = _transactions(state, Ledger.Category.WAGES)
	assert_eq(wages.size(), 2, "un movimiento por cada día que acaba")
	assert_eq(state.ledger.get_day_total(1, Ledger.Category.WAGES), -8 * WAGE)
	assert_eq(state.ledger.get_day_total(2, Ledger.Category.WAGES), -8 * WAGE)
	assert_eq(state.ledger.get_day_total(3, Ledger.Category.WAGES), 0)
	if wages.size() == 2:
		assert_eq(wages[0]["note"], "Sueldos del día 1")
		assert_eq(wages[1]["note"], "Sueldos del día 2")
	assert_eq(member.accrued_wages, 2 * WAGE, "miércoles 08:00 y 09:00")


func test_without_charges_nothing_is_recorded() -> void:
	var state := _hotel(EconomyRules.without_costs())
	var before: int = state.ledger.balance
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_true(member != null, "contratar no falla aunque no haya saldo")
	_advance(state, 3 * 60)
	assert_eq(member.accrued_wages, 3 * WAGE, "se acumula igual")
	_advance(state, 14 * 60)
	assert_eq(member.accrued_wages, 0, "al cambiar de día se pone a 0")
	_advance(state, 3 * 60)
	assert_true(state.staff.fire(member.id))
	assert_eq(state.ledger.balance, before)
	assert_eq(_transactions(state, Ledger.Category.WAGES).size(), 0)
	assert_eq(_transactions(state, Ledger.Category.HIRING).size(), 0)
