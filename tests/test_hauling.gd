extends TestCase
## Pruebas del operario: cada montón pone una tarea `HAUL` en el tablón; el operario la reserva solo
## si alcanza un almacén operativo y queda sitio de verdad en el inventario, recoge hasta
## `StaffRegistry.CARRY_CAPACITY` piezas en `StaffRegistry.PICKUP_MINUTES`, las lleva a la celda de
## almacén más cercana y allí las mete en el inventario (lo que no cabe se queda en un montón). Los
## montones también se pueden vender (`Economy.sell_piles`).
## El tablero es el hotel de prueba (sin dormitorios) con personal exigido, almacén limitado, un
## almacén de 2x2 (48 piezas) y el reloj a las 09:00 del lunes (en turno).

const HANDYMAN: StringName = &"handyman"
const FLOOR := BuildItem.Kind.FLOOR
const WALL := BuildItem.Kind.WALL
const DOOR := BuildItem.Kind.DOOR
const NEW := BuildItem.Condition.NEW
const USED := BuildItem.Condition.USED
const STORAGE_RECT := Rect2i(Vector2i(20, 5), Vector2i(2, 2)) # 4 celdas x 12 = 48 piezas
const PILE_CELL := Vector2i(14, 12)


func _rules() -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	rules.limited_storage = true
	return rules


func _hotel(with_storage: bool = true) -> GameState:
	var state: GameState = HotelFixture.build(0, 1, false, _rules(), HotelFixture.staffed_rules())
	_set_clock(state, 0, 9, 0)
	if with_storage:
		_build_storage(state)
	return state


func _build_storage(state: GameState) -> Room:
	return _build_storage_at(state, STORAGE_RECT)


func _build_storage_at(state: GameState, rect: Rect2i) -> Room:
	state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(rect.position, Edge.Side.NORTH), 0)
	var room: Room = state.rooms.get_room_at(rect.position, 0)
	state.rooms.set_room_type(room.id, &"storage")
	return room


## Pone el reloj a mano (día 0 = lunes de la primera semana) y sincroniza el devengo.
func _set_clock(state: GameState, day_index: int, hour: int, minute: int) -> void:
	state.clock.total_minutes = float(day_index * 24 * 60 + hour * 60 + minute)
	state.staff.sync_clock()


func _slot(kind: BuildItem.Kind, condition: BuildItem.Condition) -> int:
	return Inventory.stock_index(kind, condition)


func _sum(counts: PackedInt32Array) -> int:
	var total: int = 0
	for amount: int in counts:
		total += amount
	return total


func _agent_cell(state: GameState, agent_id: int) -> Vector2i:
	var agent: Agent = state.agents.get_agent(agent_id)
	return agent.get_cell() if agent != null else Vector2i(-1, -1)


## Cuenta cuántas veces el empleado pasa a CARRYING (un viaje cada vez). No captura el estado.
func _count_trips(state: GameState, member_id: int) -> Array[int]:
	var trips: Array[int] = [0]
	state.staff.staff_state_changed.connect(func(member: StaffMember) -> void:
		if member.id == member_id and member.state == StaffMember.State.CARRYING:
			trips[0] += 1)
	return trips


## Contrata a un operario y espera a que lleve piezas en la mano.
func _carrier(state: GameState) -> StaffMember:
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.CARRYING, 40.0)
	assert_true(elapsed >= 0.0, "el operario recoge el montón")
	return member


# --- Tareas ------------------------------------------------------------------------------------

