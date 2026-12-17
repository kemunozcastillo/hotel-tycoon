class_name PiecePiles
extends RefCounted
## Los montones de piezas en el suelo. Con personal exigido, lo que se quita con «Guardar» no entra
## en el inventario: se queda en un montón en su celda hasta que un operario lo lleva a un almacén.
## Cada montón cuenta sus piezas por tipo y estado (nueva o usada), con las mismas casillas que el
## inventario (`Inventory.stock_index`). Mientras están aquí ya ocupan sitio en el almacén
## (`Inventory.in_transit_provider`), pero no se pueden usar para construir.

## Cambió algún montón.
signal piles_changed

## La clave admite celdas de 0 a KEY_SPAN - 1 en cada eje (mapas de hasta 256 x 256): 8 bits por
## eje y el nivel por encima.
const KEY_BITS: int = 8
const KEY_SPAN: int = 1 << KEY_BITS

## clave (ver `key`) -> PackedInt32Array de `kinds.slot_count()` con las piezas del montón.
var _piles: Dictionary = {}
var _total: int = 0
## nivel -> piezas en sus montones (la etiqueta de estado lo pregunta en cada fotograma).
var _level_totals: Dictionary = {}
## Los tipos de pieza (de ellos sale cuántas casillas tiene cada montón).
var kinds: PieceKinds


func _init(p_kinds: PieceKinds = null) -> void:
	kinds = p_kinds if p_kinds != null else PieceKinds.new(EconomyRules.new())


## La clave de un montón: codifica la celda y el nivel sin choques en mapas de hasta 256 x 256.
## Es también la referencia de la tarea que lo recoge. Ordenar por clave es ordenar por nivel,
## luego por fila (y) y luego por columna (x).
static func key(cell: Vector2i, level: int) -> int:
	return (level << (2 * KEY_BITS)) | (cell.y << KEY_BITS) | cell.x


## true si todas las celdas de un mapa de ese tamaño tienen clave propia (como mucho KEY_SPAN por eje).
## `GameState` lo comprueba cuando se exige personal (que es cuando hay montones).
static func fits_map(map_size: Vector2i) -> bool:
	return map_size.x <= KEY_SPAN and map_size.y <= KEY_SPAN


static func cell_of(pile_key: int) -> Vector2i:
	return Vector2i(pile_key & (KEY_SPAN - 1), (pile_key >> KEY_BITS) & (KEY_SPAN - 1))


static func level_of(pile_key: int) -> int:
	return pile_key >> (2 * KEY_BITS)


func add(cell: Vector2i, level: int, kind: int, condition: BuildItem.Condition, amount: int = 1) -> void:
	if amount <= 0:
		return
	var pile_key: int = key(cell, level)
	var counts: PackedInt32Array = _piles.get(pile_key, _empty_counts())
	counts[Inventory.stock_index(kind, condition)] += amount
	_piles[pile_key] = counts
	_total += amount
	_count_on(level, amount)
	piles_changed.emit()


## Saca hasta `max_amount` piezas del montón: primero las usadas y luego las nuevas (en cada estado,
## por orden de tipo). Devuelve cuántas salieron de cada casilla de `Inventory.stock_index`. Un
## montón que se vacía desaparece.
func take(cell: Vector2i, level: int, max_amount: int) -> PackedInt32Array:
	var taken: PackedInt32Array = _empty_counts()
	var pile_key: int = key(cell, level)
	if max_amount <= 0 or not _piles.has(pile_key):
		return taken
	var counts: PackedInt32Array = _piles[pile_key]
	var left: int = max_amount
	for condition: BuildItem.Condition in [BuildItem.Condition.USED, BuildItem.Condition.NEW]:
		for kind in range(kinds.count()):
			var slot: int = Inventory.stock_index(kind, condition)
			var amount: int = mini(counts[slot], left)
			counts[slot] -= amount
			taken[slot] += amount
			left -= amount
	var moved: int = max_amount - left
	if moved == 0:
		return taken
	_total -= moved
	_count_on(level, -moved)
	if _sum(counts) == 0:
		_piles.erase(pile_key)
	else:
		_piles[pile_key] = counts
	piles_changed.emit()
	return taken


## Saca del montón una pieza del tipo `kind` (primero una usada). Devuelve su estado
## (BuildItem.Condition) o -1 si el montón no tiene ninguna de ese tipo.
func take_kind(cell: Vector2i, level: int, kind: int) -> int:
	var pile_key: int = key(cell, level)
	if not _piles.has(pile_key):
		return -1
	var counts: PackedInt32Array = _piles[pile_key]
	for condition: BuildItem.Condition in [BuildItem.Condition.USED, BuildItem.Condition.NEW]:
		var slot: int = Inventory.stock_index(kind, condition)
		if counts[slot] > 0:
			counts[slot] -= 1
			_total -= 1
			_count_on(level, -1)
			if _sum(counts) == 0:
				_piles.erase(pile_key)
			else:
				_piles[pile_key] = counts
			piles_changed.emit()
			return condition
	return -1


