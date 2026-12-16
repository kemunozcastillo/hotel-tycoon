class_name StaffRules
extends RefCounted
## Reglas del personal cargadas desde data/staff_types.json: si hace falta personal, los límites
## de horas, los tipos de empleado y los nombres. Lo mal formado se descarta y queda anotado en
## `warnings`; nunca impide arrancar el juego.
##
## Nota para la exportación: incluir `data/*.json` en el filtro de exportación del preset.

const DEFAULT_PATH: String = "res://data/staff_types.json"

## Si es false, el check-in no necesita recepcionista, los dormitorios no se ensucian y
## «Guardar» es instantáneo (como antes de existir el personal).
var staff_required: bool = false
var max_hours_per_day: int = 10
var max_hours_per_week: int = 48
var names: Array[String] = []
## Problemas encontrados al cargar (vacío si todo estaba bien).
var warnings: Array[String] = []

var _types: Array[StaffType] = []
var _by_id: Dictionary = {}


## Carga data/staff_types.json y muestra los avisos en la consola.
static func load_default() -> StaffRules:
	return load_file(DEFAULT_PATH)


## Con `report_warnings` los avisos también se escriben en la consola (push_warning).
static func load_file(path: String, report_warnings: bool = true) -> StaffRules:
	var rules: StaffRules
	if not FileAccess.file_exists(path):
		rules = StaffRules.new()
		rules.warnings.append("no existe el archivo de personal: %s" % path)
	else:
		rules = parse(FileAccess.get_file_as_string(path))
	if report_warnings:
		for warning: String in rules.warnings:
			push_warning("staff_types: %s" % warning)
	return rules


## Los mismos tipos que el archivo pero sin exigir personal (lo usa `GameState.new` por defecto).
static func not_required() -> StaffRules:
	var rules: StaffRules = load_file(DEFAULT_PATH, false)
	rules.staff_required = false
	return rules


## Interpreta el texto de un JSON. No escribe nada en la consola (los avisos van en `warnings`).
static func parse(text: String) -> StaffRules:
	var rules := StaffRules.new()
	var json := JSON.new()
	if json.parse(text) != OK:
		rules.warnings.append("JSON inválido (línea %d): %s" % [json.get_error_line(), json.get_error_message()])
		return rules
	var root: Variant = json.data
	if typeof(root) != TYPE_DICTIONARY:
		rules.warnings.append("se esperaba un objeto")
		return rules
	var dict: Dictionary = root

	var raw_required: Variant = dict.get("staff_required", false)
	if typeof(raw_required) != TYPE_BOOL:
		rules.warnings.append("'staff_required' debe ser true o false")
	else:
		rules.staff_required = raw_required as bool
	rules.max_hours_per_day = rules._read_limit(dict, "max_hours_per_day", 10)
	rules.max_hours_per_week = rules._read_limit(dict, "max_hours_per_week", 48)

	var raw_names: Variant = dict.get("names", [])
	if typeof(raw_names) != TYPE_ARRAY:
		rules.warnings.append("'names' debe ser una lista de textos")
	else:
		for raw_name: Variant in raw_names as Array:
			if typeof(raw_name) == TYPE_STRING and not (raw_name as String).strip_edges().is_empty():
				rules.names.append((raw_name as String).strip_edges())
			else:
				rules.warnings.append("nombre descartado: debe ser un texto no vacío")

	var raw_types: Variant = dict.get("staff_types", [])
	if typeof(raw_types) != TYPE_ARRAY:
		rules.warnings.append("se esperaba la lista \"staff_types\"")
		return rules
	var entries: Array = raw_types
	for i in range(entries.size()):
		if typeof(entries[i]) != TYPE_DICTIONARY:
			rules.warnings.append("entrada %d: no es un objeto" % i)
			continue
		var errors: Array[String] = []
		var type: StaffType = StaffType.from_dict(entries[i] as Dictionary, errors)
		if type == null:
			for error: String in errors:
				rules.warnings.append("entrada %d descartada: %s" % [i, error])
		elif rules._by_id.has(type.id):
			rules.warnings.append("entrada %d descartada: el id '%s' está repetido" % [i, type.id])
		elif not rules._schedule_fits(type):
			rules.warnings.append("entrada %d descartada: el horario de '%s' supera las horas máximas" % [i, type.id])
		else:
			rules._types.append(type)
			rules._by_id[type.id] = type
	return rules


func has_type(id: StringName) -> bool:
	return _by_id.has(id)


## El tipo con ese id, o null si no existe.
func get_type(id: StringName) -> StaffType:
	return _by_id.get(id) as StaffType


## Todos los tipos, en el orden del archivo.
func get_types() -> Array[StaffType]:
	return _types.duplicate()


## Nombre del empleado número `staff_id` (los ids empiezan en 1): recorre la lista en círculo.
func name_for(staff_id: int) -> String:
	if names.is_empty():
		return "Empleado %d" % staff_id
	return names[posmod(staff_id - 1, names.size())]


func _schedule_fits(type: StaffType) -> bool:
	var per_day: int = type.default_hours.y - type.default_hours.x
	return per_day <= max_hours_per_day and per_day * type.default_days.size() <= max_hours_per_week


func _read_limit(dict: Dictionary, key: String, default_value: int) -> int:
	if not dict.has(key):
		return default_value
	var raw: Variant = dict[key]
	var is_number: bool = typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT
	if not is_number or float(raw) != floorf(float(raw)) or int(raw) < 1:
		warnings.append("'%s' debe ser un entero >= 1" % key)
		return default_value
	return int(raw)
