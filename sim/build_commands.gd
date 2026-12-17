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
## Estrellas que tiene el hotel (`Callable() -> int`; lo conecta GameState solo con el progreso por
## estrellas activo). Vacío = sin límite: ningún mueble está bloqueado.
var stars_provider: Callable = Callable()
## Único punto que decide si un modelo de ascensor está desbloqueado: `Callable(required_stars: int)
## -> bool`. Vacío = todos desbloqueados. GameState lo conecta a `StarProgress.is_unlocked` cuando el
## progreso por estrellas está activo. Lo ya construido no se toca.
var elevator_unlocked: Callable

var _grid: GridMap2D
var _rules: EconomyRules
var _ledger: Ledger
var _inventory: Inventory
var _pieces: PlacedPieces
## El id del último mueble que colocó `_apply_to_grid` (para marcarlo como usado).
var _last_placed_id: int = 0
## El historial para deshacer y rehacer (no se guarda en la partida).
var history: BuildHistory = BuildHistory.new()
# Grupos abiertos (`begin_group`) y el registro que se va llenando mientras dura el grupo.
var _group_depth: int = 0
var _open_record: BuildHistory.BuildRecord = null
# Quién ejecuta: una orden normal, deshacer o rehacer (decide a qué pila va el registro).
enum _Replay { NONE, UNDO, REDO }
var _replay: _Replay = _Replay.NONE
## `func() -> Array[Dictionary]`: las habitaciones con tipo (`{level, cells, type_id}`) antes de una
## orden, para que deshacer y rehacer devuelvan el tipo a las que lo pierdan. Lo conecta GameState;
## vacío = no se anotan.
var typed_rooms_provider: Callable = Callable()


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
## Un mueble que pide más estrellas de las que tiene el hotel está bloqueado (LOCKED) venga de la
## tienda o del inventario; se comprueba antes que las reglas de colocación.
func placement_problem(type: FurnitureType, origin: Vector2i, rotation: int, level: int) -> FurniturePlacement.Problem:
	if type != null and type.required_stars > 0 and not stars_provider.is_null() \
			and (stars_provider.call() as int) < type.required_stars:
		return FurniturePlacement.Problem.LOCKED
	return FurniturePlacement.check(_grid, piles, type, origin, rotation, level)


# --- Ascensores -------------------------------------------------------------------------------

## Construye una planta de ascensor del modelo `type_id` en `cell`: amplía el ascensor del mismo modelo
## y giro que haya justo encima o debajo (o une los dos) o, si no, crea uno nuevo de una planta.
func place_elevator(type_id: StringName, cell: Vector2i, rotation: int, level: int) -> bool:
	var type: ElevatorType = _grid.elevator_types.get_type(type_id)
	if type == null:
		return false
	return execute(plan_place_elevator(type, cell, rotation, level)) > 0


## Quita la planta `level` del ascensor cuyo hueco está en `cell` (en un extremo lo recorta; en medio
## lo parte en dos). Se vende siempre: un ascensor no va al almacén.
func remove_elevator_at(cell: Vector2i, level: int) -> bool:
	return execute(plan_remove_elevator(cell, level)) > 0


## El motivo por el que no se puede construir ahí una planta de ese modelo (NONE si se puede).
func elevator_problem(type: ElevatorType, cell: Vector2i, rotation: int, level: int) -> ElevatorPlacement.Problem:
	return ElevatorPlacement.check(_grid, piles, type, cell, rotation, level, is_elevator_unlocked(type))


## true si el modelo está desbloqueado (ver `elevator_unlocked`).
func is_elevator_unlocked(type: ElevatorType) -> bool:
	return elevator_unlocked.is_null() or bool(elevator_unlocked.call(type.required_stars))


func plan_place_elevator(type: ElevatorType, cell: Vector2i, rotation: int, level: int) -> Array[BuildOp]:
	if elevator_problem(type, cell, rotation, level) != ElevatorPlacement.Problem.NONE:
		return []
	return _single(_raw_elevator_op(type, cell, rotation, level))