## Las piezas del montón de esa celda por casilla de `Inventory.stock_index` (todo a cero si no hay).
func contents(cell: Vector2i, level: int) -> PackedInt32Array:
	var counts: PackedInt32Array = _piles.get(key(cell, level), _empty_counts())
	return counts.duplicate()


func count_at(cell: Vector2i, level: int) -> int:
	var pile_key: int = key(cell, level)
	if not _piles.has(pile_key):
		return 0
	return _sum(_piles[pile_key])


## Piezas en todos los montones.
func total_items() -> int:
	return _total


## Piezas en los montones de un nivel.
func total_items_on(level: int) -> int:
	return _level_totals.get(level, 0)


## Las celdas con montón de un nivel, ordenadas por `key` (fila y luego columna).
func get_cells(level: int) -> Array[Vector2i]:
	var keys: Array = _piles.keys()
	keys.sort()
	var cells: Array[Vector2i] = []
	for pile_key: int in keys:
		if level_of(pile_key) == level:
			cells.append(cell_of(pile_key))
	return cells


## Vacía todos los montones. Devuelve cuántas piezas había de cada casilla de
## `Inventory.stock_index`.
func clear_all() -> PackedInt32Array:
	var all: PackedInt32Array = _empty_counts()
	if _piles.is_empty():
		return all
	for counts: PackedInt32Array in _piles.values():
		for slot in range(kinds.slot_count()):
			all[slot] += counts[slot]
	_piles.clear()
	_total = 0
	_level_totals.clear()
	piles_changed.emit()
	return all


# --- Guardado -----------------------------------------------------------------------------------

## Los montones por orden de clave: celda, nivel y piezas por casilla de `Inventory.stock_index`.
func serialize() -> Dictionary:
	var keys: Array = _piles.keys()
	keys.sort()
	var rows: Array = []
	for pile_key: int in keys:
		var counts: Array = []
		for amount: int in _piles[pile_key]:
			counts.append(amount)
		rows.append({
			"cell": SaveReader.vec2i_data(cell_of(pile_key)), "level": level_of(pile_key), "counts": counts,
		})
	return {"cells": rows}


## Sustituye los montones por los guardados. Cada uno tiene que estar en una celda del mapa y en un
## nivel que exista, no repetirse y tener al menos una pieza (las cifras, de 0 a
## `BuildItem.MAX_STOCK`). Los errores se anotan en `reader`.
func restore(data: Dictionary, reader: SaveReader, grid: GridMap2D) -> void:
	_piles.clear()
	_total = 0
	_level_totals.clear()
	var rows: Array = reader.read_array(data, "cells", "montones")
	for i in range(rows.size()):
		var where: String = "montones.cells[%d]" % i
		var row: Dictionary = reader.as_dict(rows[i], where)
		if row.is_empty():
			continue
		var cell: Vector2i = reader.read_vec2i(row, "cell", where)
		var level: int = reader.read_int(row, "level", where, -64, 64)
		var raw: Array = reader.read_array(row, "counts", where)
		if not grid.has_level(level):
			reader.fail("%s: el nivel %d no existe" % [where, level])
			continue
		if not grid.in_bounds(cell):
			reader.fail("%s: la celda %s está fuera del mapa" % [where, str(cell)])
			continue
		# Una cifra por tipo de pieza de la paleta del archivo y por estado (`PieceKinds.remap_counts`).
		var errors_before: int = reader.errors.size()
		var counts: PackedInt32Array = kinds.remap_counts(raw, reader, where + ".counts")
		if reader.errors.size() != errors_before:
			continue
		var pile_key: int = key(cell, level)
		if _piles.has(pile_key):
			reader.fail("%s: ya hay un montón en %s" % [where, str(cell)])
			continue
		var amount: int = _sum(counts)
		if amount <= 0:
			# Un montón que solo tenía piezas de tipos que ya no existen desaparece (con el aviso de la
			# paleta); uno guardado vacío es un error.
			if not PieceKinds.has_pieces(raw):
				reader.fail("%s: un montón vacío" % where)
			continue
		_piles[pile_key] = counts
		_total += amount
		_count_on(level, amount)
	piles_changed.emit()


## Suma `amount` (puede ser negativo) a la cuenta del nivel; un nivel sin piezas desaparece.
func _count_on(level: int, amount: int) -> void:
	var total: int = int(_level_totals.get(level, 0)) + amount
	if total == 0:
		_level_totals.erase(level)
	else:
		_level_totals[level] = total


func _empty_counts() -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(kinds.slot_count())
	return counts


func _sum(counts: PackedInt32Array) -> int:
	var sum: int = 0
	for amount: int in counts:
		sum += amount
	return sum
