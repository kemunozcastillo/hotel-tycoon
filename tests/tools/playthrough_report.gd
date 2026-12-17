extends RefCounted
## Las cifras de una partida simulada: muestras por hora, totales por día y el informe final
## (`days.csv` y `report.md`). Solo lee el estado; no guarda una referencia a él (así no hay ciclos
## con las señales a las que se conecta).

const CATEGORY_KEYS: Array[String] = [
	"build", "sale", "deposit", "final", "refund", "upkeep", "wages", "hiring", "award",
]

## Una fila por día (Dictionary), en orden.
var days: Array[Dictionary] = []
## Día y hora de cada estrella: [estrella, día, hora].
var stars: Array = []
## Motivos de nota: id de texto -> {"count", "points"}.
var motives: Dictionary = {}
var all_scores: Array[int] = []

var _day: Dictionary = {}
var _last_minutes_until_next: float = 0.0
var _last_arrived: int = 0
var _last_left_happy: int = 0
var _last_left_unhappy: int = 0


func connect_to(state: GameState) -> void:
	state.guests.guest_reviewed.connect(_on_reviewed)
	state.guests.guest_left.connect(_on_left)
	state.stars.star_earned.connect(_on_star_earned.bind(state.clock))
	_last_minutes_until_next = state.spawner.get_minutes_until_next()
	_start_day(state.clock.get_day())


func _start_day(day: int) -> void:
	_day = {
		"day": day, "arrived": 0, "arrival_attempts": 0, "left_happy": 0, "left_no_room": 0,
		"left_no_bath": 0, "reviews": 0, "score_sum": 0, "samples": 0, "occupied_sum": 0,
		"bedrooms_sum": 0, "queue_sum": 0, "queue_max": 0, "dirty_sum": 0, "bath_none_sum": 0,
		"bath_busy_sum": 0, "desk_unstaffed_hours": 0, "all_dirty_hours": 0, "all_occupied_hours": 0,
	}


## Cada tick: cuenta los intentos de llegada (el contador del spawner vuelve a subir).
func after_tick(state: GameState) -> void:
	var left: float = state.spawner.get_minutes_until_next()
	if left > _last_minutes_until_next + 0.001:
		_day["arrival_attempts"] = int(_day["arrival_attempts"]) + 1
	_last_minutes_until_next = left


## Una muestra por hora de juego.
func sample_hour(state: GameState) -> void:
	var guests: GuestRegistry = state.guests
	var bedrooms: Vector2i = guests.count_bedrooms_all()
	var bath: Vector2i = guests.count_bath_waiting_all()
	var queue: int = guests.get_waiting_count_all()
	_day["samples"] = int(_day["samples"]) + 1
	_day["occupied_sum"] = int(_day["occupied_sum"]) + guests.count_in_state(Guest.State.STAYING)
	_day["bedrooms_sum"] = int(_day["bedrooms_sum"]) + bedrooms.y
	_day["queue_sum"] = int(_day["queue_sum"]) + queue
	_day["queue_max"] = maxi(int(_day["queue_max"]), queue)
	_day["dirty_sum"] = int(_day["dirty_sum"]) + guests.count_dirty_bedrooms_all()
	_day["bath_none_sum"] = int(_day["bath_none_sum"]) + bath.x
	_day["bath_busy_sum"] = int(_day["bath_busy_sum"]) + bath.y
	var reasons: Dictionary = {}
	for guest: Guest in guests.get_guests():
		reasons[guests.wait_reason(guest)] = true
	if reasons.has(GuestRegistry.WaitReason.DESK_UNSTAFFED):
		_day["desk_unstaffed_hours"] = int(_day["desk_unstaffed_hours"]) + 1
	if reasons.has(GuestRegistry.WaitReason.ALL_DIRTY):
		_day["all_dirty_hours"] = int(_day["all_dirty_hours"]) + 1
	if reasons.has(GuestRegistry.WaitReason.ALL_OCCUPIED):
		_day["all_occupied_hours"] = int(_day["all_occupied_hours"]) + 1