func _raw_elevator_op(type: ElevatorType, cell: Vector2i, rotation: int, level: int) -> BuildOp:
	var op := _elevator_op(cell, level)
	op.elevator_type = type
	op.elevator_rotation = posmod(rotation, 4)
	op.extra_cost = 0 if _rules.furniture_free else type.price_per_level
	return op


func plan_remove_elevator(cell: Vector2i, level: int) -> Array[BuildOp]:
	return _single(_elevator_removal_op(cell, level))


func _elevator_op(cell: Vector2i, level: int) -> BuildOp:
	var op := BuildOp.new()
	op.level = level
	op.is_floor = false
	op.is_elevator = true
	op.cell = cell
	op.extra_label = "ascensor"
	return op


func _elevator_removal_op(cell: Vector2i, level: int) -> BuildOp:
	var elevator: Elevator = _grid.get_elevator_at(cell, level)
	if elevator == null:
		return null
	var op := _elevator_op(cell, level)
	op.removes_elevator = true
	op.elevator_type = elevator.type
	op.elevator_rotation = elevator.rotation
	if not _rules.furniture_free:
		op.extra_income = _rules.sale_value_of_price(elevator.type.price_per_level, _pieces.elevator_condition(cell, level))
	return op


## Aplica una op de ascensor al mapa: ampliar, unir, recortar o partir conservando los ids (el de
## abajo manda al unir; al partir, la parte de abajo conserva el id).
func _apply_elevator(op: BuildOp) -> bool:
	var cell: Vector2i = op.cell
	var level: int = op.level
	if op.removes_elevator:
		var current: Elevator = _grid.get_elevator_at(cell, level)
		if current == null:
			return false
		var parts: Array[Elevator] = []
		if level > current.min_level:
			parts.append(Elevator.new(current.id, current.type, cell, current.rotation, current.min_level, level - 1))
		if level < current.max_level:
			var upper_id: int = 0 if level > current.min_level else current.id
			parts.append(Elevator.new(upper_id, current.type, cell, current.rotation, level + 1, current.max_level))
		var old: Array[int] = [current.id]
		return not _grid.reshape_elevators(old, parts).is_empty() or parts.is_empty()
	var below: Elevator = _matching_elevator(op, level - 1, true)
	var above: Elevator = _matching_elevator(op, level + 1, false)
	var old_ids: Array[int] = []
	var low: int = level
	var high: int = level
	var id: int = 0
	if above != null:
		old_ids.append(above.id)
		high = above.max_level
		id = above.id
	if below != null:
		old_ids.append(below.id)
		low = below.min_level
		id = below.id
	var merged := Elevator.new(id, op.elevator_type, cell, op.elevator_rotation, low, high)
	return not _grid.reshape_elevators(old_ids, [merged] as Array[Elevator]).is_empty()


## El ascensor del mismo modelo y giro que acaba justo en `level` (por arriba si `ends_at_top`, por
## abajo si no) en la celda de la op, o null.
func _matching_elevator(op: BuildOp, level: int, ends_at_top: bool) -> Elevator:
	var other: Elevator = _grid.get_elevator_at(op.cell, level)
	if other == null or other.type != op.elevator_type or other.rotation != op.elevator_rotation:
		return null
	if ends_at_top and other.max_level != level:
		return null
	if not ends_at_top and other.min_level != level:
		return null
	return other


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
	return _single(_raw_furniture_op(type, origin, rotation, level))


func _raw_furniture_op(type: FurnitureType, origin: Vector2i, rotation: int, level: int) -> BuildOp:
	var op := BuildOp.new()
	op.level = level
	op.is_floor = false
	op.is_furniture = true
	op.furniture_type = type
	op.origin = origin
	op.rotation = posmod(rotation, 4)
	op.needed_kind = _inventory.kinds.furniture_kind(type)
	return op


func plan_remove_furniture(id: int) -> Array[BuildOp]:
	return _single(_furniture_removal_op(_grid.get_furniture_by_id(id)))


func plan_place_floor(cell: Vector2i, level: int, type: CellTypes.FloorType = CellTypes.FloorType.BASIC) -> Array[BuildOp]:
	return _single(_floor_op(cell, level, type))


