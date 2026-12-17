extends TestCase
## Pruebas de construir y quitar muebles: siguen el flujo plan -> presupuesto -> ejecución de las
## demás piezas (precio, nuevo/usado, vender o guardar, almacén y montones) más las reglas de
## colocación (suelo, montón, paredes, puntos de uso).

const MAP := Vector2i(12, 12)
const NEW := BuildItem.Condition.NEW
const USED := BuildItem.Condition.USED
## El precio de la cama en data/furniture_types.json (sale del archivo para que estas pruebas no
## dependan del equilibrio del juego) y su valor de venta usada (85 %, redondeado).
var BED: int = FurnitureCatalog.load_default().get_type(&"bed").price
var BED_USED: int = roundi(BED * 0.85)


## Estado con las reglas reales de economía (saldo 2000), suelo en todo el mapa y, si `unlimited`,
## almacén sin límite (para poder guardar piezas sin construir un almacén).
func _state(unlimited: bool = false, staff: StaffRules = null) -> GameState:
	var rules: EconomyRules = EconomyRules.load_default()
	if unlimited:
		rules.limited_storage = false
	var state := GameState.new(MAP, null, rules, null, staff)
	# El suelo se pone sin cobrar: el saldo vuelve a su valor inicial.
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP), 0)
	state.ledger.balance = 2000
	return state


func _type(state: GameState, id: StringName) -> FurnitureType:
	return state.furniture.get_type(id)


func test_place_bed_charges_price_and_records_ledger() -> void:
	var state := _state()
	assert_eq(state.ledger.balance, 2000)
	var plan: Array[BuildOp] = state.build.plan_place_furniture(_type(state, &"bed"), Vector2i(2, 2), 0, 0)
	var quote: BuildQuote = state.build.quote(plan)
	assert_eq(quote.cost, BED)
	assert_eq(quote.bought, 1)
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	assert_eq(state.ledger.balance, 2000 - BED)
	assert_true(state.grid.get_furniture_at(Vector2i(2, 3), 0) != null, "ocupa sus dos celdas")
	var last: Dictionary = state.ledger.get_recent(1)[0]
	assert_eq(last["category"], Ledger.Category.BUILD)
	assert_eq(last["amount"], -BED)
	assert_eq(state.pieces.furniture_condition(state.grid.get_furniture_at(Vector2i(2, 2), 0).id), NEW)


func test_placement_problems() -> void:
	var state := _state()
	var bed: FurnitureType = _type(state, &"bed")
	var plant: FurnitureType = _type(state, &"plant")
	var rug: FurnitureType = _type(state, &"rug")
	var p := FurniturePlacement.Problem
	assert_eq(state.build.placement_problem(bed, Vector2i(2, 2), 0, 0), p.NONE)
	assert_eq(state.build.placement_problem(bed, Vector2i(-1, 2), 0, 0), p.OUT_OF_BOUNDS)
	assert_eq(state.build.placement_problem(bed, Vector2i(2, 11), 0, 0), p.OUT_OF_BOUNDS)
	# Sin suelo.
	state.build.remove_floor(Vector2i(2, 3), 0)
	assert_eq(state.build.placement_problem(bed, Vector2i(2, 2), 0, 0), p.NO_FLOOR)
	state.build.place_floor(Vector2i(2, 3), 0)
	# Sobre otra cama.
	assert_true(state.build.place_furniture(&"bed", Vector2i(6, 6), 0, 0))
	assert_eq(state.build.placement_problem(bed, Vector2i(6, 5), 0, 0), p.OCCUPIED)
	# Sobre un montón.
	state.piles.add(Vector2i(9, 9), 0, BuildItem.Kind.FLOOR, NEW)
	assert_eq(state.build.placement_problem(plant, Vector2i(9, 9), 0, 0), p.PILE)
	# Una pared entre las dos celdas de la huella.
	assert_true(state.build.place_wall(Edge.from_side(Vector2i(2, 3), Edge.Side.NORTH), 0))
	assert_eq(state.build.placement_problem(bed, Vector2i(2, 2), 0, 0), p.CROSSES_WALL)
	state.build.remove_wall(Edge.from_side(Vector2i(2, 3), Edge.Side.NORTH), 0)
	# Una planta sobre un punto de uso de la cama.
	assert_true(state.build.place_furniture(&"plant", Vector2i(3, 2), 0, 0))
	assert_eq(state.build.placement_problem(bed, Vector2i(2, 2), 0, 0), p.SPOT_BLOCKED)
	# Una pared entre la cama y su punto de uso también lo tapa.
	state.build.remove_furniture(state.grid.get_furniture_at(Vector2i(3, 2), 0).id)
	assert_true(state.build.place_wall(Edge.from_side(Vector2i(3, 2), Edge.Side.WEST), 0))
	assert_eq(state.build.placement_problem(bed, Vector2i(2, 2), 0, 0), p.SPOT_BLOCKED)
	state.build.remove_wall(Edge.from_side(Vector2i(3, 2), Edge.Side.WEST), 0)
	# Con la cama puesta: una planta tapa su acceso; una alfombra no.
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	assert_eq(state.build.placement_problem(plant, Vector2i(3, 3), 0, 0), p.COVERS_SPOT)
	assert_eq(state.build.placement_problem(rug, Vector2i(3, 3), 0, 0), p.NONE)
	assert_true(state.build.plan_place_furniture(plant, Vector2i(3, 3), 0, 0).is_empty(), "plan vacío")
	assert_false(state.build.place_furniture(&"plant", Vector2i(3, 3), 0, 0))


