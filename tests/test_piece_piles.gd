extends TestCase
## Pruebas de los montones de piezas: con personal exigido, lo quitado con «Guardar» queda en un
## montón en el suelo (no en el inventario) y ya ocupa sitio en el almacén.

const MAP_SIZE := Vector2i(24, 16)
const FLOOR := BuildItem.Kind.FLOOR
const WALL := BuildItem.Kind.WALL
const DOOR := BuildItem.Kind.DOOR
const NEW := BuildItem.Condition.NEW
const USED := BuildItem.Condition.USED
const STORAGE_RECT := Rect2i(Vector2i(2, 2), Vector2i(2, 2)) # 4 celdas x 12 = 48 piezas


## Partida con precios por defecto, almacén limitado y, si `staff`, personal exigido.
func _state(staff: bool = true) -> GameState:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	rules.limited_storage = true
	var staff_rules: StaffRules = StaffRules.not_required()
	staff_rules.staff_required = staff
	return GameState.new(MAP_SIZE, null, rules, null, staff_rules)


## Un almacén operativo de 48 piezas.
func _storage(state: GameState) -> void:
	state.build.build_room(STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STORAGE_RECT.position, Edge.Side.NORTH), 0)
	var room: Room = state.rooms.get_room_at(STORAGE_RECT.position, 0)
	state.rooms.set_room_type(room.id, &"storage")


func _slot(kind: BuildItem.Kind, condition: BuildItem.Condition) -> int:
	return Inventory.stock_index(kind, condition)


# --- PiecePiles ----------------------------------------------------------------------------------

func test_key_encodes_cell_and_level_without_collisions() -> void:
	var seen: Dictionary = {}
	for level in range(3):
		for y in [0, 1, 17, 255]:
			for x in [0, 1, 200, 255]:
				var cell := Vector2i(x, y)
				var key: int = PiecePiles.key(cell, level)
				assert_false(seen.has(key), "clave repetida para %s nivel %d" % [str(cell), level])
				seen[key] = true
				assert_eq(PiecePiles.cell_of(key), cell)
				assert_eq(PiecePiles.level_of(key), level)


func test_total_items_on_counts_only_one_level() -> void:
	var piles := PiecePiles.new()
	piles.add(Vector2i(3, 4), 0, WALL, USED, 2)
	piles.add(Vector2i(5, 1), 0, FLOOR, NEW, 3)
	piles.add(Vector2i(3, 4), 1, FLOOR, NEW, 4)
	assert_eq(piles.total_items_on(0), 5)
	assert_eq(piles.total_items_on(1), 4)
	assert_eq(piles.total_items_on(2), 0)
	assert_eq(piles.total_items(), 9)
	# La cuenta por nivel se lleva al día al sacar, vaciar y cargar.
	piles.take(Vector2i(3, 4), 1, 3)
	assert_eq(piles.total_items_on(1), 1)
	piles.take(Vector2i(3, 4), 0, 10)
	assert_eq(piles.total_items_on(0), 3)
	assert_eq(piles.total_items(), 4)
	var data: Dictionary = piles.serialize()
	piles.clear_all()
	assert_eq(piles.total_items_on(0), 0)
	assert_eq(piles.total_items_on(1), 0)
	var grid := GridMap2D.new(Vector2i(8, 8))
	grid.add_level(1)
	var reader := SaveReader.new()
	piles.restore(data, reader, grid)
	assert_true(reader.is_ok(), str(reader.errors))
	assert_eq(piles.total_items_on(0), 3, "al cargar")
	assert_eq(piles.total_items_on(1), 1, "al cargar")


