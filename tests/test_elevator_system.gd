extends TestCase
## La cabina del ascensor: recoge y deja gente, capacidad, control colectivo, quedarse quieta y qué
## pasa al quitar o partir el ascensor con gente dentro o esperando.

const SHAFT := Vector2i(8, 5)
const LANDING := Vector2i(8, 6)
const TICK: float = 0.05


## Cuatro plantas (0..3) con suelo y un ascensor `type_id` que las sirve todas.
func _tower(type_id: StringName = &"basic") -> GameState:
	var state := GameState.new(Vector2i(16, 16))
	for level in range(1, 4):
		state.grid.add_level(level)
	for level in range(0, 4):
		state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(12, 10)), level)
	for level in range(0, 4):
		state.build.place_elevator(type_id, SHAFT, 0, level)
	return state


func _elevator(state: GameState) -> Elevator:
	return state.grid.get_elevator_at(SHAFT, 0)


## Un huésped en el rellano de `from` que quiere ir al de `to`.
func _passenger(state: GameState, from: int, to: int) -> Agent:
	var agent: Agent = state.agents.spawn(LANDING, from)
	agent.profile = TravelProfile.Kind.GUEST
	assert_true(state.agents.set_destination(agent.id, LANDING, to))
	return agent


func _step(state: GameState) -> void:
	state.agents.tick(TICK)
	state.elevators.tick(TICK)


## Avanza hasta que `condition` se cumpla. Devuelve los minutos que tardó (o -1).
func _run_until(state: GameState, condition: Callable, max_minutes: float = 60.0) -> float:
	var minutes: float = 0.0
	while minutes < max_minutes:
		if condition.call():
			return minutes
		_step(state)
		minutes += TICK
	return -1.0


func test_cabin_picks_up_and_drops_off() -> void:
	var state := _tower()
	var agent: Agent = _passenger(state, 0, 3)
	var minutes: float = _run_until(state, func() -> bool: return agent.state == Agent.State.IDLE)
	assert_eq(agent.get_spot(), Vector3i(8, 6, 3))
	assert_true(minutes >= 3.0 and minutes <= 4.5, "tardó %s min" % minutes)
	assert_eq(state.elevators.elevator_of(agent.id), 0)


func test_capacity_leaves_the_rest_for_the_next_trip() -> void:
	var state := _tower()
	var agents: Array[Agent] = []
	for i in range(6):
		agents.append(_passenger(state, 0, 2))
	var cabin: ElevatorCabin = state.elevators.cabin_of(_elevator(state).id)
	var most: Array[int] = [0] # las lambdas copian los enteros: se guarda en una lista
	var all_there := func() -> bool:
		most[0] = maxi(most[0], cabin.riders.size())
		for agent: Agent in agents:
			if agent.get_spot() != Vector3i(8, 6, 2) or agent.state != Agent.State.IDLE:
				return false
		return true
	assert_true(_run_until(state, all_there) >= 0.0, "todos llegan")
	assert_eq(most[0], 4)


func test_collective_control_stops_on_the_way() -> void:
	var state := _tower()
	var a: Agent = _passenger(state, 0, 3)
	var b: Agent = _passenger(state, 1, 3)
	var c: Agent = _passenger(state, 2, 0)
	var seen: Dictionary = {"b_with_a": false, "c_early": false} # las lambdas copian los booleanos
	var a_arrived := func() -> bool:
		if a.state == Agent.State.RIDING and b.state == Agent.State.RIDING:
			seen["b_with_a"] = true
		if a.level != 3 and c.state == Agent.State.RIDING:
			seen["c_early"] = true
		return a.get_spot() == Vector3i(8, 6, 3)
	assert_true(_run_until(state, a_arrived) >= 0.0)
	assert_true(seen["b_with_a"], "para en la 1 al subir")
	assert_false(seen["c_early"], "no recoge a quien baja mientras sube con gente")
	assert_true(_run_until(state, func() -> bool: return c.get_spot() == Vector3i(8, 6, 0)) >= 0.0)


func test_idle_cabin_stays_where_it_is() -> void:
	var state := _tower()
	var agent: Agent = _passenger(state, 0, 2)
	_run_until(state, func() -> bool: return agent.state == Agent.State.IDLE)
	for i in range(200):
		_step(state)
	var cabin: ElevatorCabin = state.elevators.cabin_of(_elevator(state).id)
	assert_near(cabin.position, 2.0)
	assert_eq(cabin.direction, 0)
	assert_eq(cabin.current_level(), 2)


func test_waiting_and_queries() -> void:
	var state := _tower()
	var agent: Agent = _passenger(state, 1, 3)
	_step(state)
	var id: int = _elevator(state).id
	assert_eq(agent.state, Agent.State.WAITING_ELEVATOR)
	assert_eq(state.elevators.elevator_of(agent.id), id)
	assert_eq(state.elevators.waiting_at(id, 1), 1)
	assert_eq(state.elevators.waiting_at(id, 0), 0)


func test_removing_the_elevator_ejects_riders_and_cancels_calls() -> void:
	var state := _tower()
	var rider: Agent = _passenger(state, 0, 3)
	var waiting: Agent = _passenger(state, 2, 0)
	_run_until(state, func() -> bool: return rider.state == Agent.State.RIDING and rider.level == 1)
	assert_eq(waiting.state, Agent.State.WAITING_ELEVATOR)
	state.grid.remove_elevator(_elevator(state).id)
	_step(state)
	assert_true(rider.state != Agent.State.RIDING)
	assert_eq(rider.get_cell(), SHAFT, "sale en el hueco")
	assert_eq(rider.state, Agent.State.BLOCKED, "sin escalera no hay camino")
	assert_true(waiting.state != Agent.State.WAITING_ELEVATOR)
	assert_eq(state.elevators.elevator_of(rider.id), 0)
	assert_eq(state.elevators.elevator_of(waiting.id), 0)