func plan_remove_floor(cell: Vector2i, level: int) -> Array[BuildOp]:
	var op: BuildOp = _floor_op(cell, level, CellTypes.FloorType.NONE)
	var cells: Array[Vector2i] = []
	var floor_ops: Array[BuildOp] = []
	if op != null:
		cells.append(cell)
		floor_ops.append(op)
	return _with_dependents(cells, floor_ops, level)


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
	return _with_dependents(cells, floor_ops, level)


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
	_plan_piles(ops)
	return BuildQuote.evaluate(ops, _inventory, _inventory.kinds, _ledger.balance, pile_sink == null, piles)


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
	var extra_spent: Dictionary = {} # etiqueta -> true (lo que se pagó o cobró fuera del inventario)
	var extra_earned: Dictionary = {}
	# La capacidad se fija al empezar, como en el presupuesto: si la orden estropea un almacén (por
	# ejemplo, al derribarlo), lo que se previó guardar se guarda igualmente.
	var capacity: int = _inventory.get_capacity()
	# Lo que ocupa sitio (inventario y lo que está en camino), llevado a mano como en el presupuesto.
	var occupied: int = _inventory.occupied_items()
	var record: BuildHistory.BuildRecord = _open_record
	if record == null:
		record = _new_record()
	for op in ops:
		var piled: bool = false
		# 1. Se retira la pieza antigua: se guarda (en el inventario o, con personal, en un montón)
		# o se vende.
		if op.freed_kind >= 0 and op.disposal == BuildOp.Disposal.RESTOCK:
			# Deshacer: vuelve directa al inventario de donde salió (sin montón), o se vende si no cabe.
			if capacity > occupied:
				occupied += 1
				_inventory.add(op.freed_kind, op.freed_condition)
			else:
				earned += _inventory.kinds.sale_value(op.freed_kind, op.freed_condition)
				sold[op.freed_kind] += 1
		elif op.freed_kind >= 0:
			var freed: int = op.freed_kind
			if op.disposal == BuildOp.Disposal.BY_MODE \
					and _inventory.removal_mode == Inventory.RemovalMode.STORE and capacity > occupied \
					and (pile_sink == null or op.can_pile):
				occupied += 1
				if pile_sink != null:
					pile_sink.add(op.pile_cell, op.level, freed, op.freed_condition)
					piled = true
				else:
					_inventory.add(freed, op.freed_condition)
			else:
				earned += _inventory.kinds.sale_value(freed, op.freed_condition)
				sold[freed] += 1
		# 2. Se toma la pieza nueva: del montón indicado (deshacer), del inventario si queda, si no se
		# compra.
		var taken: int = -1
		if op.needed_kind >= 0:
			var needed: int = op.needed_kind
			if op.take_pile and piles != null:
				taken = piles.take_kind(op.take_pile_cell, op.level, needed)
			if taken < 0:
				taken = _inventory.take_for_building(needed)
			if taken < 0:
				spent += _inventory.kinds.price_of(needed)
				bought[needed] += 1
			else:
				occupied -= 1
		# 3. El dinero que no pasa por el inventario (excavar el sótano, plantas de ascensor).
		if op.extra_cost > 0:
			spent += op.extra_cost
			extra_spent[op.extra_label] = true
		if op.extra_income > 0:
			earned += op.extra_income
			extra_earned[op.extra_label] = true
		# 4. Se cambia el mapa (anotando antes cómo estaba, para deshacer).
		var change: BuildHistory.BuildChange = _change_before(op)
		if not _apply_to_grid(op):
			continue
		done += 1
		change.from_stock = taken >= 0
		change.piled = piled
		change.pile_cell = op.pile_cell
		change.extra_cost = op.extra_cost
		record.changes.append(change)
		# 5. Una pieza de segunda mano sigue siéndolo.
		if taken == BuildItem.Condition.USED:
			_mark_used(op)

	_ledger.record(Ledger.Category.BUILD, -spent, "Construcción: %s" % _describe(bought, extra_spent))
	_ledger.record(Ledger.Category.SALE, earned, "Venta de piezas: %s" % _describe(sold, extra_earned))
	if _open_record == null:
		_finish_record(record)
	return done


