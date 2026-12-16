class_name BuildCommands
extends RefCounted
## Órdenes de construcción. Es la única vía para modificar el mapa desde el juego.
##
## Cada orden se planifica como una lista de operaciones (plan_*), de la que se saca el
## presupuesto (quote) y la ejecución (execute). Construir cuesta dinero, salvo las piezas que haya
## en el inventario, que se usan primero y salen gratis. Lo que se retira se vende o se guarda en
## el inventario según `Inventory.removal_mode`; la venta vale el 100% si la pieza es nueva y menos
## si es usada (EconomyRules.sale_value).
##
## Una lista se ejecuta entera o no se ejecuta: si no hay dinero para todo, no se construye nada y
## se emite `funds_insufficient`. Construir nunca deja el saldo en negativo.
##
## Los comandos individuales devuelven true solo si el mapa realmente cambió; los de forma
## (rectángulos) devuelven cuántas celdas o aristas cambiaron.

## Una orden se rechazó por falta de dinero: hace falta `required_balance` y hay `balance`.
signal funds_insufficient(required_balance: int, balance: int)

## Con personal exigido (lo pone GameState), lo que se guarda al quitar no entra en el inventario:
## se deja en un montón de aquí (ver `_pile_cell`) para que un operario lo lleve al almacén. Esas
## piezas ya ocupan sitio y no se pueden usar para construir, ni siquiera en la misma orden.
var pile_sink: PiecePiles = null
## Los montones del mapa (los pone GameState siempre): un mueble no se coloca sobre un montón.
var piles: PiecePiles = null

var _grid: GridMap2D
var _rules: EconomyRules
var _ledger: Ledger
var _inventory: Inventory
var _pieces: PlacedPieces
## El id del último mueble que colocó `_apply_to_grid` (para marcarlo como usado).
var _last_placed_id: int = 0


func _init(grid: GridMap2D, rules: EconomyRules, ledger: Ledger, inventory: Inventory, pieces: PlacedPieces) -> void:
	_grid = grid
	_rules = rules
	_ledger = ledger
	_inventory = inventory
	_pieces = pieces


# --- Comandos individuales --------------------------------------------------------------

func place_floor(cell: Vector2i, level: int, type: CellTypes.FloorType = CellTypes.FloorType.BASIC) -> bool:
	return execute(plan_place_floor(cell, level, type)) > 0


func remove_floor(cell: Vector2i, level: int) -> bool:
	return execute(plan_remove_floor(cell, level)) > 0


## Pone una pared; si había una puerta, la sustituye.
func place_wall(edge: Edge, level: int) -> bool:
	return execute(plan_place_wall(edge, level)) > 0


## Quita una pared. No toca las puertas.
func remove_wall(edge: Edge, level: int) -> bool:
	return execute(plan_remove_wall(edge, level)) > 0


## Pone una puerta; si había una pared, la sustituye.
func place_door(edge: Edge, level: int) -> bool:
	return execute(plan_place_door(edge, level)) > 0


## Quita una puerta dejando la arista abierta. No toca las paredes.
func remove_door(edge: Edge, level: int) -> bool:
	return execute(plan_remove_door(edge, level)) > 0


## Quita lo que haya en la arista, sea pared o puerta.
func clear_edge(edge: Edge, level: int) -> bool:
	return execute(plan_clear_edge(edge, level)) > 0


# --- Muebles ----------------------------------------------------------------------------------

## Coloca un mueble (`type_id` del catálogo). Devuelve false si no existe el tipo, no se cumplen
## las reglas de colocación (ver FurniturePlacement) o no hay dinero.
func place_furniture(type_id: StringName, origin: Vector2i, rotation: int, level: int) -> bool:
	var type: FurnitureType = _grid.furniture.get_type(type_id)
	if type == null:
		return false
	return execute(plan_place_furniture(type, origin, rotation, level)) > 0


## Quita un mueble (se vende o se guarda según el modo de retirada).
func remove_furniture(id: int) -> bool:
	return execute(plan_remove_furniture(id)) > 0


## El motivo por el que no se puede colocar (NONE si se puede).
func placement_problem(type: FurnitureType, origin: Vector2i, rotation: int, level: int) -> FurniturePlacement.Problem:
	return FurniturePlacement.check(_grid, piles, type, origin, rotation, level)


# --- Comandos de forma (rectángulos) ----------------------------------------------------

## Pone suelo en todas las celdas del rectángulo. Devuelve cuántas cambiaron.
func fill_rect_floor(rect: Rect2i, level: int) -> int:
	return execute(plan_fill_rect_floor(rect, level))


