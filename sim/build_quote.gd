class_name BuildQuote
extends RefCounted
## El presupuesto de una lista de operaciones de construcción, calculado igual que se ejecutará:
## una a una, retirando primero la pieza antigua (que se vende o se guarda) y colocando después la
## nueva (del inventario si queda, si no comprándola). Así lo que se ve antes de ordenar es lo que
## se cobra después.

## Cuántas operaciones cambian algo.
var ops_count: int = 0
## Dinero que se paga por piezas que hay que comprar.
var cost: int = 0
## Dinero que se recibe por piezas retiradas que se venden.
var income: int = 0
## Piezas del inventario que se usan (salen gratis).
var from_stock: int = 0
## Piezas retiradas que se guardan en el inventario.
var stored: int = 0
## Piezas retiradas que se venden (con "Guardar" también las que no caben en el inventario).
var sold: int = 0
## Piezas que se querían guardar (modo "Guardar") pero no caben en el almacén y se venden; ya
## están contadas en `sold`.
var no_room: int = 0
## Piezas que hay que comprar.
var bought: int = 0
## Piezas que se toman de un montón (`BuildOp.take_pile`; salen gratis).
var from_piles: int = 0
## Saldo mínimo con el que se puede hacer toda la lista sin quedar en negativo en ningún paso.
var required_balance: int = 0
## true si el saldo actual alcanza.
var affordable: bool = true


## Resultado neto en dinero (positivo si se gana).
func net_money() -> int:
	return income - cost


func is_empty() -> bool:
	return ops_count == 0


## `reuse_stored` dice si lo que se guarda en la orden entra al inventario y puede usarse en las
## operaciones siguientes (sin personal). Con personal exigido es false: lo guardado queda en un
## montón, que ocupa sitio pero no se puede usar para construir hasta que llega al almacén, y lo que
## no tiene dónde dejar su montón (`BuildOp.can_pile` false) se vende.
## `piles` son los montones de los que una operación con `take_pile` puede tomar su pieza (null = no
## se mira ninguno).
static func evaluate(ops: Array[BuildOp], inventory: Inventory, kinds: PieceKinds, balance: int,
		reuse_stored: bool = true, piles: PiecePiles = null) -> BuildQuote:
	var quote := BuildQuote.new()
	quote.ops_count = ops.size()
	var stock: Array[int] = []
	for kind in range(kinds.count()):
		stock.append(inventory.total(kind))
	# La capacidad es un fondo compartido por todos los tipos de pieza, y lo que está en camino
	# (montones, operarios) ya ocupa sitio.
	var capacity: int = inventory.get_capacity()
	var stored_total: int = inventory.occupied_items()
	var storing: bool = inventory.removal_mode == Inventory.RemovalMode.STORE

	var running: int = 0 # dinero acumulado por la lista, sin contar el saldo inicial
	var lowest: int = 0
	var taken_from_piles: Dictionary = {} # Vector4i(x, y, nivel, tipo) -> piezas ya tomadas
	for op in ops:
		if op.freed_kind >= 0 and op.disposal == BuildOp.Disposal.RESTOCK:
			var restocked: int = op.freed_kind
			if capacity > stored_total:
				stored_total += 1
				stock[restocked] += 1
				quote.stored += 1
			else:
				var restock_value: int = kinds.sale_value(restocked, op.freed_condition)
				quote.income += restock_value
				quote.sold += 1
				quote.no_room += 1
				running += restock_value
		elif op.freed_kind >= 0:
			var freed: int = op.freed_kind
			var pileable: bool = reuse_stored or op.can_pile
			if op.disposal == BuildOp.Disposal.BY_MODE and storing and pileable and capacity > stored_total:
				stored_total += 1
				if reuse_stored:
					stock[freed] += 1
				quote.stored += 1
			else:
				var value: int = kinds.sale_value(freed, op.freed_condition)
				quote.income += value
				quote.sold += 1
				if op.disposal == BuildOp.Disposal.BY_MODE and storing and pileable:
					quote.no_room += 1
				running += value
		if op.needed_kind >= 0:
			var needed: int = op.needed_kind
			var pile_key := Vector4i(op.take_pile_cell.x, op.take_pile_cell.y, op.level, needed)
			if op.take_pile and piles != null \
					and pile_count(piles, op.take_pile_cell, op.level, needed) > int(taken_from_piles.get(pile_key, 0)):
				taken_from_piles[pile_key] = int(taken_from_piles.get(pile_key, 0)) + 1
				stored_total -= 1 # el montón ya ocupaba sitio
				quote.from_piles += 1
			elif stock[needed] > 0:
				stock[needed] -= 1
				stored_total -= 1
				quote.from_stock += 1
			else:
				var price: int = kinds.price_of(needed)
				quote.cost += price
				quote.bought += 1
				running -= price
				lowest = mini(lowest, running)
		if op.extra_cost > 0:
			quote.cost += op.extra_cost
			running -= op.extra_cost
			lowest = mini(lowest, running)
		if op.extra_income > 0:
			quote.income += op.extra_income
			running += op.extra_income
	quote.required_balance = -lowest
	quote.affordable = balance >= quote.required_balance
	return quote


## Cuántas piezas del tipo `kind` (nuevas y usadas) tiene el montón de esa celda.
static func pile_count(piles: PiecePiles, cell: Vector2i, level: int, kind: int) -> int:
	var counts: PackedInt32Array = piles.contents(cell, level)
	return counts[Inventory.stock_index(kind, BuildItem.Condition.NEW)] \
			+ counts[Inventory.stock_index(kind, BuildItem.Condition.USED)]