# --- Historial ---------------------------------------------------------------------------------

## Junta en un solo registro del historial todo lo que se ejecute hasta el `end_group` que lo cierra
## (un trazo de pincel es un paso de deshacer). Se pueden anidar.
func begin_group() -> void:
	_group_depth += 1
	if _group_depth == 1:
		_open_record = _new_record()


func end_group() -> void:
	if _group_depth == 0:
		return
	_group_depth -= 1
	if _group_depth == 0:
		var record: BuildHistory.BuildRecord = _open_record
		_open_record = null
		_finish_record(record)


func is_grouping() -> bool:
	return _group_depth > 0


## Un registro nuevo con la foto de las habitaciones con tipo de antes de la orden.
func _new_record() -> BuildHistory.BuildRecord:
	var record := BuildHistory.BuildRecord.new()
	if not typed_rooms_provider.is_null():
		record.room_types = typed_rooms_provider.call()
	return record


## Apila un registro con cambios en la pila que toca según quién ejecutó la orden. Antes se queda solo
## con las habitaciones con tipo que tocó la orden.
func _finish_record(record: BuildHistory.BuildRecord) -> void:
	if record == null or record.is_empty():
		return
	_keep_touched_rooms(record)
	match _replay:
		_Replay.NONE:
			history.push_undo(record, true)
		_Replay.UNDO:
			history.push_redo(record)
		_Replay.REDO:
			history.push_undo(record, false)


## Quita de `record.room_types` las habitaciones que no tienen ninguna celda tocada por sus cambios.
func _keep_touched_rooms(record: BuildHistory.BuildRecord) -> void:
	if record.room_types.is_empty():
		return
	var touched: Dictionary = {} # Vector3i -> true
	for change: BuildHistory.BuildChange in record.changes:
		var cells: Array[Vector2i] = []
		match change.kind:
			BuildHistory.BuildChange.Kind.FLOOR, BuildHistory.BuildChange.Kind.ELEVATOR:
				cells.append(change.cell)
			BuildHistory.BuildChange.Kind.EDGE:
				cells = change.edge.cells()
			BuildHistory.BuildChange.Kind.FURNITURE:
				cells = change.furniture_type.footprint(change.origin, change.rotation)
		for cell: Vector2i in cells:
			touched[_cell_key(cell, change.level)] = true
	var kept: Array[Dictionary] = []
	for entry: Dictionary in record.room_types:
		for cell: Vector2i in entry["cells"]:
			if touched.has(_cell_key(cell, int(entry["level"]))):
				kept.append(entry)
				break
	record.room_types = kept


## El cambio que va a hacer `op`, con el estado del mapa de antes de aplicarla.
func _change_before(op: BuildOp) -> BuildHistory.BuildChange:
	var change := BuildHistory.BuildChange.new()
	change.level = op.level
	if op.is_elevator:
		change.kind = BuildHistory.BuildChange.Kind.ELEVATOR
		change.cell = op.cell
		change.elevator_type = op.elevator_type
		change.rotation = op.elevator_rotation
		change.placed = not op.removes_elevator
	elif op.is_furniture:
		change.kind = BuildHistory.BuildChange.Kind.FURNITURE
		change.furniture_type = op.furniture_type
		change.origin = op.origin
		change.rotation = op.rotation
		change.placed = op.furniture_id == 0
	elif op.is_floor:
		change.kind = BuildHistory.BuildChange.Kind.FLOOR
		change.cell = op.cell
		change.floor_before = _grid.get_floor_type(op.cell, op.level)
		change.floor_after = op.new_floor
	else:
		change.kind = BuildHistory.BuildChange.Kind.EDGE
		change.edge = op.edge
		change.edge_before = _grid.get_edge_type(op.edge, op.level)
		change.edge_after = op.new_edge
	return change


# --- Deshacer y rehacer ------------------------------------------------------------------------

