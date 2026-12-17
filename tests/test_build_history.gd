extends TestCase
## Pruebas del historial de construcción (`BuildHistory`): qué anota cada orden, los grupos (un trazo
## de pincel = un paso), el máximo de registros y la pila de rehacer.

const MAP_SIZE := Vector2i(24, 16)
const FLOOR := BuildItem.Kind.FLOOR
const USED := BuildItem.Condition.USED
const CELL := Vector2i(2, 2)
const STORAGE_RECT := Rect2i(Vector2i(16, 2), Vector2i(2, 2))


func _rules(start: int = 1000, limited: bool = false) -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = start
	rules.limited_storage = limited
	return rules


func _state(start: int = 1000, staffed: bool = false, limited: bool = false) -> GameState:
	var staff: StaffRules = HotelFixture.staffed_rules() if staffed else null
	return GameState.new(MAP_SIZE, null, _rules(start, limited), null, staff)


func _build_storage(state: GameState) -> void:
	state.build.build_room(STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STORAGE_RECT.position, Edge.Side.NORTH), 0)
	var room: Room = state.rooms.get_room_at(STORAGE_RECT.position, 0)
	state.rooms.set_room_type(room.id, &"storage")


# --- Anotar -----------------------------------------------------------------------------------

func test_each_order_records_its_changes() -> void:
	var state := _state()
	assert_false(state.build.history.can_undo(), "empieza vacío")
	state.build.place_floor(CELL, 0)
	assert_true(state.build.history.can_undo())
	var record: BuildHistory.BuildRecord = state.build.history.peek_undo()
	assert_eq(record.changes.size(), 1)
	var change: BuildHistory.BuildChange = record.changes[0]
	assert_eq(change.kind, BuildHistory.BuildChange.Kind.FLOOR)
	assert_eq(change.cell, CELL)
	assert_eq(change.floor_before, CellTypes.FloorType.NONE)
	assert_eq(change.floor_after, CellTypes.FloorType.BASIC)
	assert_false(change.from_stock)
	assert_eq(record.describe(state.piece_kinds), "1 suelo")


func test_edges_record_before_and_after() -> void:
	var state := _state()
	var edge: Edge = Edge.from_side(CELL, Edge.Side.NORTH)
	state.build.place_wall(edge, 0)
	state.build.place_door(edge, 0)
	var change: BuildHistory.BuildChange = state.build.history.peek_undo().changes[0]
	assert_eq(change.kind, BuildHistory.BuildChange.Kind.EDGE)
	assert_eq(change.edge_before, CellTypes.EdgeType.WALL)
	assert_eq(change.edge_after, CellTypes.EdgeType.DOOR)


func test_noop_orders_are_not_recorded() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.build.place_floor(CELL, 0)
	assert_eq(state.build.history.undo_count(), 1)


func test_failed_order_is_not_recorded() -> void:
	var state := _state(5)
	state.build.place_floor(CELL, 0)
	assert_false(state.build.history.can_undo())


func test_group_makes_one_record() -> void:
	var state := _state()
	state.build.begin_group()
	assert_true(state.build.is_grouping())
	for x in range(5):
		state.build.place_floor(Vector2i(x, 3), 0)
	assert_false(state.build.history.can_undo(), "hasta cerrar el grupo no se apila")
	state.build.end_group()
	assert_false(state.build.is_grouping())
	assert_eq(state.build.history.undo_count(), 1)
	assert_eq(state.build.history.peek_undo().changes.size(), 5)
	assert_eq(state.build.history.peek_undo().describe(state.piece_kinds), "5 suelos")


func test_empty_group_is_not_recorded() -> void:
	var state := _state()
	state.build.begin_group()
	state.build.end_group()
	assert_false(state.build.history.can_undo())


func test_new_order_clears_redo() -> void:
	var state := _state()
	state.build.history.push_redo(BuildHistory.BuildRecord.new())
	assert_true(state.build.history.can_redo())
	state.build.place_floor(CELL, 0)
	assert_false(state.build.history.can_redo())


