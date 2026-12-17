extends TestCase
## Pruebas de guardar y cargar la partida: ida y vuelta exacta, determinismo tras cargar,
## archivos rotos y ranuras en disco.

const TEST_DIR: String = "user://test_saves"
const RECEPTIONIST: StringName = &"receptionist"
const CLEANER: StringName = &"cleaner"
const HANDYMAN: StringName = &"handyman"
## Almacén del escenario con personal (puerta al norte de (22,9)) y montón que el operario va
## llevando: al guardar tiene piezas en la mano y aún queda montón.
const STAFFED_STORAGE_RECT: Rect2i = Rect2i(Vector2i(22, 9), Vector2i(3, 3))
const STAFFED_PILE_CELL: Vector2i = Vector2i(14, 11)
## Estancia máxima en el escenario con limpiadora: corta, para que haya dormitorios sucios.
const SHORT_STAY_MINUTES: float = 15.0
## Reflejo de la recepción del hotel de prueba ((8,2), 4x3, puerta al oeste de (8,3)) respecto a la
## fila de la entrada (y = 7): su mostrador queda a la misma distancia de la entrada.
const MIRROR_RECEPTION_RECT: Rect2i = Rect2i(Vector2i(8, 10), Vector2i(4, 3))
## Segunda recepción, más lejos de la entrada que la del hotel de prueba (puerta al oeste de (20,3)).
const FAR_RECEPTION_RECT: Rect2i = Rect2i(Vector2i(20, 2), Vector2i(4, 3))


func _rules() -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	return rules


## Un hotel con huéspedes en distintos puntos de su estancia, un par de agentes paseando y (con
## `with_staff`) una recepcionista en su mostrador. No se exige personal: el check-in no la espera,
## pero ella coge su tarea, cobra y se guarda igual.
func _busy_hotel(seed_value: int = 5, with_staff: bool = true) -> GameState:
	var state := HotelFixture.build(3, seed_value, true, _rules())
	state.inventory.add(BuildItem.Kind.WALL, BuildItem.Condition.USED, 3)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	state.agents.spawn(Vector2i(20, 5), 0)
	state.agents.spawn(Vector2i(22, 12), 0)
	if with_staff:
		state.staff.hire(RECEPTIONIST)
	HotelFixture.run(state, 150.0)
	return state


## Hotel con personal exigido, dos recepciones a la misma distancia de la entrada (la del hotel de
## prueba y su reflejo al otro lado de la fila de la entrada), tres dormitorios, dos recepcionistas
## con horarios distintos (la primera trabaja de 08 a 11 el lunes y el segundo de 08 a 16), una
## limpiadora y un operario que lleva a un almacén un montón de 200 piezas (150 suelos nuevos y 50
## paredes usadas). Las estancias se acortan (`_shorten_stays`) para que haya dormitorios sucios que
## limpiar. Se juega hasta las 10:30, así que el turno de la primera acaba en la partida cargada.
func _staffed_hotel(seed_value: int = 7) -> GameState:
	var state := HotelFixture.build(0, seed_value, true, _rules(), HotelFixture.staffed_rules())
	state.build.build_room(MIRROR_RECEPTION_RECT, 0)
	state.build.place_door(Edge.from_side(Vector2i(8, 11), Edge.Side.WEST), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(MIRROR_RECEPTION_RECT.position, 0).id,
			GuestRegistry.RECEPTION_TYPE)
	assert_true(HotelFixture.furnish(state, state.rooms.get_room_at(MIRROR_RECEPTION_RECT.position, 0)))
	for i in range(3):
		var rect := Rect2i(Vector2i(16 + i * 5, 2), Vector2i(3, 2))
		state.build.build_room(rect, 0)
		state.build.place_door(Edge.from_side(rect.position, Edge.Side.NORTH), 0)
		state.rooms.set_room_type(state.rooms.get_room_at(rect.position, 0).id, GuestRegistry.BEDROOM_TYPE)
		assert_true(HotelFixture.furnish(state, state.rooms.get_room_at(rect.position, 0)))
	var early: StaffMember = state.staff.hire(RECEPTIONIST)
	state.staff.hire(RECEPTIONIST)
	assert_true(state.staff.set_hours(early.id, 0, 11, 16, false), "la primera trabaja de 08 a 11")
	state.staff.hire(CLEANER)
	state.build.build_room(STAFFED_STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STAFFED_STORAGE_RECT.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(STAFFED_STORAGE_RECT.position, 0).id, &"storage")
	state.piles.add(STAFFED_PILE_CELL, 0, BuildItem.Kind.FLOOR, BuildItem.Condition.NEW, 150)
	state.piles.add(STAFFED_PILE_CELL, 0, BuildItem.Kind.WALL, BuildItem.Condition.USED, 50)
	state.staff.hire(HANDYMAN)
	for i in range(1500): # 150 minutos
		state.tick(0.1)
		_shorten_stays(state)
	return state


## Acorta a `SHORT_STAY_MINUTES` lo que les queda a los huéspedes alojados. Se aplica igual a la
## partida original y a la cargada, así que no rompe el determinismo.
func _shorten_stays(state: GameState) -> void:
	for guest: Guest in state.guests.get_guests():
		if guest.state == Guest.State.STAYING and guest.timer_minutes > SHORT_STAY_MINUTES:
			guest.timer_minutes = SHORT_STAY_MINUTES


func _text(state: GameState) -> String:
	return SaveGame.to_text(SaveGame.serialize(state))


func _reload(state: GameState) -> GameState:
	var errors: Array[String] = []
	var data: Dictionary = SaveGame.parse_text(_text(state), errors)
	assert_eq(errors, [] as Array[String], "el texto guardado se puede leer")
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules(), null, state.staff_rules, null, state.guest_rules)
	assert_eq(result.errors, [] as Array[String], "se restaura sin errores")
	return result.state


func _clean_dir() -> void:
	if DirAccess.dir_exists_absolute(TEST_DIR):
		for file_name: String in DirAccess.get_files_at(TEST_DIR):
			DirAccess.remove_absolute(TEST_DIR + "/" + file_name)
		DirAccess.remove_absolute(TEST_DIR)


# --- Ida y vuelta ------------------------------------------------------------------------------------

func test_the_scenario_really_has_everything_to_save() -> void:
	var state := _busy_hotel()
	assert_true(state.guests.get_guest_count() >= 2, "hay huéspedes")
	assert_true(state.guests.total_checked_in >= 1, "alguno ya tiene dormitorio")
	assert_true(state.agents.get_agents().size() >= 4, "huéspedes y paseantes")
	assert_true(state.ledger.get_days().size() >= 1 and state.ledger.balance != 100000)
	assert_true(state.pieces.record_count() > 0)
	assert_eq(state.inventory.total_items(), 3)


func test_save_and_load_gives_an_identical_game() -> void:
	var state := _busy_hotel()
	var first: String = _text(state)
	var loaded: GameState = _reload(state)
	assert_true(loaded != null)
	var again: String = _text(loaded)
	assert_true(again == first, "guardar lo cargado da exactamente el mismo archivo: " + _diff(first, again))


func test_furniture_is_saved_with_the_map() -> void:
	var state := HotelFixture.build(2, 1, false, _rules())
	assert_true(state.build.place_furniture(&"plant", Vector2i(20, 6), 1, 0))
	var loaded: GameState = _reload(state)
	var rows: Array = []
	for item: PlacedFurniture in state.grid.get_furniture_list(0):
		rows.append([item.id, item.type.id, item.origin, item.rotation, item.cells()])
	var loaded_rows: Array = []
	for item: PlacedFurniture in loaded.grid.get_furniture_list(0):
		loaded_rows.append([item.id, item.type.id, item.origin, item.rotation, item.cells()])
	assert_eq(rows.size(), 4, "mostrador, dos camas y la planta")
	assert_eq(loaded_rows, rows, "mismos ids, tipos, sitios y giros")
	assert_eq(loaded.grid.next_furniture_id, state.grid.next_furniture_id)
	assert_eq(loaded.grid.get_furniture_at(Vector2i(5, 10), 0).id, state.grid.get_furniture_at(Vector2i(5, 10), 0).id)
	assert_false(loaded.grid.is_walkable(Vector2i(5, 10), 0), "la cama sigue sin dejar pisar")
	assert_true(loaded.rooms.get_status(HotelFixture.reception(loaded)).is_operational(), "la recepción conserva su mostrador")