## Cierra el día `day` (ya terminado) con lo que dice el libro y empieza el siguiente.
func close_day(state: GameState, day: int) -> void:
	var guests: GuestRegistry = state.guests
	_day["arrived"] = guests.total_arrived - _last_arrived
	_day["left_happy"] = guests.total_left_happy - _last_left_happy
	_day["left_unhappy"] = guests.total_left_unhappy - _last_left_unhappy
	_last_arrived = guests.total_arrived
	_last_left_happy = guests.total_left_happy
	_last_left_unhappy = guests.total_left_unhappy
	for i in range(Ledger.CATEGORY_COUNT):
		_day[CATEGORY_KEYS[i]] = state.ledger.get_day_total(day, i as Ledger.Category)
	# El mantenimiento de un día se cobra al empezar el siguiente: se anota en el día que empieza.
	_day["balance"] = state.ledger.balance
	_day["reputation"] = state.reputation.get_value()
	_day["stars"] = state.stars.get_stars()
	_day["bedrooms"] = guests.count_bedrooms_all().y
	_day["staff"] = state.staff.get_members().size()
	days.append(_day)
	_start_day(day + 1)


func _on_reviewed(guest: Guest) -> void:
	if guest.review == null:
		return
	_day["reviews"] = int(_day["reviews"]) + 1
	_day["score_sum"] = int(_day["score_sum"]) + guest.review.score
	all_scores.append(guest.review.score)
	for item: GuestReview.Item in guest.review.items:
		var key: String = String(GuestReview.MOTIVE_IDS[item.motive])
		if item.label != "":
			key += " (%s)" % item.label
		if not motives.has(key):
			motives[key] = {"count": 0, "points": 0}
		motives[key]["count"] = int(motives[key]["count"]) + 1
		motives[key]["points"] = int(motives[key]["points"]) + item.points


func _on_left(guest: Guest) -> void:
	if guest.left_early:
		_day["left_no_bath"] = int(_day["left_no_bath"]) + 1
	elif guest.left_unhappy:
		_day["left_no_room"] = int(_day["left_no_room"]) + 1


func _on_star_earned(star_count: int, clock: GameClock) -> void:
	stars.append([star_count, clock.get_day(), clock.get_hour()])


# --- Salida --------------------------------------------------------------------------------------

const CSV_COLUMNS: Array[String] = [
	"day", "balance", "income", "expenses", "net", "deposit", "final", "refund", "sale", "award",
	"build", "upkeep", "wages", "hiring", "arrived", "arrival_attempts", "left_happy", "left_no_room",
	"left_no_bath", "reviews", "avg_score", "reputation", "stars", "bedrooms", "staff", "occupancy",
	"avg_queue", "queue_max", "avg_dirty", "bath_none", "bath_busy", "desk_unstaffed_hours",
	"all_dirty_hours", "all_occupied_hours",
]


static func income_of(row: Dictionary) -> int:
	var total: int = 0
	for key: String in CATEGORY_KEYS:
		total += maxi(int(row[key]), 0)
	return total


static func expenses_of(row: Dictionary) -> int:
	var total: int = 0
	for key: String in CATEGORY_KEYS:
		total += maxi(-int(row[key]), 0)
	return total


static func derived(row: Dictionary, column: String) -> String:
	var samples: int = maxi(int(row["samples"]), 1)
	match column:
		"income":
			return str(income_of(row))
		"expenses":
			return str(expenses_of(row))
		"net":
			return str(income_of(row) - expenses_of(row))
		"avg_score":
			return "%.2f" % (float(row["score_sum"]) / row["reviews"]) if int(row["reviews"]) > 0 else ""
		"reputation":
			return "%.2f" % float(row["reputation"])
		"occupancy":
			var beds: int = int(row["bedrooms_sum"])
			return "%.2f" % (float(row["occupied_sum"]) / beds) if beds > 0 else "0.00"
		"avg_queue":
			return "%.2f" % (float(row["queue_sum"]) / samples)
		"avg_dirty":
			return "%.2f" % (float(row["dirty_sum"]) / samples)
		"bath_none":
			return "%.2f" % (float(row["bath_none_sum"]) / samples)
		"bath_busy":
			return "%.2f" % (float(row["bath_busy_sum"]) / samples)
	return str(row[column])