func test_history_keeps_at_most_50() -> void:
	var state := _state(100000)
	for i in range(BuildHistory.MAX_RECORDS + 1):
		state.build.place_floor(Vector2i(i % 20, i / 20), 0)
	assert_eq(state.build.history.undo_count(), BuildHistory.MAX_RECORDS)
	# La más antigua (celda 0,0) ya no está: la primera que queda es la (1,0).
	var records: Array[BuildHistory.BuildRecord] = state.build.history.get_undo_records()
	assert_eq(records[0].changes[0].cell, Vector2i(1, 0))


func test_records_stock_and_piles() -> void:
	var state := _state(1000, true, true)
	_build_storage(state)
	state.inventory.add(FLOOR, USED)
	state.build.place_floor(CELL, 0)
	assert_true(state.build.history.peek_undo().changes[0].from_stock, "salió del inventario")
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	state.build.remove_floor(CELL, 0)
	var change: BuildHistory.BuildChange = state.build.history.peek_undo().changes[0]
	assert_true(change.piled, "quedó en un montón")
	assert_eq(change.pile_cell, CELL)


func test_demolish_records_furniture_and_floor_in_execution_order() -> void:
	var state := _state(100000)
	var rect := Rect2i(Vector2i(4, 4), Vector2i(3, 3))
	state.build.build_room(rect, 0)
	state.build.place_furniture(&"plant", Vector2i(5, 5), 0, 0)
	state.build.demolish_room(rect, 0)
	var record: BuildHistory.BuildRecord = state.build.history.peek_undo()
	var furniture_index: int = -1
	var floor_index: int = -1
	for i in range(record.changes.size()):
		var change: BuildHistory.BuildChange = record.changes[i]
		if change.kind == BuildHistory.BuildChange.Kind.FURNITURE:
			furniture_index = i
			assert_false(change.placed, "el mueble se quitó")
			assert_eq(change.origin, Vector2i(5, 5))
		elif change.kind == BuildHistory.BuildChange.Kind.FLOOR and change.cell == Vector2i(5, 5):
			floor_index = i
	assert_true(furniture_index >= 0 and floor_index > furniture_index, "el mueble sale antes que su suelo")


func test_history_changed_signal() -> void:
	var state := _state()
	var counter: Array[int] = [0]
	state.build.history.changed.connect(func() -> void: counter[0] += 1)
	state.build.place_floor(CELL, 0)
	assert_eq(counter[0], 1)


# --- Deshacer y rehacer -------------------------------------------------------------------------

## Valor de todo lo del jugador: saldo, inventario, montones y lo construido (cada pieza a su valor
## de venta). Deshacer y rehacer nunca lo suben.
func _wealth(state: GameState) -> int:
	var total: int = state.ledger.balance + _map_value(state)
	var kinds: PieceKinds = state.piece_kinds
	for kind in range(kinds.count()):
		for condition: BuildItem.Condition in [BuildItem.Condition.NEW, USED]:
			total += state.inventory.count(kind, condition) * kinds.sale_value(kind, condition)
	for level: int in state.grid.get_levels():
		for cell: Vector2i in state.piles.get_cells(level):
			var counts: PackedInt32Array = state.piles.contents(cell, level)
			for kind in range(kinds.count()):
				for condition: BuildItem.Condition in [BuildItem.Condition.NEW, USED]:
					total += counts[Inventory.stock_index(kind, condition)] * kinds.sale_value(kind, condition)
	return total


func _map_value(state: GameState) -> int:
	var kinds: PieceKinds = state.piece_kinds
	var total: int = 0
	for level: int in state.grid.get_levels():
		for y in range(MAP_SIZE.y):
			for x in range(MAP_SIZE.x):
				var cell := Vector2i(x, y)
				if state.grid.get_floor_type(cell, level) != CellTypes.FloorType.NONE:
					total += kinds.sale_value(FLOOR, state.pieces.floor_condition(cell, level))
				for side: Edge.Side in [Edge.Side.NORTH, Edge.Side.WEST]:
					var edge: Edge = Edge.from_side(cell, side)
					if not state.grid.is_edge_valid(edge, level):
						continue
					var kind: int = BuildItem.kind_of_edge(state.grid.get_edge_type(edge, level))
					if kind >= 0:
						total += kinds.sale_value(kind, state.pieces.edge_condition(edge, level))
		for item: PlacedFurniture in state.grid.get_furniture_list(level):
			if item.level == level:
				total += kinds.sale_value(kinds.furniture_kind(item.type), state.pieces.furniture_condition(item.id))
	return total


