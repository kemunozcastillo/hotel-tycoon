extends TestCase
## Pruebas de los muebles exigidos por un tipo de habitación y de su utilidad (se llega a sus puntos
## de uso andando por dentro de la habitación).

const MAP := Vector2i(30, 14)

const TYPES_JSON := """{"room_types": [
	{"id": "reception", "name": "Recepción", "min_area": 4, "min_doors": 1, "required_furniture": {"desk": 1}},
	{"id": "bedroom", "name": "Dormitorio", "min_area": 4, "min_doors": 1, "required_furniture": {"bed": 1}}
]}"""


func _state() -> GameState:
	var state := GameState.new(MAP, RoomTypeCatalog.parse(TYPES_JSON))
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP), 0)
	return state


## Construye una habitación con una puerta y le pone tipo.
func _room(state: GameState, rect: Rect2i, door_cell: Vector2i, side: Edge.Side, type_id: StringName) -> Room:
	state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(door_cell, side), 0)
	var room: Room = state.rooms.get_room_at(rect.position, 0)
	state.rooms.set_room_type(room.id, type_id)
	return room


func _furniture_check(state: GameState, room: Room) -> RoomCheck:
	var status: RoomStatus = state.rooms.get_status(state.rooms.get_room(room.id))
	for check: RoomCheck in status.checks:
		if check.kind == RoomCheck.Kind.REQUIRED_FURNITURE:
			return check
	return null


func test_reception_without_desk_fails_requirement() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(8, 2, 4, 3), Vector2i(8, 3), Edge.Side.WEST, &"reception")
	var check: RoomCheck = _furniture_check(state, room)
	assert_eq(check.furniture_id, &"desk")
	assert_eq(check.present, 0)
	assert_eq(check.actual, 0)
	assert_eq(check.required, 1)
	assert_false(check.passed)


func test_reception_with_reachable_desk_passes() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(8, 2, 4, 3), Vector2i(8, 3), Edge.Side.WEST, &"reception")
	assert_true(state.build.place_furniture(&"desk", Vector2i(10, 3), 0, 0))
	var check: RoomCheck = _furniture_check(state, room)
	assert_eq(check.present, 1)
	assert_eq(check.actual, 1)
	assert_true(check.passed)


func test_desk_cutting_small_reception_in_two_is_not_usable() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(2, 2, 2, 3), Vector2i(2, 2), Edge.Side.NORTH, &"reception")
	assert_true(state.build.place_furniture(&"desk", Vector2i(2, 3), 0, 0))
	var check: RoomCheck = _furniture_check(state, room)
	assert_eq(check.present, 1)
	assert_eq(check.actual, 0)
	assert_false(check.passed)
	var item: PlacedFurniture = state.grid.get_furniture_at(Vector2i(2, 3), 0)
	var reachable: Dictionary = RoomFurniture.reachable_cells(room, state.grid)
	assert_false(RoomFurniture.is_usable(item, reachable, state.grid))


func test_bed_unreachable_from_door_is_not_usable() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(3, 9, 3, 3), Vector2i(3, 9), Edge.Side.NORTH, &"bedroom")
	assert_true(state.build.place_furniture(&"bed", Vector2i(5, 10), 2, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(4, 9), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(3, 10), 0, 0))
	var check: RoomCheck = _furniture_check(state, room)
	assert_eq(check.present, 1)
	assert_eq(check.actual, 0)
	assert_false(check.passed)


func test_wall_between_bed_and_its_spot_makes_it_unusable() -> void:
	var state: GameState = HotelFixture.build(1)
	assert_true(state.grid.get_furniture_at(Vector2i(5, 9), 0) != null, "el hotel de prueba trae la cama en (5,9)")
	var bedroom: Room = HotelFixture.bedroom(state, 0)
	assert_eq(RoomFurniture.usable_of_type(bedroom, state.grid, &"bed").size(), 1, "antes de las paredes se usa")
	for cell: Vector2i in [Vector2i(5, 9), Vector2i(5, 10)]:
		assert_true(state.build.place_wall(Edge.between(cell, cell + Vector2i.LEFT), 0))
	var room: Room = state.rooms.get_room_at(Vector2i(5, 9), 0)
	assert_eq(RoomFurniture.furniture_in(room, state.grid).size(), 1, "la cama sigue en su habitación")
	assert_eq(RoomFurniture.usable_of_type(room, state.grid, &"bed").size(), 0)


