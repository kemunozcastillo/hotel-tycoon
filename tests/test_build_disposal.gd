extends TestCase
## Pruebas del destino forzado de lo que se retira (`BuildOp.disposal`) y de las piezas que se toman
## de un montón (`BuildOp.take_pile`): lo que usa deshacer para que cada pieza vuelva a su origen.
## El presupuesto y la ejecución deben decidir lo mismo.

const MAP_SIZE := Vector2i(24, 16)
const FLOOR := BuildItem.Kind.FLOOR
const NEW := BuildItem.Condition.NEW
const USED := BuildItem.Condition.USED
const CELL := Vector2i(2, 2)
const STORAGE_RECT := Rect2i(Vector2i(10, 5), Vector2i(2, 2))


func _rules(limited: bool = false) -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 1000
	rules.limited_storage = limited
	return rules


func _state(limited: bool = false, staffed: bool = false) -> GameState:
	var staff: StaffRules = HotelFixture.staffed_rules() if staffed else null
	return GameState.new(MAP_SIZE, null, _rules(limited), null, staff)


func _build_storage(state: GameState) -> void:
	state.build.build_room(STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STORAGE_RECT.position, Edge.Side.NORTH), 0)
	var room: Room = state.rooms.get_room_at(STORAGE_RECT.position, 0)
	state.rooms.set_room_type(room.id, &"storage")


## Ops de quitar el suelo de CELL con el destino indicado.
func _removal(state: GameState, disposal: BuildOp.Disposal) -> Array[BuildOp]:
	var ops: Array[BuildOp] = state.build.plan_remove_floor(CELL, 0)
	for op: BuildOp in ops:
		op.disposal = disposal
	return ops


## Ops de poner suelo en CELL tomando la pieza del montón de `pile_cell`.
func _placement_from_pile(state: GameState, pile_cell: Vector2i) -> Array[BuildOp]:
	var ops: Array[BuildOp] = state.build.plan_place_floor(CELL, 0)
	for op: BuildOp in ops:
		op.take_pile = true
		op.take_pile_cell = pile_cell
	return ops


func test_sell_disposal_sells_even_in_store_mode() -> void:
	var state := _state()
	state.build.place_floor(CELL, 0)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	state.build.execute(_removal(state, BuildOp.Disposal.SELL))
	assert_eq(state.ledger.balance, 1000, "nueva: se devuelve el 100 %")
	assert_eq(state.inventory.total(FLOOR), 0, "no se guarda")


func test_restock_goes_to_inventory_without_piles_when_staff_required() -> void:
	var state := _state(true, true)
	_build_storage(state)
	state.build.place_floor(CELL, 0)
	state.inventory.removal_mode = Inventory.RemovalMode.SELL
	var balance: int = state.ledger.balance
	state.build.execute(_removal(state, BuildOp.Disposal.RESTOCK))
	assert_eq(state.inventory.total(FLOOR), 1, "al inventario aunque el modo sea Vender")
	assert_eq(state.piles.total_items(), 0, "sin montón aunque haya personal")
	assert_eq(state.ledger.balance, balance, "no se cobra nada")


func test_restock_without_room_sells() -> void:
	var state := _state(true)
	state.build.place_floor(CELL, 0)
	state.build.execute(_removal(state, BuildOp.Disposal.RESTOCK))
	assert_eq(state.inventory.total(FLOOR), 0, "sin almacén no cabe")
	assert_eq(state.ledger.balance, 1000, "y se vende")


func test_take_pile_uses_the_pile_piece_for_free() -> void:
	var state := _state()
	var pile := Vector2i(5, 5)
	state.piles.add(pile, 0, FLOOR, USED)
	state.build.execute(_placement_from_pile(state, pile))
	assert_eq(state.grid.get_floor_type(CELL, 0), CellTypes.FloorType.BASIC)
	assert_eq(state.ledger.balance, 1000, "gratis")
	assert_eq(state.piles.total_items(), 0, "el montón se vacía")
	assert_eq(state.pieces.floor_condition(CELL, 0), USED, "sigue siendo usada")


func test_take_pile_falls_back_to_inventory_then_buys() -> void:
	var state := _state()
	var pile := Vector2i(5, 5)
	state.inventory.add(FLOOR, USED)
	state.build.execute(_placement_from_pile(state, pile))
	assert_eq(state.inventory.total(FLOOR), 0, "sin montón sale del inventario")
	assert_eq(state.ledger.balance, 1000)
	state.build.remove_floor(CELL, 0)
	var before: int = state.ledger.balance
	state.build.execute(_placement_from_pile(state, pile))
	assert_eq(state.ledger.balance, before - 10, "sin montón ni inventario se compra")


func test_take_pile_only_takes_the_kind_needed() -> void:
	var state := _state()
	var pile := Vector2i(5, 5)
	state.piles.add(pile, 0, BuildItem.Kind.WALL, USED)
	state.build.execute(_placement_from_pile(state, pile))
	assert_eq(state.piles.total_items(), 1, "la pared se queda en el montón")
	assert_eq(state.ledger.balance, 990, "y el suelo se compra")


func test_pile_take_kind_prefers_used() -> void:
	var piles := PiecePiles.new(PieceKinds.new(EconomyRules.new()))
	piles.add(CELL, 0, FLOOR, NEW)
	piles.add(CELL, 0, FLOOR, USED)
	assert_eq(piles.take_kind(CELL, 0, FLOOR), USED)
	assert_eq(piles.take_kind(CELL, 0, FLOOR), NEW)
	assert_eq(piles.take_kind(CELL, 0, FLOOR), -1)
	assert_eq(piles.total_items(), 0)


func test_quote_matches_execute_for_disposals() -> void:
	for disposal: BuildOp.Disposal in [BuildOp.Disposal.SELL, BuildOp.Disposal.RESTOCK, BuildOp.Disposal.BY_MODE]:
		var state := _state()
		state.build.place_floor(CELL, 0)
		state.clock.total_minutes += 61.0 # usada: 85 %
		state.inventory.removal_mode = Inventory.RemovalMode.STORE
		var ops: Array[BuildOp] = _removal(state, disposal)
		var expected: int = state.build.quote(ops).net_money()
		var before: int = state.ledger.balance
		state.build.execute(ops)
		assert_eq(state.ledger.balance - before, expected, "destino %d" % disposal)
	var piled := _state()
	piled.piles.add(Vector2i(5, 5), 0, FLOOR, USED)
	var pile_ops: Array[BuildOp] = _placement_from_pile(piled, Vector2i(5, 5))
	var quote: BuildQuote = piled.build.quote(pile_ops)
	assert_eq(quote.net_money(), 0, "el presupuesto ve el montón")
	assert_eq(quote.from_piles, 1)
