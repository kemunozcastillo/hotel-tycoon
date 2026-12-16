class_name Reputation
extends RefCounted
## La reputación del hotel: la media de las últimas notas de los huéspedes (`reputation_window`).
## Mientras haya menos notas que la ventana, los huecos cuentan como la reputación inicial, así que
## una sola nota no la dispara. Cambia el ritmo de llegadas (`arrival_factor`, que usa GuestSpawner).

## Llegó una nota nueva.
signal reputation_changed

## Una nota de la ventana: de quién, cuándo y cuál.
class Entry extends RefCounted:
	var guest_id: int = 0
	var day: int = 1
	## Minuto del día (0..1439).
	var minute: int = 0
	var result: GuestReview.Result


## Cuántas notas se han recibido en toda la partida.
var total_reviews: int = 0

var _rules: GuestRules
var _clock: GameClock
var _entries: Array[Entry] = [] # la más reciente primero


func _init(rules: GuestRules, clock: GameClock) -> void:
	_rules = rules
	_clock = clock


## Anota la nota de un huésped (con el día y la hora del reloj) y emite `reputation_changed`.
func add(guest_id: int, result: GuestReview.Result) -> void:
	var entry := Entry.new()
	entry.guest_id = guest_id
	entry.day = _clock.get_day()
	entry.minute = _clock.get_hour() * 60 + _clock.get_minute()
	entry.result = result
	_entries.push_front(entry)
	while _entries.size() > _rules.reputation_window:
		_entries.pop_back()
	total_reviews += 1
	reputation_changed.emit()


## Anota la nota que acaba de dejar un huésped (se conecta a `GuestRegistry.guest_reviewed`).
func add_review_of(guest: Guest) -> void:
	if guest.review != null:
		add(guest.id, guest.review)


## Las notas de la ventana, la más reciente primero.
func get_entries() -> Array[Entry]:
	return _entries.duplicate()


## La media de la ventana, con los huecos a la reputación inicial.
func get_value() -> float:
	var total: float = 0.0
	for entry: Entry in _entries:
		total += entry.result.score
	var empty_slots: int = maxi(_rules.reputation_window - _entries.size(), 0)
	total += empty_slots * _rules.initial_reputation
	return total / float(_entries.size() + empty_slots)


## Cuántas notas cuentan para la media.
func window_size() -> int:
	return _rules.reputation_window


## true si todavía no hay ninguna nota.
func is_initial() -> bool:
	return _entries.is_empty()


## Por cuánto se multiplica el intervalo entre llegadas (1,0 si la reputación no cuenta).
func arrival_factor() -> float:
	if not _rules.reputation_affects_arrivals:
		return 1.0
	return _rules.arrival_factor_for(get_value())


## Los motivos de la ventana agrupados por (motivo, etiqueta): `{"motive", "label", "count",
## "points"}`, primero los que más restan (luego los más repetidos). «Se fue sin habitación» lleva 0
## puntos en su nota (la nota es fija), así que aquí cuenta lo que le quitó a la nota de partida
## (`left_no_room_score − base_score`) para que salga entre los que más pesan.
func motive_summary() -> Array[Dictionary]:
	var rows: Dictionary = {} # "motivo|etiqueta" -> fila
	for entry: Entry in _entries:
		for item: GuestReview.Item in entry.result.items:
			var key: String = "%d|%s" % [item.motive, item.label]
			if not rows.has(key):
				rows[key] = {"motive": item.motive, "label": item.label, "count": 0, "points": 0}
			var row: Dictionary = rows[key]
			row["count"] = int(row["count"]) + 1
			var points: int = item.points
			if item.motive == GuestReview.Motive.LEFT_NO_ROOM:
				points = _rules.left_no_room_score - _rules.base_score
			row["points"] = int(row["points"]) + points
	var result: Array[Dictionary] = []
	for row: Dictionary in rows.values():
		result.append(row)
	result.sort_custom(_compare_rows)
	return result


static func _compare_rows(a: Dictionary, b: Dictionary) -> bool:
	if int(a["points"]) != int(b["points"]):
		return int(a["points"]) < int(b["points"])
	if int(a["count"]) != int(b["count"]):
		return int(a["count"]) > int(b["count"])
	if int(a["motive"]) != int(b["motive"]):
		return int(a["motive"]) < int(b["motive"])
	return String(a["label"]) < String(b["label"])


# --- Guardado -----------------------------------------------------------------------------------

func serialize() -> Dictionary:
	var notes: Array = []
	for entry: Entry in _entries:
		notes.append({
			"guest_id": entry.guest_id, "day": entry.day, "minute": entry.minute,
			"score": entry.result.score, "motives": result_motives_data(entry.result),
		})
	return {"notes": notes, "total_reviews": total_reviews}


## Los motivos de una nota tal como se guardan: `[[id de texto, puntos, etiqueta], ...]`.
static func result_motives_data(result: GuestReview.Result) -> Array:
	var motives: Array = []
	for item: GuestReview.Item in result.items:
		motives.append([String(GuestReview.MOTIVE_IDS[item.motive]), item.points, item.label])
	return motives


## Lee una nota guardada (`score` y `motives`); los errores van al lector.
static func read_result(data: Dictionary, reader: SaveReader, where: String) -> GuestReview.Result:
	var result := GuestReview.Result.new()
	result.score = reader.read_int(data, "score", where, 0, 10)
	for raw: Variant in reader.read_array(data, "motives", where):
		if typeof(raw) != TYPE_ARRAY or (raw as Array).size() != 3:
			reader.fail("%s: un motivo debe ser [id, puntos, etiqueta]" % where)
			continue
		var parts: Array = raw
		var motive: int = GuestReview.motive_from_id(StringName(str(parts[0]))) if typeof(parts[0]) == TYPE_STRING else -1
		if motive < 0:
			reader.fail("%s: motivo desconocido %s" % [where, str(parts[0])])
			continue
		if typeof(parts[2]) != TYPE_STRING:
			reader.fail("%s: la etiqueta de un motivo debe ser un texto" % where)
			continue
		var item := GuestReview.Item.new()
		item.motive = motive as GuestReview.Motive
		item.points = reader.as_int(parts[1], where, -100, 100)
		item.label = parts[2]
		result.items.append(item)
	return result


## Sustituye las notas por las guardadas. No emite señales.
func restore(data: Dictionary, reader: SaveReader) -> void:
	_entries.clear()
	var notes: Array = reader.read_array(data, "notes", "reputación")
	for i in range(notes.size()):
		var where: String = "reputación.notes[%d]" % i
		var row: Dictionary = reader.as_dict(notes[i], where)
		if row.is_empty():
			continue
		var entry := Entry.new()
		entry.guest_id = reader.read_int(row, "guest_id", where, 1)
		entry.day = reader.read_int(row, "day", where, 1)
		entry.minute = reader.read_int(row, "minute", where, 0, 1439)
		entry.result = read_result(row, reader, where)
		_entries.append(entry)
	if _entries.size() > _rules.reputation_window:
		_entries.resize(_rules.reputation_window)
	total_reviews = reader.read_int(data, "total_reviews", "reputación", _entries.size())
