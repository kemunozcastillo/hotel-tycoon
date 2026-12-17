class_name RoomType
extends RefCounted
## Definición de un tipo de habitación (dormitorio, baño...) y sus requisitos.
## Son datos: se leen de data/room_types.json mediante RoomTypeCatalog.

var id: StringName = &""
var display_name: String = ""
## Color asociado al tipo (lo usa la vista para teñir la habitación).
var color: Color = Color.WHITE
## Celdas mínimas.
var min_area: int = 1
## Celdas máximas (0 = sin límite).
var max_area: int = 0
## Lado corto mínimo del rectángulo que contiene la habitación (0 = sin requisito).
var min_short_side: int = 0
## Puertas mínimas en el perímetro (0 = sin requisito).
var min_doors: int = 0
var requires_complete_floor: bool = true
## Precio de una estancia en una habitación de este tipo (solo los dormitorios lo usan; 0 = no se
## alquila).
var stay_price: int = 0
## Extra por cada celda por encima de `min_area`: las habitaciones grandes rinden más.
var stay_price_per_extra_cell: int = 0
## Mantenimiento diario de cada habitación de este tipo (se paga siempre, sea o no operativa).
var daily_upkeep: int = 0
## Piezas que guarda por celda una habitación de este tipo cuando es operativa (solo el almacén lo
## usa; 0 = no guarda nada). Las de todos los almacenes se suman en un fondo compartido.
var storage_capacity_per_cell: int = 0
## Lo que suma al precio de la estancia tener un baño privado operativo (solo los dormitorios lo
## usan; 0 = nada). Solo cuenta con las necesidades de los huéspedes activas (GuestRules).
var private_bath_bonus: int = 0
## Confort por tamaño: +1 por cada tantas celdas por encima de `min_area` (0 = el tamaño no cuenta).
var comfort_cells_step: int = 0
## Confort que suma tener un baño privado operativo (solo con las necesidades activas; 0 = nada).
var private_bath_comfort: int = 0
## Muebles que exige la habitación: id del tipo de mueble -> cuántos (>= 1) tienen que ser utilizables.
var required_furniture: Dictionary = {}
## Categorías de confort (solo los dormitorios las usan), ordenadas por `min_comfort` creciente. Por
## debajo de la primera la habitación es «básica» y no cobra extra.
var comfort_levels: Array[RoomType.ComfortLevel] = []


## Una categoría de confort: a partir de `min_comfort` la estancia suma `stay_bonus` al precio.
class ComfortLevel extends RefCounted:
	var name: String = ""
	var min_comfort: int = 0
	var stay_bonus: int = 0

	func _init(p_name: String = "", p_min_comfort: int = 0, p_stay_bonus: int = 0) -> void:
		name = p_name
		min_comfort = p_min_comfort
		stay_bonus = p_stay_bonus


## La categoría más alta que alcanza ese confort, o null si es básica.
func comfort_level_for(comfort: int) -> RoomType.ComfortLevel:
	var best: RoomType.ComfortLevel = null
	for level: RoomType.ComfortLevel in comfort_levels:
		if comfort >= level.min_comfort:
			best = level
	return best


## La siguiente categoría por encima de ese confort, o null si ya está en la más alta.
func next_comfort_level(comfort: int) -> RoomType.ComfortLevel:
	for level: RoomType.ComfortLevel in comfort_levels:
		if comfort < level.min_comfort:
			return level
	return null