func _floor_count(state: GameState, level: int = 0) -> int:
	var count: int = 0
	for y in range(MAP_SIZE.y):
		for x in range(MAP_SIZE.x):
			if state.grid.get_floor_type(Vector2i(x, y), level) != CellTypes.FloorType.NONE:
				count += 1
	return count


func test_undo_place_floor_refunds_fully_while_new() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	var result: BuildCommands.UndoResult = state.build.undo()
	assert_true(result.done)
	assert_eq(result.net_money, 10)
	assert_eq(result.description, "1 suelo")
	assert_eq(state.grid.get_floor_type(CELL, 0), CellTypes.FloorType.NONE)
	assert_eq(state.ledger.balance, 1000)
	assert_false(state.build.history.can_undo())
	assert_true(state.build.history.can_redo())


func test_undo_after_it_is_used_refunds_85() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.clock.total_minutes += 61.0
	state.build.undo()
	assert_eq(state.ledger.balance, 999, "el 85 % de 10 redondea a 9")


func test_undo_sells_even_in_store_mode() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	state.build.undo()
	assert_eq(state.ledger.balance, 1000, "lo comprado se devuelve en dinero")
	assert_eq(state.inventory.total(FLOOR), 0)


func test_undo_piece_from_inventory_goes_back_to_inventory() -> void:
	var state := _state()
	state.inventory.add(FLOOR, USED)
	state.build.place_floor(CELL, 0)
	state.build.undo()
	assert_eq(state.inventory.count(FLOOR, USED), 1)
	assert_eq(state.ledger.balance, 1000)


func test_undo_removal_rebuilds_paying() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.clock.total_minutes += 61.0
	state.build.remove_floor(CELL, 0) # se vende usada: +9
	assert_eq(state.ledger.balance, 999)
	assert_true(state.build.undo().done)
	assert_eq(state.grid.get_floor_type(CELL, 0), CellTypes.FloorType.BASIC)
	assert_eq(state.ledger.balance, 989, "reconstruir cuesta lo de siempre")


func test_redo_repeats_the_order() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.build.undo()
	var result: BuildCommands.UndoResult = state.build.redo()
	assert_true(result.done)
	assert_eq(state.grid.get_floor_type(CELL, 0), CellTypes.FloorType.BASIC)
	assert_eq(state.ledger.balance, 990)
	assert_true(state.build.history.can_undo())
	assert_false(state.build.history.can_redo())
	state.build.undo()
	assert_eq(state.ledger.balance, 1000, "y se puede volver a deshacer")


func test_nothing_to_undo_or_redo() -> void:
	var state := _state()
	assert_false(state.build.undo().done)
	assert_eq(state.build.undo().reason, "Nada que deshacer")
	assert_eq(state.build.redo().reason, "Nada que rehacer")


func test_undo_redo_wall_door_and_shapes() -> void:
	var state := _state(100000)
	var edge: Edge = Edge.from_side(CELL, Edge.Side.NORTH)
	state.build.place_wall(edge, 0)
	state.build.place_door(edge, 0)
	state.build.undo()
	assert_eq(state.grid.get_edge_type(edge, 0), CellTypes.EdgeType.WALL, "la puerta vuelve a ser pared")
	var rect := Rect2i(Vector2i(6, 6), Vector2i(4, 4))
	state.build.build_room(rect, 0)
	assert_eq(_floor_count(state), 16)
	state.build.undo()
	assert_eq(_floor_count(state), 0)
	assert_eq(GridTestHelpers.count_walls(state.grid), 1, "solo queda la pared del principio")
	state.build.redo()
	assert_eq(_floor_count(state), 16)
	assert_eq(GridTestHelpers.count_walls(state.grid), 17)


