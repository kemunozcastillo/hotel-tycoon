extends TestCase
## Guardar y cargar un hotel de varias plantas (versión 7): escaleras, ascensores con gente esperando,
## dentro de la cabina y en la escalera; la migración de las partidas de la versión 5 y los datos rotos.

const SHAFT := Vector2i(12, 5) # rellano (12,6)
const LANDING := Vector2i(12, 6)
const STAIRS_ORIGIN := Vector2i(20, 9) # entrada (20,11) en la 0; salida (20,8) en la 1


func _rules() -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	return rules


func _text(state: GameState) -> String:
	return SaveGame.to_text(SaveGame.serialize(state))


func _restore(data: Dictionary) -> SaveGame.LoadResult:
	return SaveGame.restore(data, _rules(), null, null, null, GuestRules.load_default())


func _reload(state: GameState) -> GameState:
	var errors: Array[String] = []
	var result: SaveGame.LoadResult = _restore(SaveGame.parse_text(_text(state), errors))
	assert_true(result.is_ok(), str(result.errors))
	return result.state


## Hotel de prueba con dormitorios en las plantas 1 y 2, un ascensor básico de la 0 a la 2, una
## escalera de la 0 a la 1 y un baño público abajo. Se juega un rato con llegadas automáticas y luego
## se ponen tres agentes sueltos: uno sube en el ascensor, otro lo espera para bajar y otro sube la
## escalera.
func _tower_hotel() -> GameState:
	var state := HotelFixture.build(0, 9, true, _rules(), null, GuestRules.load_default())
	HotelFixture.add_upper_bedroom(state, 1, Rect2i(Vector2i(8, 9), Vector2i(3, 2)))
	HotelFixture.add_upper_bedroom(state, 2, Rect2i(Vector2i(3, 9), Vector2i(3, 2)))
	HotelFixture.add_upper_bedroom(state, 2, Rect2i(Vector2i(8, 9), Vector2i(3, 2)))
	HotelFixture.add_elevator(state, &"basic", SHAFT, 0, 0, 2)
	HotelFixture.add_stairs(state, STAIRS_ORIGIN, 0)
	HotelFixture.add_public_bath(state)
	HotelFixture.run(state, 120.0)
	return state


## Los tres agentes sueltos y el momento en que cada uno está en su sitio (dentro, esperando y en la
## escalera).
func _set_travellers(state: GameState) -> Array[Agent]:
	var rider: Agent = state.agents.spawn(LANDING, 0)
	rider.wanders = false
	state.agents.set_destination(rider.id, LANDING, 2)
	var waiter: Agent = state.agents.spawn(LANDING, 2)
	waiter.wanders = false
	state.agents.set_destination(waiter.id, LANDING, 0)
	var one_in_one_waiting := func() -> bool:
		return (rider.state == Agent.State.RIDING and waiter.state == Agent.State.WAITING_ELEVATOR) \
				or (waiter.state == Agent.State.RIDING and rider.state == Agent.State.WAITING_ELEVATOR)
	assert_true(HotelFixture.run_until(state, one_in_one_waiting, 30.0) >= 0.0, "uno dentro y otro esperando")
	# El tercero empieza en la entrada de la escalera: enseguida está subiendo.
	var climber: Agent = state.agents.spawn(Vector2i(20, 11), 0)
	climber.wanders = false
	state.agents.set_destination(climber.id, Vector2i(20, 3), 1)
	state.tick(0.1)
	assert_true(climber.on_stairs, "en la escalera")
	assert_true(one_in_one_waiting.call(), "y los otros dos siguen igual")
	return [rider, waiter, climber] as Array[Agent]


func test_a_multi_level_hotel_continues_exactly_like_the_original() -> void:
	var state := _tower_hotel()
	var travellers: Array[Agent] = _set_travellers(state)
	var saved: Dictionary = SaveGame.serialize(state)
	assert_eq(saved["version"], 7)
	assert_true((saved["grid"] as Dictionary).has("elevators"))
	var loaded: GameState = _reload(state)
	assert_eq(loaded.agents.get_agent(travellers[0].id).state, travellers[0].state)
	assert_eq(loaded.agents.get_agent(travellers[1].id).state, travellers[1].state)
	assert_true(loaded.agents.get_agent(travellers[2].id).on_stairs)
	assert_true(_text(loaded) == _text(state), "recién cargada es igual")
	for step in range(40):
		state.tick(0.5)
		loaded.tick(0.5)
		if step % 10 == 9:
			assert_true(_text(loaded) == _text(state), "paso %d: siguen idénticas" % step)
	assert_eq(loaded.agents.get_agent(travellers[0].id).get_spot(), Vector3i(12, 6, 2), "llegó a su planta")
	assert_eq(loaded.agents.get_agent(travellers[2].id).get_spot(), Vector3i(20, 3, 1))