func test_desk_staff_spot_must_be_free() -> void:
	var state := _state()
	var desk: FurnitureType = _type(state, &"desk")
	# El mostrador (2x1) en (4,4): punto de uso (4,5), del empleado (4,3).
	assert_eq(state.build.placement_problem(desk, Vector2i(4, 4), 0, 0), FurniturePlacement.Problem.NONE)
	assert_true(state.build.place_furniture(&"plant", Vector2i(4, 3), 0, 0))
	assert_eq(state.build.placement_problem(desk, Vector2i(4, 4), 0, 0), FurniturePlacement.Problem.SPOT_BLOCKED)


func test_insufficient_funds_places_nothing() -> void:
	var state := _state()
	state.ledger.balance = 50
	var spy: Array = []
	state.build.funds_insufficient.connect(func(required: int, balance: int) -> void:
		spy.append([required, balance]))
	assert_false(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	assert_eq(spy, [[BED, 50]])
	assert_eq(state.ledger.balance, 50)
	assert_eq(state.grid.get_furniture_list(0).size(), 0, "el mapa no cambia")


func test_remove_sells_new_furniture_at_full_price() -> void:
	var state := _state()
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	var id: int = state.grid.get_furniture_at(Vector2i(2, 2), 0).id
	assert_true(state.build.remove_furniture(id))
	assert_eq(state.ledger.balance, 2000, "nueva: se recupera todo")
	assert_eq(state.grid.get_furniture_list(0).size(), 0)
	assert_false(state.build.remove_furniture(id), "ya no existe")
	# Pasada la ventana de "nueva", vale el 85%.
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	state.clock.total_minutes += 61.0
	var id2: int = state.grid.get_furniture_at(Vector2i(2, 2), 0).id
	assert_eq(state.pieces.furniture_condition(id2), USED)
	var before: int = state.ledger.balance
	assert_true(state.build.remove_furniture(id2))
	assert_eq(state.ledger.balance - before, BED_USED)


func test_store_and_reuse_from_inventory_for_free() -> void:
	var state := _state(true)
	var kind: int = state.piece_kinds.furniture_kind(_type(state, &"bed"))
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	assert_true(state.build.remove_furniture(state.grid.get_furniture_at(Vector2i(2, 2), 0).id))
	assert_eq(state.inventory.count(kind, NEW), 1, "guardada como nueva")
	assert_eq(state.ledger.balance, 2000 - BED, "no se vende")
	var plan: Array[BuildOp] = state.build.plan_place_furniture(_type(state, &"bed"), Vector2i(2, 2), 0, 0)
	var quote: BuildQuote = state.build.quote(plan)
	assert_eq(quote.cost, 0)
	assert_eq(quote.from_stock, 1)
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	assert_eq(state.ledger.balance, 2000 - BED, "gratis")
	assert_eq(state.inventory.count(kind, NEW), 0)
	var id: int = state.grid.get_furniture_at(Vector2i(2, 2), 0).id
	assert_eq(state.pieces.furniture_condition(id), NEW, "sigue contando como recién colocada")


func test_used_stock_furniture_stays_used() -> void:
	var state := _state(true)
	var kind: int = state.piece_kinds.furniture_kind(_type(state, &"bed"))
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	state.clock.total_minutes += 61.0
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	assert_true(state.build.remove_furniture(state.grid.get_furniture_at(Vector2i(2, 2), 0).id))
	assert_eq(state.inventory.count(kind, USED), 1)
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	var id: int = state.grid.get_furniture_at(Vector2i(2, 2), 0).id
	assert_eq(state.pieces.furniture_condition(id), USED, "la de segunda mano sigue siéndolo")


func test_removing_floor_under_furniture_removes_it_once() -> void:
	var state := _state()
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	var plan: Array[BuildOp] = state.build.plan_clear_rect_floor(Rect2i(2, 2, 1, 2), 0)
	var furniture_ops: int = 0
	var floor_ops: int = 0
	for op: BuildOp in plan:
		if op.is_furniture:
			furniture_ops += 1
			assert_false(op.is_floor)
		elif op.is_floor:
			floor_ops += 1
	assert_eq(furniture_ops, 1)
	assert_eq(floor_ops, 2)
	var quote: BuildQuote = state.build.quote(plan)
	assert_eq(quote.sold, 3, "1 cama y 2 suelos")
	assert_eq(state.build.clear_rect_floor(Rect2i(2, 2, 1, 2), 0), 3)
	assert_eq(state.grid.get_furniture_list(0).size(), 0)
	# Quitar un solo suelo bajo otra cama también la retira.
	assert_true(state.build.place_furniture(&"bed", Vector2i(5, 5), 0, 0))
	assert_true(state.build.remove_floor(Vector2i(5, 6), 0))
	assert_eq(state.grid.get_furniture_list(0).size(), 0)


func test_demolish_room_removes_its_furniture() -> void:
	var state := _state()
	var rect := Rect2i(2, 2, 4, 4)
	state.build.outline_rect_walls(rect, 0)
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(4, 4), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(8, 8), 0, 0), "fuera de la habitación")
	state.build.demolish_room(rect, 0)
	var left: Array[PlacedFurniture] = state.grid.get_furniture_list(0)
	assert_eq(left.size(), 1)
	assert_eq(left[0].origin, Vector2i(8, 8))