## Lo que pasó al deshacer o rehacer (o lo que pasaría, con `preview_undo` / `preview_redo`).
class UndoResult:
	extends RefCounted
	var done: bool = false
	## Por qué no se hizo (vacío si se hizo).
	var reason: String = ""
	## Dinero que entra (positivo) o sale (negativo).
	var net_money: int = 0
	## Lo que se deshace o rehace («12 suelos, 4 paredes»).
	var description: String = ""
	## El registro que se aplicó (sus `room_types` los restaura GameState).
	var record: BuildHistory.BuildRecord = null


const REASON_NOTHING_TO_UNDO: String = "Nada que deshacer"
const REASON_NOTHING_TO_REDO: String = "Nada que rehacer"
const REASON_MAP_CHANGED: String = "El mapa ha cambiado"
const REASON_PILE: String = "Hay un montón en medio"
const REASON_FUNDS: String = "No hay dinero suficiente"
const REASON_BUSY: String = "Termina antes lo que estás construyendo"


## Deshace la última orden: la contraria, pasando por el presupuesto y la ejecución de siempre. Lo
## que la orden puso vuelve a su origen (lo comprado se vende a su valor; lo que salió del
## inventario o de un montón vuelve al inventario); lo que quitó se vuelve a poner pagando como
## siempre (primero con la pieza del montón que dejó, si sigue allí). Si el mapa ya no está como lo
## dejó la orden, o no hay dinero, no se hace nada y el registro se queda.
func undo() -> UndoResult:
	return _replay_record(true, false)


## Rehace la última orden deshecha (con el modo «Al quitar» de siempre).
func redo() -> UndoResult:
	return _replay_record(false, false)


## Lo que haría `undo()` (dinero y descripción), sin cambiar nada.
func preview_undo() -> UndoResult:
	return _replay_record(true, true)


func preview_redo() -> UndoResult:
	return _replay_record(false, true)


func _replay_record(undoing: bool, preview_only: bool) -> UndoResult:
	var result := UndoResult.new()
	var record: BuildHistory.BuildRecord = history.peek_undo() if undoing else history.peek_redo()
	if record == null:
		result.reason = REASON_NOTHING_TO_UNDO if undoing else REASON_NOTHING_TO_REDO
		return result
	result.record = record
	result.description = record.describe(_inventory.kinds)
	if is_grouping():
		result.reason = REASON_BUSY
		return result
	var reason: Array[String] = [""]
	var ops: Array[BuildOp] = _plan_inverse(record, undoing, reason)
	if not reason[0].is_empty():
		result.reason = reason[0]
		return result
	if preview_only:
		var budget: BuildQuote = quote(ops)
		result.net_money = budget.net_money()
		result.done = budget.affordable
		if not budget.affordable:
			result.reason = REASON_FUNDS
		return result
	var before: int = _ledger.balance
	_replay = _Replay.UNDO if undoing else _Replay.REDO
	var done: int = execute(ops)
	_replay = _Replay.NONE
	if done == 0:
		result.reason = REASON_FUNDS
		return result
	if undoing:
		history.pop_undo()
	else:
		history.pop_redo()
	result.done = true
	result.net_money = _ledger.balance - before
	return result