func test_add_counts_by_kind_and_condition_and_signals() -> void:
	var piles := PiecePiles.new()
	var changes: Array[int] = [0]
	piles.piles_changed.connect(func() -> void: changes[0] += 1)
	piles.add(Vector2i(3, 4), 0, WALL, USED, 2)
	piles.add(Vector2i(3, 4), 0, FLOOR, NEW)
	piles.add(Vector2i(3, 4), 0, FLOOR, NEW, 0)
	piles.add(Vector2i(3, 4), 0, FLOOR, NEW, -3)
	piles.add(Vector2i(5, 1), 0, DOOR, NEW)
	assert_eq(changes[0], 3, "las cantidades no positivas no cambian nada")
	assert_eq(piles.count_at(Vector2i(3, 4), 0), 3)
	assert_eq(piles.count_at(Vector2i(3, 4), 1), 0, "otro nivel")
	assert_eq(piles.count_at(Vector2i(9, 9), 0), 0)
	assert_eq(piles.total_items(), 4)
	var contents: PackedInt32Array = piles.contents(Vector2i(3, 4), 0)
	assert_eq(contents.size(), piles.kinds.slot_count())
	assert_eq(contents[_slot(WALL, USED)], 2)
	assert_eq(contents[_slot(FLOOR, NEW)], 1)
	assert_eq(contents[_slot(DOOR, NEW)], 0)
	assert_eq(piles.contents(Vector2i(9, 9), 0).size(), piles.kinds.slot_count(), "sin montón: todo a cero")


func test_get_cells_is_sorted_by_key_and_filtered_by_level() -> void:
	var piles := PiecePiles.new()
	piles.add(Vector2i(7, 3), 0, FLOOR, NEW)
	piles.add(Vector2i(2, 5), 0, FLOOR, NEW)
	piles.add(Vector2i(9, 3), 0, FLOOR, NEW)
	piles.add(Vector2i(1, 1), 1, FLOOR, NEW)
	piles.add(Vector2i(0, 3), 0, FLOOR, NEW)
	assert_eq(piles.get_cells(0), [Vector2i(0, 3), Vector2i(7, 3), Vector2i(9, 3), Vector2i(2, 5)] as Array[Vector2i])
	assert_eq(piles.get_cells(1), [Vector2i(1, 1)] as Array[Vector2i])
	assert_eq(piles.get_cells(2), [] as Array[Vector2i])


func test_take_prefers_used_and_respects_the_limit() -> void:
	var piles := PiecePiles.new()
	var cell := Vector2i(4, 4)
	piles.add(cell, 0, FLOOR, NEW, 3)
	piles.add(cell, 0, WALL, USED, 2)
	piles.add(cell, 0, DOOR, USED, 1)
	var changes: Array[int] = [0]
	piles.piles_changed.connect(func() -> void: changes[0] += 1)
	var taken: PackedInt32Array = piles.take(cell, 0, 4)
	assert_eq(taken.size(), piles.kinds.slot_count())
	assert_eq(taken[_slot(WALL, USED)], 2, "primero las usadas")
	assert_eq(taken[_slot(DOOR, USED)], 1)
	assert_eq(taken[_slot(FLOOR, NEW)], 1, "y luego las nuevas hasta el límite")
	assert_eq(piles.count_at(cell, 0), 2)
	assert_eq(piles.total_items(), 2)
	assert_eq(changes[0], 1)
	var rest: PackedInt32Array = piles.take(cell, 0, 10)
	assert_eq(rest[_slot(FLOOR, NEW)], 2, "no saca más de lo que hay")
	assert_eq(piles.count_at(cell, 0), 0)
	assert_eq(piles.get_cells(0), [] as Array[Vector2i], "un montón vacío desaparece")
	var nothing: PackedInt32Array = piles.take(cell, 0, 5)
	assert_eq(nothing.size(), piles.kinds.slot_count())
	assert_eq(changes[0], 2, "sacar de donde no hay nada no avisa")
	piles.add(cell, 0, FLOOR, USED, 3)
	piles.take(cell, 0, 0)
	assert_eq(piles.count_at(cell, 0), 3, "un límite de 0 no saca nada")


func test_clear_all_returns_everything_by_inventory_slot() -> void:
	var piles := PiecePiles.new()
	piles.add(Vector2i(1, 1), 0, FLOOR, NEW, 2)
	piles.add(Vector2i(2, 1), 0, FLOOR, NEW, 1)
	piles.add(Vector2i(2, 1), 0, DOOR, USED, 4)
	var changes: Array[int] = [0]
	piles.piles_changed.connect(func() -> void: changes[0] += 1)
	var all: PackedInt32Array = piles.clear_all()
	assert_eq(all[_slot(FLOOR, NEW)], 3)
	assert_eq(all[_slot(DOOR, USED)], 4)
	assert_eq(piles.total_items(), 0)
	assert_eq(piles.get_cells(0), [] as Array[Vector2i])
	assert_eq(changes[0], 1)
	piles.clear_all()
	assert_eq(changes[0], 1, "vaciar lo vacío no avisa")


