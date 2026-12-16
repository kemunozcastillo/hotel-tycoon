class_name StaffType
extends RefCounted
## Definición de un tipo de empleado (recepcionista, limpieza...). Son datos: se leen de
## data/staff_types.json mediante StaffRules.

var id: StringName = &""
var display_name: String = ""
var color: Color = Color.WHITE
## Clase de tarea que hace este tipo de empleado.
var job: Job.Kind = Job.Kind.DESK
## Coste único de contratar.
var hire_cost: int = 0
## Sueldo por hora trabajada.
var hourly_wage: int = 0
## Horario por defecto: (inicio, fin), es decir [inicio, fin).
var default_hours: Vector2i = Vector2i(8, 16)
## Días de la semana por defecto (0 = lunes).
var default_days: Array[int] = []


## Crea un tipo a partir de un diccionario del JSON. Si es inválido devuelve null y añade los
## motivos a `errors`.
static func from_dict(data: Dictionary, errors: Array[String]) -> StaffType:
	var type := StaffType.new()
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

	var raw_color: Variant = data.get("color", "#ffffff")
	if typeof(raw_color) != TYPE_STRING or not Color.html_is_valid(raw_color as String):
		errors.append("'%s': 'color' no es un color HTML válido (ej. \"#5b8def\")" % label)
	else:
		type.color = Color.html(raw_color as String)

	var raw_job: Variant = data.get("job")
	var kind: int = -1
	if typeof(raw_job) == TYPE_STRING:
		kind = Job.kind_from_name(raw_job as String)
	if kind < 0:
		errors.append("'%s': 'job' debe ser desk, clean o haul" % label)
	else:
		type.job = kind as Job.Kind

	type.hire_cost = _read_int(data, "hire_cost", 0, 0, label, errors)
	type.hourly_wage = _read_int(data, "hourly_wage", 0, 0, label, errors)

	var raw_hours: Variant = data.get("default_hours", [8, 16])
	var hours_ok: bool = false
	if typeof(raw_hours) == TYPE_ARRAY and (raw_hours as Array).size() == 2:
		var start: Variant = (raw_hours as Array)[0]
		var end: Variant = (raw_hours as Array)[1]
		if _is_whole(start) and _is_whole(end):
			var s: int = int(start)
			var e: int = int(end)
			if s >= 0 and s < e and e <= 24:
				type.default_hours = Vector2i(s, e)
				hours_ok = true
	if not hours_ok:
		errors.append("'%s': 'default_hours' debe ser [inicio, fin] con 0 <= inicio < fin <= 24" % label)

	var raw_days: Variant = data.get("default_days", [0, 1, 2, 3, 4])
	var days_ok: bool = typeof(raw_days) == TYPE_ARRAY
	if days_ok:
		var days: Array[int] = []
		for day: Variant in raw_days as Array:
			if not _is_whole(day) or int(day) < 0 or int(day) > 6 or days.has(int(day)):
				days_ok = false
				break
			days.append(int(day))
		if days_ok:
			type.default_days = days
	if not days_ok:
		errors.append("'%s': 'default_days' debe ser una lista de días 0..6 sin repetir" % label)

	return type if errors.size() == count_before else null


static func _is_whole(value: Variant) -> bool:
	var is_number: bool = typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
	return is_number and float(value) == floorf(float(value))


## Lee un entero >= minimum. JSON no distingue enteros de decimales, así que se acepta un
## número sin parte fraccionaria.
static func _read_int(data: Dictionary, key: String, default_value: int, minimum: int, label: String, errors: Array[String]) -> int:
	if not data.has(key):
		return default_value
	var raw: Variant = data[key]
	if not _is_whole(raw) or int(raw) < minimum:
		errors.append("'%s': '%s' debe ser un entero >= %d" % [label, key, minimum])
		return default_value
	return int(raw)