func test_haul_jobs_follow_the_piles() -> void:
	var state := _hotel()
	state.piles.add(Vector2i(4, 12), 0, FLOOR, NEW, 2)
	state.piles.add(PILE_CELL, 0, WALL, USED, 1)
	state.tick(0.1)
	var jobs: Array[Job] = state.jobs.get_jobs(Job.Kind.HAUL)
	assert_eq(jobs.size(), 2, "una tarea por montón")
	var first: Job = state.jobs.find(Job.Kind.HAUL, PiecePiles.key(PILE_CELL, 0))
	assert_true(first != null, "con la clave del montón como referencia")
	if first != null:
		assert_eq(first.cell, PILE_CELL, "en la celda del montón")
		assert_eq(first.priority, 0, "solo cuenta la distancia")
	state.piles.take(PILE_CELL, 0, 5)
	state.tick(0.1)
	assert_true(state.jobs.find(Job.Kind.HAUL, PiecePiles.key(PILE_CELL, 0)) == null,
			"un montón vacío no tiene tarea")
	assert_eq(state.jobs.get_jobs(Job.Kind.HAUL).size(), 1)


func test_handyman_carries_a_pile_to_the_storage() -> void:
	var state := _hotel()
	assert_eq(StaffRegistry.CARRY_CAPACITY, 10)
	assert_eq(StaffRegistry.PICKUP_MINUTES, 1.0)
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 5)
	state.piles.add(PILE_CELL, 0, WALL, USED, 3)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.inventory.total_items() == 8, 60.0)
	assert_true(elapsed >= 0.0, "las piezas llegan al almacén")
	assert_eq(state.piles.total_items(), 0, "el montón queda vacío")
	assert_eq(state.inventory.count(FLOOR, NEW), 5)
	assert_eq(state.inventory.count(WALL, USED), 3, "las usadas siguen siendo usadas")
	assert_eq(state.inventory.count(WALL, NEW), 0)
	assert_eq(state.staff.carried_items(), 0)
	assert_true(STORAGE_RECT.has_point(_agent_cell(state, member.agent_id)), "las dejó en el almacén")
	state.tick(0.1)
	assert_eq(member.state, StaffMember.State.IDLE, "vuelve a estar libre")
	assert_false(member.has_job())
	assert_eq(state.jobs.get_jobs(Job.Kind.HAUL).size(), 0, "sin montones no hay tareas")
	HotelFixture.run(state, 10.0)
	assert_eq(member.state, StaffMember.State.IDLE, "sin más que llevar, se queda libre")
	assert_eq(state.inventory.total_items(), 8)


func test_big_piles_take_several_trips() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 25)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var trips: Array[int] = _count_trips(state, member.id)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.inventory.total_items() == 25, 150.0)
	assert_true(elapsed >= 0.0, "todo llega al almacén")
	assert_eq(trips[0], 3, "25 piezas son 3 viajes")
	assert_eq(state.piles.total_items(), 0)
	HotelFixture.run(state, 10.0)
	assert_eq(trips[0], 3, "y no hay más viajes")


## Piezas en montones, en manos de operarios y en el inventario: no se crean ni se pierden.
func _all_pieces(state: GameState) -> int:
	return state.piles.total_items() + state.staff.carried_items() + state.inventory.total_items()


func test_handyman_gathers_nearby_piles_in_one_trip() -> void:
	var state := _hotel()
	assert_eq(StaffRegistry.GATHER_RADIUS, 6.0)
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 3)
	state.piles.add(PILE_CELL + Vector2i(1, 0), 0, WALL, USED, 2)
	state.piles.add(PILE_CELL + Vector2i(2, 1), 0, DOOR, NEW, 4)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var trips: Array[int] = _count_trips(state, member.id)
	var lost: Array[int] = [0]
	var elapsed: float = HotelFixture.run_until(state, func() -> bool:
			if _all_pieces(state) != 9:
				lost[0] += 1
			return state.inventory.total_items() == 9, 80.0)
	assert_true(elapsed >= 0.0, "todo llega al almacén")
	assert_eq(lost[0], 0, "en ningún momento se crea ni se pierde una pieza")
	assert_eq(trips[0], 1, "los tres montones cercanos van en un solo viaje")
	assert_eq(state.inventory.count(FLOOR, NEW), 3)
	assert_eq(state.inventory.count(WALL, USED), 2, "las usadas siguen siendo usadas")
	assert_eq(state.inventory.count(DOOR, NEW), 4)
	assert_eq(state.piles.total_items(), 0)
	HotelFixture.run(state, 5.0)
	assert_eq(member.state, StaffMember.State.IDLE)
	assert_eq(trips[0], 1)