# --- Inventario: lo que está en camino ocupa sitio ------------------------------------------------

func test_occupied_items_adds_what_is_on_the_way() -> void:
	var inventory := Inventory.new()
	inventory.capacity_provider = func() -> int: return 10
	inventory.add(FLOOR, NEW, 3)
	assert_eq(inventory.occupied_items(), 3, "sin nada en camino es lo guardado")
	assert_eq(inventory.capacity_left(), 7)
	inventory.in_transit_provider = func() -> int: return 5
	assert_eq(inventory.occupied_items(), 8)
	assert_eq(inventory.total_items(), 3, "lo que está en camino no está en el inventario")
	assert_eq(inventory.capacity_left(), 2)
	assert_false(inventory.can_store(3))
	inventory.in_transit_provider = func() -> int: return 20
	assert_eq(inventory.capacity_left(), 0)


# --- Guardar con personal: montones ---------------------------------------------------------------

func test_game_state_wires_piles_only_when_staff_is_required() -> void:
	var with_staff := _state(true)
	assert_true(with_staff.piles != null)
	assert_true(with_staff.build.pile_sink == with_staff.piles)
	with_staff.piles.add(Vector2i(1, 1), 0, FLOOR, NEW, 2)
	assert_eq(with_staff.inventory.occupied_items(), 2, "los montones ocupan sitio")
	var without := _state(false)
	assert_true(without.piles != null)
	assert_true(without.build.pile_sink == null)
	assert_false(without.inventory.in_transit_provider.is_valid())


func test_store_with_staff_leaves_a_pile_not_stock() -> void:
	var state := _state()
	_storage(state)
	state.build.fill_rect_floor(Rect2i(Vector2i(10, 8), Vector2i(3, 2)), 0)
	var edge := Edge.new(Vector2i(11, 9), Edge.Axis.X) # entre (11, 8) y (11, 9), las dos con suelo
	state.build.place_wall(edge, 0)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	var balance: int = state.ledger.balance
	var budget: BuildQuote = state.build.quote(state.build.plan_remove_wall(edge, 0))
	assert_eq(budget.stored, 1)
	assert_eq(budget.sold, 0)
	assert_true(state.build.remove_wall(edge, 0))
	assert_eq(state.piles.count_at(edge.cell, 0), 1, "queda en el montón de la celda de la arista")
	assert_eq(state.piles.contents(edge.cell, 0)[_slot(WALL, NEW)], 1, "con su estado: era nueva")
	assert_eq(state.inventory.total_items(), 0, "no entra en el inventario")
	assert_eq(state.inventory.occupied_items(), 1)
	assert_eq(state.inventory.capacity_left(), 47)
	assert_eq(state.ledger.balance, balance, "guardar no da dinero")


