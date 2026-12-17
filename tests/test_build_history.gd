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