func test_a_map_saved_without_furniture_loads_empty() -> void:
	var state := HotelFixture.build(1, 1, false, _rules())
	var data: Dictionary = SaveGame.serialize(state)
	(data["grid"] as Dictionary).erase("next_furniture_id")
	for level_data: Variant in ((data["grid"] as Dictionary)["levels"] as Dictionary).values():
		(level_data as Dictionary).erase("furniture")
	var result: SaveGame.LoadResult = SaveGame.restore(SaveGame.parse_text(SaveGame.to_text(data), [] as Array[String]),
			_rules(), null, state.staff_rules)
	assert_eq(result.errors, [] as Array[String], "se carga")
	if result.state != null:
		assert_true(result.state.grid.get_furniture_list(0).is_empty(), "sin muebles")
		assert_eq(result.state.grid.next_furniture_id, 1)


func test_decimals_survive_the_text_exactly() -> void:
	var state := _busy_hotel()
	state.clock.total_minutes += 1.0 / 3.0
	var loaded: GameState = _reload(state)
	assert_eq(loaded.clock.total_minutes, state.clock.total_minutes, "sin perder ni un decimal")
	for agent: Agent in state.agents.get_agents():
		assert_eq(loaded.agents.get_agent(agent.id).position, agent.position)


func test_the_loaded_game_keeps_the_hotel_working() -> void:
	var state := _busy_hotel()
	var loaded: GameState = _reload(state)
	assert_eq(loaded.ledger.balance, state.ledger.balance)
	assert_eq(loaded.guests.get_guest_count(), state.guests.get_guest_count())
	assert_eq(loaded.rooms.get_rooms(0).size(), state.rooms.get_rooms(0).size())
	for room: Room in state.rooms.get_rooms(0):
		var twin: Room = loaded.rooms.get_room(room.id)
		assert_true(twin != null, "la habitación %d conserva su id" % room.id)
		assert_eq(twin.type_id, room.type_id)
		assert_eq(twin.cells, room.cells)
	assert_eq(loaded.inventory.count(BuildItem.Kind.WALL, BuildItem.Condition.USED), 3)
	assert_eq(loaded.inventory.removal_mode, Inventory.RemovalMode.STORE)
	assert_eq(loaded.entrances.get_all(0), state.entrances.get_all(0))
	assert_eq(loaded.clock.total_minutes, state.clock.total_minutes)


func test_a_loaded_game_continues_exactly_like_the_original() -> void:
	var state := _busy_hotel(11)
	var loaded: GameState = _reload(state)
	for step in range(60):
		state.tick(2.5)
		loaded.tick(2.5)
		if step % 10 == 9:
			assert_true(_text(loaded) == _text(state), "paso %d: siguen idénticas: %s" % [step, _diff(_text(state), _text(loaded))])
	assert_eq(loaded.ledger.balance, state.ledger.balance)
	assert_true(state.guests.total_arrived > 0)


func test_a_loaded_game_with_staff_continues_exactly_like_the_original() -> void:
	var state := _staffed_hotel()
	var members: Array[StaffMember] = state.staff.get_members()
	assert_eq(members.size(), 4)
	var cleaner: StaffMember = members[2]
	var handyman: StaffMember = members[3]
	for member: StaffMember in members.slice(0, 2):
		assert_true(member.has_job() and member.job_kind == Job.Kind.DESK, "%s tiene un mostrador" % member.name)
	assert_true(members[0].job_ref != members[1].job_ref, "uno en cada recepción")
	assert_true(state.guests.total_checked_in >= 1, "los recepcionistas ya han atendido a alguien")
	assert_true(state.guests.total_left_happy >= 1, "alguien ha terminado ya su estancia")
	assert_true(cleaner.job_kind == Job.Kind.CLEAN and cleaner.state == StaffMember.State.WORKING,
			"la limpiadora está limpiando al guardar (estado %d)" % cleaner.state)
	assert_true(cleaner.work_minutes > 0.0, "con la limpieza a medias")
	assert_eq(handyman.state, StaffMember.State.CARRYING, "el operario lleva piezas al guardar")
	assert_true(state.staff.carried_items() > 0 and state.piles.total_items() > 0, "y aún queda montón")
	var stored_before: int = state.inventory.total_items()
	assert_true(stored_before > 0, "ya ha hecho algún viaje")
	var loaded: GameState = _reload(state)
	assert_true(_text(loaded) == _text(state), "recién cargada: " + _diff(_text(state), _text(loaded)))
	assert_true(loaded.staff_rules.staff_required, "la partida cargada sigue exigiendo personal")
	assert_eq(loaded.guests.cleanliness.get_dirty_ids(), state.guests.cleanliness.get_dirty_ids())
	assert_eq(loaded.piles.contents(STAFFED_PILE_CELL, 0), state.piles.contents(STAFFED_PILE_CELL, 0))
	assert_eq(loaded.staff.get_member(handyman.id).carrying, handyman.carrying, "con lo que llevaba en la mano")
	assert_eq(loaded.inventory.occupied_items(), state.inventory.occupied_items())
	assert_eq(loaded.jobs.get_jobs(Job.Kind.HAUL).size(), 1, "el montón vuelve a tener su tarea")
	for member: StaffMember in members.slice(0, 3):
		var job: Job = state.jobs.reserved_job_of(member.id)
		var twin: Job = loaded.jobs.reserved_job_of(member.id)
		assert_true(twin != null, "%s vuelve a tener su tarea reservada" % member.name)
		if twin != null:
			assert_eq([twin.kind, twin.ref_id, twin.cell, twin.priority], [job.kind, job.ref_id, job.cell, job.priority])
		if member.job_kind == Job.Kind.DESK:
			assert_eq(loaded.staff.is_desk_staffed(member.job_ref), state.staff.is_desk_staffed(member.job_ref))
	var cleaned: int = 0
	for step in range(60):
		var dirty_before: Array[int] = state.guests.cleanliness.get_dirty_ids()
		state.tick(2.5)
		loaded.tick(2.5)
		_shorten_stays(state)
		_shorten_stays(loaded)
		for room_id: int in dirty_before:
			if not state.guests.cleanliness.is_dirty(room_id):
				cleaned += 1
		if step % 10 == 9:
			assert_true(_text(loaded) == _text(state), "paso %d: siguen idénticas: %s" % [step, _diff(_text(state), _text(loaded))])
	assert_true(cleaned >= 2, "la limpiadora sigue limpiando en la partida cargada (%d)" % cleaned)
	assert_true(loaded.inventory.total_items() >= stored_before + 50, "el operario sigue llevando piezas al almacén")
	assert_eq(loaded.staff.get_member(members[0].id).state, StaffMember.State.OFF_DUTY, "su turno acabó a las 11")
	assert_true(loaded.staff.get_member(members[1].id).has_job(), "el otro sigue en un mostrador")
	assert_eq(loaded.ledger.balance, state.ledger.balance)


