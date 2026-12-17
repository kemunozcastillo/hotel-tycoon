class_name GuestRules
extends RefCounted
## Reglas de los huéspedes cargadas desde data/guest_rules.json: sus ganas de ir al baño, cómo se
## calcula la nota que dejan al irse, la reputación del hotel (la media de las últimas notas) y la
## queja con descuento. Lo mal formado cae al valor por defecto y queda anotado en `warnings`; nunca
## impide arrancar el juego. Los valores son provisionales.
##
## Nota para la exportación: incluir `data/*.json` en el filtro de exportación del preset.

const DEFAULT_PATH: String = "res://data/guest_rules.json"
## Las claves de `motives` (puntos que suma o resta cada motivo de la nota).
const MOTIVE_KEYS: Array[StringName] = [
	&"comfort_level", &"private_bath", &"wait_medium", &"wait_long",
	&"bath_queue", &"bath_far", &"bath_desperate", &"room_lost", &"elevator_wait",
]
const DEFAULT_MOTIVE_POINTS: Dictionary = {
	&"comfort_level": 1, &"private_bath": 1, &"wait_medium": -1, &"wait_long": -2,
	&"bath_queue": -1, &"bath_far": -1, &"bath_desperate": -3, &"room_lost": -2, &"elevator_wait": -1,
}
const DEFAULT_ARRIVAL_POINTS: Array[Vector2] = [Vector2(0, 3.0), Vector2(5, 1.0), Vector2(10, 0.6)]

## Si es false, a los huéspedes no les entran ganas de ir al baño (y el baño privado no suma al
## precio).
var needs_enabled: bool = true
## Si es false, la reputación no cambia el ritmo de llegadas.
var reputation_affects_arrivals: bool = true
## Si es false, una nota baja no aplica descuento.
var complaints_enabled: bool = true

## Minutos entre una llegada automática y la siguiente, antes del factor de la reputación (se sortea
## entre ambos).
var arrival_interval_min: float = 15.0
var arrival_interval_max: float = 45.0
## Minutos que se aloja un huésped en su dormitorio (se sortea entre ambos).
var stay_min_minutes: float = 120.0
var stay_max_minutes: float = 360.0

## Minutos de estancia entre unas ganas y las siguientes (se sortea entre ambos).
var urge_interval_min: float = 120.0
var urge_interval_max: float = 180.0
## Minutos que tarda en el inodoro y en el lavabo.
var toilet_minutes: float = 5.0
var sink_minutes: float = 2.0
## Si tarda más de esto en llegar al inodoro desde que se levanta, el baño le queda lejos.
var bath_far_minutes: float = 10.0
## Con ganas durante tanto tiempo, anota que no pudo ir al baño.
var desperate_minutes: float = 30.0
## Con ganas durante tanto tiempo, se marcha antes de tiempo.
var give_up_minutes: float = 60.0

## Nota de partida de una estancia normal (0..10).
var base_score: int = 7
## Espera hasta tener habitación a partir de la cual resta (más de 15: media; más de 30: larga).
var wait_medium_minutes: float = 15.0
var wait_long_minutes: float = 30.0
## Más de estos minutos esperando el ascensor (en total) es un motivo de la nota («esperó al ascensor»).
var elevator_wait_minutes: float = 5.0
## Puntos de cada motivo (clave de MOTIVE_KEYS -> int).
var motive_points: Dictionary = DEFAULT_MOTIVE_POINTS.duplicate()
## Nota fija de quien se va enfadado sin habitación.
var left_no_room_score: int = 1
## Nota máxima de quien se va antes de tiempo por no poder ir al baño.
var left_no_bath_max_score: int = 3

## Cuántas notas recientes cuentan para la reputación.
var reputation_window: int = 20
## Reputación de un hotel sin notas (y valor de los huecos de la ventana).
var initial_reputation: float = 5.0
## Factor del intervalo entre llegadas según la reputación: x = reputación, y = factor (ordenados
## por x; entre puntos se interpola).
var arrival_points: Array[Vector2] = DEFAULT_ARRIVAL_POINTS.duplicate()

## Con una nota así o menor, el huésped se queja y paga menos el resto de la estancia.
var complaint_max_score: int = 4
## Porcentaje que se descuenta del resto al quejarse.
var complaint_discount_percent: int = 50

## Problemas encontrados al cargar (vacío si todo estaba bien).
var warnings: Array[String] = []


## Carga data/guest_rules.json y muestra los avisos en la consola.
static func load_default() -> GuestRules:
	return load_file(DEFAULT_PATH)