func test_wall_across_furniture_is_skipped() -> void:
	var state := _state()
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	var across: Edge = Edge.from_side(Vector2i(2, 3), Edge.Side.NORTH)
	assert_false(state.build.place_wall(across, 0))
	assert_false(state.build.place_door(across, 0))
	assert_false(state.grid.has_wall(across, 0))
	# El perímetro de un rectángulo que cruza la cama: el resto de paredes se pone.
	var rect := Rect2i(2, 2, 3, 3) # la arista entre (2,2) y (2,3) no es del perímetro
	var perimeter: int = GridShapes.rect_perimeter(rect).size()
	assert_eq(state.build.outline_rect_walls(rect, 0), perimeter)
	# Un rectángulo cuyo perímetro pasa entre las dos celdas de la cama: se salta esa arista.
	var cross := Rect2i(1, 1, 5, 2) # su lado inferior es y = 3, entre (2,2) y (2,3)
	var done: int = state.build.outline_rect_walls(cross, 0)
	assert_false(state.grid.has_wall(across, 0))
	assert_true(done > 0, "las demás paredes se ponen")


func test_staffed_store_leaves_furniture_in_a_pile_at_origin() -> void:
	var state := _state(true, HotelFixture.staffed_rules())
	var kind: int = state.piece_kinds.furniture_kind(_type(state, &"bed"))
	assert_true(state.build.place_furniture(&"bed", Vector2i(2, 2), 0, 0))
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	assert_true(state.build.remove_furniture(state.grid.get_furniture_at(Vector2i(2, 2), 0).id))
	assert_eq(state.piles.count_at(Vector2i(2, 2), 0), 1)
	assert_eq(state.piles.contents(Vector2i(2, 2), 0)[Inventory.stock_index(kind, NEW)], 1)
	assert_eq(state.inventory.count(kind, NEW), 0, "no entra en el inventario")
	# Y un mueble no se puede colocar sobre el montón.
	assert_eq(state.build.placement_problem(_type(state, &"plant"), Vector2i(2, 2), 0, 0),
			FurniturePlacement.Problem.PILE)


func test_locked_furniture_cannot_be_placed() -> void:
	var state := _state()
	state.build.stars_provider = func() -> int: return 2
	var sofa: FurnitureType = _type(state, &"sofa")
	assert_eq(state.build.placement_problem(sofa, Vector2i(2, 2), 0, 0), FurniturePlacement.Problem.LOCKED)
	assert_true(state.build.plan_place_furniture(sofa, Vector2i(2, 2), 0, 0).is_empty())
	assert_false(state.build.place_furniture(&"sofa", Vector2i(2, 2), 0, 0))
	assert_true(state.grid.get_furniture_at(Vector2i(2, 2), 0) == null)
	assert_eq(state.ledger.balance, 2000)
	assert_true(state.build.place_furniture(&"nightstand", Vector2i(6, 6), 0, 0), "pide 2: ya se puede")


func test_locked_furniture_from_inventory_is_also_rejected() -> void:
	var state := _state(true)
	state.build.stars_provider = func() -> int: return 3
	var sofa: FurnitureType = _type(state, &"sofa")
	var kind: int = state.piece_kinds.furniture_kind(sofa)
	state.inventory.add(kind, USED, 1)
	assert_eq(state.build.placement_problem(sofa, Vector2i(2, 2), 0, 0), FurniturePlacement.Problem.LOCKED)
	assert_false(state.build.place_furniture(&"sofa", Vector2i(2, 2), 0, 0))
	assert_eq(state.inventory.count(kind, USED), 1, "el inventario no cambia")


func test_without_stars_provider_nothing_is_locked() -> void:
	var state := _state()
	assert_true(state.build.stars_provider.is_null())
	assert_true(state.build.place_furniture(&"sofa", Vector2i(2, 2), 0, 0))