## Las operaciones contrarias de un registro, de su último cambio al primero. Si algo no encaja con
## el mapa actual devuelve una lista vacía y deja el motivo en `reason[0]`. Al deshacer, lo que se
## retira vuelve a su origen (`RESTOCK` o `SELL`) y se devuelve la excavación; al rehacer, lo retirado
## sigue el modo «Al quitar».
func _plan_inverse(record: BuildHistory.BuildRecord, undoing: bool, reason: Array[String]) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	# Estado previsto de suelos y aristas tras las contrarias ya planificadas (por si un registro
	# toca dos veces lo mismo): clave -> tipo.
	var floors: Dictionary = {}
	var edges: Dictionary = {}
	# Montones de los que la propia orden recoge piezas: no estorban a lo que se vuelve a poner.
	var own_piles: Dictionary = {}
	for change: BuildHistory.BuildChange in record.changes:
		if change.piled:
			own_piles[_cell_key(change.pile_cell, change.level)] = true
	for i in range(record.changes.size() - 1, -1, -1):
		var change: BuildHistory.BuildChange = record.changes[i]
		var op: BuildOp = null
		match change.kind:
			BuildHistory.BuildChange.Kind.FLOOR:
				var key: Vector3i = _cell_key(change.cell, change.level)
				var current: int = int(floors.get(key, _grid.get_floor_type(change.cell, change.level)))
				if current != change.floor_after:
					reason[0] = REASON_MAP_CHANGED
					return []
				floors[key] = change.floor_before
				op = _raw_floor_op(change.cell, change.level, change.floor_before)
				if undoing and change.extra_cost > 0 and change.floor_before == CellTypes.FloorType.NONE:
					op.extra_income = change.extra_cost # se devuelve la excavación
					op.extra_label = "excavación"
			BuildHistory.BuildChange.Kind.EDGE:
				var edge_key: String = "%d:%s" % [change.level, str(change.edge)]
				var current_edge: int = int(edges.get(edge_key, _grid.get_edge_type(change.edge, change.level)))
				if current_edge != change.edge_after:
					reason[0] = REASON_MAP_CHANGED
					return []
				edges[edge_key] = change.edge_before
				op = _raw_edge_op(change.edge, change.level, change.edge_before)
			BuildHistory.BuildChange.Kind.FURNITURE:
				op = _inverse_furniture_op(change, own_piles, reason)
			BuildHistory.BuildChange.Kind.ELEVATOR:
				op = _inverse_elevator_op(change, reason)
		if not reason[0].is_empty():
			return []
		if op == null:
			reason[0] = REASON_MAP_CHANGED
			return []
		if undoing and op.freed_kind >= 0 and not op.is_elevator:
			op.disposal = BuildOp.Disposal.RESTOCK if change.from_stock else BuildOp.Disposal.SELL
		if change.piled and op.needed_kind >= 0:
			op.take_pile = true
			op.take_pile_cell = change.pile_cell
		ops.append(op)
	return ops


func _inverse_furniture_op(change: BuildHistory.BuildChange, own_piles: Dictionary,
		reason: Array[String]) -> BuildOp:
	var type: FurnitureType = change.furniture_type
	var rotation: int = posmod(change.rotation, 4)
	if change.placed:
		var item: PlacedFurniture = _grid.get_furniture_at(change.origin, change.level)
		if item == null or item.type != type or item.origin != change.origin or item.rotation != rotation:
			return null
		return _furniture_removal_op(item)
	# Volver a poner un mueble quitado: su sitio debe estar libre (sin mueble ni montón ajeno).
	var cells: Array[Vector2i] = type.footprint(change.origin, rotation)
	var levels: Array[int] = [change.level]
	if type.has_climb:
		levels.append(change.level + 1)
	for level: int in levels:
		for cell: Vector2i in cells:
			if _grid.get_furniture_at(cell, level) != null:
				return null
			if piles != null and piles.count_at(cell, level) > 0 and not own_piles.has(_cell_key(cell, level)):
				reason[0] = REASON_PILE
				return null
	return _raw_furniture_op(type, change.origin, rotation, change.level)


func _inverse_elevator_op(change: BuildHistory.BuildChange, reason: Array[String]) -> BuildOp:
	var current: Elevator = _grid.get_elevator_at(change.cell, change.level)
	if change.placed:
		if current == null or current.type != change.elevator_type:
			return null
		return _elevator_removal_op(change.cell, change.level)
	if current != null:
		return null
	if piles != null and piles.count_at(change.cell, change.level) > 0:
		reason[0] = REASON_PILE
		return null
	return _raw_elevator_op(change.elevator_type, change.cell, change.rotation, change.level)


# --- Interno ---------------------------------------------------------------------------------