## Un huésped llega entre dos ticks a la recepción sin recepcionista: el tablón aún no lo sabe (se
## pone al día en el próximo tick y entonces la recepcionista se cambia de mostrador). La partida
## cargada tiene el tablón ya al día y tiene que hacer el mismo cambio en el mismo tick.
func test_a_game_saved_before_the_board_is_updated_continues_identically() -> void:
	var state := HotelFixture.build(1, 1, false, _rules(), HotelFixture.staffed_rules())
	var near: Room = HotelFixture.reception(state)
	state.build.build_room(FAR_RECEPTION_RECT, 0)
	state.build.place_door(Edge.from_side(Vector2i(20, 3), Edge.Side.WEST), 0)
	var far: Room = state.rooms.get_room_at(FAR_RECEPTION_RECT.position, 0)
	state.rooms.set_room_type(far.id, GuestRegistry.RECEPTION_TYPE)
	assert_true(HotelFixture.furnish(state, far))
	state.rooms.set_room_type(near.id, &"")
	var member: StaffMember = state.staff.hire(RECEPTIONIST)
	assert_true(HotelFixture.run_until(state, func() -> bool: return member.state == StaffMember.State.WORKING, 30.0) >= 0.0)
	state.rooms.set_room_type(near.id, GuestRegistry.RECEPTION_TYPE)
	HotelFixture.run(state, 2.0)
	assert_eq(member.job_ref, far.id, "sin cola en ninguna, sigue en la lejana")
	assert_true(state.guests.arrive(0) != null)
	var loaded: GameState = _reload(state)
	state.tick(0.1)
	loaded.tick(0.1)
	assert_eq(member.job_ref, near.id, "la original se cambia a la recepción con cola")
	assert_true(_text(loaded) == _text(state), "tras un tick: " + _diff(_text(state), _text(loaded)))
	HotelFixture.run(state, 20.0)
	HotelFixture.run(loaded, 20.0)
	assert_true(_text(loaded) == _text(state), "tras 20 min: " + _diff(_text(state), _text(loaded)))


func test_the_money_still_adds_up_after_loading() -> void:
	var state := _busy_hotel(21)
	var loaded: GameState = _reload(state)
	HotelFixture.run(loaded, 400.0)
	# El saldo es el inicial más todos los movimientos de todos los días.
	var total: int = 0
	for day: int in loaded.ledger.get_days():
		for category in range(Ledger.CATEGORY_COUNT):
			total += loaded.ledger.get_day_total(day, category as Ledger.Category)
	assert_eq(loaded.ledger.balance, 100000 + total)


func test_building_after_loading_works_and_pieces_keep_their_age() -> void:
	var state := HotelFixture.build(1, 1, false, _rules())
	var old_cell := Vector2i(15, 12)
	state.build.remove_floor(old_cell, 0)
	state.build.place_floor(old_cell, 0)
	state.clock.total_minutes += 500.0 # esa pieza queda vieja
	state.build.remove_floor(Vector2i(16, 12), 0)
	state.build.place_floor(Vector2i(16, 12), 0) # esta, nueva
	var loaded: GameState = _reload(state)
	assert_eq(loaded.pieces.floor_condition(old_cell, 0), BuildItem.Condition.USED)
	assert_eq(loaded.pieces.floor_condition(Vector2i(16, 12), 0), BuildItem.Condition.NEW)
	var balance: int = loaded.ledger.balance
	assert_eq(loaded.build.remove_floor(Vector2i(16, 12), 0), true)
	assert_eq(loaded.ledger.balance, balance + 10, "la nueva se vende al 100%")
	assert_true(loaded.build.place_floor(Vector2i(16, 12), 0))


func test_an_empty_new_game_round_trips() -> void:
	var state := GameState.new(Vector2i(10, 8), null, _rules())
	var loaded: GameState = _reload(state)
	assert_eq(_text(loaded), _text(state))


func test_other_levels_and_map_sizes_are_kept() -> void:
	var state := GameState.new(Vector2i(12, 9), null, _rules())
	state.grid.add_level(-1)
	state.grid.set_floor_type(Vector2i(2, 2), -1, CellTypes.FloorType.BASIC)
	var loaded: GameState = _reload(state)
	assert_eq(loaded.grid.size, Vector2i(12, 9))
	assert_true(loaded.grid.has_level(-1))
	assert_eq(loaded.grid.get_floor_type(Vector2i(2, 2), -1), CellTypes.FloorType.BASIC)


func test_storage_capacity_is_recomputed_on_load() -> void:
	var rules := _rules()
	rules.limited_storage = true
	var state := GameState.new(Vector2i(14, 10), null, rules)
	state.build.build_room(Rect2i(Vector2i(2, 2), Vector2i(2, 2)), 0)
	state.build.place_door(Edge.from_side(Vector2i(2, 2), Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(Vector2i(2, 2), 0).id, &"storage")
	var errors: Array[String] = []
	var result: SaveGame.LoadResult = SaveGame.restore(SaveGame.parse_text(_text(state), errors), rules)
	assert_eq(result.state.storage.get_capacity(), 48)
	assert_eq(result.state.inventory.get_capacity(), 48)
	var changes: Array[int] = []
	result.state.storage.capacity_changed.connect(func(capacity: int) -> void: changes.append(capacity))
	result.state.rooms.set_room_type(result.state.rooms.get_room_at(Vector2i(2, 2), 0).id, &"")
	assert_eq(changes, [0] as Array[int], "los cambios posteriores avisan bien")


# --- Datos que ya no encajan -------------------------------------------------------------------------

func test_an_unknown_room_type_is_dropped_with_a_warning() -> void:
	var state := _busy_hotel()
	var data: Dictionary = JSON.parse_string(_text(state))
	var rooms: Array = (data["rooms"] as Dictionary)["rooms"]
	(rooms[0] as Dictionary)["type_id"] = "casino"
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_true(result.is_ok(), "no impide cargar")
	assert_eq(result.warnings.size(), 1)
	assert_true(result.warnings[0].contains("casino"))
	var room_id: int = int((rooms[0] as Dictionary)["id"])
	assert_eq(result.state.rooms.get_room(room_id).type_id, &"")


func test_an_unknown_staff_type_is_rejected() -> void:
	var data: Dictionary = JSON.parse_string(_text(_busy_hotel()))
	var members: Array = (data["staff"] as Dictionary)["members"]
	(members[0] as Dictionary)["type_id"] = "chef"
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_false(result.is_ok(), "un empleado sin tipo no puede trabajar")
	assert_true(result.errors.size() >= 1 and result.errors[0].contains("chef"), str(result.errors))


func test_a_version_2_game_loads_with_no_staff() -> void:
	var state := _busy_hotel(5, false)
	var data: Dictionary = JSON.parse_string(_text(state))
	data.erase("staff")
	data.erase("cleanliness")
	data.erase("piles")
	data["version"] = 2
	_as_basic_piece_counts(data)
	var days: Dictionary = (data["ledger"] as Dictionary)["days"]
	for key: String in days.keys():
		(days[key] as Array).resize(6) # antes de los sueldos y la contratación
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules(), null, HotelFixture.staffed_rules())
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	var loaded: GameState = result.state
	assert_eq(loaded.staff.get_members().size(), 0, "sin personal")
	assert_eq(loaded.ledger.balance, state.ledger.balance, "el saldo intacto")
	for day: int in state.ledger.get_days():
		for category in range(Ledger.CATEGORY_COUNT):
			assert_eq(loaded.ledger.get_day_total(day, category as Ledger.Category),
					state.ledger.get_day_total(day, category as Ledger.Category))
	var saved: Dictionary = SaveGame.serialize(loaded)
	assert_eq(saved["version"], SaveGame.VERSION)
	assert_eq((saved["staff"] as Dictionary)["last_hour_index"], loaded.clock.total_hours(),
			"las horas ya pasadas no se devengan")
	var balance: int = loaded.ledger.balance
	loaded.staff.hire(RECEPTIONIST)
	assert_eq(loaded.ledger.balance, balance - StaffRules.load_default().get_type(RECEPTIONIST).hire_cost,
			"se puede contratar")


