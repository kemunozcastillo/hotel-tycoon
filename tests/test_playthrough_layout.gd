extends TestCase
## Los planos y la estrategia de las partidas simuladas (tests/tools/): sin gastar dinero ni avanzar
## el reloj, la estrategia construye el hotel entero y todo queda operativo.

const Layout := preload("res://tests/tools/playthrough_layout.gd")
const Strategy := preload("res://tests/tools/playthrough_strategy.gd")


func _free_game() -> GameState:
	return GameState.new_hotel_game(EconomyRules.without_costs(), StaffRules.not_required(), null,
			StarLevels.disabled())


func _build_all(strategy_name: String) -> GameState:
	var state := _free_game()
	var strategy: RefCounted = Strategy.create(strategy_name)
	strategy.reserve = -1000000 # sin dinero: nunca espera a tener saldo
	for _i in range(80):
		strategy.decide(state)
	state.rooms.refresh()
	return state


func _operational(state: GameState, type_id: StringName) -> int:
	var count: int = 0
	for room: Room in state.rooms.get_rooms(0):
		if room.type_id == type_id and state.rooms.get_status(room).is_operational():
			count += 1
	return count


func test_slots_do_not_overlap() -> void:
	var seen: Dictionary = {}
	for slot: Vector2i in Layout.slot_order():
		var rect: Rect2i = Layout.slot_rect(slot.x, slot.y, 6)
		for x in range(rect.position.x, rect.end.x):
			for y in range(rect.position.y, rect.end.y):
				assert_false(seen.has(Vector2i(x, y)), "celda repetida %s" % str(Vector2i(x, y)))
				seen[Vector2i(x, y)] = true
		assert_true(rect.position.y >= 0 and rect.end.y <= Layout.RECEPTION_RECT.position.y, "ranura dentro del césped")


func test_furniture_site_finds_mirrored_bed() -> void:
	var bed: FurnitureType = FurnitureCatalog.load_default().get_type(&"bed")
	var footprint: Array[Vector2i] = [Vector2i(19, 21), Vector2i(19, 22)]
	var use: Array[Vector2i] = [Vector2i(18, 21), Vector2i(18, 22)]
	var site: Array = Layout.furniture_site(bed, footprint, use)
	assert_eq(site.size(), 2)
	assert_eq(bed.use_cells(site[0], site[1]), use)


func test_basic_strategy_builds_operational_hotel() -> void:
	var state := _build_all("basica")
	assert_eq(_operational(state, GuestRegistry.RECEPTION_TYPE), 1, "recepción operativa")
	assert_true(state.guests.is_reception_reachable(0), "se llega a la recepción desde la acera")
	assert_eq(_operational(state, GuestRegistry.BEDROOM_TYPE), 14, "14 dormitorios operativos")
	assert_eq(_operational(state, BathroomFinder.BATHROOM_TYPE), 3, "3 baños operativos")


func test_comfort_strategy_reaches_luxury() -> void:
	var state := _build_all("confort")
	assert_eq(_operational(state, GuestRegistry.BEDROOM_TYPE), 14, "14 dormitorios operativos")
	var bedroom: RoomType = state.room_types.get_type(GuestRegistry.BEDROOM_TYPE)
	for room: Room in state.rooms.get_rooms(0):
		if room.type_id != GuestRegistry.BEDROOM_TYPE:
			continue
		var comfort: int = RoomComfort.of(room, bedroom, state.grid, state.rooms, true)
		var level: RoomType.ComfortLevel = bedroom.comfort_level_for(comfort)
		assert_true(level != null and level.name == "Lujosa", "dormitorio %d lujoso (confort %d)" % [room.id, comfort])
