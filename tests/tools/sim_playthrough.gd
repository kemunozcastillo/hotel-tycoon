extends SceneTree
## Partidas simuladas sin ventana: parte de `GameState.new_hotel_game()` (las reglas reales de
## data/), deja jugar a una estrategia sencilla (tests/tools/playthrough_strategy.gd) y escribe un
## informe por partida (`report.md` y `days.csv`) y un resumen comparativo (`README.md`).
##
##   godot --headless --path . --script res://tests/tools/sim_playthrough.gd -- \
##       --days 30 --seeds 1,2,3 --strategy all --out docs/balance/actual
##
## Opciones (todas opcionales):
##   --days N        días de juego (30)
##   --seeds a,b,c   semillas (1); cada semilla es una partida distinta, reproducible
##   --strategy x    basica, 24h, confort o all (all)
##   --step M        minutos de juego por tick (0,5; con 0,1 tarda el doble y da cifras parecidas)
##   --out carpeta   carpeta del informe, relativa al proyecto o absoluta (docs/balance/actual)
##   --title texto   título del resumen
##
## Misma semilla y estrategia → mismo `days.csv`. Termina con código 1 si algo falla al arrancar.

const Strategy := preload("res://tests/tools/playthrough_strategy.gd")
const Report := preload("res://tests/tools/playthrough_report.gd")