## Con `report_warnings` los avisos también se escriben en la consola (push_warning).
static func load_file(path: String, report_warnings: bool = true) -> GuestRules:
	var rules: GuestRules
	if not FileAccess.file_exists(path):
		rules = GuestRules.new()
		rules.warnings.append("no existe el archivo de huéspedes: %s" % path)
	else:
		rules = parse(FileAccess.get_file_as_string(path))
	if report_warnings:
		for warning: String in rules.warnings:
			push_warning("guest_rules: %s" % warning)
	return rules


## Las mismas cifras que el archivo pero sin ningún efecto: sin ganas de ir al baño, sin cambiar las
## llegadas y sin descuentos (lo usa `GameState.new` por defecto). Las notas se siguen calculando.
## Las llegadas y las estancias duran lo de siempre (los valores por defecto del código, no los del
## archivo), así las pruebas de otras fases no dependen de cómo se equilibre el juego.
static func disabled() -> GuestRules:
	var rules: GuestRules = load_file(DEFAULT_PATH, false)
	rules.needs_enabled = false
	rules.reputation_affects_arrivals = false
	rules.complaints_enabled = false
	var classic := GuestRules.new()
	rules.arrival_interval_min = classic.arrival_interval_min
	rules.arrival_interval_max = classic.arrival_interval_max
	rules.stay_min_minutes = classic.stay_min_minutes
	rules.stay_max_minutes = classic.stay_max_minutes
	return rules


## Interpreta el texto de un JSON. No escribe nada en la consola (los avisos van en `warnings`).
static func parse(text: String) -> GuestRules:
	var rules := GuestRules.new()
	var json := JSON.new()
	if json.parse(text) != OK:
		rules.warnings.append("JSON inválido (línea %d): %s" % [json.get_error_line(), json.get_error_message()])
		return rules
	if typeof(json.data) != TYPE_DICTIONARY:
		rules.warnings.append("se esperaba un objeto")
		return rules
	var dict: Dictionary = json.data

	rules.needs_enabled = rules._read_bool(dict, "needs_enabled", true)
	rules.reputation_affects_arrivals = rules._read_bool(dict, "reputation_affects_arrivals", true)
	rules.complaints_enabled = rules._read_bool(dict, "complaints_enabled", true)

	var arrival_min: float = rules._read_number(dict, "arrival_interval_min", 15.0, 1.0)
	var arrival_max: float = rules._read_number(dict, "arrival_interval_max", 45.0, 1.0)
	if arrival_min > arrival_max:
		rules.warnings.append("'arrival_interval_min' no puede ser mayor que 'arrival_interval_max'")
	else:
		rules.arrival_interval_min = arrival_min
		rules.arrival_interval_max = arrival_max
	var stay_min: float = rules._read_number(dict, "stay_min_minutes", 120.0, 1.0)
	var stay_max: float = rules._read_number(dict, "stay_max_minutes", 360.0, 1.0)
	if stay_min > stay_max:
		rules.warnings.append("'stay_min_minutes' no puede ser mayor que 'stay_max_minutes'")
	else:
		rules.stay_min_minutes = stay_min
		rules.stay_max_minutes = stay_max

	var urge_min: float = rules._read_number(dict, "urge_interval_min", 120.0, 1.0)
	var urge_max: float = rules._read_number(dict, "urge_interval_max", 180.0, 1.0)
	if urge_min > urge_max:
		rules.warnings.append("'urge_interval_min' no puede ser mayor que 'urge_interval_max'")
	else:
		rules.urge_interval_min = urge_min
		rules.urge_interval_max = urge_max
	rules.toilet_minutes = rules._read_number(dict, "toilet_minutes", 5.0, 0.1)
	rules.sink_minutes = rules._read_number(dict, "sink_minutes", 2.0, 0.1)
	rules.bath_far_minutes = rules._read_number(dict, "bath_far_minutes", 10.0, 0.0)
	rules.desperate_minutes = rules._read_number(dict, "desperate_minutes", 30.0, 0.0)
	rules.give_up_minutes = rules._read_number(dict, "give_up_minutes", 60.0, 0.0)

	rules.base_score = rules._read_score(dict, "base_score", 7)
	rules.wait_medium_minutes = rules._read_number(dict, "wait_medium_minutes", 15.0, 0.0)
	rules.wait_long_minutes = rules._read_number(dict, "wait_long_minutes", 30.0, 0.0)
	rules.elevator_wait_minutes = rules._read_number(dict, "elevator_wait_minutes", 5.0, 0.0)
	rules._read_motives(dict)
	rules.left_no_room_score = rules._read_score(dict, "left_no_room_score", 1)
	rules.left_no_bath_max_score = rules._read_score(dict, "left_no_bath_max_score", 3)

	rules.reputation_window = int(rules._read_number(dict, "reputation_window", 20.0, 1.0))
	rules.initial_reputation = rules._read_number(dict, "initial_reputation", 5.0, 0.0)
	if rules.initial_reputation > 10.0:
		rules.warnings.append("'initial_reputation' debe estar entre 0 y 10")
		rules.initial_reputation = 5.0
	rules._read_arrival_points(dict)

	rules.complaint_max_score = rules._read_score(dict, "complaint_max_score", 4)
	var percent: float = rules._read_number(dict, "complaint_discount_percent", 50.0, 0.0)
	if percent > 100.0:
		rules.warnings.append("'complaint_discount_percent' debe estar entre 0 y 100")
		percent = 50.0
	rules.complaint_discount_percent = int(percent)
	return rules