## Crea un tipo a partir de un diccionario del JSON. Si es inválido devuelve null y añade los
## motivos a `errors`.
static func from_dict(data: Dictionary, errors: Array[String]) -> RoomType:
	var type := RoomType.new()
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

	type.min_area = _read_int(data, "min_area", 1, 1, label, errors)
	type.max_area = _read_int(data, "max_area", 0, 0, label, errors)
	type.min_short_side = _read_int(data, "min_short_side", 0, 0, label, errors)
	type.min_doors = _read_int(data, "min_doors", 0, 0, label, errors)
	type.stay_price = _read_int(data, "stay_price", 0, 0, label, errors)
	type.stay_price_per_extra_cell = _read_int(data, "stay_price_per_extra_cell", 0, 0, label, errors)
	type.daily_upkeep = _read_int(data, "daily_upkeep", 0, 0, label, errors)
	type.storage_capacity_per_cell = _read_int(data, "storage_capacity_per_cell", 0, 0, label, errors)
	type.private_bath_bonus = _read_int(data, "private_bath_bonus", 0, 0, label, errors)
	type.comfort_cells_step = _read_int(data, "comfort_cells_step", 0, 0, label, errors)
	type.private_bath_comfort = _read_int(data, "private_bath_comfort", 0, 0, label, errors)

	var raw_floor: Variant = data.get("requires_complete_floor", true)
	if typeof(raw_floor) != TYPE_BOOL:
		errors.append("'%s': 'requires_complete_floor' debe ser true o false" % label)
	else:
		type.requires_complete_floor = raw_floor as bool

	_read_required_furniture(data, type, label, errors)
	_read_comfort_levels(data, type, label, errors)

	if type.max_area != 0 and type.max_area < type.min_area:
		errors.append("'%s': 'max_area' (%d) es menor que 'min_area' (%d)" % [label, type.max_area, type.min_area])

	return type if errors.size() == count_before else null


## Lee un entero >= minimum. JSON no distingue enteros de decimales, así que se acepta un
## número sin parte fraccionaria.
static func _read_int(data: Dictionary, key: String, default_value: int, minimum: int, label: String, errors: Array[String]) -> int:
	if not data.has(key):
		return default_value
	var raw: Variant = data[key]
	var is_number: bool = typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT
	if not is_number or float(raw) != floorf(float(raw)) or int(raw) < minimum:
		errors.append("'%s': '%s' debe ser un entero >= %d" % [label, key, minimum])
		return default_value
	return int(raw)


static func _read_required_furniture(data: Dictionary, type: RoomType, label: String, errors: Array[String]) -> void:
	if not data.has("required_furniture"):
		return
	var raw: Variant = data["required_furniture"]
	if typeof(raw) != TYPE_DICTIONARY:
		errors.append("'%s': 'required_furniture' debe ser un objeto {tipo de mueble: cantidad}" % label)
		return
	for key: Variant in (raw as Dictionary).keys():
		var amount: Variant = (raw as Dictionary)[key]
		var is_number: bool = typeof(amount) == TYPE_INT or typeof(amount) == TYPE_FLOAT
		if typeof(key) != TYPE_STRING or (key as String).strip_edges().is_empty() \
				or not is_number or float(amount) != floorf(float(amount)) or int(amount) < 1:
			errors.append("'%s': 'required_furniture' debe asociar ids de mueble a enteros >= 1" % label)
			return
		type.required_furniture[StringName((key as String).strip_edges())] = int(amount)


static func _read_comfort_levels(data: Dictionary, type: RoomType, label: String, errors: Array[String]) -> void:
	if not data.has("comfort_levels"):
		return
	var raw: Variant = data["comfort_levels"]
	if typeof(raw) != TYPE_ARRAY:
		errors.append("'%s': 'comfort_levels' debe ser una lista" % label)
		return
	var last_min: int = -1
	for entry: Variant in (raw as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("'%s': cada categoría de 'comfort_levels' debe ser un objeto" % label)
			return
		var row: Dictionary = entry as Dictionary
		var level_name: Variant = row.get("name")
		if typeof(level_name) != TYPE_STRING or (level_name as String).strip_edges().is_empty():
			errors.append("'%s': cada categoría de confort necesita un 'name'" % label)
			return
		var before: int = errors.size()
		var min_comfort: int = _read_int(row, "min_comfort", 0, 1, label, errors)
		var bonus: int = _read_int(row, "stay_bonus", 0, 0, label, errors)
		if errors.size() != before:
			return
		if min_comfort <= last_min:
			errors.append("'%s': 'min_comfort' de 'comfort_levels' debe ser creciente" % label)
			return
		last_min = min_comfort
		type.comfort_levels.append(RoomType.ComfortLevel.new((level_name as String).strip_edges(), min_comfort, bonus))