func test_furniture_change_emits_room_changed_on_refresh() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(8, 2, 4, 3), Vector2i(8, 3), Edge.Side.WEST, &"reception")
	var other: Room = _room(state, Rect2i(3, 9, 3, 2), Vector2i(3, 9), Edge.Side.NORTH, &"bedroom")
	state.rooms.refresh()
	var ids: Array[int] = []
	state.rooms.room_changed.connect(func(changed: Room) -> void: ids.append(changed.id))
	state.build.place_furniture(&"desk", Vector2i(10, 3), 0, 0)
	state.build.place_furniture(&"plant", Vector2i(11, 2), 0, 0)
	assert_eq(ids.size(), 0, "no emite hasta refresh")
	state.rooms.refresh()
	assert_eq(ids, [room.id], "una sola vez, solo la habitación con muebles")
	state.rooms.refresh()
	assert_eq(ids.size(), 1)
	assert_true(other.id != room.id)


func test_unknown_required_furniture_is_dropped_with_warning() -> void:
	var catalog := RoomTypeCatalog.parse("""{"room_types": [
		{"id": "x", "name": "X", "required_furniture": {"desk": 1, "ghost": 2}}]}""")
	assert_eq(catalog.warnings.size(), 0)
	var state := GameState.new(MAP, catalog)
	assert_eq(state.room_types.get_type(&"x").required_furniture.keys(), [&"desk"])
	assert_eq(state.room_types.warnings.size(), 1)
	assert_true("ghost" in state.room_types.warnings[0])


func test_required_furniture_checks_are_alphabetical() -> void:
	var catalog := RoomTypeCatalog.parse("""{"room_types": [
		{"id": "x", "name": "X", "required_furniture": {"toilet": 1, "sink": 1, "bed": 1, "wardrobe": 1}}]}""")
	var state := GameState.new(MAP, catalog)
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP), 0)
	var room: Room = _room(state, Rect2i(3, 9, 3, 3), Vector2i(3, 9), Edge.Side.NORTH, &"x")
	var ids: Array[StringName] = []
	for check: RoomCheck in state.rooms.get_status(room).checks:
		if check.kind == RoomCheck.Kind.REQUIRED_FURNITURE:
			ids.append(check.furniture_id)
	assert_eq(ids, [&"bed", &"sink", &"toilet", &"wardrobe"] as Array[StringName])


func test_open_use_cells_and_counts_from_a_precomputed_list() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(3, 9, 3, 2), Vector2i(3, 9), Edge.Side.NORTH, &"bedroom")
	assert_true(state.build.place_furniture(&"bed", Vector2i(5, 9), 2, 0))
	var items: Array[PlacedFurniture] = RoomFurniture.furniture_in(room, state.grid)
	var reachable: Dictionary = RoomFurniture.reachable_cells(room, state.grid)
	assert_eq(RoomFurniture.open_use_cells(items[0], reachable, state.grid), [Vector2i(4, 9), Vector2i(4, 10)] as Array[Vector2i])
	assert_eq(RoomFurniture.count_in(items, reachable, state.grid, &"bed"), Vector2i(1, 1))
	assert_eq(RoomFurniture.count_in(items, reachable, state.grid, &"desk"), Vector2i(0, 0))
	# Una pared entre la cama y uno de sus puntos de uso deja solo el otro.
	state.build.place_wall(Edge.between(Vector2i(4, 10), Vector2i(5, 10)), 0)
	reachable = RoomFurniture.reachable_cells(room, state.grid)
	assert_eq(RoomFurniture.open_use_cells(items[0], reachable, state.grid), [Vector2i(4, 9)] as Array[Vector2i])
	assert_eq(RoomFurniture.count_in(items, {}, state.grid, &"bed"), Vector2i(1, 0), "sin nada alcanzable no se usa")


