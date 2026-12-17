class_name BuildHistory
extends RefCounted
## El historial de construcción para deshacer y rehacer: dos pilas de registros (`BuildRecord`), uno
## por orden ejecutada (o por grupo: un trazo de pincel). Cada registro guarda lo que cambió en el
## mapa (`BuildChange`), con lo necesario para planificar la orden contraria y comprobar que el mapa
## sigue igual. No se guarda en la partida: una partida cargada empieza sin historial.

signal changed

## Registros que caben en la pila de deshacer (al pasar, se olvida el más antiguo).
const MAX_RECORDS: int = 50


## Un cambio aplicado al mapa por una operación.
class BuildChange:
	extends RefCounted

	enum Kind { FLOOR, EDGE, FURNITURE, ELEVATOR }

	var kind: Kind = Kind.FLOOR
	var level: int = 0
	## Suelo y ascensor: la celda.
	var cell: Vector2i = Vector2i.ZERO
	var edge: Edge = null
	var floor_before: CellTypes.FloorType = CellTypes.FloorType.NONE
	var floor_after: CellTypes.FloorType = CellTypes.FloorType.NONE
	var edge_before: CellTypes.EdgeType = CellTypes.EdgeType.NONE
	var edge_after: CellTypes.EdgeType = CellTypes.EdgeType.NONE
	var furniture_type: FurnitureType = null
	var origin: Vector2i = Vector2i.ZERO
	var rotation: int = 0
	var elevator_type: ElevatorType = null
	## Mueble o planta de ascensor: true si se puso, false si se quitó.
	var placed: bool = false
	## La pieza nueva salió del inventario o de un montón (no se compró).
	var from_stock: bool = false
	## La pieza retirada quedó en un montón, en `pile_cell`.
	var piled: bool = false
	var pile_cell: Vector2i = Vector2i.ZERO
	## Suplemento pagado al hacerla (la excavación del sótano).
	var extra_cost: int = 0

	## El tipo de pieza que puso (o, si solo quitó, el que quitó): para describir el registro. −1 en
	## un ascensor.
	func piece_kind(kinds: PieceKinds) -> int:
		match kind:
			Kind.FLOOR:
				return BuildItem.Kind.FLOOR
			Kind.EDGE:
				var shown: CellTypes.EdgeType = edge_after if edge_after != CellTypes.EdgeType.NONE else edge_before
				return BuildItem.kind_of_edge(shown)
			Kind.FURNITURE:
				return kinds.furniture_kind(furniture_type)
		return -1


## Lo que cambió una orden (o un grupo), en el orden en que se hizo.
class BuildRecord:
	extends RefCounted

	var changes: Array[BuildChange] = []
	## Habitaciones con tipo que tocaba la orden antes de hacerse: `{level, cells, type_id}`. Deshacer
	## o rehacer les devuelve el tipo si lo pierden (lo hace GameState).
	var room_types: Array[Dictionary] = []

	func is_empty() -> bool:
		return changes.is_empty()

	## «12 suelos, 4 paredes»: lo que puso o quitó, por tipo de pieza.
	func describe(kinds: PieceKinds) -> String:
		var counts := PackedInt32Array()
		counts.resize(kinds.count())
		var lifts: int = 0
		for change: BuildChange in changes:
			var piece: int = change.piece_kind(kinds)
			if piece >= 0:
				counts[piece] += 1
			elif change.kind == BuildChange.Kind.ELEVATOR:
				lifts += 1
		var parts: Array[String] = []
		for piece in range(kinds.count()):
			if counts[piece] > 0:
				parts.append(kinds.describe_count(piece, counts[piece]))
		if lifts > 0:
			parts.append("%d planta%s de ascensor" % [lifts, "" if lifts == 1 else "s"])
		return ", ".join(parts)


var _undo: Array[BuildRecord] = []
var _redo: Array[BuildRecord] = []


## Apila un registro para deshacer. `from_new_order` (una orden del jugador, no un rehacer) vacía la
## pila de rehacer.
func push_undo(record: BuildRecord, from_new_order: bool = true) -> void:
	_undo.append(record)
	if _undo.size() > MAX_RECORDS:
		_undo.pop_front()
	if from_new_order:
		_redo.clear()
	changed.emit()


func push_redo(record: BuildRecord) -> void:
	_redo.append(record)
	changed.emit()


func pop_undo() -> BuildRecord:
	var record: BuildRecord = _undo.pop_back()
	changed.emit()
	return record


func pop_redo() -> BuildRecord:
	var record: BuildRecord = _redo.pop_back()
	changed.emit()
	return record


func peek_undo() -> BuildRecord:
	return _undo.back() if not _undo.is_empty() else null


func peek_redo() -> BuildRecord:
	return _redo.back() if not _redo.is_empty() else null


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo_count() -> int:
	return _undo.size()


func redo_count() -> int:
	return _redo.size()


## Los registros de deshacer, del más antiguo al más reciente (una copia).
func get_undo_records() -> Array[BuildRecord]:
	return _undo.duplicate()


func clear_redo() -> void:
	if _redo.is_empty():
		return
	_redo.clear()
	changed.emit()