func test_undo_demolish_restores_furniture_and_upper_walls() -> void:
	var state := _state(100000)
	state.grid.add_level(1)
	var rect := Rect2i(Vector2i(4, 4), Vector2i(5, 5))
	state.build.build_room(rect, 0)
	# Una pared de la planta 1 que solo se apoya en el suelo de la habitación: cae con el derribo.
	var upper: Edge = Edge.from_side(Vector2i(5, 5), Edge.Side.NORTH)
	assert_true(state.build.place_wall(upper, 1))
	state.build.place_furniture(&"plant", Vector2i(5, 5), 0, 0)
	state.build.demolish_room(rect, 0)
	assert_eq(state.grid.get_furniture_list(0).size(), 0)
	assert_eq(state.grid.get_edge_type(upper, 1), CellTypes.EdgeType.NONE, "la pared de arriba cae")
	assert_true(state.build.undo().done)
	assert_eq(_floor_count(state), 25)
	assert_eq(state.grid.get_edge_type(upper, 1), CellTypes.EdgeType.WALL, "y vuelve")
	var plant: PlacedFurniture = state.grid.get_furniture_at(Vector2i(5, 5), 0)
	assert_true(plant != null and plant.type.id == &"plant")


func test_undo_stairs_removal() -> void:
	var state := _state(100000)
	state.grid.add_level(1)
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), 0)
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), 1)
	assert_true(state.build.place_furniture(&"stairs", Vector2i(5, 5), 0, 0))
	var stairs: PlacedFurniture = state.grid.get_furniture_at(Vector2i(5, 5), 0)
	state.build.remove_furniture(stairs.id)
	assert_true(state.build.undo().done)
	var back: PlacedFurniture = state.grid.get_furniture_at(Vector2i(5, 5), 0)
	assert_true(back != null and back.type.id == &"stairs")
	assert_true(state.grid.get_furniture_at(Vector2i(5, 5), 1) == back, "con su hueco arriba")
	assert_true(state.build.undo().done, "y se puede deshacer también ponerla")
	assert_true(state.grid.get_furniture_at(Vector2i(5, 5), 0) == null)


func test_undo_elevator_level() -> void:
	var state := _state(100000)
	state.grid.add_level(1)
	state.grid.add_level(2)
	for level in range(3):
		state.build.fill_rect_floor(Rect2i(Vector2i(2, 2), Vector2i(4, 4)), level)
	for level in range(3):
		assert_true(state.build.place_elevator(&"basic", Vector2i(3, 3), 0, level), "planta %d" % level)
	assert_eq(state.grid.get_elevator_at(Vector2i(3, 3), 0).max_level, 2)
	var balance: int = state.ledger.balance
	state.build.undo()
	assert_eq(state.grid.get_elevator_at(Vector2i(3, 3), 0).max_level, 1)
	assert_true(state.ledger.balance > balance, "la planta se vende")
	state.build.redo()
	assert_eq(state.grid.get_elevator_at(Vector2i(3, 3), 0).max_level, 2)


func test_undo_takes_back_the_pile_it_left() -> void:
	var state := _state(100000, true, true)
	_build_storage(state)
	state.build.fill_rect_floor(Rect2i(Vector2i(2, 2), Vector2i(4, 4)), 0)
	state.build.place_furniture(&"bed", Vector2i(3, 3), 0, 0)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	var bed: PlacedFurniture = state.grid.get_furniture_at(Vector2i(3, 3), 0)
	state.build.remove_furniture(bed.id)
	assert_eq(state.piles.total_items(), 1, "la cama queda en un montón")
	var balance: int = state.ledger.balance
	assert_true(state.build.undo().done)
	assert_true(state.grid.get_furniture_at(Vector2i(3, 3), 0) != null)
	assert_eq(state.piles.total_items(), 0, "se recoge del montón")
	assert_eq(state.ledger.balance, balance, "gratis")


func test_foreign_pile_blocks_undo() -> void:
	var state := _state(100000)
	state.build.fill_rect_floor(Rect2i(Vector2i(2, 2), Vector2i(4, 4)), 0)
	state.build.place_furniture(&"bed", Vector2i(3, 3), 0, 0)
	var bed: PlacedFurniture = state.grid.get_furniture_at(Vector2i(3, 3), 0)
	state.build.remove_furniture(bed.id)
	state.piles.add(Vector2i(3, 4), 0, FLOOR, USED)
	var result: BuildCommands.UndoResult = state.build.undo()
	assert_false(result.done)
	assert_eq(result.reason, "Hay un montón en medio")
	assert_true(state.build.history.can_undo(), "el registro sigue")


func test_changed_map_refuses_undo() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.grid.set_floor_type(CELL, 0, CellTypes.FloorType.NONE)
	var result: BuildCommands.UndoResult = state.build.undo()
	assert_false(result.done)
	assert_eq(result.reason, "El mapa ha cambiado")
	assert_true(state.build.history.can_undo())