func test_floor_goes_to_its_cell_and_edges_to_a_walkable_side() -> void:
	var state := _state()
	_storage(state)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	# Suelo: a su propia celda.
	state.build.place_floor(Vector2i(10, 10), 0)
	state.build.remove_floor(Vector2i(10, 10), 0)
	assert_eq(state.piles.count_at(Vector2i(10, 10), 0), 1)
	# Arista con las dos celdas pisables: la que la posee.
	state.build.fill_rect_floor(Rect2i(Vector2i(14, 4), Vector2i(1, 2)), 0) # (14, 4) y (14, 5)
	var both := Edge.new(Vector2i(14, 5), Edge.Axis.X)
	state.build.place_wall(both, 0)
	state.build.remove_wall(both, 0)
	assert_eq(state.piles.count_at(Vector2i(14, 5), 0), 1, "las dos se pisan: la que posee la arista")
	# Arista cuya celda propia no se pisa (sin suelo ni terreno): a la otra.
	state.build.place_floor(Vector2i(17, 7), 0)
	var west := Edge.new(Vector2i(18, 7), Edge.Axis.Y) # entre (17, 7) y (18, 7)
	state.build.place_door(west, 0)
	state.build.remove_door(west, 0)
	assert_eq(state.piles.count_at(Vector2i(18, 7), 0), 0)
	assert_eq(state.piles.count_at(Vector2i(17, 7), 0), 1, "va al lado que se pisa")
	assert_eq(state.piles.contents(Vector2i(17, 7), 0)[_slot(DOOR, NEW)], 1)
	# Arista del borde norte del mapa: la otra celda queda fuera, así que se queda en la suya.
	state.build.place_floor(Vector2i(20, 0), 0)
	var border := Edge.new(Vector2i(20, 0), Edge.Axis.X)
	state.build.place_wall(border, 0)
	state.build.remove_wall(border, 0)
	assert_eq(state.piles.count_at(Vector2i(20, 0), 0), 1, "nunca fuera del mapa")
	assert_eq(state.inventory.total_items(), 0)


func test_edge_without_a_walkable_side_is_sold_and_the_quote_says_so() -> void:
	var state := _state()
	_storage(state)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	state.build.fill_rect_floor(Rect2i(Vector2i(10, 8), Vector2i(2, 2)), 0) # (10..11, 8..9)
	var blocked := Edge.new(Vector2i(10, 9), Edge.Axis.X) # entre (10, 8) y (10, 9)
	var half := Edge.new(Vector2i(11, 9), Edge.Axis.X) # entre (11, 8) y (11, 9)
	state.build.place_wall(blocked, 0)
	state.build.place_wall(half, 0)
	# Plantas (bloquean) a los dos lados de `blocked` y a un lado de `half`.
	assert_true(state.build.place_furniture(&"plant", Vector2i(10, 8), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(10, 9), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(11, 9), 0, 0))

	var budget: BuildQuote = state.build.quote(state.build.plan_remove_wall(blocked, 0))
	assert_eq(budget.stored, 0, "no hay dónde dejar el montón")
	assert_eq(budget.sold, 1, "así que se vende")
	assert_eq(budget.no_room, 0, "no es por falta de sitio en el almacén")
	var balance: int = state.ledger.balance
	assert_true(state.build.remove_wall(blocked, 0))
	assert_eq(state.piles.total_items(), 0, "ningún montón sobre un mueble")
	assert_eq(state.ledger.balance - balance, budget.income, "cobra lo que dijo el presupuesto")
	assert_true(budget.income > 0)

	# Con un lado libre, el montón va a ese lado aunque no sea la celda que posee la arista.
	budget = state.build.quote(state.build.plan_remove_wall(half, 0))
	assert_eq(budget.stored, 1)
	assert_true(state.build.remove_wall(half, 0))
	assert_eq(state.piles.count_at(Vector2i(11, 8), 0), 1, "al lado que se pisa")
	assert_eq(state.piles.count_at(Vector2i(11, 9), 0), 0)


func test_pile_side_counts_what_the_same_order_changes_first() -> void:
	var state := _state()
	_storage(state)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	# Dos celdas con suelo separadas por una pared, y una planta en la que posee la arista.
	state.build.fill_rect_floor(Rect2i(Vector2i(14, 8), Vector2i(1, 2)), 0) # (14, 8) y (14, 9)
	var edge := Edge.new(Vector2i(14, 9), Edge.Axis.X)
	state.build.place_wall(edge, 0)
	assert_true(state.build.place_furniture(&"plant", Vector2i(14, 9), 0, 0))
	# Una orden que primero quita el suelo de (14, 8) (sin terreno deja de pisarse) y luego la pared:
	# ya no queda ningún lado pisable para el montón de la pared.
	var ops: Array[BuildOp] = state.build.plan_remove_floor(Vector2i(14, 8), 0)
	ops.append_array(state.build.plan_remove_wall(edge, 0))
	var budget: BuildQuote = state.build.quote(ops)
	assert_eq(budget.stored, 1, "solo el suelo va a un montón")
	assert_eq(budget.sold, 1, "la pared se vende")
	assert_eq(state.build.execute(ops), 2)
	assert_eq(state.piles.total_items(), 1)
	assert_eq(state.piles.count_at(Vector2i(14, 8), 0), 1, "el suelo, en su celda")