func test_splitting_with_the_cabin_on_the_removed_level() -> void:
	var state := _tower()
	var rider: Agent = _passenger(state, 2, 3)
	var id: int = _elevator(state).id
	var cabin: ElevatorCabin = state.elevators.cabin_of(id)
	_run_until(state, func() -> bool: return rider.state == Agent.State.RIDING)
	assert_near(cabin.position, 2.0)
	state.build.remove_elevator_at(SHAFT, 2)
	assert_eq(rider.get_spot(), Vector3i(8, 6, 1), "sale en la planta servida más cercana")
	assert_true(rider.state != Agent.State.RIDING)
	assert_near(state.elevators.cabin_of(id).position, 1.0)
	var upper: Elevator = state.grid.get_elevator_at(SHAFT, 3)
	assert_true(state.elevators.cabin_of(upper.id) != null, "la parte nueva tiene su cabina")
	assert_near(state.elevators.cabin_of(upper.id).position, 3.0)


func test_staff_only_cabin_refuses_guests() -> void:
	var state := _tower(&"service")
	var guest: Agent = state.agents.spawn(LANDING, 0)
	guest.profile = TravelProfile.Kind.GUEST
	assert_false(state.elevators.request(guest, _elevator(state).id, 2))
	var worker: Agent = state.agents.spawn(LANDING, 0)
	worker.profile = TravelProfile.Kind.STAFF
	assert_true(state.elevators.request(worker, _elevator(state).id, 2))
	assert_false(state.elevators.request(worker, _elevator(state).id, 9), "planta que no sirve")


func test_agent_boarded_is_emitted() -> void:
	var state := _tower(&"panoramic")
	var boarded: Array = []
	state.elevators.agent_boarded.connect(func(agent_id: int, elevator_id: int) -> void: boarded.append([agent_id, elevator_id]))
	var agent: Agent = _passenger(state, 0, 1)
	_run_until(state, func() -> bool: return agent.state == Agent.State.IDLE)
	assert_eq(boarded, [[agent.id, _elevator(state).id]])


func test_splitting_with_someone_waiting_above_keeps_them_going() -> void:
	var state := _tower()
	var cabin_id: int = _elevator(state).id
	var waiter: Agent = _passenger(state, 3, 2)
	_step(state)
	assert_eq(waiter.state, Agent.State.WAITING_ELEVATOR)
	assert_eq(state.elevators.elevator_of(waiter.id), cabin_id)
	state.build.remove_elevator_at(SHAFT, 1) # la parte de arriba (2..3) es otro ascensor
	assert_true(_run_until(state, func() -> bool: return waiter.get_spot() == Vector3i(8, 6, 2) and waiter.state == Agent.State.IDLE, 30.0) >= 0.0,
			"vuelve a pedir el ascensor nuevo y llega")


func test_merging_with_someone_waiting_above_keeps_them_going() -> void:
	var state := GameState.new(Vector2i(16, 16))
	for level in range(1, 4):
		state.grid.add_level(level)
	for level in range(0, 4):
		state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(12, 10)), level)
	state.build.place_elevator(&"basic", SHAFT, 0, 0)
	state.build.place_elevator(&"basic", SHAFT, 0, 2)
	state.build.place_elevator(&"basic", SHAFT, 0, 3)
	var waiter: Agent = _passenger(state, 3, 2)
	var rider: Agent = _passenger(state, 2, 3)
	assert_true(_run_until(state, func() -> bool: return rider.state == Agent.State.RIDING and waiter.state == Agent.State.WAITING_ELEVATOR, 10.0) >= 0.0)
	state.build.place_elevator(&"basic", SHAFT, 0, 1) # se unen en uno de 0..3: el de arriba desaparece
	assert_true(rider.state != Agent.State.RIDING)
	assert_true(state.grid.is_walkable(rider.get_cell(), rider.level), "sale al rellano, no dentro del hueco")
	assert_true(_run_until(state, func() -> bool: return waiter.get_spot() == Vector3i(8, 6, 2) and waiter.state == Agent.State.IDLE, 30.0) >= 0.0,
			"quien esperaba vuelve a pedirlo y llega")
	assert_true(_run_until(state, func() -> bool: return rider.get_spot() == Vector3i(8, 6, 3) and rider.state == Agent.State.IDLE, 30.0) >= 0.0)


func test_a_new_destination_while_riding_is_kept() -> void:
	var state := _tower()
	var agent: Agent = state.agents.spawn(LANDING, 0)
	agent.profile = TravelProfile.Kind.GUEST
	assert_true(state.agents.set_destination(agent.id, Vector2i(3, 9), 3), "la ruta vieja sigue andando tras bajar")
	assert_true(_run_until(state, func() -> bool: return agent.state == Agent.State.RIDING and agent.level >= 1) >= 0.0)
	assert_true(state.agents.set_destination(agent.id, Vector2i(3, 3), 1))
	assert_true(_run_until(state, func() -> bool: return agent.state == Agent.State.IDLE, 40.0) >= 0.0)
	assert_eq(agent.get_spot(), Vector3i(3, 3, 1), "llega al destino nuevo")