func test_redo_without_money_keeps_the_record() -> void:
	var state := _state(10)
	state.build.place_floor(CELL, 0)
	state.build.undo()
	state.ledger.record(Ledger.Category.UPKEEP, -10, "prueba")
	var warnings: Array[int] = [0]
	state.build.funds_insufficient.connect(func(_r: int, _b: int) -> void: warnings[0] += 1)
	var result: BuildCommands.UndoResult = state.build.redo()
	assert_false(result.done)
	assert_eq(result.reason, "No hay dinero suficiente")
	assert_eq(warnings[0], 1)
	assert_true(state.build.history.can_redo())


func test_undo_with_open_group_does_nothing() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.build.begin_group()
	assert_false(state.build.undo().done)
	state.build.end_group()
	assert_eq(state.grid.get_floor_type(CELL, 0), CellTypes.FloorType.BASIC)


func test_preview_undo_matches_undo() -> void:
	var state := _state(100000)
	state.build.build_room(Rect2i(Vector2i(4, 4), Vector2i(3, 3)), 0)
	state.clock.total_minutes += 61.0
	var preview: BuildCommands.UndoResult = state.build.preview_undo()
	assert_eq(_floor_count(state), 9, "la vista previa no cambia nada")
	var result: BuildCommands.UndoResult = state.build.undo()
	assert_eq(preview.net_money, result.net_money)
	assert_eq(preview.description, result.description)


func test_undo_redo_cycles_never_make_money() -> void:
	for staffed: bool in [false, true]:
		var state := _state(100000, staffed, true)
		_build_storage(state)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for step in range(200):
			var choice: int = rng.randi_range(0, 9)
			var rect := Rect2i(Vector2i(rng.randi_range(0, 10), rng.randi_range(5, 10)),
					Vector2i(rng.randi_range(1, 4), rng.randi_range(1, 4)))
			state.inventory.removal_mode = Inventory.RemovalMode.STORE if rng.randf() < 0.5 \
					else Inventory.RemovalMode.SELL
			if rng.randf() < 0.3:
				state.clock.total_minutes += 30.0
			var before: int = _wealth(state)
			match choice:
				0, 1:
					state.build.build_room(rect, 0)
				2:
					state.build.demolish_room(rect, 0)
				3:
					state.build.place_furniture(&"plant", rect.position, 0, 0)
				4, 5, 6:
					state.build.undo()
					assert_true(_wealth(state) <= before, "deshacer no da dinero (paso %d)" % step)
				_:
					state.build.redo()
					assert_true(_wealth(state) <= before, "rehacer no da dinero (paso %d)" % step)


# --- Tipos de habitación y partidas cargadas ------------------------------------------------------

## Un dormitorio de 4x4 con puerta, amueblado y con tipo.
func _bedroom(state: GameState, rect: Rect2i) -> Room:
	state.build.build_room(rect, 0)
	state.build.place_door(Edge.from_side(rect.position + Vector2i(1, 0), Edge.Side.NORTH), 0)
	var room: Room = state.rooms.get_room_at(rect.position, 0)
	state.rooms.set_room_type(room.id, &"bedroom")
	assert_true(HotelFixture.furnish(state, room), "se amuebla")
	return room


func test_undo_demolish_restores_room_type() -> void:
	var state := _state(100000)
	var rect := Rect2i(Vector2i(4, 4), Vector2i(4, 4))
	_bedroom(state, rect)
	state.build.demolish_room(rect, 0)
	var result: BuildCommands.UndoResult = state.undo_build()
	assert_true(result.done)
	var room: Room = state.rooms.get_room_at(Vector2i(5, 5), 0)
	assert_true(room != null)
	assert_eq(room.type_id, &"bedroom", "vuelve con su tipo")
	assert_true(state.rooms.get_status(room).is_operational(), "y funciona")


func test_redo_then_undo_again_restores_type() -> void:
	var state := _state(100000)
	var rect := Rect2i(Vector2i(4, 4), Vector2i(4, 4))
	_bedroom(state, rect)
	state.build.demolish_room(rect, 0)
	state.undo_build()
	assert_true(state.redo_build().done)
	assert_true(state.rooms.get_room_at(Vector2i(5, 5), 0) == null, "derribada otra vez")
	state.undo_build()
	assert_eq(state.rooms.get_room_at(Vector2i(5, 5), 0).type_id, &"bedroom")


