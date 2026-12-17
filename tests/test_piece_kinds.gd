extends TestCase
## Pruebas de PieceKinds: los tipos de pieza (suelo, pared, puerta y un tipo por mueble) y su uso
## en el inventario y en los montones.

const NEW := BuildItem.Condition.NEW
const USED := BuildItem.Condition.USED


func _kinds(rules: EconomyRules = null) -> PieceKinds:
	return PieceKinds.new(rules if rules != null else EconomyRules.new(), FurnitureCatalog.load_default())


func _kind(kinds: PieceKinds, id: StringName) -> int:
	return kinds.kind_of_id(id)


func test_counts_and_ids() -> void:
	var kinds: PieceKinds = _kinds()
	assert_eq(kinds.count(), 13)
	assert_eq(kinds.slot_count(), 26)
	assert_eq(kinds.id_of(0), &"floor")
	assert_eq(kinds.id_of(1), &"wall")
	assert_eq(kinds.id_of(2), &"door")
	assert_eq(kinds.id_of(3), &"bed")
	assert_eq(kinds.kind_of_id(&"sofa"), 3 + 6)
	assert_eq(kinds.kind_of_id(&"nada"), -1)
	assert_eq(kinds.palette()[0], "floor")
	assert_eq(kinds.palette().size(), 13)
	assert_true(kinds.furniture_type_of(0) == null)
	assert_eq(kinds.furniture_type_of(3).id, &"bed")
	assert_eq(kinds.furniture_kind(kinds.furniture_type_of(9)), 9)
	var base_only := PieceKinds.new(EconomyRules.new())
	assert_eq(base_only.count(), 3, "sin catálogo solo hay las básicas")


func test_prices_and_sale_values() -> void:
	var kinds: PieceKinds = _kinds()
	var bed: int = _kind(kinds, &"bed")
	assert_eq(kinds.price_of(BuildItem.Kind.FLOOR), 10)
	assert_eq(kinds.price_of(bed), 120)
	assert_eq(kinds.sale_value(bed, USED), roundi(120 * 0.85))
	assert_eq(kinds.sale_value(bed, USED), 102)
	assert_eq(kinds.sale_value(bed, NEW), 120)
	var free: PieceKinds = _kinds(EconomyRules.without_costs())
	assert_eq(free.price_of(_kind(free, &"bed")), 0)
	assert_eq(free.price_of(BuildItem.Kind.DOOR), 0)


func test_labels() -> void:
	var kinds: PieceKinds = _kinds()
	var bed: int = _kind(kinds, &"bed")
	assert_eq(kinds.describe_count(bed, 1), "1 cama")
	assert_eq(kinds.describe_count(bed, 2), "2 camas")
	assert_eq(kinds.label_plural(_kind(kinds, &"sofa")), "Sofás")
	assert_eq(kinds.describe_count(BuildItem.Kind.WALL, 10), "10 paredes")
	assert_eq(kinds.describe_count(BuildItem.Kind.FLOOR, 1), "1 suelo")
	assert_eq(kinds.label(BuildItem.Kind.DOOR), "Puerta")
	assert_false(kinds.is_feminine(BuildItem.Kind.FLOOR))
	assert_true(kinds.is_feminine(BuildItem.Kind.WALL))
	assert_true(kinds.is_feminine(bed))
	assert_false(kinds.is_feminine(_kind(kinds, &"sofa")))


func test_inventory_stores_furniture_kinds() -> void:
	var kinds: PieceKinds = _kinds()
	var inventory := Inventory.new(kinds)
	var bed: int = _kind(kinds, &"bed")
	inventory.add(bed, NEW)
	assert_eq(inventory.total(bed), 1)
	assert_eq(inventory.total_items(), 1)
	assert_eq(inventory.slot_count(), 26)
	assert_eq(inventory.take_for_building(bed), NEW)
	assert_eq(inventory.total_items(), 0)


func test_piles_hold_furniture() -> void:
	var kinds: PieceKinds = _kinds()
	var piles := PiecePiles.new(kinds)
	var bed: int = _kind(kinds, &"bed")
	piles.add(Vector2i(1, 1), 0, bed, USED)
	assert_eq(piles.contents(Vector2i(1, 1), 0).size(), 26)
	var taken: PackedInt32Array = piles.take(Vector2i(1, 1), 0, 5)
	assert_eq(taken[Inventory.stock_index(bed, USED)], 1)
	assert_eq(piles.total_items(), 0)


func test_game_state_wires_kinds() -> void:
	var state := GameState.new()
	assert_eq(state.piece_kinds.count(), 13)
	assert_true(state.inventory.kinds == state.piece_kinds)
	assert_true(state.piles.kinds == state.piece_kinds)