## Los dormitorios sucios se guardan tal cual y, al cargar, el tablón vuelve a tener su tarea de
## limpieza, reservada por la limpiadora que iba a ella.
func test_dirty_rooms_are_saved_and_their_jobs_rebuilt() -> void:
	var state := HotelFixture.build(2, 1, false, _rules(), HotelFixture.staffed_rules())
	var room_id: int = HotelFixture.bedroom(state, 1).id
	state.guests.cleanliness.mark_dirty(room_id)
	var cleaner: StaffMember = state.staff.hire(CLEANER)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return cleaner.state == StaffMember.State.GOING_TO_JOB, 5.0) >= 0.0)
	var data: Dictionary = SaveGame.serialize(state)
	assert_eq(data["cleanliness"], {"dirty": [room_id]})
	var loaded: GameState = _reload(state)
	assert_true(loaded.guests.cleanliness.is_dirty(room_id), "sigue sucio")
	var job: Job = loaded.jobs.find(Job.Kind.CLEAN, room_id)
	assert_true(job != null and job.reserved_by == cleaner.id, "su tarea vuelve a ser de la limpiadora")
	HotelFixture.run(state, 40.0)
	HotelFixture.run(loaded, 40.0)
	assert_false(loaded.guests.cleanliness.is_dirty(room_id), "y lo limpia")
	assert_true(_text(loaded) == _text(state), "tras 40 min: " + _diff(_text(state), _text(loaded)))


## Una marca de suciedad guardada justo antes de un tick (el tablón aún no tiene su tarea) da la
## misma partida al seguir.
func test_a_room_dirtied_just_before_saving_continues_identically() -> void:
	var state := HotelFixture.build(2, 1, false, _rules(), HotelFixture.staffed_rules())
	var cleaner: StaffMember = state.staff.hire(CLEANER)
	HotelFixture.run(state, 5.0)
	assert_eq(cleaner.state, StaffMember.State.IDLE, "sin nada que limpiar")
	state.guests.cleanliness.mark_dirty(HotelFixture.bedroom(state, 0).id)
	var loaded: GameState = _reload(state)
	state.tick(0.1)
	loaded.tick(0.1)
	assert_eq(cleaner.state, StaffMember.State.GOING_TO_JOB, "la original va a limpiar")
	assert_true(_text(loaded) == _text(state), "tras un tick: " + _diff(_text(state), _text(loaded)))
	HotelFixture.run(state, 30.0)
	HotelFixture.run(loaded, 30.0)
	assert_true(_text(loaded) == _text(state), "tras 30 min: " + _diff(_text(state), _text(loaded)))


func test_a_dirty_room_that_no_longer_exists_is_dropped_with_a_warning() -> void:
	var state := HotelFixture.build(1, 1, false, _rules(), HotelFixture.staffed_rules())
	var room_id: int = HotelFixture.bedroom(state, 0).id
	state.guests.cleanliness.mark_dirty(room_id)
	var data: Dictionary = JSON.parse_string(_text(state))
	((data["cleanliness"] as Dictionary)["dirty"] as Array).append(999)
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules(), null, state.staff_rules)
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	assert_eq(result.state.guests.cleanliness.get_dirty_ids(), [room_id] as Array[int])
	assert_true(result.warnings.size() == 1 and result.warnings[0].contains("999"), str(result.warnings))


## Un hotel de prueba con personal exigido, un almacén, un montón de 14 piezas (una puerta usada) y
## un operario que acaba de recoger las primeras 10 y las lleva al almacén.
func _hauling_hotel() -> GameState:
	var state := HotelFixture.build(0, 1, false, _rules(), HotelFixture.staffed_rules())
	state.build.build_room(STAFFED_STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STAFFED_STORAGE_RECT.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(STAFFED_STORAGE_RECT.position, 0).id, &"storage")
	state.piles.add(STAFFED_PILE_CELL, 0, BuildItem.Kind.FLOOR, BuildItem.Condition.NEW, 13)
	state.piles.add(STAFFED_PILE_CELL, 0, BuildItem.Kind.DOOR, BuildItem.Condition.USED, 1)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.CARRYING, 40.0) >= 0.0,
			"el operario recoge el montón")
	HotelFixture.run(state, 1.0)
	return state


func test_piles_and_a_carrying_handyman_continue_identically() -> void:
	var state := _hauling_hotel()
	var member: StaffMember = state.staff.get_members()[0]
	var data: Dictionary = SaveGame.serialize(state)
	var piles: Array = (data["piles"] as Dictionary)["cells"]
	assert_eq(piles.size(), 1, "un montón")
	assert_eq((piles[0] as Dictionary)["cell"], SaveReader.vec2i_data(STAFFED_PILE_CELL))
	assert_eq(state.piles.total_items(), 4)
	assert_eq(state.staff.carried_items(), 10, "la puerta usada va en la mano (las usadas primero)")
	var loaded: GameState = _reload(state)
	assert_true(_text(loaded) == _text(state), "recién cargada: " + _diff(_text(state), _text(loaded)))
	var twin: StaffMember = loaded.staff.get_member(member.id)
	assert_eq(twin.state, StaffMember.State.CARRYING)
	assert_eq(twin.carrying, member.carrying)
	assert_eq(loaded.piles.contents(STAFFED_PILE_CELL, 0), state.piles.contents(STAFFED_PILE_CELL, 0))
	assert_eq(loaded.inventory.occupied_items(), 14, "lo que está en camino sigue ocupando sitio")
	HotelFixture.run(state, 30.0)
	HotelFixture.run(loaded, 30.0)
	assert_true(_text(loaded) == _text(state), "tras 30 min: " + _diff(_text(state), _text(loaded)))
	assert_eq(loaded.inventory.total_items(), 14, "lo lleva todo al almacén")
	assert_eq(loaded.inventory.count(BuildItem.Kind.DOOR, BuildItem.Condition.USED), 1, "la usada sigue usada")


## El operario va a por un segundo montón con piezas del primero en la mano: se guarda así (con
## tarea y con piezas) y la partida cargada sigue igual.
func test_a_gathering_handyman_continues_identically() -> void:
	var state := HotelFixture.build(0, 1, false, _rules(), HotelFixture.staffed_rules())
	state.build.build_room(STAFFED_STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STAFFED_STORAGE_RECT.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(STAFFED_STORAGE_RECT.position, 0).id, &"storage")
	state.piles.add(STAFFED_PILE_CELL, 0, BuildItem.Kind.FLOOR, BuildItem.Condition.NEW, 3)
	state.piles.add(STAFFED_PILE_CELL + Vector2i(2, 0), 0, BuildItem.Kind.WALL, BuildItem.Condition.USED, 4)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	assert_true(HotelFixture.run_until(state, func() -> bool:
			return member.state == StaffMember.State.GOING_TO_JOB and member.carried_items() > 0, 60.0) >= 0.0,
			"va a por el segundo montón con piezas en la mano")
	var loaded: GameState = _reload(state)
	assert_true(_text(loaded) == _text(state), "recién cargada: " + _diff(_text(state), _text(loaded)))
	var twin: StaffMember = loaded.staff.get_member(member.id)
	assert_eq(twin.carrying, member.carrying)
	assert_true(loaded.jobs.reserved_job_of(member.id) != null, "con el segundo montón reservado")
	HotelFixture.run(state, 40.0)
	HotelFixture.run(loaded, 40.0)
	assert_true(_text(loaded) == _text(state), "tras 40 min: " + _diff(_text(state), _text(loaded)))
	assert_eq(loaded.inventory.total_items(), 7, "lo lleva todo al almacén")


func test_without_staff_required_the_piles_section_is_empty() -> void:
	var data: Dictionary = SaveGame.serialize(_busy_hotel())
	assert_eq(data["piles"], {"cells": []})
	for row: Dictionary in (data["staff"] as Dictionary)["members"]:
		assert_eq(row["carrying"], [], "nadie lleva nada")