func _floor_op(cell: Vector2i, level: int, type: CellTypes.FloorType) -> BuildOp:
	if not _grid.has_level(level) or not _grid.in_bounds(cell):
		return null
	var old: CellTypes.FloorType = _grid.get_floor_type(cell, level)
	if old == type:
		return null
	if type != CellTypes.FloorType.NONE and not _grid.is_buildable_cell(cell, level):
		return null # calle, acera, sin apoyo...: no se construye (quitar lo que hubiera sí se puede)
	if type == CellTypes.FloorType.NONE and _grid.supports_above(cell, level):
		return null # sostiene el suelo de la planta de encima
	return _raw_floor_op(cell, level, type)


## La operación de poner `type` en el suelo de `cell` sin comprobar si se puede (deshacer: el
## registro dice cómo estaba y la orden contraria lo deja así).
func _raw_floor_op(cell: Vector2i, level: int, type: CellTypes.FloorType) -> BuildOp:
	var old: CellTypes.FloorType = _grid.get_floor_type(cell, level)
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
		if level < 0:
			op.extra_cost = maxi(_rules.basement_floor_price - _inventory.kinds.price_of(BuildItem.Kind.FLOOR), 0)
			op.extra_label = "excavación"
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
	return _raw_edge_op(edge, level, type)


## La operación de poner `type` en la arista sin comprobar si se puede (ver `_raw_floor_op`).
func _raw_edge_op(edge: Edge, level: int, type: CellTypes.EdgeType) -> BuildOp:
	var old: CellTypes.EdgeType = _grid.get_edge_type(edge, level)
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


## Las operaciones de quitar el suelo de `cells` precedidas de lo que se cae con él: cada mueble que
## ocupa alguna de esas celdas o, si es una escalera, que sale en una de ellas (una sola vez por mueble) y las paredes y puertas de la planta de encima
## que se quedan sin apoyo (ninguna de sus dos celdas tendría suelo debajo).
func _with_dependents(cells: Array[Vector2i], floor_ops: Array[BuildOp], level: int) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	var seen: Dictionary = {}
	for cell: Vector2i in cells:
		var item: PlacedFurniture = _grid.get_furniture_at(cell, level)
		if item != null and not seen.has(item.id):
			seen[item.id] = true
			_append(ops, _furniture_removal_op(item))
		# Un hueco de ascensor pierde esta planta.
		if _grid.get_elevator_at(cell, level) != null:
			_append(ops, _elevator_removal_op(cell, level))
		# Una escalera que sale en esta celda se queda sin salida.
		var stairs: PlacedFurniture = _grid.get_stairs_exiting_at(cell, level)
		if stairs != null and not seen.has(stairs.id):
			seen[stairs.id] = true
			_append(ops, _furniture_removal_op(stairs))
	ops.append_array(_unsupported_edge_ops(cells, level))
	ops.append_array(floor_ops)
	return ops


## Las paredes y puertas de la planta `level + 1` que se quedarían sin apoyo al quitar el suelo de
## `removed` en `level` (en orden de celda y eje, una vez cada una). Solo aplica de la planta baja hacia
## arriba: el sótano no sostiene nada.
func _unsupported_edge_ops(removed: Array[Vector2i], level: int) -> Array[BuildOp]:
	var ops: Array[BuildOp] = []
	var above: int = level + 1
	if level < 0 or not _grid.has_level(above):
		return ops
	var gone: Dictionary = {}
	for cell: Vector2i in removed:
		gone[cell] = true
	var seen: Dictionary = {}
	for cell: Vector2i in removed:
		for side: Edge.Side in [Edge.Side.NORTH, Edge.Side.WEST, Edge.Side.SOUTH, Edge.Side.EAST]:
			var edge: Edge = Edge.from_side(cell, side)
			var key := Vector3i(edge.cell.x, edge.cell.y, edge.axis)
			if seen.has(key) or _grid.get_edge_type(edge, above) == CellTypes.EdgeType.NONE:
				continue
			seen[key] = true
			var supported: bool = false
			for side_cell: Vector2i in edge.cells():
				if not gone.has(side_cell) and _grid.get_floor_type(side_cell, level) != CellTypes.FloorType.NONE:
					supported = true
			if not supported:
				_append(ops, _edge_op(edge, above, CellTypes.EdgeType.NONE))
	return ops