func test_a_version_5_game_gets_the_hotel_levels() -> void:
	var state := HotelFixture.build(2, 4, true, _rules(), HotelFixture.staffed_rules(), GuestRules.load_default())
	state.clock.total_minutes = 9.0 * 60.0
	state.staff.sync_clock()
	state.staff.hire(&"receptionist")
	HotelFixture.run(state, 90.0)
	var data: Dictionary = JSON.parse_string(_text(state))
	data["version"] = 5
	(data["grid"] as Dictionary).erase("elevators")
	(data["grid"] as Dictionary).erase("next_elevator_id")
	data.erase("elevators")
	var guest_agents: Array[int] = []
	for row: Dictionary in (data["guests"] as Dictionary)["guests"]:
		for key: String in ["target_level", "elevator_wait_minutes", "elevator_bonus"]:
			row.erase(key)
		guest_agents.append(int(row["agent_id"]))
	var staff_agents: Array[int] = []
	for row: Dictionary in (data["staff"] as Dictionary)["members"]:
		row.erase("target_level")
		if int(row["agent_id"]) != 0:
			staff_agents.append(int(row["agent_id"]))
	for row: Dictionary in (data["agents"] as Dictionary)["agents"]:
		for key: String in ["destination_level", "profile", "climb", "on_stairs", "stairs_from"]:
			row.erase(key)
		var flat: Array = []
		for node: Array in row["path"]:
			flat.append([node[0], node[1]])
		row["path"] = flat
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules(), null, HotelFixture.staffed_rules(), null, GuestRules.load_default())
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	var loaded: GameState = result.state
	assert_eq(loaded.grid.get_levels(), [-1, 0, 1, 2, 3, 4] as Array[int], "las plantas del hotel, vacías")
	assert_eq(loaded.grid.get_elevators().size(), 0)
	for agent: Agent in loaded.agents.get_agents():
		assert_eq(agent.path_levels.size(), agent.path.size())
		for level: int in agent.path_levels:
			assert_eq(level, agent.level)
		var expected: int = TravelProfile.Kind.DEFAULT
		if guest_agents.has(agent.id):
			expected = TravelProfile.Kind.GUEST
		elif staff_agents.has(agent.id):
			expected = TravelProfile.Kind.STAFF
		assert_eq(agent.profile, expected, "perfil del agente %d" % agent.id)
	var arrived: int = loaded.guests.total_arrived
	HotelFixture.run(loaded, 60.0)
	assert_true(loaded.guests.total_arrived > arrived, "el hotel sigue funcionando")
	assert_true(loaded.build.place_floor(Vector2i(3, 3), 1), "se puede construir arriba")


func test_broken_elevator_data_is_rejected() -> void:
	var state := _tower_hotel()
	var travellers: Array[Agent] = _set_travellers(state)
	var good: Dictionary = JSON.parse_string(_text(state))
	var cabins: Array = (good["elevators"] as Dictionary)["cabins"]
	assert_true(cabins.size() == 1)
	# Un pasajero que no existe.
	var broken: Dictionary = good.duplicate(true)
	((broken["elevators"] as Dictionary)["cabins"][0]["riders"] as Array).append([9999, 2])
	assert_false(_restore(broken).is_ok(), "pasajero inexistente")
	# Una llamada a una planta que el ascensor no sirve.
	broken = good.duplicate(true)
	var calls: Array = (broken["elevators"] as Dictionary)["cabins"][0]["calls"]
	calls[0][2] = 7
	assert_false(_restore(broken).is_ok(), "planta fuera del tramo")
	# Un agente RIDING que no va en ninguna cabina.
	broken = good.duplicate(true)
	assert_true(((broken["elevators"] as Dictionary)["cabins"][0]["riders"] as Array).size() > 0)
	((broken["elevators"] as Dictionary)["cabins"][0]["riders"] as Array).clear()
	assert_false(_restore(broken).is_ok(), "dentro de una cabina que no lo lleva")
	# Un modelo que ya no existe: aviso y el ascensor (vacío) fuera.
	var lonely := HotelFixture.build(0, 1, false, _rules())
	HotelFixture.add_elevator(lonely, &"basic", SHAFT, 0, 0, 1)
	var data: Dictionary = JSON.parse_string(_text(lonely))
	((data["grid"] as Dictionary)["elevators"][0] as Array)[1] = "teletransporte"
	var result: SaveGame.LoadResult = _restore(data)
	assert_true(result.is_ok(), str(result.errors))
	assert_true(result.warnings.size() > 0 and result.warnings[0].contains("teletransporte"), str(result.warnings))
	assert_eq(result.state.grid.get_elevators().size(), 0)
	assert_true(travellers.size() == 3)


func test_a_handyman_going_for_a_basement_pile_survives_saving() -> void:
	var state := HotelFixture.build(0, 2, false, _rules(), HotelFixture.staffed_rules())
	state.clock.total_minutes = 9.0 * 60.0
	state.staff.sync_clock()
	HotelFixture.add_level(state, -1)
	var storage := Rect2i(Vector2i(14, 4), Vector2i(2, 2))
	state.build.build_room(storage, 0)
	state.build.place_door(Edge.from_side(storage.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(storage.position, 0).id, &"storage")
	HotelFixture.add_stairs(state, Vector2i(20, 9), -1)
	state.piles.add(Vector2i(6, 6), -1, BuildItem.Kind.FLOOR, BuildItem.Condition.USED, 2)
	var handyman: StaffMember = state.staff.hire(&"handyman")
	assert_true(HotelFixture.run_until(state, func() -> bool: return handyman.job_kind == Job.Kind.HAUL, 30.0) >= 0.0)
	assert_true(handyman.job_ref < 0, "la clave de un montón del sótano es negativa")
	var errors: Array[String] = []
	var result: SaveGame.LoadResult = SaveGame.restore(SaveGame.parse_text(_text(state), errors), _rules(),
			null, HotelFixture.staffed_rules())
	assert_true(result.is_ok(), str(result.errors))


func test_a_vanished_model_with_people_inside_still_loads() -> void:
	var state := _tower_hotel()
	var travellers: Array[Agent] = _set_travellers(state)
	var data: Dictionary = JSON.parse_string(_text(state))
	((data["grid"] as Dictionary)["elevators"][0] as Array)[1] = "teletransporte"
	var result: SaveGame.LoadResult = _restore(data)
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	assert_true(result.warnings[0].contains("teletransporte"))
	for agent: Agent in result.state.agents.get_agents():
		assert_true(agent.state != Agent.State.RIDING and agent.state != Agent.State.WAITING_ELEVATOR,
				"nadie se queda en un ascensor que ya no existe")
	assert_true(travellers.size() == 3)