func test_broken_piles_are_rejected() -> void:
	var good: Dictionary = JSON.parse_string(_text(_hauling_hotel()))
	var broken: Dictionary = good.duplicate(true)
	_first_pile(broken)["cell"] = [HotelFixture.MAP_SIZE.x, 0]
	_expect_rejected_with(broken, "fuera del mapa", "un montón fuera del mapa")
	broken = good.duplicate(true)
	_first_pile(broken)["level"] = 3
	_expect_rejected_with(broken, "nivel", "un montón en un nivel que no existe")
	broken = good.duplicate(true)
	(_first_pile(broken)["counts"] as Array)[0] = -1
	_expect_rejected_with(broken, "counts[0]", "una cifra negativa")
	broken = good.duplicate(true)
	(_first_pile(broken)["counts"] as Array).append(0)
	_expect_rejected_with(broken, "cifras", "cifras de más")
	broken = good.duplicate(true)
	var counts: Array = _first_pile(broken)["counts"]
	for i in range(counts.size()):
		counts[i] = 0
	_expect_rejected_with(broken, "vacío", "un montón vacío")
	broken = good.duplicate(true)
	var cells: Array = (broken["piles"] as Dictionary)["cells"]
	cells.append((cells[0] as Dictionary).duplicate(true))
	_expect_rejected_with(broken, "ya hay un montón", "dos montones en la misma celda")


func test_carrying_must_match_the_state() -> void:
	var good: Dictionary = JSON.parse_string(_text(_hauling_hotel()))
	assert_eq(int(_first_member(good)["state"]), StaffMember.State.CARRYING)
	var broken: Dictionary = good.duplicate(true)
	var member: Dictionary = _first_member(broken)
	var carrying: Array = member["carrying"]
	for i in range(carrying.size()):
		carrying[i] = 0
	_expect_rejected_with(broken, "sin llevar ninguna", "CARRYING con las manos vacías")
	broken = good.duplicate(true)
	_first_member(broken)["carrying"] = []
	_expect_rejected_with(broken, "sin llevar ninguna", "CARRYING sin cifras")
	broken = good.duplicate(true)
	member = _first_member(broken)
	member["state"] = StaffMember.State.OFF_DUTY
	member["agent_id"] = 0
	_expect_rejected_with(broken, "no puede llevarlas", "fuera de turno con piezas en la mano")
	broken = good.duplicate(true)
	(_first_member(broken)["carrying"] as Array)[0] = -3
	_expect_rejected_with(broken, "carrying[0]", "una cifra negativa en la mano")
	broken = good.duplicate(true)
	(_first_member(broken)["carrying"] as Array)[0] = StaffRegistry.CARRY_CAPACITY + 1
	_expect_rejected_with(broken, "en la mano caben", "más piezas de las que caben en la mano")
	broken = good.duplicate(true)
	member = _first_member(broken)
	member["job_kind"] = Job.Kind.HAUL
	member["job_ref"] = PiecePiles.key(STAFFED_PILE_CELL, 0)
	_expect_rejected_with(broken, "no puede tener tarea", "llevando piezas al almacén con tarea")
	# Una recepcionista no lleva piezas.
	var desk: Dictionary = JSON.parse_string(_text(_busy_hotel()))
	var desk_carrying: Array = []
	desk_carrying.resize((desk["piece_palette"] as Array).size() * BuildItem.CONDITION_COUNT)
	desk_carrying.fill(0)
	desk_carrying[0] = 1
	_first_member(desk)["carrying"] = desk_carrying
	_expect_rejected_with(desk, "solo el operario", "una recepcionista con piezas")


func _first_pile(data: Dictionary) -> Dictionary:
	return ((data["piles"] as Dictionary)["cells"] as Array)[0] as Dictionary


# --- Archivos rotos ----------------------------------------------------------------------------------

func _expect_rejected(data: Dictionary, why: String) -> void:
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_false(result.is_ok(), "se rechaza: %s" % why)
	assert_true(result.errors.size() >= 1, "y explica por qué: %s" % why)


func test_files_that_are_not_a_game_are_rejected() -> void:
	_expect_rejected({}, "vacío")
	_expect_rejected({"game": "otro", "version": 1}, "otro juego")
	_expect_rejected({"game": SaveGame.GAME_ID}, "sin versión")
	var errors: Array[String] = []
	assert_eq(SaveGame.parse_text("{ esto no es json", errors), {})
	assert_eq(errors.size(), 1)
	errors.clear()
	assert_eq(SaveGame.parse_text("[1, 2]", errors), {})
	assert_eq(errors.size(), 1)


func test_a_newer_version_is_rejected() -> void:
	var data: Dictionary = JSON.parse_string(_text(_busy_hotel()))
	data["version"] = SaveGame.VERSION + 1
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_false(result.is_ok())
	assert_true(result.errors[0].contains("versión más nueva"))


func test_broken_sections_are_rejected() -> void:
	var good: Dictionary = JSON.parse_string(_text(_busy_hotel()))
	var broken: Dictionary = good.duplicate(true)
	broken.erase("clock")
	_expect_rejected(broken, "falta el reloj")
	broken = good.duplicate(true)
	((broken["grid"] as Dictionary)["levels"] as Dictionary)["0"]["floor"] = "AAAA"
	_expect_rejected(broken, "el suelo no tiene el tamaño del mapa")
	broken = good.duplicate(true)
	broken["map_size"] = [9999, 4]
	_expect_rejected(broken, "mapa enorme")
	broken = good.duplicate(true)
	broken["map_size"] = [10, 10]
	_expect_rejected(broken, "el tamaño no coincide con el mapa guardado")
	broken = good.duplicate(true)
	(((broken["agents"] as Dictionary)["agents"] as Array)[0] as Dictionary)["state"] = 77
	_expect_rejected(broken, "estado de agente inexistente")
	broken = good.duplicate(true)
	(((broken["guests"] as Dictionary)["guests"] as Array)[0] as Dictionary)["agent_id"] = 9999
	_expect_rejected(broken, "un huésped sin cuerpo")
	broken = good.duplicate(true)
	(broken["ledger"] as Dictionary)["balance"] = "mucho"
	_expect_rejected(broken, "saldo que no es un número")
	broken = good.duplicate(true)
	((broken["inventory"] as Dictionary)["stock"] as Array).append(1)
	_expect_rejected(broken, "inventario con cifras de más")
	broken = good.duplicate(true)
	var schedule: Array = _first_member(broken)["schedule"]
	schedule[0] = 1 << StaffSchedule.HOURS
	_expect_rejected(broken, "un horario de 25 horas")
	broken = good.duplicate(true)
	var member: Dictionary = _first_member(broken)
	member["job_kind"] = Job.Kind.size()
	_expect_rejected(broken, "una clase de tarea que no existe")
	broken = good.duplicate(true)
	var twin: Dictionary = _first_member(broken).duplicate(true)
	twin["state"] = StaffMember.State.OFF_DUTY
	twin["agent_id"] = 0
	twin["job_kind"] = -1
	twin["job_ref"] = 0
	((broken["staff"] as Dictionary)["members"] as Array).append(twin)
	_expect_rejected(broken, "dos empleados con el mismo id")
	broken = good.duplicate(true)
	member = _first_member(broken)
	member["agent_id"] = 9999
	_expect_rejected(broken, "una empleada sin cuerpo")
	broken = good.duplicate(true)
	broken.erase("piles")
	_expect_rejected(broken, "falta la sección de montones")
	broken = good.duplicate(true)
	(broken["piles"] as Dictionary).erase("cells")
	_expect_rejected(broken, "faltan las celdas de los montones")
	broken = good.duplicate(true)
	(broken["cleanliness"] as Dictionary).erase("dirty")
	_expect_rejected(broken, "faltan los dormitorios sucios")
	broken = good.duplicate(true)
	(broken["cleanliness"] as Dictionary)["dirty"] = [0]
	_expect_rejected(broken, "un id de habitación imposible")
	broken = good.duplicate(true)
	var room_id: int = (((broken["rooms"] as Dictionary)["rooms"] as Array)[0] as Dictionary)["id"]
	(broken["cleanliness"] as Dictionary)["dirty"] = [room_id, room_id]
	_expect_rejected(broken, "un dormitorio sucio repetido")