func test_desk_reachable_only_from_the_front_says_no_se_llega_detras() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(8, 2, 4, 3), Vector2i(8, 3), Edge.Side.WEST, &"reception")
	# Mostrador en (10,3)-(11,3): cliente en (10,4) y empleado en (10,2), encerrado entre dos plantas.
	assert_true(state.build.place_furniture(&"desk", Vector2i(10, 3), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(9, 2), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(11, 2), 0, 0))
	var check: RoomCheck = _furniture_check(state, room)
	assert_eq(check.present, 1)
	assert_eq(check.actual, 0)
	assert_false(check.passed)
	assert_true(check.staff_side_blocked, "se llega delante pero no detrás")
	assert_eq(RoomTexts.problem_text(check), "Mostrador: no se llega detrás")
	assert_eq(RoomTexts.requirement_text(check), "Mostrador: 0/1 (no se llega detrás)")


func test_desk_unreachable_from_the_front_keeps_the_generic_text() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(2, 2, 2, 3), Vector2i(2, 2), Edge.Side.NORTH, &"reception")
	assert_true(state.build.place_furniture(&"desk", Vector2i(2, 3), 0, 0))
	var check: RoomCheck = _furniture_check(state, room)
	assert_false(check.passed)
	assert_false(check.staff_side_blocked, "detrás se llega; lo que falla es el lado del cliente")
	assert_eq(RoomTexts.problem_text(check), "No se llega al mostrador")
	assert_eq(RoomTexts.requirement_text(check), "Mostrador: 0/1")


## Resumen comparable de un estado: tipo, resultado y valores de cada comprobación.
func _summary(status: RoomStatus) -> String:
	var parts: Array[String] = []
	for check: RoomCheck in status.checks:
		parts.append("%d:%s:%d/%d:%d:%s" % [check.kind, check.passed, check.actual, check.required, check.present,
				check.staff_side_blocked])
	return ",".join(parts)


## El estado guardado coincide con calcularlo de nuevo.
func _assert_fresh(state: GameState, room_id: int, where: String) -> RoomStatus:
	var room: Room = state.rooms.get_room(room_id)
	var status: RoomStatus = state.rooms.get_status(room)
	var fresh: RoomStatus = RoomValidator.evaluate(room, state.rooms.get_type_of(room), state.grid)
	assert_eq(_summary(status), _summary(fresh), where)
	return status


func test_status_is_cached_until_the_map_or_the_type_changes() -> void:
	var state := _state()
	var id: int = _room(state, Rect2i(8, 2, 4, 3), Vector2i(8, 3), Edge.Side.WEST, &"reception").id
	var empty: RoomStatus = _assert_fresh(state, id, "sin mostrador")
	assert_false(empty.is_operational())
	assert_true(state.rooms.get_status(state.rooms.get_room(id)) == empty, "sin cambios, el mismo objeto")

	# Poner un mueble.
	assert_true(state.build.place_furniture(&"desk", Vector2i(10, 3), 0, 0))
	var with_desk: RoomStatus = _assert_fresh(state, id, "con mostrador")
	assert_true(with_desk != empty, "un mueble nuevo lo recalcula")
	assert_true(with_desk.is_operational())
	assert_true(state.rooms.get_status(state.rooms.get_room(id)) == with_desk)

	# Quitarlo.
	var desk: PlacedFurniture = state.grid.get_furniture_at(Vector2i(10, 3), 0)
	assert_true(state.build.remove_furniture(desk.id))
	var removed: RoomStatus = _assert_fresh(state, id, "sin el mostrador")
	assert_true(removed != with_desk, "quitar un mueble lo recalcula")
	assert_false(removed.is_operational())

	# Una pared entre el mostrador y su punto de uso (la habitación no cambia de forma).
	assert_true(state.build.place_furniture(&"desk", Vector2i(10, 3), 0, 0))
	var again: RoomStatus = _assert_fresh(state, id, "otra vez con mostrador")
	assert_true(again.is_operational())
	assert_true(state.build.place_wall(Edge.between(Vector2i(10, 3), Vector2i(10, 4)), 0))
	var walled: RoomStatus = _assert_fresh(state, id, "con la pared")
	assert_true(walled != again, "una pared lo recalcula")
	assert_false(walled.is_operational())

	# Cambiar el tipo no sube la revisión del mapa, pero el estado es otro.
	var revision: int = state.grid.revision
	assert_true(state.rooms.set_room_type(id, &"bedroom"))
	assert_eq(state.grid.revision, revision)
	var as_bedroom: RoomStatus = _assert_fresh(state, id, "como dormitorio")
	assert_true(as_bedroom != walled, "otro tipo, otro estado")
	assert_eq(as_bedroom.get_first_failed().furniture_id, &"bed")
	assert_true(state.rooms.set_room_type(id, &"reception"))
	assert_true(_assert_fresh(state, id, "otra vez recepción") != as_bedroom)
	assert_true(state.rooms.set_room_type(id, &""))
	assert_true(state.rooms.get_status(state.rooms.get_room(id)) == null, "sin tipo no hay estado")


