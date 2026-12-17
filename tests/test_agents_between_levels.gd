extends TestCase
## Agentes que cambian de planta: suben y bajan escaleras (más despacio con maleta) y esperan el
## ascensor en el rellano (lo demás del ascensor es de ElevatorSystem).

const STAIRS_ORIGIN := Vector2i(5, 5) # entrada (5,7) en la 0; salida (5,4) en la 1
const SHAFT := Vector2i(8, 5) # rellano (8,6)
const TICK: float = 0.05


func _levels(count: int) -> GameState:
	var state := GameState.new(Vector2i(16, 16))
	for level in range(1, count):
		state.grid.add_level(level)
	for level in range(0, count):
		state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(12, 10)), level)
	return state


func _with_stairs() -> GameState:
	var state := _levels(2)
	state.build.place_furniture(&"stairs", STAIRS_ORIGIN, 0, 0)
	return state


## Minutos de juego que el agente pasa en la escalera yendo de (5,9,0) a (5,2,1).
func _stairs_minutes(profile: int) -> float:
	var state := _with_stairs()
	var agent: Agent = state.agents.spawn(Vector2i(5, 9), 0)
	agent.profile = profile
	assert_true(state.agents.set_destination(agent.id, Vector2i(5, 2), 1))
	var on_stairs: float = 0.0
	for i in range(2000):
		state.agents.tick(TICK)
		if agent.on_stairs:
			on_stairs += TICK
		if agent.state == Agent.State.IDLE:
			break
	assert_eq(agent.get_spot(), Vector3i(5, 2, 1))
	return on_stairs


func test_agent_climbs_stairs_to_another_level() -> void:
	var state := _with_stairs()
	var agent: Agent = state.agents.spawn(Vector2i(5, 9), 0)
	assert_true(state.agents.set_destination(agent.id, Vector2i(5, 2), 1))
	assert_eq(agent.destination_level, 1)
	assert_eq(agent.path_levels.size(), agent.path.size())
	assert_eq(agent.path_levels[agent.path_levels.size() - 1], 1)
	var level_changes: int = 0
	var last_level: int = agent.level
	var saw_stairs: bool = false
	for i in range(2000):
		state.agents.tick(TICK)
		if agent.level != last_level:
			level_changes += 1
			last_level = agent.level
		if agent.on_stairs:
			saw_stairs = true
			assert_true(agent.climb >= -0.5 and agent.climb <= 0.5, "climb %s" % agent.climb)
		else:
			assert_near(agent.climb, 0.0)
		if agent.state == Agent.State.IDLE:
			break
	assert_true(saw_stairs)
	assert_eq(level_changes, 1)
	assert_eq(agent.get_spot(), Vector3i(5, 2, 1))
	assert_eq(agent.state, Agent.State.IDLE)


func test_guest_profile_climbs_slower() -> void:
	var staff: float = _stairs_minutes(TravelProfile.Kind.STAFF)
	var guest: float = _stairs_minutes(TravelProfile.Kind.GUEST)
	assert_near(staff, 3.0 * Pathfinder.STAIRS_COST / Agent.DEFAULT_SPEED, "", TICK * 1.5)
	assert_near(guest, 3.0 * staff, "", TICK * 3.0)


func test_removing_stairs_mid_climb_replans() -> void:
	var state := _with_stairs()
	var agent: Agent = state.agents.spawn(Vector2i(5, 9), 0)
	state.agents.set_destination(agent.id, Vector2i(5, 2), 1)
	for i in range(2000):
		state.agents.tick(TICK)
		if agent.on_stairs:
			break
	assert_true(agent.on_stairs)
	state.build.remove_furniture(state.grid.get_furniture_at(STAIRS_ORIGIN, 0).id)
	state.agents.tick(TICK)
	assert_false(agent.on_stairs)
	assert_near(agent.climb, 0.0)
	assert_true(agent.state == Agent.State.BLOCKED or agent.state == Agent.State.WALKING or agent.state == Agent.State.IDLE)
	for i in range(400):
		state.agents.tick(TICK)
	assert_true(agent.state == Agent.State.BLOCKED or agent.get_spot() == Vector3i(5, 2, 1), str(agent.get_spot()))


