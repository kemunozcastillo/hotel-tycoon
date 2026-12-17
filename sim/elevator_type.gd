class_name ElevatorType
extends RefCounted
## Un modelo de ascensor (básico, montacargas...): capacidad, velocidad, quién lo usa, precio y
## desbloqueo. Son datos: se leen de data/elevator_types.json mediante ElevatorCatalog.

const MAX_STARS: int = 5

var id: StringName = &""
var display_name: String = ""
var plural: String = ""
## Género gramatical (para los textos).
var feminine: bool = false
var color: Color = Color.WHITE
## Personas que caben en la cabina a la vez.
var capacity: int = 4
## Plantas por minuto de juego.
var speed: float = 1.0
## Minutos que la cabina tiene las puertas abiertas en cada parada.
var door_minutes: float = 0.5
## Si solo lo usa el personal (el montacargas).
var staff_only: bool = false
## Puntos de nota que suma a quien viaja en él (el panorámico).
var review_bonus: int = 0
## Precio de cada planta servida (€).
var price_per_level: int = 0
## Mantenimiento por planta servida y día (€).
var daily_upkeep: int = 0
## Estrellas del hotel que hacen falta para construirlo (0 = desde el principio).
var required_stars: int = 0
## Posición en el catálogo (lo pone ElevatorCatalog).
var index: int = 0


## Crea un modelo a partir de un diccionario del JSON. Si es inválido devuelve null y añade los
## motivos a `errors`; lo que solo cae a su valor por defecto va a `warnings`.
static func from_dict(data: Dictionary, errors: Array[String], warnings: Array[String]) -> ElevatorType:
	var type := ElevatorType.new()
	var count_before: int = errors.size()
	var raw_id: Variant = data.get("id")
	if typeof(raw_id) != TYPE_STRING or (raw_id as String).strip_edges().is_empty():
		errors.append("falta 'id' (texto no vacío)")
	else:
		type.id = StringName((raw_id as String).strip_edges())
	var label: String = str(type.id) if type.id != &"" else "?"
	var raw_name: Variant = data.get("name")
	if typeof(raw_name) != TYPE_STRING or (raw_name as String).strip_edges().is_empty():
		errors.append("'%s': falta 'name' (texto no vacío)" % label)
	else:
		type.display_name = (raw_name as String).strip_edges()
	var raw_plural: Variant = data.get("plural", type.display_name)
	if typeof(raw_plural) != TYPE_STRING or (raw_plural as String).strip_edges().is_empty():
		errors.append("'%s': 'plural' debe ser un texto no vacío" % label)
	else:
		type.plural = (raw_plural as String).strip_edges()
	type.feminine = _read_bool(data, "feminine", false, label, errors)
	type.staff_only = _read_bool(data, "staff_only", false, label, errors)
	var raw_color: Variant = data.get("color", "#ffffff")
	if typeof(raw_color) != TYPE_STRING or not Color.html_is_valid(raw_color as String):
		errors.append("'%s': 'color' no es un color HTML válido" % label)
	else:
		type.color = Color.html(raw_color as String)
	type.capacity = _read_int(data, "capacity", 4, label, errors)
	if type.capacity < 1:
		errors.append("'%s': 'capacity' debe ser al menos 1" % label)
	type.speed = _read_positive(data, "speed", 1.0, label, errors, false)
	type.door_minutes = _read_positive(data, "door_minutes", 0.5, label, errors, true)
	type.review_bonus = _read_int(data, "review_bonus", 0, label, errors)
	type.price_per_level = _read_int(data, "price_per_level", 0, label, errors)
	type.daily_upkeep = _read_int(data, "daily_upkeep", 0, label, errors)
	var stars_errors: Array[String] = []
	var stars: int = _read_int(data, "required_stars", 0, label, stars_errors)
	if not stars_errors.is_empty() or stars > MAX_STARS:
		warnings.append("'%s': 'required_stars' debe ser un entero de 0 a %d (se usa 0)" % [label, MAX_STARS])
		stars = 0
	type.required_stars = stars
	return type if errors.size() == count_before else null


static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT


static func _read_int(data: Dictionary, key: String, default_value: int, label: String, errors: Array[String]) -> int:
	if not data.has(key):
		return default_value
	var raw: Variant = data[key]
	if not _is_number(raw) or float(raw) != floorf(float(raw)) or int(raw) < 0:
		errors.append("'%s': '%s' debe ser un entero >= 0" % [label, key])
		return default_value
	return int(raw)


## Un número > 0 (o >= 0 con `allow_zero`).
static func _read_positive(data: Dictionary, key: String, default_value: float, label: String,
		errors: Array[String], allow_zero: bool) -> float:
	if not data.has(key):
		return default_value
	var raw: Variant = data[key]
	if not _is_number(raw) or float(raw) < 0.0 or (not allow_zero and float(raw) == 0.0):
		errors.append("'%s': '%s' debe ser un número %s" % [label, key, ">= 0" if allow_zero else "> 0"])
		return default_value
	return float(raw)


static func _read_bool(data: Dictionary, key: String, default_value: bool, label: String, errors: Array[String]) -> bool:
	if not data.has(key):
		return default_value
	if typeof(data[key]) != TYPE_BOOL:
		errors.append("'%s': '%s' debe ser true o false" % [label, key])
		return default_value
	return data[key] as bool