## Rechaza la partida y comprueba que uno de los errores menciona `needle`.
func _expect_rejected_with(data: Dictionary, needle: String, why: String) -> void:
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_false(result.is_ok(), "se rechaza: %s" % why)
	var found: bool = false
	for error: String in result.errors:
		found = found or error.contains(needle)
	assert_true(found, "%s: %s" % [why, str(result.errors)])


func test_a_member_off_duty_or_leaving_with_a_job_is_rejected() -> void:
	var good: Dictionary = JSON.parse_string(_text(_busy_hotel()))
	assert_eq(int(_first_member(good)["job_kind"]), Job.Kind.DESK, "la recepcionista tiene su mostrador")
	var broken: Dictionary = good.duplicate(true)
	var member: Dictionary = _first_member(broken)
	member["state"] = StaffMember.State.OFF_DUTY
	member["agent_id"] = 0
	_expect_rejected_with(broken, "no puede tener tarea", "fuera de turno con tarea")
	broken = good.duplicate(true)
	_first_member(broken)["state"] = StaffMember.State.LEAVING
	_expect_rejected_with(broken, "no puede tener tarea", "saliendo con tarea")


func test_wages_accrued_past_the_clock_are_rejected() -> void:
	var good: Dictionary = JSON.parse_string(_text(_busy_hotel()))
	var hours: int = int((good["staff"] as Dictionary)["last_hour_index"])
	var broken: Dictionary = good.duplicate(true)
	(broken["staff"] as Dictionary)["last_hour_index"] = hours + 1
	_expect_rejected_with(broken, "last_hour_index", "horas devengadas que aún no han llegado")


## Un `last_hour_index` muy atrasado cobraría de golpe muchas horas de sueldo al cargar: se rechaza.
## Un atraso de hasta un día se acepta (la partida no lo genera, pero no hace daño).
func test_wages_accrued_too_far_behind_the_clock_are_rejected() -> void:
	var state := _busy_hotel()
	state.clock.total_minutes += 3.0 * 24.0 * 60.0
	state.staff.sync_clock()
	var good: Dictionary = JSON.parse_string(_text(state))
	var hours: int = int((good["staff"] as Dictionary)["last_hour_index"])
	assert_true(hours > StaffRegistry.MAX_RESTORED_HOURS_BEHIND, "el reloj va lo bastante adelantado")
	var broken: Dictionary = good.duplicate(true)
	(broken["staff"] as Dictionary)["last_hour_index"] = hours - StaffRegistry.MAX_RESTORED_HOURS_BEHIND - 1
	_expect_rejected_with(broken, "last_hour_index", "horas devengadas muy atrasadas")
	var late: Dictionary = good.duplicate(true)
	(late["staff"] as Dictionary)["last_hour_index"] = hours - StaffRegistry.MAX_RESTORED_HOURS_BEHIND
	var result: SaveGame.LoadResult = SaveGame.restore(late, _rules())
	assert_eq(result.errors, [] as Array[String], "un día de atraso se acepta")


func test_migrate_pads_only_the_old_ledger_days() -> void:
	var state := _busy_hotel(5, false)
	var good: Dictionary = JSON.parse_string(_text(state))
	good.erase("staff")
	good.erase("cleanliness")
	good.erase("piles")
	good["version"] = 2
	for size: int in [5, 7]:
		var broken: Dictionary = good.duplicate(true)
		var days: Dictionary = (broken["ledger"] as Dictionary)["days"]
		for key: String in days.keys():
			(days[key] as Array).resize(size)
		_expect_rejected_with(broken, "totales", "días del libro con %d totales" % size)


## Deja los recuentos de piezas como en las partidas de antes de los muebles (versión 3 y
## anteriores): 6 cifras (suelo, pared y puerta, nuevas y usadas).
func _as_basic_piece_counts(data: Dictionary) -> void:
	var old_slots: int = PieceKinds.BASE_COUNT * BuildItem.CONDITION_COUNT
	((data["inventory"] as Dictionary)["stock"] as Array).resize(old_slots)
	if data.has("piles"):
		for pile: Variant in (data["piles"] as Dictionary)["cells"]:
			((pile as Dictionary)["counts"] as Array).resize(old_slots)
	if data.has("staff"):
		for member: Variant in (data["staff"] as Dictionary)["members"]:
			if not ((member as Dictionary)["carrying"] as Array).is_empty():
				((member as Dictionary)["carrying"] as Array).resize(old_slots)


func _first_member(data: Dictionary) -> Dictionary:
	return ((data["staff"] as Dictionary)["members"] as Array)[0] as Dictionary


func test_random_damage_never_crashes_and_always_ends_clean() -> void:
	var good: Dictionary = JSON.parse_string(_text(_busy_hotel()))
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var rejected: int = 0
	var accepted: int = 0
	for attempt in range(120):
		var damaged: Dictionary = good.duplicate(true)
		_damage(damaged, rng, 0)
		var result: SaveGame.LoadResult = SaveGame.restore(damaged, _rules())
		assert_eq(result.is_ok(), result.errors.is_empty(), "o hay partida o hay errores, nunca ambas cosas")
		if result.is_ok():
			accepted += 1
			HotelFixture.run(result.state, 5.0) # una partida aceptada también tiene que poder seguir
		else:
			rejected += 1
	assert_true(rejected > 20, "muchos daños se detectan (%d rechazados, %d aceptados)" % [rejected, accepted])


## Estropea al azar un valor del árbol (lo borra o lo cambia por otro tipo).
func _damage(node: Variant, rng: RandomNumberGenerator, depth: int) -> void:
	var keys: Array = []
	if typeof(node) == TYPE_DICTIONARY:
		keys = (node as Dictionary).keys()
	elif typeof(node) == TYPE_ARRAY:
		keys = range((node as Array).size())
	if keys.is_empty():
		return
	var key: Variant = keys[rng.randi_range(0, keys.size() - 1)]
	var child: Variant = node[key]
	var container: bool = typeof(child) == TYPE_DICTIONARY or typeof(child) == TYPE_ARRAY
	if container and depth < 4 and rng.randf() < 0.75:
		_damage(child, rng, depth + 1)
		return
	match rng.randi_range(0, 4):
		0:
			if typeof(node) == TYPE_DICTIONARY:
				(node as Dictionary).erase(key)
			else:
				(node as Array).remove_at(key as int)
		1:
			node[key] = "basura"
		2:
			node[key] = -7
		3:
			node[key] = 1.0e30
		_:
			node[key] = null


# --- Archivos en disco -------------------------------------------------------------------------------

func test_slots_save_and_load_from_disk() -> void:
	_clean_dir()
	var state := _busy_hotel()
	assert_false(SaveGame.has_slot(SaveGame.MANUAL_SLOT, TEST_DIR))
	assert_eq(SaveGame.save_slot(state, SaveGame.MANUAL_SLOT, TEST_DIR), "")
	assert_true(SaveGame.has_slot(SaveGame.MANUAL_SLOT, TEST_DIR))
	assert_false(FileAccess.file_exists(SaveGame.slot_path(SaveGame.MANUAL_SLOT, TEST_DIR) + ".tmp"), "no queda el temporal")
	var result: SaveGame.LoadResult = SaveGame.load_slot(SaveGame.MANUAL_SLOT, _rules(), null, TEST_DIR)
	assert_true(result.is_ok())
	assert_eq(_text(result.state), _text(state))
	# Guardar encima reemplaza la partida anterior.
	HotelFixture.run(state, 30.0)
	assert_eq(SaveGame.save_slot(state, SaveGame.MANUAL_SLOT, TEST_DIR), "")
	assert_eq(_text(SaveGame.load_slot(SaveGame.MANUAL_SLOT, _rules(), null, TEST_DIR).state), _text(state))
	# Las ranuras son independientes.
	assert_false(SaveGame.has_slot(SaveGame.AUTO_SLOT, TEST_DIR))
	_clean_dir()


