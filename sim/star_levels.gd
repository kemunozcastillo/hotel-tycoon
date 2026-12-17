class_name StarLevels
extends RefCounted
## Catálogo de estrellas cargado de data/star_levels.json: la posición en la lista es la estrella
## (la 1.ª entrada da la 1.ª estrella); cada una tiene nombre, premio y metas (StarLevel, StarGoal).
## Lo mal formado se descarta con un aviso en `warnings` (una meta; un nivel sin metas válidas
## entero, y entonces los siguientes suben un puesto); un premio mal escrito cae a 0. Nunca impide
## arrancar el juego.
##
## Los ids de habitación, empleado y nivel de confort se comprueban aparte con `check_catalogs`,
## porque el catálogo se carga sin los demás. `disabled()` es un catálogo vacío y desactivado: así
## empieza `GameState.new(...)` (nada bloqueado, sin metas ni premios).
##
## Nota para la exportación: hay que incluir `data/*.json` en el filtro de exportación del preset.

const DEFAULT_PATH: String = "res://data/star_levels.json"
## Estrellas como mucho (los niveles que sobran se descartan con un aviso).
const MAX_STARS: int = 5

## false solo en `disabled()`: el progreso por estrellas no existe en esa partida.
var enabled: bool = true
## Problemas encontrados al cargar (vacío si todo estaba bien).
var warnings: Array[String] = []

var _levels: Array[StarLevel] = []


## Carga data/star_levels.json y muestra los avisos en la consola.
static func load_default() -> StarLevels:
	return load_file(DEFAULT_PATH)


## Con `report_warnings` los avisos también se escriben en la consola (push_warning).
static func load_file(path: String, report_warnings: bool = true) -> StarLevels:
	var levels: StarLevels
	if not FileAccess.file_exists(path):
		levels = StarLevels.new()
		levels.warnings.append("no existe el archivo de estrellas: %s" % path)
	else:
		levels = parse(FileAccess.get_file_as_string(path))
	if report_warnings:
		for warning: String in levels.warnings:
			push_warning("star_levels: %s" % warning)
	return levels


## Catálogo vacío y desactivado.
static func disabled() -> StarLevels:
	var levels := StarLevels.new()
	levels.enabled = false
	return levels


## Interpreta el texto de un JSON. No escribe nada en la consola (los avisos van en `warnings`).
static func parse(text: String) -> StarLevels:
	var levels := StarLevels.new()
	var json := JSON.new()
	if json.parse(text) != OK:
		levels.warnings.append("JSON inválido (línea %d): %s" % [json.get_error_line(), json.get_error_message()])
		return levels
	var root: Variant = json.data
	if typeof(root) != TYPE_DICTIONARY or typeof((root as Dictionary).get("star_levels")) != TYPE_ARRAY:
		levels.warnings.append("se esperaba un objeto con la lista \"star_levels\"")
		return levels
	var entries: Array = (root as Dictionary)["star_levels"]
	for i in range(entries.size()):
		if typeof(entries[i]) != TYPE_DICTIONARY:
			levels.warnings.append("estrella %d descartada: no es un objeto" % (i + 1))
			continue
		var level: StarLevel = levels._read_level(entries[i] as Dictionary, i + 1)
		if level == null:
			continue
		if levels._levels.size() >= MAX_STARS:
			levels.warnings.append("estrella %d descartada: hay como mucho %d" % [i + 1, MAX_STARS])
			continue
		levels._levels.append(level)
	return levels


## Descarta (con aviso) las metas que nombran un tipo de habitación o de empleado que no existe o un
## nivel de confort que no tiene el dormitorio, y luego los niveles que se quedan sin metas.
func check_catalogs(room_types: RoomTypeCatalog, staff_rules: StaffRules) -> void:
	var bedroom: RoomType = room_types.get_type(GuestRegistry.BEDROOM_TYPE)
	var comfort_names: Array[String] = []
	if bedroom != null:
		for comfort: RoomType.ComfortLevel in bedroom.comfort_levels:
			comfort_names.append(comfort.name)
	var kept: Array[StarLevel] = []
	for star in range(_levels.size()):
		var level: StarLevel = _levels[star]
		var goals: Array[StarGoal] = []
		for goal: StarGoal in level.goals:
			var problem: String = ""
			match goal.kind:
				StarGoal.Kind.OPERATIONAL_ROOMS:
					if not room_types.has_type(goal.room_type):
						problem = "el tipo de habitación '%s' no existe" % goal.room_type
				StarGoal.Kind.STAFF_COUNT:
					if not staff_rules.has_type(goal.staff_type):
						problem = "el puesto '%s' no existe" % goal.staff_type
				StarGoal.Kind.COMFORT_ROOMS:
					if not comfort_names.has(goal.comfort_level):
						problem = "el dormitorio no tiene el nivel de confort '%s'" % goal.comfort_level
			if problem.is_empty():
				goals.append(goal)
			else:
				warnings.append("'%s': meta descartada: %s" % [level.name, problem])
		level.goals = goals
		if goals.is_empty():
			warnings.append("'%s' descartada: se queda sin metas" % level.name)
		else:
			kept.append(level)
	_levels = kept


func get_levels() -> Array[StarLevel]:
	return _levels.duplicate()


func count() -> int:
	return _levels.size()


## El nivel de esa estrella (1..count()), o null fuera de rango.
func get_level(star: int) -> StarLevel:
	if star < 1 or star > _levels.size():
		return null
	return _levels[star - 1]


## Lee un nivel; null (con aviso) si no tiene ninguna meta válida.
func _read_level(data: Dictionary, star: int) -> StarLevel:
	var level := StarLevel.new()
	var raw_name: Variant = data.get("name")
	if typeof(raw_name) == TYPE_STRING and not (raw_name as String).strip_edges().is_empty():
		level.name = (raw_name as String).strip_edges()
	else:
		level.name = "Estrella %d" % star
	if data.has("reward"):
		var raw_reward: Variant = data["reward"]
		var numeric: bool = typeof(raw_reward) == TYPE_INT or typeof(raw_reward) == TYPE_FLOAT
		if numeric and float(raw_reward) >= 0.0 and float(raw_reward) == floorf(float(raw_reward)):
			level.reward = int(raw_reward)
		else:
			warnings.append("'%s': 'reward' debe ser un entero >= 0; queda en 0" % level.name)
	var raw_goals: Variant = data.get("goals", [])
	if typeof(raw_goals) == TYPE_ARRAY:
		for entry: Variant in raw_goals as Array:
			if typeof(entry) != TYPE_DICTIONARY:
				warnings.append("'%s': meta descartada: no es un objeto" % level.name)
				continue
			var errors: Array[String] = []
			var goal: StarGoal = StarGoal.from_dict(entry as Dictionary, errors)
			if goal == null:
				for error: String in errors:
					warnings.append("'%s': meta descartada: %s" % [level.name, error])
			else:
				level.goals.append(goal)
	if level.goals.is_empty():
		warnings.append("'%s' (estrella %d) descartada: no tiene metas válidas" % [level.name, star])
		return null
	return level