## Quita el suelo de todas las celdas del rectángulo. Devuelve cuántas cambiaron.
func clear_rect_floor(rect: Rect2i, level: int) -> int:
	return execute(plan_clear_rect_floor(rect, level))


## Pone paredes en el perímetro del rectángulo, respetando las puertas que ya hubiera.
## Devuelve cuántas aristas cambiaron.
func outline_rect_walls(rect: Rect2i, level: int) -> int:
	return execute(plan_outline_rect_walls(rect, level))


## Quita las paredes del perímetro del rectángulo (las puertas se quedan).
## Devuelve cuántas aristas cambiaron.
func clear_outline_walls(rect: Rect2i, level: int) -> int:
	return execute(plan_clear_outline_walls(rect, level))


## Construye una habitación: suelo en el interior y paredes en el perímetro. Solo añade lo
## que falta; no quita nada existente. Devuelve el total de cambios.
func build_room(rect: Rect2i, level: int) -> int:
	return execute(plan_build_room(rect, level))


## Derriba una habitación: quita el suelo interior y todo el perímetro (paredes y puertas).
func demolish_room(rect: Rect2i, level: int) -> int:
	return execute(plan_demolish_room(rect, level))


# --- Planes (listas de operaciones) -----------------------------------------------------------

func plan_place_furniture(type: FurnitureType, origin: Vector2i, rotation: int, level: int) -> Array[BuildOp]:
	if placement_problem(type, origin, rotation, level) != FurniturePlacement.Problem.NONE:
		return []
	var op := BuildOp.new()
	op.level = level
	op.is_floor = false
	op.is_furniture = true
	op.furniture_type = type
	op.origin = origin
	op.rotation = posmod(rotation, 4)
	op.needed_kind = _inventory.kinds.furniture_kind(type)
	return _single(op)


func plan_remove_furniture(id: int) -> Array[BuildOp]:
	return _single(_furniture_removal_op(_grid.get_furniture_by_id(id)))


func plan_place_floor(cell: Vector2i, level: int, type: CellTypes.FloorType = CellTypes.FloorType.BASIC) -> Array[BuildOp]:
	return _single(_floor_op(cell, level, type))


func plan_remove_floor(cell: Vector2i, level: int) -> Array[BuildOp]:
	var op: BuildOp = _floor_op(cell, level, CellTypes.FloorType.NONE)
	var cells: Array[Vector2i] = []
	if op != null:
		cells.append(cell)
	return _with_furniture_removals(cells, [op], level)


func plan_place_wall(edge: Edge, level: int) -> Array[BuildOp]:
	return _single(_edge_op(edge, level, CellTypes.EdgeType.WALL))


func plan_remove_wall(edge: Edge, level: int) -> Array[BuildOp]:
	if not _grid.has_wall(edge, level):
		return []
	return _single(_edge_op(edge, level, CellTypes.EdgeType.NONE))


func plan_place_door(edge: Edge, level: int) -> Array[BuildOp]:
	return _single(_edge_op(edge, level, CellTypes.EdgeType.DOOR))


func plan_remove_door(edge: Edge, level: int) -> Array[BuildOp]:
	if not _grid.has_door(edge, level):
		return []
	return _single(_edge_op(edge, level, CellTypes.EdgeType.NONE))


func plan_clear_edge(edge: Edge, level: int) -> Array[BuildOp]:
	return _single(_edge_op(edge, level, CellTypes.EdgeType.NONE))


func plan_fill_rect_floor(rect: Rect2i, level: int) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	for cell: Vector2i in GridShapes.rect_cells(rect):
		_append(ops, _floor_op(cell, level, CellTypes.FloorType.BASIC))
	return ops


func plan_clear_rect_floor(rect: Rect2i, level: int) -> Array[BuildOp]:
	var cells: Array[Vector2i] = []
	var floor_ops: Array[BuildOp] = []
	for cell: Vector2i in GridShapes.rect_cells(rect):
		var op: BuildOp = _floor_op(cell, level, CellTypes.FloorType.NONE)
		if op != null:
			cells.append(cell)
			floor_ops.append(op)
	return _with_furniture_removals(cells, floor_ops, level)


func plan_outline_rect_walls(rect: Rect2i, level: int) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	for edge: Edge in GridShapes.rect_perimeter(rect):
		if _grid.has_door(edge, level):
			continue
		_append(ops, _edge_op(edge, level, CellTypes.EdgeType.WALL))
	return ops


func plan_clear_outline_walls(rect: Rect2i, level: int) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	for edge: Edge in GridShapes.rect_perimeter(rect):
		if _grid.has_wall(edge, level):
			_append(ops, _edge_op(edge, level, CellTypes.EdgeType.NONE))
	return ops