func test_gathering_stops_at_the_carry_capacity() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 6)
	state.piles.add(PILE_CELL + Vector2i(2, 0), 0, FLOOR, USED, 6)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var trips: Array[int] = _count_trips(state, member.id)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.CARRYING, 60.0)
	assert_true(elapsed >= 0.0, "lleva piezas al almacén")
	assert_eq(member.carried_items(), StaffRegistry.CARRY_CAPACITY, "junta hasta llenar la mano")
	assert_eq(state.piles.count_at(PILE_CELL + Vector2i(2, 0), 0), 2, "y deja lo que no cabe")
	elapsed = HotelFixture.run_until(state, func() -> bool: return state.inventory.total_items() == 12, 80.0)
	assert_true(elapsed >= 0.0, "todo llega al almacén")
	assert_eq(trips[0], 2, "12 piezas son 2 viajes")
	assert_eq(state.inventory.count(FLOOR, USED), 6)


func test_far_piles_are_not_gathered() -> void:
	var state := _hotel()
	var near := Vector2i(4, 12) # el más cercano a la entrada: lo recoge primero
	state.piles.add(near, 0, FLOOR, NEW, 2)
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 2) # a 10 casillas: fuera del radio
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var trips: Array[int] = _count_trips(state, member.id)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.CARRYING, 60.0) >= 0.0)
	assert_eq(member.carried_items(), 2, "solo el montón cercano")
	assert_eq(state.piles.count_at(PILE_CELL, 0), 2)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.inventory.total_items() == 4, 120.0)
	assert_true(elapsed >= 0.0, "el lejano va en otro viaje")
	assert_eq(trips[0], 2)


func test_gathering_only_fills_the_free_room_in_the_storage() -> void:
	var state := _hotel()
	state.inventory.add(WALL, USED, 43) # quedan 5 huecos
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 3)
	state.piles.add(PILE_CELL + Vector2i(1, 0), 0, FLOOR, NEW, 4)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var trips: Array[int] = _count_trips(state, member.id)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.CARRYING, 60.0) >= 0.0)
	assert_eq(member.carried_items(), 5, "junta solo lo que cabe en el almacén")
	assert_eq(state.piles.count_at(PILE_CELL + Vector2i(1, 0), 0), 2)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.inventory.total_items() == 48 and state.staff.carried_items() == 0, 60.0)
	assert_true(elapsed >= 0.0, "llena el almacén")
	assert_eq(state.piles.total_items(), 2, "sin dejar un montón en el almacén")
	HotelFixture.run(state, 30.0)
	assert_eq(trips[0], 1, "con el almacén lleno no hay más viajes")
	assert_eq(_all_pieces(state), 50)


func test_a_carrier_whose_shift_ends_while_gathering_delivers_what_he_has() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 3)
	state.piles.add(PILE_CELL + Vector2i(2, 0), 0, WALL, NEW, 3)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var elapsed: float = HotelFixture.run_until(state, func() -> bool:
			return member.state == StaffMember.State.GOING_TO_JOB and member.carried_items() > 0, 60.0)
	assert_true(elapsed >= 0.0, "va a por el segundo montón con piezas en la mano")
	assert_eq(member.carried_items(), 3)
	_set_clock(state, 0, 16, 0)
	state.tick(0.1)
	assert_eq(member.state, StaffMember.State.CARRYING, "acabado el turno, va directo al almacén")
	assert_false(member.has_job(), "y suelta el montón que iba a recoger")
	elapsed = HotelFixture.run_until(state, func() -> bool: return member.state == StaffMember.State.LEAVING, 30.0)
	assert_true(elapsed >= 0.0, "entrega y se va")
	assert_eq(state.inventory.total_items(), 3)
	assert_eq(state.piles.count_at(PILE_CELL + Vector2i(2, 0), 0), 3, "el otro montón sigue ahí")