func test_status_of_a_new_room_object_is_not_reused() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(8, 2, 4, 3), Vector2i(8, 3), Edge.Side.WEST, &"reception")
	var before: RoomStatus = state.rooms.get_status(room)
	assert_eq(before.checks[1].kind, RoomCheck.Kind.MIN_DOORS)
	assert_eq(before.checks[1].actual, 1)
	# Otra puerta crea otro objeto Room con el mismo id.
	assert_true(state.build.place_door(Edge.from_side(Vector2i(11, 3), Edge.Side.EAST), 0))
	var changed: Room = state.rooms.get_room(room.id)
	assert_true(changed != room)
	var after: RoomStatus = _assert_fresh(state, room.id, "con dos puertas")
	assert_true(after != before)
	assert_eq(after.checks[1].actual, 2)


func test_open_spot_is_cached_until_the_map_changes() -> void:
	var state: GameState = HotelFixture.build(1)
	var room: Room = HotelFixture.bedroom(state, 0)
	var spot: RoomFurniture.Spot = RoomFurniture.first_open_spot(room, state.grid, &"bed")
	assert_eq(spot.cell, Vector2i(4, 9))
	assert_true(spot.item != null and spot.usable == spot.item)
	assert_true(RoomFurniture.first_open_spot(room, state.grid, &"bed") == spot, "sin cambios, el mismo")
	assert_eq(RoomFurniture.first_open_spot(room, state.grid, &"desk").cell, RoomFurniture.NO_CELL)
	# Una pared entre la cama y su primer punto de uso: queda el otro.
	assert_true(state.build.place_wall(Edge.between(Vector2i(4, 9), Vector2i(5, 9)), 0))
	var moved: RoomFurniture.Spot = RoomFurniture.first_open_spot(state.rooms.get_room(room.id), state.grid, &"bed")
	assert_true(moved != spot)
	assert_eq(moved.cell, Vector2i(4, 10))
	assert_eq(GuestRegistry.bed_use_cell(state.rooms.get_room(room.id), state.grid), Vector2i(4, 10))
	assert_eq(GuestRegistry.bed_rest_cell(state.rooms.get_room(room.id), state.grid), Vector2i(5, 10))


func test_furniture_in_only_looks_at_the_room() -> void:
	var state := _state()
	var room: Room = _room(state, Rect2i(3, 9, 3, 3), Vector2i(3, 9), Edge.Side.NORTH, &"bedroom")
	assert_true(state.build.place_furniture(&"bed", Vector2i(5, 9), 2, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(3, 11), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(20, 3), 0, 0), "fuera de la habitación")
	var items: Array[PlacedFurniture] = RoomFurniture.furniture_in(room, state.grid)
	assert_eq(items.size(), 2, "la cama (dos celdas) cuenta una vez y la planta de fuera no")
	assert_true(items[0].id < items[1].id, "por id")
	assert_eq(items[0].type.id, &"bed")