func plan_build_room(rect: Rect2i, level: int) -> Array[BuildOp]:
	return plan_fill_rect_floor(rect, level) + plan_outline_rect_walls(rect, level)


func plan_demolish_room(rect: Rect2i, level: int) -> Array[BuildOp]:
	var ops: Array[BuildOp] = plan_clear_rect_floor(rect, level)
	for edge: Edge in GridShapes.rect_perimeter(rect):
		_append(ops, _edge_op(edge, level, CellTypes.EdgeType.NONE))
	return ops


# --- Presupuesto y ejecución ----------------------------------------------------------------

## El presupuesto de una lista de operaciones con el estado actual del dinero y del inventario. Es
## la única llamada a `BuildQuote.evaluate`: la vista previa y `execute` usan este mismo cálculo.
func quote(ops: Array[BuildOp]) -> BuildQuote:
	return BuildQuote.evaluate(ops, _inventory, _inventory.kinds, _ledger.balance, pile_sink == null)


## Ejecuta una lista entera o nada. Devuelve cuántas operaciones se hicieron (0 si no había nada que
## hacer o si no alcanza el dinero, caso en que además emite `funds_insufficient`).
func execute(ops: Array[BuildOp]) -> int:
	if ops.is_empty():
		return 0
	var budget: BuildQuote = quote(ops)
	if not budget.affordable:
		funds_insufficient.emit(budget.required_balance, _ledger.balance)
		return 0

	var spent: int = 0
	var earned: int = 0
	var bought: PackedInt32Array = _zero_counts()
	var sold: PackedInt32Array = _zero_counts()
	var done: int = 0
	# La capacidad se fija al empezar, como en el presupuesto: si la orden estropea un almacén (por
	# ejemplo, al derribarlo), lo que se previó guardar se guarda igualmente.
	var capacity: int = _inventory.get_capacity()
	# Lo que ocupa sitio (inventario y lo que está en camino), llevado a mano como en el presupuesto.
	var occupied: int = _inventory.occupied_items()
	for op in ops:
		# 1. Se retira la pieza antigua: se guarda (en el inventario o, con personal, en un montón)
		# o se vende.
		if op.freed_kind >= 0:
			var freed: int = op.freed_kind
			if _inventory.removal_mode == Inventory.RemovalMode.STORE and capacity > occupied:
				occupied += 1
				if pile_sink != null:
					pile_sink.add(_pile_cell(op), op.level, freed, op.freed_condition)
				else:
					_inventory.add(freed, op.freed_condition)
			else:
				earned += _inventory.kinds.sale_value(freed, op.freed_condition)
				sold[freed] += 1
		# 2. Se toma la pieza nueva: del inventario si queda, si no se compra.
		var taken: int = -1
		if op.needed_kind >= 0:
			var needed: int = op.needed_kind
			taken = _inventory.take_for_building(needed)
			if taken < 0:
				spent += _inventory.kinds.price_of(needed)
				bought[needed] += 1
			else:
				occupied -= 1
		# 3. Se cambia el mapa.
		if not _apply_to_grid(op):
			continue
		done += 1
		# 4. Una pieza de segunda mano sigue siéndolo.
		if taken == BuildItem.Condition.USED:
			_mark_used(op)

	_ledger.record(Ledger.Category.BUILD, -spent, "Construcción: %s" % _describe(bought))
	_ledger.record(Ledger.Category.SALE, earned, "Venta de piezas: %s" % _describe(sold))
	return done


# --- Interno ---------------------------------------------------------------------------------

func _floor_op(cell: Vector2i, level: int, type: CellTypes.FloorType) -> BuildOp:
	if not _grid.has_level(level) or not _grid.in_bounds(cell):
		return null
	var old: CellTypes.FloorType = _grid.get_floor_type(cell, level)
	if old == type:
		return null
	if type != CellTypes.FloorType.NONE and not _grid.is_buildable_cell(cell, level):
		return null # calle, acera...: no se construye (quitar lo que hubiera sí se puede)
	var op := BuildOp.new()
	op.level = level
	op.is_floor = true
	op.cell = cell
	op.new_floor = type
	if old != CellTypes.FloorType.NONE:
		op.freed_kind = BuildItem.Kind.FLOOR
		op.freed_condition = _pieces.floor_condition(cell, level)
	if type != CellTypes.FloorType.NONE:
		op.needed_kind = BuildItem.Kind.FLOOR
	return op