func test_no_storage_means_no_haul() -> void:
	var state := _hotel(false)
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 4)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	HotelFixture.run(state, 30.0)
	assert_eq(member.state, StaffMember.State.IDLE, "sin almacén no reserva el montón")
	assert_false(member.has_job())
	var job: Job = state.jobs.find(Job.Kind.HAUL, PiecePiles.key(PILE_CELL, 0))
	assert_true(job != null and job.reserved_by == 0, "la tarea sigue libre en el tablón")
	assert_eq(state.piles.count_at(PILE_CELL, 0), 4)
	# Con un almacén lleno tampoco: no hay sitio de verdad en el inventario.
	_build_storage(state)
	state.inventory.add(FLOOR, USED, 48)
	HotelFixture.run(state, 30.0)
	assert_false(member.has_job(), "con el almacén lleno no reserva")
	assert_eq(state.piles.count_at(PILE_CELL, 0), 4)
	# Al hacer sitio, va a por él.
	state.economy.sell_stock(FLOOR, USED, 10)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.piles.total_items() == 0 and state.staff.carried_items() == 0, 60.0)
	assert_true(elapsed >= 0.0, "con sitio, lo lleva")
	assert_eq(state.inventory.total_items(), 42)


func test_unreachable_piles_do_not_trap_the_handyman() -> void:
	var state := _hotel()
	# Una habitación sin puerta: su montón no se alcanza.
	var closed := Rect2i(Vector2i(25, 10), Vector2i(2, 2))
	state.build.build_room(closed, 0)
	state.piles.add(closed.position, 0, FLOOR, NEW, 3)
	state.piles.add(PILE_CELL, 0, DOOR, NEW, 2)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.inventory.total_items() == 2, 60.0)
	assert_true(elapsed >= 0.0, "lleva el montón al que llega")
	HotelFixture.run(state, 20.0)
	assert_eq(member.state, StaffMember.State.IDLE, "el otro no lo atrapa")
	assert_false(member.has_job())
	assert_eq(state.piles.count_at(closed.position, 0), 3, "el inalcanzable sigue ahí")


func test_storage_demolished_while_carrying_drops_a_pile() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 4)
	state.piles.add(PILE_CELL, 0, DOOR, USED, 2)
	var member: StaffMember = _carrier(state)
	assert_eq(state.staff.carried_items(), 6)
	HotelFixture.run(state, 1.0)
	state.build.demolish_room(STORAGE_RECT, 0)
	state.tick(0.1)
	var cell: Vector2i = _agent_cell(state, member.agent_id)
	assert_eq(member.state, StaffMember.State.IDLE, "sin almacén vuelve a estar libre")
	assert_eq(state.staff.carried_items(), 0, "ya no lleva nada")
	assert_eq(state.piles.count_at(cell, 0), 6, "lo deja en un montón donde está")
	assert_eq(state.piles.contents(cell, 0)[_slot(DOOR, USED)], 2, "con su estado")
	assert_eq(state.inventory.total_items(), 0)
	HotelFixture.run(state, 20.0)
	assert_false(member.has_job(), "sin almacén no vuelve a reservarlo")
	assert_eq(state.piles.count_at(cell, 0), 6)


func test_full_storage_on_arrival_leaves_the_rest_in_a_pile() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 8)
	var member: StaffMember = _carrier(state)
	var trips: Array[int] = _count_trips(state, member.id)
	state.inventory.add(WALL, USED, 45) # otro lo llenó mientras tanto: solo caben 3
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.staff.carried_items() == 0, 30.0)
	assert_true(elapsed >= 0.0, "entrega lo que lleva")
	var cell: Vector2i = _agent_cell(state, member.agent_id)
	assert_true(STORAGE_RECT.has_point(cell), "en el almacén")
	assert_eq(state.inventory.total_items(), 48, "mete lo que cabe")
	assert_eq(state.inventory.count(FLOOR, NEW), 3)
	assert_eq(state.piles.count_at(cell, 0), 5, "y deja el resto en un montón allí")
	HotelFixture.run(state, 60.0)
	assert_eq(trips[0], 0, "no vuelve a cargar con un montón que no cabe")
	assert_eq(member.state, StaffMember.State.IDLE)
	assert_eq(state.piles.count_at(cell, 0), 5)