func test_undo_split_wall_keeps_types() -> void:
	var state := _state(100000)
	var rect := Rect2i(Vector2i(4, 4), Vector2i(6, 4))
	state.build.build_room(rect, 0)
	var room: Room = state.rooms.get_room_at(Vector2i(5, 5), 0)
	state.rooms.set_room_type(room.id, &"storage")
	var split: Array[BuildOp] = []
	for y in range(4, 8):
		split.append_array(state.build.plan_place_wall(Edge.from_side(Vector2i(6, y), Edge.Side.WEST), 0))
	state.build.execute(split)
	state.undo_build()
	assert_eq(state.rooms.get_room_at(Vector2i(5, 5), 0).type_id, &"storage")
	assert_eq(state.rooms.get_room_at(Vector2i(8, 5), 0).type_id, &"storage", "una sola habitación otra vez")


func test_undo_only_restores_types_of_touched_rooms() -> void:
	var state := _state(100000)
	var other := Rect2i(Vector2i(12, 4), Vector2i(3, 3))
	state.build.build_room(other, 0)
	var other_room: Room = state.rooms.get_room_at(Vector2i(13, 5), 0)
	state.rooms.set_room_type(other_room.id, &"storage")
	state.build.place_floor(CELL, 0)
	state.rooms.set_room_type(other_room.id, &"") # el jugador le quita el tipo a mano
	state.undo_build()
	assert_eq(state.rooms.get_room_at(Vector2i(13, 5), 0).type_id, &"", "la otra habitación no se toca")


func test_loaded_game_starts_without_history() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	var data: Dictionary = SaveGame.serialize(state)
	var loaded: GameState = SaveGame.restore(data, _rules()).state
	assert_true(loaded != null)
	assert_false(loaded.build.history.can_undo())
	assert_false(loaded.build.history.can_redo())


func test_recording_does_not_refresh_rooms_early() -> void:
	var state := _state(100000)
	state.build.build_room(Rect2i(Vector2i(4, 4), Vector2i(3, 3)), 0)
	state.rooms.refresh()
	var created: Array[int] = [0]
	state.rooms.room_created.connect(func(_room: Room) -> void: created[0] += 1)
	state.build.build_room(Rect2i(Vector2i(10, 4), Vector2i(3, 3)), 0)
	state.build.place_floor(CELL, 0)
	assert_eq(created[0], 0, "las habitaciones siguen recalculándose solo al refrescar")
	state.rooms.refresh()
	assert_eq(created[0], 1)


func test_undo_does_not_clean_a_dirty_bedroom() -> void:
	# Quitar una pared de un dormitorio sucio y deshacerlo no lo deja limpio gratis: la habitación vuelve
	# con su tipo y sucia.
	var state := _state(100000, true)
	var rect := Rect2i(Vector2i(4, 4), Vector2i(4, 4))
	var room: Room = _bedroom(state, rect)
	state.guests.cleanliness.mark_dirty(room.id)
	state.build.demolish_room(rect, 0)
	state.rooms.refresh() # el siguiente fotograma: la habitación desaparece (y se olvida su suciedad)
	assert_true(state.undo_build().done)
	var back: Room = state.rooms.get_room_at(Vector2i(5, 5), 0)
	assert_eq(back.type_id, &"bedroom")
	assert_true(state.guests.cleanliness.is_dirty(back.id), "sigue sucio")
	state.redo_build()
	state.rooms.refresh()
	state.undo_build()
	assert_true(state.guests.cleanliness.is_dirty(state.rooms.get_room_at(Vector2i(5, 5), 0).id),
			"también tras rehacer y deshacer otra vez")


func test_undo_keeps_a_clean_bedroom_clean() -> void:
	var state := _state(100000, true)
	var rect := Rect2i(Vector2i(4, 4), Vector2i(4, 4))
	_bedroom(state, rect)
	state.build.demolish_room(rect, 0)
	state.rooms.refresh()
	state.undo_build()
	assert_false(state.guests.cleanliness.is_dirty(state.rooms.get_room_at(Vector2i(5, 5), 0).id))