func test_loading_a_missing_or_damaged_file_reports_an_error() -> void:
	_clean_dir()
	var missing: SaveGame.LoadResult = SaveGame.load_slot(SaveGame.MANUAL_SLOT, _rules(), null, TEST_DIR)
	assert_false(missing.is_ok())
	assert_eq(missing.errors.size(), 1)
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	var file: FileAccess = FileAccess.open(SaveGame.slot_path(SaveGame.MANUAL_SLOT, TEST_DIR), FileAccess.WRITE)
	var text: String = _text(_busy_hotel())
	file.store_string(text.substr(0, text.length() / 2)) # un archivo cortado por la mitad
	file.close()
	var damaged: SaveGame.LoadResult = SaveGame.load_slot(SaveGame.MANUAL_SLOT, _rules(), null, TEST_DIR)
	assert_false(damaged.is_ok())
	assert_true(damaged.errors.size() >= 1)
	_clean_dir()


## Dónde empiezan a diferir dos textos (para mensajes de fallo cortos).
func _diff(a: String, b: String) -> String:
	var lines_a: PackedStringArray = a.split("\n")
	var lines_b: PackedStringArray = b.split("\n")
	for i in range(mini(lines_a.size(), lines_b.size())):
		if lines_a[i] != lines_b[i]:
			var context: Array[String] = []
			for j in range(maxi(i - 6, 0), i):
				context.append(lines_a[j].strip_edges())
			return "línea %d: '%s' != '%s' (antes: %s)" % [i, lines_a[i].strip_edges(), lines_b[i].strip_edges(), " ".join(context)]
	return "longitudes distintas: %d y %d líneas" % [lines_a.size(), lines_b.size()]


# --- Exterior ---------------------------------------------------------------------------------------