## Rellena `pile_cell` y `can_pile` de cada operación (ver BuildOp) antes del presupuesto, para que
## el presupuesto y la ejecución decidan lo mismo. Un mueble deja su montón en su origen y un suelo en
## su celda; una pared o puerta, en la celda que posee la arista si se puede pisar, si no en la otra
## si se puede pisar, y si no hay ninguna, no deja montón (se vende). "Se puede pisar" se mira como
## quedará el mapa justo antes de esa operación, con lo que cambian las anteriores de la lista.
func _plan_piles(ops: Array[BuildOp]) -> void:
	# celda (x, y, nivel) -> suelo, y -> true si bloquea un mueble / quedó libre de uno, según las
	# operaciones ya repasadas.
	var floors: Dictionary = {}
	var blocked: Dictionary = {}
	var freed: Dictionary = {}
	for op: BuildOp in ops:
		op.can_pile = true
		if op.is_furniture:
			op.pile_cell = op.origin
		elif op.is_floor:
			op.pile_cell = op.cell
		elif pile_sink != null and op.freed_kind >= 0:
			op.can_pile = false
			op.pile_cell = op.edge.cell
			var candidates: Array[Vector2i] = [op.edge.cell]
			for cell: Vector2i in op.edge.cells():
				if cell != op.edge.cell:
					candidates.append(cell)
			for cell: Vector2i in candidates:
				if _walkable_after(cell, op.level, floors, blocked, freed):
					op.pile_cell = cell
					op.can_pile = true
					break
		if pile_sink == null:
			continue
		# Lo que cambia esta operación, para las siguientes.
		if op.is_floor:
			floors[_cell_key(op.cell, op.level)] = op.new_floor
		elif op.is_furniture:
			var removed: PlacedFurniture = _grid.get_furniture_by_id(op.furniture_id) if op.furniture_id > 0 else null
			if removed != null:
				for cell: Vector2i in removed.cells():
					freed[_cell_key(cell, op.level)] = true
					blocked.erase(_cell_key(cell, op.level))
			elif op.furniture_id == 0 and op.furniture_type != null and op.furniture_type.blocks:
				for cell: Vector2i in op.furniture_type.footprint(op.origin, op.rotation):
					blocked[_cell_key(cell, op.level)] = true


## `GridMap2D.is_walkable` de la celda como quedará tras las operaciones repasadas por `_plan_piles`
## (las que no tocan la celda la dejan como está ahora).
func _walkable_after(cell: Vector2i, level: int, floors: Dictionary, blocked: Dictionary, freed: Dictionary) -> bool:
	var key: Vector3i = _cell_key(cell, level)
	if not floors.has(key) and not blocked.has(key) and not freed.has(key):
		return _grid.is_walkable(cell, level)
	if not _grid.has_level(level) or not _grid.in_bounds(cell) or blocked.has(key):
		return false
	if not freed.has(key):
		var item: PlacedFurniture = _grid.get_furniture_at(cell, level)
		if item != null and item.blocks():
			return false
	var floor_type: int = int(floors.get(key, _grid.get_floor_type(cell, level)))
	return floor_type != CellTypes.FloorType.NONE or _grid.get_terrain_type(cell, level).walkable


static func _cell_key(cell: Vector2i, level: int) -> Vector3i:
	return Vector3i(cell.x, cell.y, level)


func _apply_to_grid(op: BuildOp) -> bool:
	if op.is_elevator:
		return _apply_elevator(op)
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


## "6 suelos, 10 paredes" (solo los tipos con alguna pieza), más las etiquetas de lo que se pagó o
## cobró fuera del inventario («excavación»).
func _describe(counts: PackedInt32Array, extras: Dictionary = {}) -> String:
	var parts: Array[String] = []
	for kind in range(_inventory.kinds.count()):
		if counts[kind] > 0:
			parts.append(_inventory.kinds.describe_count(kind, counts[kind]))
	for label: String in extras.keys():
		if not label.is_empty():
			parts.append(label)
	return ", ".join(parts)