func test_pieces_in_piles_count_against_capacity() -> void:
	var state := _state()
	_storage(state)
	var first := Rect2i(Vector2i(8, 2), Vector2i(10, 4)) # 40 suelos
	var second := Rect2i(Vector2i(8, 8), Vector2i(10, 2)) # 20 suelos
	state.build.fill_rect_floor(first, 0)
	state.build.fill_rect_floor(second, 0)
	assert_eq(state.inventory.get_capacity(), 48)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	assert_eq(state.build.clear_rect_floor(first, 0), 40)
	assert_eq(state.piles.total_items(), 40)
	assert_eq(state.inventory.capacity_left(), 8)
	var ops: Array[BuildOp] = state.build.plan_clear_rect_floor(second, 0)
	var budget: BuildQuote = state.build.quote(ops)
	assert_eq(budget.stored, 8)
	assert_eq(budget.sold, 12)
	assert_eq(budget.no_room, 12, "lo que ya está en los montones ocupa sitio")
	var balance: int = state.ledger.balance
	assert_eq(state.build.execute(ops), 20)
	assert_eq(state.piles.total_items(), 48)
	assert_eq(state.inventory.total_items(), 0)
	assert_eq(state.ledger.balance - balance, budget.income, "se cobra lo previsto")
	assert_eq(budget.income, 12 * 10, "eran nuevas: al 100%")


func test_stored_pieces_are_not_reused_in_the_same_order() -> void:
	var state := _state()
	_storage(state)
	state.build.fill_rect_floor(Rect2i(Vector2i(10, 8), Vector2i(4, 2)), 0)
	var old_edge := Edge.new(Vector2i(10, 9), Edge.Axis.X)
	var new_edge := Edge.new(Vector2i(12, 9), Edge.Axis.X)
	state.build.place_wall(old_edge, 0)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	var ops: Array[BuildOp] = state.build.plan_remove_wall(old_edge, 0) + state.build.plan_place_wall(new_edge, 0)
	var budget: BuildQuote = state.build.quote(ops)
	assert_eq(budget.stored, 1)
	assert_eq(budget.from_stock, 0, "la pared del montón no está en el almacén")
	assert_eq(budget.bought, 1)
	assert_eq(budget.cost, 8)
	var balance: int = state.ledger.balance
	assert_eq(state.build.execute(ops), 2)
	assert_eq(state.ledger.balance, balance - 8, "se compra una pared nueva")
	assert_eq(state.piles.count_at(old_edge.cell, 0), 1)
	assert_eq(state.inventory.total_items(), 0)
	# Lo que ya está en el inventario sí se usa.
	state.inventory.add(WALL, USED, 1)
	var other := Edge.new(Vector2i(13, 9), Edge.Axis.X)
	var reuse: BuildQuote = state.build.quote(state.build.plan_place_wall(other, 0))
	assert_eq(reuse.from_stock, 1)
	assert_eq(reuse.cost, 0)


func test_without_staff_store_goes_straight_to_inventory() -> void:
	var state := _state(false)
	_storage(state)
	state.build.fill_rect_floor(Rect2i(Vector2i(10, 8), Vector2i(4, 2)), 0)
	var old_edge := Edge.new(Vector2i(10, 9), Edge.Axis.X)
	var new_edge := Edge.new(Vector2i(12, 9), Edge.Axis.X)
	state.build.place_wall(old_edge, 0)
	state.inventory.removal_mode = Inventory.RemovalMode.STORE
	var ops: Array[BuildOp] = state.build.plan_remove_wall(old_edge, 0) + state.build.plan_place_wall(new_edge, 0)
	var budget: BuildQuote = state.build.quote(ops)
	assert_eq(budget.stored, 1)
	assert_eq(budget.from_stock, 1, "como hoy: lo guardado se reutiliza en la misma orden")
	var balance: int = state.ledger.balance
	state.build.execute(ops)
	assert_eq(state.ledger.balance, balance)
	assert_eq(state.inventory.total_items(), 0)
	assert_true(state.build.remove_wall(new_edge, 0))
	assert_eq(state.inventory.total(WALL), 1, "va directo al inventario")
	assert_eq(state.piles.total_items(), 0)