func to_csv() -> String:
	var lines := PackedStringArray([",".join(CSV_COLUMNS)])
	for row: Dictionary in days:
		var cells := PackedStringArray()
		for column: String in CSV_COLUMNS:
			cells.append(derived(row, column))
		lines.append(",".join(cells))
	return "\n".join(lines) + "\n"


## Totales de toda la partida (para el resumen y la comparación entre partidas).
func totals() -> Dictionary:
	var result: Dictionary = {}
	for key: String in CATEGORY_KEYS:
		result[key] = 0
	for key: String in ["arrived", "arrival_attempts", "left_happy", "left_no_room", "left_no_bath",
			"reviews", "score_sum", "desk_unstaffed_hours", "all_dirty_hours", "all_occupied_hours",
			"occupied_sum", "bedrooms_sum", "queue_sum", "samples", "bath_none_sum", "bath_busy_sum"]:
		result[key] = 0
	for row: Dictionary in days:
		for key: String in result.keys():
			result[key] = int(result[key]) + int(row[key])
	return result


## La racha más larga de días acabados en negativo y el saldo mínimo.
func bankruptcy() -> Dictionary:
	var longest: int = 0
	var current: int = 0
	var first_day: int = -1
	var lowest: int = 0
	for row: Dictionary in days:
		lowest = mini(lowest, int(row["balance"]))
		if int(row["balance"]) < 0:
			current += 1
			if first_day < 0:
				first_day = int(row["day"])
			longest = maxi(longest, current)
		else:
			current = 0
	return {"longest": longest, "first_day": first_day, "lowest": lowest}


func star_day(star: int) -> int:
	for entry: Array in stars:
		if int(entry[0]) == star:
			return int(entry[1])
	return -1


## Las metas que faltan de la siguiente estrella al acabar, ya en palabras («Reputación: 5,8 / 6,0»).
static func pending_goals(state: GameState) -> Array[String]:
	var result: Array[String] = []
	var level: StarLevel = state.stars.next_level()
	if level == null:
		return result
	for i in range(level.goals.size()):
		if state.stars.is_goal_done(i):
			continue
		var goal: StarGoal = level.goals[i]
		result.append(StarTexts.goal_text(goal, state.stars.goal_value(goal), state.room_types, state.staff_rules))
	return result


