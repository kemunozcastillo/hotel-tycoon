class_name StarGoal
extends RefCounted
## Una meta de una estrella (ver StarLevels): qué se mide, con qué parámetro y qué valor hay que
## alcanzar. Son datos de data/star_levels.json; lo que mide cada tipo lo calcula StarProgress.

## Tipos de meta (lista fija). Ids del JSON en `KIND_IDS`, en el mismo orden.
enum Kind { OPERATIONAL_ROOMS, RECEPTION_REACHABLE, STAFF_COUNT, GUESTS_SERVED, REPUTATION,
		DAY_INCOME, COMFORT_ROOMS }

const KIND_IDS: Array[String] = ["operational_rooms", "reception_reachable", "staff_count",
		"guests_served", "reputation", "day_income", "comfort_rooms"]
## La reputación va de 0 a 10.
const MAX_REPUTATION: float = 10.0

var kind: Kind = Kind.GUESTS_SERVED
## Tipo de habitación (OPERATIONAL_ROOMS).
var room_type: StringName = &""
## Tipo de empleado (STAFF_COUNT).
var staff_type: StringName = &""
## Nombre de un nivel de confort del dormitorio (COMFORT_ROOMS).
var comfort_level: String = ""
## Valor que hay que alcanzar: > 0 y <= 10 en la reputación; un entero >= 1 en los demás (1 en
## RECEPTION_REACHABLE).
var target: float = 1.0
## Texto opcional para el panel (si falta, la interfaz usa uno por defecto según el tipo).
var text: String = ""


## El tipo con ese id del JSON, o -1 si no existe.
static func kind_from_id(id: String) -> int:
	return KIND_IDS.find(id)


## Crea una meta a partir de un diccionario del JSON. Si es inválida devuelve null y añade el motivo
## a `errors`.
static func from_dict(data: Dictionary, errors: Array[String]) -> StarGoal:
	var goal := StarGoal.new()
	var raw_kind: Variant = data.get("kind")
	var kind_index: int = kind_from_id(raw_kind as String) if typeof(raw_kind) == TYPE_STRING else -1
	if kind_index < 0:
		errors.append("tipo de meta desconocido: %s" % str(raw_kind))
		return null
	goal.kind = kind_index as Kind
	var label: String = KIND_IDS[kind_index]

	match goal.kind:
		Kind.OPERATIONAL_ROOMS:
			goal.room_type = StringName(_read_id(data, "room_type"))
			if goal.room_type == &"":
				errors.append("'%s': falta 'room_type'" % label)
				return null
		Kind.STAFF_COUNT:
			goal.staff_type = StringName(_read_id(data, "staff_type"))
			if goal.staff_type == &"":
				errors.append("'%s': falta 'staff_type'" % label)
				return null
		Kind.COMFORT_ROOMS:
			goal.comfort_level = _read_id(data, "comfort_level")
			if goal.comfort_level.is_empty():
				errors.append("'%s': falta 'comfort_level'" % label)
				return null

	var raw_target: Variant = data.get("target")
	if typeof(raw_target) != TYPE_INT and typeof(raw_target) != TYPE_FLOAT:
		errors.append("'%s': falta 'target' (número)" % label)
		return null
	var value: float = float(raw_target)
	var valid: bool
	match goal.kind:
		Kind.REPUTATION:
			valid = value > 0.0 and value <= MAX_REPUTATION
		Kind.RECEPTION_REACHABLE:
			valid = value == 1.0
		_:
			valid = value >= 1.0 and value == floorf(value)
	if not valid:
		errors.append("'%s': 'target' no válido (%s)" % [label, str(raw_target)])
		return null
	goal.target = value

	var raw_text: Variant = data.get("text", "")
	if typeof(raw_text) == TYPE_STRING:
		goal.text = (raw_text as String).strip_edges()
	return goal


## Un texto no vacío del diccionario, o "" si falta o no es texto.
static func _read_id(data: Dictionary, key: String) -> String:
	var raw: Variant = data.get(key)
	if typeof(raw) != TYPE_STRING:
		return ""
	return (raw as String).strip_edges()