func _initialize() -> void:
	var options: Dictionary = _parse(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr(options["error"])
		quit(1)
		return
	var out: String = String(options["out"])
	var out_dir: String = out if out.is_absolute_path() else ProjectSettings.globalize_path("res://" + out)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var rows: Array[Dictionary] = []
	for strategy_name: String in options["strategies"]:
		for seed_value: int in options["seeds"]:
			rows.append(_play(strategy_name, seed_value, int(options["days"]), float(options["step"]), out_dir))
	# El resumen junta todas las partidas de la carpeta (también las de otros procesos en paralelo).
	rows = _collect_rows(out_dir)
	var summary: String = _summary(String(options["title"]), rows, options)
	_write(out_dir.path_join("README.md"), summary)
	print("Informe en %s" % out_dir)
	quit(0)


## Juega una partida y escribe su informe. Devuelve la fila del resumen.
func _play(strategy_name: String, seed_value: int, day_count: int, step: float, out_dir: String) -> Dictionary:
	var started_ms: int = Time.get_ticks_msec()
	var state := GameState.new_hotel_game()
	state.guests.set_seed(seed_value)
	state.guests.needs.set_seed(seed_value * 7 + 1)
	state.spawner.set_seed(seed_value * 13 + 2)
	state.wander.set_seed(seed_value * 17 + 3)
	state.staff.sync_clock()
	var strategy: RefCounted = Strategy.create(strategy_name)
	var report: RefCounted = Report.new()
	report.connect_to(state)

	# Del día 1 a las 08:00 hasta el final del día `day_count`.
	var end_minutes: float = day_count * GameClock.HOURS_PER_DAY * GameClock.MINUTES_PER_HOUR
	var last_hour: int = -1
	var last_day: int = state.clock.get_day()
	while state.clock.total_minutes < end_minutes - 0.0001:
		var hour: int = state.clock.total_hours()
		if hour != last_hour:
			last_hour = hour
			strategy.decide(state)
			report.sample_hour(state)
		state.tick(step)
		report.after_tick(state)
		var day: int = state.clock.get_day()
		if day != last_day:
			report.close_day(state, last_day)
			last_day = day

	var label: String = "%s-s%d" % [strategy_name, seed_value]
	var run_dir: String = out_dir.path_join(label)
	DirAccess.make_dir_recursive_absolute(run_dir)
	var seconds: float = (Time.get_ticks_msec() - started_ms) / 1000.0
	var settings: Dictionary = {"estrategia": strategy_name, "semilla": seed_value, "días": day_count,
			"paso (min)": step, "tiempo real (s)": "%.1f" % seconds}
	_write(run_dir.path_join("days.csv"), report.to_csv())
	_write(run_dir.path_join("report.md"), report.to_markdown("Partida %s" % label, state, strategy.log, settings))
	print("%s: %d días en %.1f s, saldo %d €, %d★" % [label, day_count, seconds, state.ledger.balance, state.stars.get_stars()])

	var totals: Dictionary = report.totals()
	var bust: Dictionary = report.bankruptcy()
	var row: Dictionary = {
		"label": label, "balance": state.ledger.balance, "lowest": bust["lowest"], "negative_days": bust["longest"],
		"stars": state.stars.get_stars(), "reputation": state.reputation.get_value(),
		"reviews": totals["reviews"], "avg_score": float(totals["score_sum"]) / maxi(int(totals["reviews"]), 1),
		"occupancy": float(totals["occupied_sum"]) / maxi(int(totals["bedrooms_sum"]), 1),
		"left_happy": totals["left_happy"], "left_no_room": totals["left_no_room"],
		"left_no_bath": totals["left_no_bath"], "desk_unstaffed": totals["desk_unstaffed_hours"],
		"bedrooms": state.guests.count_bedrooms_all().y, "seconds": seconds,
	}
	for star in range(1, 6):
		row["star%d" % star] = report.star_day(star)
	_write(run_dir.path_join("summary.json"), JSON.stringify(row, "\t"))
	return row


## Las filas de resumen de todas las partidas de la carpeta, por nombre.
static func _collect_rows(out_dir: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var names: PackedStringArray = DirAccess.get_directories_at(out_dir)
	names.sort()
	for dir_name: String in names:
		var path: String = out_dir.path_join(dir_name).path_join("summary.json")
		if not FileAccess.file_exists(path):
			continue
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(data) == TYPE_DICTIONARY:
			rows.append(data)
	return rows


func _summary(title: String, rows: Array[Dictionary], options: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("# %s" % title)
	lines.append("")
	lines.append("%d días por partida, paso de %s min. Generado por `tests/tools/sim_playthrough.gd`; cada carpeta tiene el `report.md` y el `days.csv` de su partida." % [
			int(options["days"]), str(options["step"])])
	lines.append("")
	lines.append("| Partida | Saldo final | Mínimo | Días seguidos en negativo | ★ | Días de 1★..5★ | Reputación | Nota media | Ocupación | Contentos | Sin habitación | Sin baño | Mostrador vacío (h) | Dorm. | s |")
	lines.append("|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
	for row: Dictionary in rows:
		var star_days := PackedStringArray()
		for star in range(1, 6):
			var day: int = int(row["star%d" % star])
			star_days.append("—" if day < 0 else str(day))
		lines.append("| %s | %d | %d | %d | %d | %s | %.2f | %.2f | %.0f %% | %d | %d | %d | %d | %d | %.0f |" % [
				row["label"], int(row["balance"]), int(row["lowest"]), int(row["negative_days"]), int(row["stars"]),
				" · ".join(star_days), float(row["reputation"]), float(row["avg_score"]), 100.0 * float(row["occupancy"]),
				int(row["left_happy"]), int(row["left_no_room"]), int(row["left_no_bath"]), int(row["desk_unstaffed"]),
				int(row["bedrooms"]), float(row["seconds"])])
	lines.append("")
	return "\n".join(lines)


func _parse(args: PackedStringArray) -> Dictionary:
	var options: Dictionary = {"days": 30, "seeds": [1], "strategies": Strategy.names(), "step": 0.5,
			"out": "docs/balance/actual", "title": "Partidas simuladas"}
	var i: int = 0
	while i < args.size():
		var key: String = args[i]
		var value: String = args[i + 1] if i + 1 < args.size() else ""
		match key:
			"--days":
				options["days"] = maxi(1, value.to_int())
			"--seeds":
				var seeds: Array[int] = []
				for part: String in value.split(",", false):
					seeds.append(part.to_int())
				options["seeds"] = seeds
			"--strategy":
				if value == "all":
					options["strategies"] = Strategy.names()
				elif Strategy.names().has(value):
					options["strategies"] = [value]
				else:
					return {"error": "Estrategia desconocida: %s (%s o all)" % [value, ", ".join(Strategy.names())]}
			"--step":
				options["step"] = clampf(value.to_float(), 0.05, 5.0)
			"--out":
				options["out"] = value
			"--title":
				options["title"] = value
			_:
				return {"error": "Opción desconocida: %s" % key}
		i += 2
	return options


static func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("No se pudo escribir %s" % path)
		return
	file.store_string(text)