## Un hotel sobre el césped con una puerta a la calle, huéspedes llegando por la acera y, como en el
## juego real, personal exigido: una recepcionista (de 08 a 16) que también llega por la acera.
func _street_hotel() -> GameState:
	var state := GameState.new_hotel_game(_rules())
	state.guests.set_seed(9)
	state.wander.set_seed(9)
	state.spawner.set_seed(9)
	var reception := Rect2i(Vector2i(8, 22), Vector2i(4, 3))
	var bedroom := Rect2i(Vector2i(14, 22), Vector2i(3, 2))
	state.build.build_room(reception, 0)
	state.build.build_room(bedroom, 0)
	state.build.place_door(Edge.from_side(Vector2i(9, 24), Edge.Side.SOUTH), 0)
	state.build.place_door(Edge.from_side(Vector2i(15, 23), Edge.Side.SOUTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(reception.position, 0).id, GuestRegistry.RECEPTION_TYPE)
	state.rooms.set_room_type(state.rooms.get_room_at(bedroom.position, 0).id, GuestRegistry.BEDROOM_TYPE)
	assert_true(HotelFixture.furnish(state, state.rooms.get_room_at(reception.position, 0)))
	assert_true(HotelFixture.furnish(state, state.rooms.get_room_at(bedroom.position, 0)))
	state.staff.hire(RECEPTIONIST)
	HotelFixture.run(state, 200.0)
	return state


func test_terrain_is_saved_and_the_street_hotel_continues_identically() -> void:
	var state := _street_hotel()
	assert_true(state.guests.total_arrived >= 1, "ya han llegado huéspedes por la calle")
	assert_true(state.guests.total_checked_in >= 1, "la recepcionista ya ha atendido a alguno")
	var loaded: GameState = _reload(state)
	assert_eq(loaded.grid.get_terrain_type(Vector2i(4, 2), 0).id, TerrainGenerator.GRASS)
	assert_eq(loaded.grid.get_terrain_type(Vector2i(4, 29), 0).id, TerrainGenerator.SIDEWALK)
	assert_eq(loaded.grid.get_terrain_type(Vector2i(4, 31), 0).id, TerrainGenerator.STREET)
	assert_eq(loaded.entrances.get_valid(0), state.entrances.get_valid(0))
	assert_true(_text(loaded) == _text(state), _diff(_text(state), _text(loaded)))
	for step in range(40):
		state.tick(5.0)
		loaded.tick(5.0)
	assert_true(_text(loaded) == _text(state), "tras seguir jugando: " + _diff(_text(state), _text(loaded)))


func test_the_terrain_palette_survives_a_reordered_catalog() -> void:
	var state := _street_hotel()
	var data: Dictionary = JSON.parse_string(_text(state))
	# El archivo se escribió con otro orden de terrenos: la paleta lo traduce.
	var grid_data: Dictionary = data["grid"]
	grid_data["terrain_palette"] = ["none", "grass", "sidewalk", "street"]
	var layer: Dictionary = (grid_data["levels"] as Dictionary)["0"]
	var bytes: PackedByteArray = Marshalls.base64_to_raw(layer["terrain"])
	for i in range(bytes.size()):
		bytes[i] = [0, 3, 2, 1][bytes[i]] # el índice del catálogo actual -> el del orden antiguo
	layer["terrain"] = Marshalls.raw_to_base64(bytes)
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_true(result.is_ok(), str(result.errors))
	assert_eq(result.state.grid.get_terrain_type(Vector2i(4, 2), 0).id, TerrainGenerator.GRASS)
	assert_eq(result.state.grid.get_terrain_type(Vector2i(4, 29), 0).id, TerrainGenerator.SIDEWALK)
	assert_eq(result.state.grid.get_terrain_type(Vector2i(4, 31), 0).id, TerrainGenerator.STREET)


func test_a_terrain_that_no_longer_exists_becomes_no_terrain_with_a_warning() -> void:
	var state := _street_hotel()
	var data: Dictionary = JSON.parse_string(_text(state))
	((data["grid"] as Dictionary)["terrain_palette"] as Array)[3] = "lava"
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_true(result.is_ok())
	assert_eq(result.warnings.size(), 1)
	assert_true(result.warnings[0].contains("lava"))
	assert_eq(result.state.grid.get_terrain_index(Vector2i(4, 2), 0), 0)
	assert_eq(result.state.grid.get_terrain_type(Vector2i(4, 29), 0).id, TerrainGenerator.SIDEWALK, "el resto se conserva")


func test_a_version_1_game_loads_without_terrain() -> void:
	var state := _busy_hotel() # sin terreno: como las partidas de la versión 1
	var data: Dictionary = JSON.parse_string(_text(state))
	data["version"] = 1
	_as_basic_piece_counts(data)
	var grid_data: Dictionary = data["grid"]
	grid_data.erase("terrain_palette")
	((grid_data["levels"] as Dictionary)["0"] as Dictionary).erase("terrain")
	var result: SaveGame.LoadResult = SaveGame.restore(data, _rules())
	assert_true(result.is_ok(), str(result.errors))
	assert_eq(result.state.grid.get_terrain_index(Vector2i(4, 2), 0), 0)
	assert_eq(result.state.guests.get_guest_count(), state.guests.get_guest_count())
	assert_eq(result.state.entrances.get_all(0), state.entrances.get_all(0), "las entradas antiguas se conservan")


func test_a_version_2_game_needs_its_terrain_data() -> void:
	var data: Dictionary = JSON.parse_string(_text(_street_hotel()))
	var broken: Dictionary = data.duplicate(true)
	(broken["grid"] as Dictionary).erase("terrain_palette")
	_expect_rejected(broken, "sin paleta de terrenos")
	broken = data.duplicate(true)
	((broken["grid"] as Dictionary)["levels"] as Dictionary)["0"].erase("terrain")
	_expect_rejected(broken, "sin los terrenos del nivel")
	broken = data.duplicate(true)
	((broken["grid"] as Dictionary)["terrain_palette"] as Array).pop_back() # la paleta es más corta que los índices
	_expect_rejected(broken, "índices de terreno que la paleta no explica")


# --- Estrellas (versión 6) --------------------------------------------------------------------------

## Hotel de prueba con el catálogo real de estrellas, un baño público y una recepcionista: cumple las
## metas de la 1.ª estrella salvo la del primer huésped atendido.
func _star_hotel(seed_value: int = 13, auto_arrivals: bool = false) -> GameState:
	var state := HotelFixture.build(1, seed_value, auto_arrivals, _rules(), null, null, StarLevels.load_default())
	HotelFixture.add_public_bath(state)
	state.staff.hire(RECEPTIONIST)
	state.rooms.refresh()
	return state


func test_stars_round_trip() -> void:
	var state := _star_hotel()
	state.guests.total_left_happy = 1
	state.stars.update()
	assert_eq(state.stars.get_stars(), 1, "la 1.ª estrella")
	state.guests.total_left_happy = 10
	state.ledger.record(Ledger.Category.STAY_FINAL, 120, "liquidación")
	state.stars.update()
	assert_true(state.stars.is_goal_done(1), "10 huéspedes atendidos")
	assert_false(state.stars.is_goal_done(0))
	var saved: Dictionary = SaveGame.serialize(state)
	assert_eq(saved["version"], SaveGame.VERSION)
	assert_eq(saved["stars"], {"enabled": true, "stars": 1, "done": [1], "best_day_income": 120})
	var loaded: GameState = _reload(state)
	assert_true(loaded.stars.enabled)
	assert_eq(loaded.stars.get_stars(), 1)
	assert_true(loaded.stars.is_goal_done(1))
	assert_eq(loaded.stars.best_day_income(), 120)
	assert_false(loaded.build.stars_provider.is_null(), "el bloqueo sigue activo")
	assert_true(_text(loaded) == _text(state), _diff(_text(state), _text(loaded)))


func test_a_game_without_stars_loads_without_stars() -> void:
	var loaded: GameState = _reload(_busy_hotel(5, false))
	assert_false(loaded.stars.enabled)
	assert_true(loaded.build.stars_provider.is_null())


func test_a_loaded_game_with_stars_continues_exactly_like_the_original() -> void:
	var state := _star_hotel(17, true)
	HotelFixture.run(state, 60.0)
	assert_eq(state.stars.get_stars(), 0, "aún nadie ha terminado su estancia")
	var loaded: GameState = _reload(state)
	var earned: Array[int] = [0, 0]
	state.stars.star_earned.connect(func(stars: int) -> void: earned[0] = stars)
	loaded.stars.star_earned.connect(func(stars: int) -> void: earned[1] = stars)
	for step in range(400):
		state.tick(1.0)
		loaded.tick(1.0)
		_shorten_stays(state)
		_shorten_stays(loaded)
		assert_eq(earned[1], earned[0], "paso %d: ganan la estrella a la vez" % step)
		if earned[0] > 0:
			break
	assert_eq(earned[0], 1, "la 1.ª estrella se gana tras cargar")
	assert_true(_text(loaded) == _text(state), _diff(_text(state), _text(loaded)))


## Una partida de la versión 5 (sin la sección `stars` y con 8 totales por día en el libro).
func _as_version_5(state: GameState) -> Dictionary:
	var data: Dictionary = JSON.parse_string(_text(state))
	data.erase("stars")
	data["version"] = 5
	var days: Dictionary = (data["ledger"] as Dictionary)["days"]
	for key: String in days.keys():
		(days[key] as Array).resize(8)
	return data


func test_a_version_5_game_gets_its_stars_recognized() -> void:
	var state := _star_hotel()
	state.guests.total_left_happy = 1
	state.ledger.record(Ledger.Category.STAY_DEPOSIT, 90, "anticipo")
	var result: SaveGame.LoadResult = SaveGame.restore(_as_version_5(state), _rules(), null, null, null, null)
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	var loaded: GameState = result.state
	assert_true(loaded.stars.enabled, "las partidas de antes juegan con estrellas")
	assert_eq(loaded.stars.get_stars(), 1)
	assert_eq(loaded.stars.best_day_income(), 90, "el mejor día sale de todo el libro")
	assert_true(result.warnings.has(SaveGame.STARS_MIGRATION_WARNING_FORMAT % 1), str(result.warnings))
	for day: int in loaded.ledger.get_days():
		assert_eq(loaded.ledger.get_day_total(day, Ledger.Category.AWARD), 0, "sin premios")
	assert_eq(loaded.ledger.balance, state.ledger.balance)
	var saved: Dictionary = SaveGame.serialize(loaded)
	assert_false((saved["stars"] as Dictionary).has("recognize"), "solo la pone la migración")


func test_a_version_5_game_without_stars_to_recognize_has_no_warning() -> void:
	var result: SaveGame.LoadResult = SaveGame.restore(_as_version_5(_busy_hotel(5, false)), _rules())
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	assert_true(result.state.stars.enabled)
	assert_eq(result.state.stars.get_stars(), 0)
	for warning: String in result.warnings:
		assert_false(warning.contains("estrella"), warning)


func test_migrate_pads_the_version_5_ledger_days() -> void:
	var data: Dictionary = _as_version_5(_busy_hotel(5, false))
	var days: Dictionary = (data["ledger"] as Dictionary)["days"]
	for key: String in days.keys():
		(days[key] as Array).resize(7)
	_expect_rejected_with(data, "totales", "días del libro con 7 totales en una versión 5")


func test_broken_stars_are_rejected() -> void:
	var good: Dictionary = JSON.parse_string(_text(_star_hotel()))
	var cases: Array = [
		["stars", -1, "estrellas negativas"],
		["stars", 6, "más de 5 estrellas"],
		["stars", "dos", "estrellas que no son un número"],
		["done", [0, 0], "meta repetida"],
		["done", [-1], "meta negativa"],
		["done", "x", "done no es una lista"],
		["best_day_income", -1, "mejor día negativo"],
		["enabled", 1, "enabled no es true o false"],
	]
	for case: Array in cases:
		var broken: Dictionary = good.duplicate(true)
		(broken["stars"] as Dictionary)[case[0]] = case[1]
		_expect_rejected(broken, case[2])
	var missing: Dictionary = good.duplicate(true)
	missing.erase("stars")
	_expect_rejected(missing, "falta la sección de estrellas")


func test_more_stars_than_levels_are_trimmed_with_a_warning() -> void:
	var state := _star_hotel()
	var small := StarLevels.parse('''{"star_levels": [
		{"name": "A", "reward": 1, "goals": [{"kind": "guests_served", "target": 1}]},
		{"name": "B", "reward": 1, "goals": [{"kind": "guests_served", "target": 5}]}]}''')
	var progress := StarProgress.new(small, state.rooms, state.guests, state.staff, state.reputation,
			state.ledger, state.clock, state.grid, state.guest_rules)
	var reader := SaveReader.new()
	progress.restore({"enabled": true, "stars": 4, "done": [0], "best_day_income": 0}, reader)
	assert_true(reader.is_ok(), str(reader.errors))
	assert_eq(progress.get_stars(), 2)
	assert_false(progress.is_goal_done(0), "sin marcas")
	assert_eq(reader.warnings.size(), 1, str(reader.warnings))
	# Una meta tachada que la siguiente estrella ya no tiene se quita.
	reader = SaveReader.new()
	progress.restore({"enabled": true, "stars": 1, "done": [0, 3], "best_day_income": 0}, reader)
	assert_true(reader.is_ok(), str(reader.errors))
	assert_eq(progress.get_stars(), 1)
	assert_true(progress.is_goal_done(0))
	assert_false(progress.is_goal_done(3))
	assert_eq(reader.warnings.size(), 1, str(reader.warnings))