func test_same_level_destination_keeps_old_behaviour() -> void:
	var state := _with_stairs()
	var agent: Agent = state.agents.spawn(Vector2i(2, 9), 0)
	assert_true(state.agents.set_destination(agent.id, Vector2i(9, 2)))
	var expected: Array[Vector2i] = Pathfinder.find_path(state.grid, 0, Vector2i(2, 9), Vector2i(9, 2))
	expected.pop_front()
	assert_eq(agent.path, expected)
	for level: int in agent.path_levels:
		assert_eq(level, 0)
	assert_eq(agent.destination_level, 0)


func test_waiting_for_an_elevator_calls_the_hook() -> void:
	var state := _levels(3)
	for level in range(0, 3):
		state.build.place_elevator(&"basic", SHAFT, 0, level)
	var elevator_id: int = state.grid.get_elevator_at(SHAFT, 0).id
	var calls: Array = []
	state.agents.ride_requested = func(agent: Agent, id: int, to_level: int) -> bool:
		calls.append([agent.id, id, to_level])
		return true
	var cancelled: Array[int] = []
	state.agents.ride_cancelled = func(agent_id: int) -> void: cancelled.append(agent_id)
	var agent: Agent = state.agents.spawn(Vector2i(8, 9), 0)
	agent.profile = TravelProfile.Kind.GUEST
	assert_true(state.agents.set_destination(agent.id, Vector2i(8, 9), 2))
	for i in range(400):
		state.agents.tick(TICK)
		if agent.state == Agent.State.WAITING_ELEVATOR:
			break
	assert_eq(agent.state, Agent.State.WAITING_ELEVATOR)
	assert_eq(agent.get_spot(), Vector3i(8, 6, 0), "espera en el rellano")
	assert_eq(calls, [[agent.id, elevator_id, 2]])
	for i in range(10):
		state.agents.tick(TICK)
	assert_eq(calls.size(), 1, "no lo pide otra vez")
	# El sistema de ascensores lo sube, lo lleva y lo baja.
	state.agents.board(agent.id, SHAFT)
	assert_eq(agent.state, Agent.State.RIDING)
	assert_eq(agent.get_cell(), SHAFT)
	state.agents.ride_to(agent.id, 1)
	assert_eq(agent.level, 1)
	state.agents.alight(agent.id, Vector2i(8, 6), 2)
	assert_eq(agent.get_spot(), Vector3i(8, 6, 2))
	for i in range(400):
		state.agents.tick(TICK)
	assert_eq(agent.get_spot(), Vector3i(8, 9, 2))
	assert_eq(agent.state, Agent.State.IDLE)
	assert_eq(cancelled.size(), 0)


func test_stopping_a_waiting_agent_cancels_the_ride() -> void:
	var state := _levels(2)
	for level in range(0, 2):
		state.build.place_elevator(&"basic", SHAFT, 0, level)
	state.agents.ride_requested = func(_agent: Agent, _id: int, _to: int) -> bool: return true
	var cancelled: Array[int] = []
	state.agents.ride_cancelled = func(agent_id: int) -> void: cancelled.append(agent_id)
	var agent: Agent = state.agents.spawn(Vector2i(8, 6), 0)
	agent.profile = TravelProfile.Kind.GUEST
	state.agents.set_destination(agent.id, Vector2i(8, 9), 1)
	state.agents.tick(TICK)
	assert_eq(agent.state, Agent.State.WAITING_ELEVATOR)
	state.agents.stop(agent.id)
	assert_eq(cancelled, [agent.id] as Array[int])
	assert_eq(agent.state, Agent.State.IDLE)


func test_removing_the_elevator_while_waiting_replans() -> void:
	var state := _levels(2)
	for level in range(0, 2):
		state.build.place_elevator(&"basic", SHAFT, 0, level)
	state.agents.ride_requested = func(_agent: Agent, _id: int, _to: int) -> bool: return true
	var cancelled: Array[int] = []
	state.agents.ride_cancelled = func(agent_id: int) -> void: cancelled.append(agent_id)
	var agent: Agent = state.agents.spawn(Vector2i(8, 6), 0)
	state.agents.set_destination(agent.id, Vector2i(8, 9), 1)
	state.agents.tick(TICK)
	assert_eq(agent.state, Agent.State.WAITING_ELEVATOR)
	state.build.remove_elevator_at(SHAFT, 1)
	state.agents.tick(TICK)
	assert_eq(cancelled, [agent.id] as Array[int])
	assert_eq(agent.state, Agent.State.BLOCKED, "sin otro camino")