func test_a_leftover_pile_in_the_storage_is_stored_once_there_is_room() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 8)
	var member: StaffMember = _carrier(state)
	state.inventory.add(WALL, USED, 45) # solo caben 3: deja 5 en un montón en el almacén
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return state.staff.carried_items() == 0, 30.0) >= 0.0)
	var cell: Vector2i = _agent_cell(state, member.agent_id)
	assert_eq(state.piles.count_at(cell, 0), 5, "el resto queda en la celda del almacén")
	# Se hace sitio: el operario recoge lo que sobró y lo mete en el inventario.
	state.economy.sell_stock(WALL, USED, 10)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.piles.total_items() == 0 and state.staff.carried_items() == 0, 30.0)
	assert_true(elapsed >= 0.0, "con sitio, guarda el montón que quedó en el almacén")
	assert_eq(state.inventory.count(FLOOR, NEW), 8, "todas las piezas acaban en el inventario")
	assert_eq(state.inventory.total_items(), 43)
	assert_eq(state.inventory.occupied_items(), 43, "sin nada en camino")
	HotelFixture.run(state, 5.0)
	assert_eq(member.state, StaffMember.State.IDLE)


func test_a_pile_on_a_cell_without_floor_is_not_reserved_again_and_again() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 4)
	var member: StaffMember = _carrier(state)
	# Lo pilla dejándolas en el almacén: se derriba con él dentro (el mapa no tiene terreno, así que
	# su celda deja de poder pisarse) y deja el montón allí mismo.
	var delivering: float = HotelFixture.run_until(state, func() -> bool:
			return member.state == StaffMember.State.WORKING and not member.has_job(), 30.0)
	assert_true(delivering >= 0.0, "llega al almacén")
	var cell: Vector2i = _agent_cell(state, member.agent_id)
	state.build.demolish_room(STORAGE_RECT, 0)
	state.tick(0.1)
	assert_false(state.grid.is_walkable(cell, 0), "su celda ya no se pisa")
	assert_eq(state.piles.count_at(cell, 0), 4, "deja el montón donde está")
	# Otro almacén alcanzable: el montón bajo sus pies no se puede pisar, así que no lo reserva
	# (antes lo reservaba y lo soltaba en cada tick, sin poder ir a una celda no pisable).
	_build_storage_at(state, Rect2i(Vector2i(24, 5), Vector2i(2, 2)))
	var changes: Array[int] = [0]
	state.jobs.jobs_changed.connect(func() -> void: changes[0] += 1)
	HotelFixture.run(state, 10.0)
	assert_true(changes[0] <= 2, "el tablón no cambia en cada tick (%d cambios)" % changes[0])
	assert_false(member.has_job(), "no reserva el montón")
	assert_eq(member.state, StaffMember.State.IDLE)
	assert_eq(state.piles.count_at(cell, 0), 4)
	# Con suelo otra vez, sí lo lleva.
	state.build.place_floor(cell, 0)
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return state.inventory.total_items() == 4, 60.0)
	assert_true(elapsed >= 0.0, "con suelo, lo lleva al almacén nuevo")
	assert_eq(state.piles.total_items(), 0)


func test_firing_a_carrier_drops_a_pile() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, WALL, NEW, 7)
	var member: StaffMember = _carrier(state)
	HotelFixture.run(state, 1.0)
	var cell: Vector2i = _agent_cell(state, member.agent_id)
	assert_true(state.staff.fire(member.id))
	assert_eq(state.staff.carried_items(), 0)
	assert_eq(state.piles.count_at(cell, 0), 7, "lo que llevaba queda en el suelo")
	assert_eq(state.piles.total_items(), 7, "no se pierde nada")
	assert_eq(state.inventory.occupied_items(), 7)