# --- Propiedad: el presupuesto coincide con lo que pasa ------------------------------------------

func _random_plan(state: GameState, rng: RandomNumberGenerator) -> Array[BuildOp]:
	var a := Vector2i(rng.randi_range(0, MAP_SIZE.x - 1), rng.randi_range(0, MAP_SIZE.y - 1))
	var b := Vector2i(clampi(a.x + rng.randi_range(0, 3), 0, MAP_SIZE.x - 1), clampi(a.y + rng.randi_range(0, 3), 0, MAP_SIZE.y - 1))
	var rect: Rect2i = GridShapes.rect_between(a, b)
	var edge := Edge.new(Vector2i(rng.randi_range(0, MAP_SIZE.x), rng.randi_range(0, MAP_SIZE.y)),
			Edge.Axis.X if rng.randf() < 0.5 else Edge.Axis.Y)
	match rng.randi_range(0, 7):
		0:
			return state.build.plan_fill_rect_floor(rect, 0)
		1:
			return state.build.plan_clear_rect_floor(rect, 0)
		2:
			return state.build.plan_build_room(rect, 0)
		3:
			return state.build.plan_demolish_room(rect, 0)
		4:
			return state.build.plan_place_door(edge, 0)
		5:
			return state.build.plan_place_wall(edge, 0)
		6:
			# Quitar y volver a poner en la misma orden: lo del montón no puede reutilizarse.
			return state.build.plan_demolish_room(rect, 0) + state.build.plan_build_room(rect, 0)
		_:
			return state.build.plan_clear_edge(edge, 0)


func test_the_quote_matches_execution_with_piles() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var executed: int = 0
	for round_index in range(3):
		var state := _state()
		state.ledger.balance = rng.randi_range(200, 900)
		var capacity: int = [6, 30, 0][round_index]
		state.inventory.capacity_provider = func() -> int: return capacity
		for step in range(150):
			if rng.randf() < 0.3:
				state.inventory.removal_mode = Inventory.RemovalMode.STORE if state.inventory.removal_mode == Inventory.RemovalMode.SELL else Inventory.RemovalMode.SELL
			if rng.randf() < 0.3:
				state.clock.total_minutes += rng.randf_range(0.0, 90.0)
			if rng.randf() < 0.1:
				state.inventory.add(rng.randi_range(0, 2) as BuildItem.Kind, rng.randi_range(0, 1) as BuildItem.Condition, rng.randi_range(1, 4))
			if rng.randf() < 0.05:
				state.piles.clear_all()
			var ops: Array[BuildOp] = _random_plan(state, rng)
			var budget: BuildQuote = state.build.quote(ops)
			var balance_before: int = state.ledger.balance
			var stock_before: int = state.inventory.total_items()
			var piles_before: int = state.piles.total_items()
			var done: int = state.build.execute(ops)
			var where := "ronda %d paso %d" % [round_index, step]
			if ops.is_empty() or not budget.affordable:
				assert_eq(done, 0)
				assert_eq(state.piles.total_items(), piles_before, where)
				continue
			executed += 1
			assert_eq(done, budget.ops_count, where)
			assert_eq(state.ledger.balance - balance_before, budget.income - budget.cost, "%s: dinero" % where)
			assert_eq(state.inventory.total_items() - stock_before, -budget.from_stock, "%s: el inventario solo pierde" % where)
			assert_eq(state.piles.total_items() - piles_before, budget.stored, "%s: lo guardado va a montones" % where)
			assert_true(state.inventory.occupied_items() <= maxi(capacity, stock_before + piles_before), "%s: nunca más en camino que sitio" % where)
	assert_true(executed > 100, "se ejecutaron órdenes suficientes (%d)" % executed)