## Puntos de un motivo de la nota (0 si la clave no existe).
func points(motive_key: StringName) -> int:
	return int(motive_points.get(motive_key, 0))


## Factor del intervalo entre llegadas para esa reputación: interpolación lineal entre los puntos de
## `arrival_points`; fuera de su rango, el del extremo.
func arrival_factor_for(reputation: float) -> float:
	if arrival_points.is_empty():
		return 1.0
	if reputation <= arrival_points[0].x:
		return arrival_points[0].y
	for i in range(1, arrival_points.size()):
		var right: Vector2 = arrival_points[i]
		if reputation <= right.x:
			var left: Vector2 = arrival_points[i - 1]
			var t: float = (reputation - left.x) / (right.x - left.x)
			return lerpf(left.y, right.y, t)
	return arrival_points[arrival_points.size() - 1].y


# --- Lectura -------------------------------------------------------------------------------------

func _read_bool(dict: Dictionary, key: String, default_value: bool) -> bool:
	if not dict.has(key):
		return default_value
	if typeof(dict[key]) != TYPE_BOOL:
		warnings.append("'%s' debe ser true o false" % key)
		return default_value
	return dict[key] as bool


## Un número >= `minimum`; si falta, el valor por defecto; si está mal, el valor por defecto y un
## aviso.
func _read_number(dict: Dictionary, key: String, default_value: float, minimum: float) -> float:
	if not dict.has(key):
		return default_value
	var raw: Variant = dict[key]
	if (typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT) or float(raw) < minimum:
		warnings.append("'%s' debe ser un número mayor o igual que %s" % [key, str(minimum)])
		return default_value
	return float(raw)


## Una nota entera entre 0 y 10.
func _read_score(dict: Dictionary, key: String, default_value: int) -> int:
	if not dict.has(key):
		return default_value
	var raw: Variant = dict[key]
	if (typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT) or float(raw) != floorf(float(raw)) \
			or float(raw) < 0.0 or float(raw) > 10.0:
		warnings.append("'%s' debe ser un entero entre 0 y 10" % key)
		return default_value
	return int(raw)


func _read_motives(dict: Dictionary) -> void:
	if not dict.has("motives"):
		return
	if typeof(dict["motives"]) != TYPE_DICTIONARY:
		warnings.append("'motives' debe ser un objeto")
		return
	var raw_motives: Dictionary = dict["motives"]
	for raw_key: Variant in raw_motives.keys():
		var key := StringName(str(raw_key))
		var raw: Variant = raw_motives[raw_key]
		if not MOTIVE_KEYS.has(key):
			warnings.append("motivo desconocido: '%s'" % str(raw_key))
		elif (typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT) or float(raw) != floorf(float(raw)):
			warnings.append("los puntos del motivo '%s' deben ser un entero" % str(raw_key))
		else:
			motive_points[key] = int(raw)


func _read_arrival_points(dict: Dictionary) -> void:
	if not dict.has("arrival_factor"):
		return
	var raw: Variant = dict["arrival_factor"]
	var parsed: Array[Vector2] = []
	var ok: bool = typeof(raw) == TYPE_DICTIONARY and not (raw as Dictionary).is_empty()
	if ok:
		for raw_key: Variant in (raw as Dictionary).keys():
			var key_text: String = str(raw_key)
			var value: Variant = (raw as Dictionary)[raw_key]
			if not key_text.is_valid_float() or (typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT) \
					or float(value) <= 0.0:
				ok = false
				break
			parsed.append(Vector2(key_text.to_float(), float(value)))
	if not ok:
		warnings.append("'arrival_factor' debe ser un objeto de reputación -> factor positivo")
		return
	parsed.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	arrival_points = parsed