func test_a_carrier_finishes_the_delivery_before_leaving() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 4)
	var member: StaffMember = _carrier(state)
	_set_clock(state, 0, 16, 0) # se acaba su turno con las piezas en la mano
	state.tick(0.1)
	assert_eq(member.state, StaffMember.State.CARRYING, "no las suelta para irse")
	var elapsed: float = HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.LEAVING, 30.0)
	assert_true(elapsed >= 0.0, "después se va")
	assert_eq(state.inventory.total_items(), 4, "las entregó antes")
	assert_eq(state.piles.total_items(), 0)


# --- Capacidad y venta -------------------------------------------------------------------------

func test_carried_pieces_count_against_capacity() -> void:
	var state := _hotel()
	state.piles.add(PILE_CELL, 0, FLOOR, NEW, 8)
	assert_eq(state.inventory.occupied_items(), 8)
	_carrier(state)
	assert_eq(state.piles.total_items(), 0, "las recogió todas")
	assert_eq(state.staff.carried_items(), 8)
	assert_eq(state.inventory.occupied_items(), 8, "las que lleva en la mano ocupan sitio")
	assert_eq(state.inventory.capacity_left(), 40)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return state.staff.carried_items() == 0, 30.0) >= 0.0)
	assert_eq(state.inventory.occupied_items(), 8, "al entregarlas siguen ocupando lo mismo")
	assert_eq(state.inventory.total_items(), 8)


func test_sell_piles_pays_by_condition() -> void:
	var state := _hotel()
	assert_eq(state.economy.sell_piles(), 0, "sin montones no hay nada que vender")
	state.piles.add(Vector2i(4, 12), 0, FLOOR, NEW, 3)
	state.piles.add(Vector2i(4, 12), 0, WALL, USED, 2)
	state.piles.add(Vector2i(6, 12), 0, DOOR, USED, 1)
	state.tick(0.1)
	var balance: int = state.ledger.balance
	var day: int = state.clock.get_day()
	var sales: int = state.ledger.get_day_total(day, Ledger.Category.SALE)
	var expected: int = 3 * state.rules.sale_value(FLOOR, NEW) + 2 * state.rules.sale_value(WALL, USED) \
			+ state.rules.sale_value(DOOR, USED)
	assert_eq(expected, 3 * 10 + 2 * 7 + 21, "nuevas al 100 %, usadas al 85 %")
	assert_eq(state.economy.sell_piles(), expected)
	assert_eq(state.ledger.balance, balance + expected)
	assert_eq(state.ledger.get_day_total(day, Ledger.Category.SALE), sales + expected, "anotado como venta")
	assert_eq(state.piles.total_items(), 0)
	assert_eq(state.inventory.total_items(), 0, "no pasa por el inventario")
	state.tick(0.1)
	assert_eq(state.jobs.get_jobs(Job.Kind.HAUL).size(), 0, "las tareas desaparecen")
	# Lo que lleva el operario no se vende.
	state.piles.add(PILE_CELL, 0, FLOOR, USED, 4)
	_carrier(state)
	state.piles.add(Vector2i(4, 12), 0, FLOOR, USED, 1)
	assert_eq(state.economy.sell_piles(), state.rules.sale_value(FLOOR, USED), "solo el montón del suelo")
	assert_eq(state.staff.carried_items(), 4)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return state.inventory.total_items() == 4, 30.0) >= 0.0,
			"y las entrega")
	assert_eq(state.inventory.count(FLOOR, USED), 4)


func test_pile_keys_fit_the_largest_map() -> void:
	assert_true(PiecePiles.fits_map(Vector2i(PiecePiles.KEY_SPAN, PiecePiles.KEY_SPAN)))
	assert_false(PiecePiles.fits_map(Vector2i(PiecePiles.KEY_SPAN + 1, 4)))
	assert_false(PiecePiles.fits_map(Vector2i(4, PiecePiles.KEY_SPAN + 1)))
	assert_true(SaveGame.MAX_MAP_SIDE <= PiecePiles.KEY_SPAN, "toda partida que se carga cabe en las claves")