func to_markdown(title: String, state: GameState, strategy_log: Array, settings: Dictionary) -> String:
	var t: Dictionary = totals()
	var lines := PackedStringArray()
	lines.append("# %s" % title)
	lines.append("")
	lines.append("Ajustes: %s" % ", ".join(_pairs(settings)))
	lines.append("")
	lines.append("## Resumen")
	lines.append("")
	var last: Dictionary = days[-1] if not days.is_empty() else {}
	var income: int = 0
	var expenses: int = 0
	for row: Dictionary in days:
		income += income_of(row)
		expenses += expenses_of(row)
	var bust: Dictionary = bankruptcy()
	lines.append("- Saldo final: **%d €** (mínimo %d €; racha más larga en negativo: %d días%s)" % [
			int(last.get("balance", 0)), int(bust["lowest"]), int(bust["longest"]),
			"" if int(bust["first_day"]) < 0 else ", el primero el día %d" % int(bust["first_day"])])
	lines.append("- Entradas %d € · salidas %d € · neto %d €" % [income, expenses, income - expenses])
	lines.append("- Estrellas: **%d** · %s" % [state.stars.get_stars(), _stars_line()])
	lines.append("- Reputación final: %.2f · notas: %d, media %s" % [state.reputation.get_value(),
			int(t["reviews"]), "%.2f" % (float(t["score_sum"]) / int(t["reviews"])) if int(t["reviews"]) > 0 else "—"])
	lines.append("- Huéspedes: %d intentos de llegada, %d llegaron, %d se fueron contentos, %d sin habitación, %d antes de tiempo (sin baño)" % [
			int(t["arrival_attempts"]), int(t["arrived"]), int(t["left_happy"]), int(t["left_no_room"]), int(t["left_no_bath"])])
	lines.append("- Dormitorios al final: %d · personal: %d · ocupación media %.0f %%" % [
			int(last.get("bedrooms", 0)), int(last.get("staff", 0)),
			100.0 * int(t["occupied_sum"]) / maxi(int(t["bedrooms_sum"]), 1)])
	lines.append("")
	lines.append("### Dinero por categoría (toda la partida)")
	lines.append("")
	lines.append("| Categoría | € |")
	lines.append("|---|---:|")
	for key: String in CATEGORY_KEYS:
		lines.append("| %s | %d |" % [key, int(t[key])])
	lines.append("")
	lines.append("### Cuellos de botella (horas de juego con al menos un huésped así)")
	lines.append("")
	lines.append("- Mostrador sin atender con gente esperando: %d h" % int(t["desk_unstaffed_hours"]))
	lines.append("- Esperando dormitorio con los libres sucios: %d h" % int(t["all_dirty_hours"]))
	lines.append("- Esperando dormitorio con todos ocupados: %d h" % int(t["all_occupied_hours"]))
	lines.append("- Cola media en recepción: %.2f · huéspedes sin baño al que ir (media por hora): %.2f · con los baños ocupados: %.2f" % [
			float(t["queue_sum"]) / maxi(int(t["samples"]), 1), float(t["bath_none_sum"]) / maxi(int(t["samples"]), 1),
			float(t["bath_busy_sum"]) / maxi(int(t["samples"]), 1)])
	lines.append("")
	lines.append("### Motivos de las notas")
	lines.append("")
	lines.append("| Motivo | Veces | Puntos |")
	lines.append("|---|---:|---:|")
	var keys: Array = motives.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return int(motives[a]["points"]) < int(motives[b]["points"]))
	for key: String in keys:
		lines.append("| %s | %d | %d |" % [key, int(motives[key]["count"]), int(motives[key]["points"])])
	lines.append("")
	lines.append("Reparto de notas: %s" % _histogram())
	lines.append("")
	var pending: Array[String] = pending_goals(state)
	if not pending.is_empty():
		lines.append("### Lo que falta para la siguiente estrella")
		lines.append("")
		for goal: String in pending:
			lines.append("- %s" % goal)
		lines.append("")
	lines.append("### Por día")
	lines.append("")
	lines.append("| Día | Saldo | Entradas | Salidas | Llegan | Contentos | Sin hab. | Sin baño | Nota media | Rep. | ★ | Dorm. | Ocup. | Mostrador vacío (h) |")
	lines.append("|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
	for row: Dictionary in days:
		lines.append("| %d | %d | %d | %d | %d | %d | %d | %d | %s | %s | %d | %d | %s | %d |" % [
				int(row["day"]), int(row["balance"]), income_of(row), expenses_of(row), int(row["arrived"]),
				int(row["left_happy"]), int(row["left_no_room"]), int(row["left_no_bath"]),
				derived(row, "avg_score"), derived(row, "reputation"), int(row["stars"]), int(row["bedrooms"]),
				derived(row, "occupancy"), int(row["desk_unstaffed_hours"])])
	lines.append("")
	lines.append("### Lo que hizo el jugador")
	lines.append("")
	for entry: Array in strategy_log:
		lines.append("- Día %d, %02d h: %s" % [int(entry[0]), int(entry[1]), entry[2]])
	lines.append("")
	return "\n".join(lines)


func _stars_line() -> String:
	if stars.is_empty():
		return "ninguna"
	var parts := PackedStringArray()
	for entry: Array in stars:
		parts.append("%d★ el día %d a las %02d h" % [int(entry[0]), int(entry[1]), int(entry[2])])
	return ", ".join(parts)


func _histogram() -> String:
	var counts: Array[int] = []
	counts.resize(11)
	for score: int in all_scores:
		counts[clampi(score, 0, 10)] += 1
	var parts := PackedStringArray()
	for i in range(11):
		if counts[i] > 0:
			parts.append("%d: %d" % [i, counts[i]])
	return ", ".join(parts) if not parts.is_empty() else "—"


static func _pairs(settings: Dictionary) -> PackedStringArray:
	var parts := PackedStringArray()
	for key: String in settings.keys():
		parts.append("%s = %s" % [key, str(settings[key])])
	return parts