func _edge_op(edge: Edge, level: int, type: CellTypes.EdgeType) -> BuildOp:
	if not _grid.is_edge_valid(edge, level):
		return null
	var old: CellTypes.EdgeType = _grid.get_edge_type(edge, level)
	if old == type:
		return null
	if type != CellTypes.EdgeType.NONE and not _grid.is_buildable_edge(edge, level):
		return null
	if type != CellTypes.EdgeType.NONE and _splits_furniture(edge, level):
		return null # no se pone una pared entre dos celdas de un mismo mueble
	var op := BuildOp.new()
	op.level = level
	op.is_floor = false
	op.edge = edge
	op.new_edge = type
	op.freed_kind = BuildItem.kind_of_edge(old)
	if op.freed_kind >= 0:
		op.freed_condition = _pieces.edge_condition(edge, level)
	op.needed_kind = BuildItem.kind_of_edge(type)
	return op


## true si la arista separa dos celdas del mismo mueble.
func _splits_furniture(edge: Edge, level: int) -> bool:
	var cells: Array[Vector2i] = edge.cells()
	if cells.size() != 2 or not _grid.in_bounds(cells[0]) or not _grid.in_bounds(cells[1]):
		return false
	var a: PlacedFurniture = _grid.get_furniture_at(cells[0], level)
	return a != null and a == _grid.get_furniture_at(cells[1], level)


func _furniture_removal_op(item: PlacedFurniture) -> BuildOp:
	if item == null:
		return null
	var op := BuildOp.new()
	op.level = item.level
	op.is_floor = false
	op.is_furniture = true
	op.furniture_type = item.type
	op.origin = item.origin
	op.rotation = item.rotation
	op.furniture_id = item.id
	op.freed_kind = _inventory.kinds.furniture_kind(item.type)
	op.freed_condition = _pieces.furniture_condition(item.id)
	return op


## Las operaciones de quitar suelo precedidas de la retirada de cada mueble que ocupa alguna de
## `cells` (una sola vez por mueble).
func _with_furniture_removals(cells: Array[Vector2i], floor_ops: Array, level: int) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	var seen: Dictionary = {}
	for cell: Vector2i in cells:
		var item: PlacedFurniture = _grid.get_furniture_at(cell, level)
		if item != null and not seen.has(item.id):
			seen[item.id] = true
			_append(ops, _furniture_removal_op(item))
	for op: Variant in floor_ops:
		_append(ops, op as BuildOp)
	return ops


## Dónde queda el montón de lo que retira `op`: un suelo, en su celda; una pared o puerta, en la
## celda que posee la arista si se puede pisar y si no en la otra (salvo que la otra quede fuera
## del mapa). Se mira antes de aplicar `op`, con el mapa como lo dejaron las operaciones anteriores.
func _pile_cell(op: BuildOp) -> Vector2i:
	if op.is_furniture:
		return op.origin
	if op.is_floor:
		return op.cell
	if _grid.is_walkable(op.edge.cell, op.level):
		return op.edge.cell
	for cell: Vector2i in op.edge.cells():
		if cell != op.edge.cell and _grid.in_bounds(cell):
			return cell
	return op.edge.cell


func _apply_to_grid(op: BuildOp) -> bool:
	if op.is_furniture:
		if op.furniture_id > 0:
			return _grid.remove_furniture(op.furniture_id)
		var item: PlacedFurniture = _grid.add_furniture(op.furniture_type, op.origin, op.rotation, op.level)
		_last_placed_id = item.id if item != null else 0
		return item != null
	if op.is_floor:
		return _grid.set_floor_type(op.cell, op.level, op.new_floor)
	return _grid.set_edge_type(op.edge, op.level, op.new_edge)


func _mark_used(op: BuildOp) -> void:
	if op.is_furniture:
		if _last_placed_id > 0:
			_pieces.mark_furniture_used(_last_placed_id)
	elif op.is_floor:
		_pieces.mark_floor_used(op.cell, op.level)
	else:
		_pieces.mark_edge_used(op.edge, op.level)


func _single(op: BuildOp) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	_append(ops, op)
	return ops


func _append(ops: Array[BuildOp], op: BuildOp) -> void:
	if op != null:
		ops.append(op)


func _zero_counts() -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(_inventory.kinds.count())
	return counts


## "6 suelos, 10 paredes" (solo los tipos con alguna pieza).
func _describe(counts: PackedInt32Array) -> String:
	var parts: Array[String] = []
	for kind in range(_inventory.kinds.count()):
		if counts[kind] > 0:
			parts.append(_inventory.kinds.describe_count(kind, counts[kind]))
	return ", ".join(parts)
