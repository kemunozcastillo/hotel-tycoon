class_name FurnitureType
extends RefCounted
## Un tipo de mueble (cama, mostrador...) con su huella, giro y puntos de uso. Son datos: se leen de
## data/furniture_types.json mediante FurnitureCatalog.
##
## Las coordenadas del JSON (`use_spots`, `staff_spot`) son relativas a la esquina de origen del
## mueble sin girar. Girar un cuarto de vuelta lleva (x, y) de un marco ancho x alto a
## (alto - 1 - y, x) y el marco pasa a alto x ancho.

const MAX_SIDE: int = 4
## Lo más que puede pedir `required_stars` (las estrellas del hotel van de 0 a 5).
const MAX_REQUIRED_STARS: int = 5

var id: StringName = &""
var display_name: String = ""
var plural: String = ""
## Género gramatical (para los textos: «una cama», «un mostrador»).
var feminine: bool = false
var color: Color = Color.WHITE
## Huella sin girar: ancho (X) x alto (Y), en celdas.
var size: Vector2i = Vector2i(1, 1)
var price: int = 0
var comfort: int = 0
## Si ocupa la celda (no se puede pisar). La alfombra no.
var blocks: bool = true
## Altura visual en píxeles.
var height: int = 16
## Celdas desde las que se usa, relativas al origen sin girar y fuera de la huella.
var use_spots: Array[Vector2i] = []
var has_staff_spot: bool = false
## Celda del empleado (mostrador), relativa al origen sin girar y fuera de la huella.
var staff_spot: Vector2i = Vector2i.ZERO
## Si es una escalera: une su planta con la de encima. Ocupa su huella en las dos plantas; se entra por
## su punto de uso abajo y se sale por `climb_exit` arriba (relativa al origen sin girar, fuera de la
## huella). En el JSON: `"climb": {"exit": [x, y]}`.
var has_climb: bool = false
var climb_exit: Vector2i = Vector2i.ZERO
## Posición en el catálogo (lo pone FurnitureCatalog).
var index: int = 0
## Estrellas que necesita el hotel para poder colocarlo (0 = desde el principio; ver StarProgress).
var required_stars: int = 0


## Crea un tipo a partir de un diccionario del JSON. Si es inválido devuelve null y añade los
## motivos a `errors`.
static func from_dict(data: Dictionary, errors: Array[String]) -> FurnitureType:
	var type := FurnitureType.new()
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

	var raw_plural: Variant = data.get("plural", type.display_name + "s")
	if typeof(raw_plural) != TYPE_STRING or (raw_plural as String).strip_edges().is_empty():
		errors.append("'%s': 'plural' debe ser un texto no vacío" % label)
	else:
		type.plural = (raw_plural as String).strip_edges()

	type.feminine = _read_bool(data, "feminine", false, label, errors)
	type.blocks = _read_bool(data, "blocks", true, label, errors)

	var raw_color: Variant = data.get("color", "#ffffff")
	if typeof(raw_color) != TYPE_STRING or not Color.html_is_valid(raw_color as String):
		errors.append("'%s': 'color' no es un color HTML válido (ej. \"#5b8def\")" % label)
	else:
		type.color = Color.html(raw_color as String)

	var raw_size: Variant = data.get("size")
	var size_ok: bool = false
	if typeof(raw_size) == TYPE_ARRAY and (raw_size as Array).size() == 2 \
			and _is_int(raw_size[0]) and _is_int(raw_size[1]):
		var sx: int = int(raw_size[0])
		var sy: int = int(raw_size[1])
		if sx >= 1 and sx <= MAX_SIDE and sy >= 1 and sy <= MAX_SIDE:
			type.size = Vector2i(sx, sy)
			size_ok = true
	if not size_ok:
		errors.append("'%s': 'size' debe ser [ancho, alto] con enteros entre 1 y %d" % [label, MAX_SIDE])

	type.price = _read_int(data, "price", 0, label, errors)
	type.comfort = _read_int(data, "comfort", 0, label, errors)
	type.height = _read_int(data, "height", 16, label, errors)
	type.required_stars = _read_int(data, "required_stars", 0, label, errors)
	if type.required_stars > MAX_REQUIRED_STARS:
		errors.append("'%s': 'required_stars' debe estar entre 0 y %d" % [label, MAX_REQUIRED_STARS])

	if data.has("use_spots"):
		var raw_spots: Variant = data["use_spots"]
		if typeof(raw_spots) != TYPE_ARRAY:
			errors.append("'%s': 'use_spots' debe ser una lista de pares [x, y]" % label)
		else:
			for spot_value: Variant in (raw_spots as Array):
				var spot: Variant = _read_pair(spot_value)
				if spot == null:
					errors.append("'%s': cada punto de 'use_spots' debe ser un par de enteros" % label)
				elif size_ok and _in_footprint(spot as Vector2i, type.size):
					errors.append("'%s': el punto de uso %s cae dentro de la huella" % [label, spot])
				else:
					type.use_spots.append(spot as Vector2i)

	if data.has("staff_spot"):
		var staff: Variant = _read_pair(data["staff_spot"])
		if staff == null:
			errors.append("'%s': 'staff_spot' debe ser un par de enteros" % label)
		elif size_ok and _in_footprint(staff as Vector2i, type.size):
			errors.append("'%s': 'staff_spot' cae dentro de la huella" % label)
		else:
			type.has_staff_spot = true
			type.staff_spot = staff as Vector2i

	if data.has("climb"):
		var raw_climb: Variant = data["climb"]
		var exit: Variant = _read_pair((raw_climb as Dictionary).get("exit")) if typeof(raw_climb) == TYPE_DICTIONARY else null
		if exit == null:
			errors.append("'%s': 'climb' debe ser {\"exit\": [x, y]}" % label)
		elif size_ok and _in_footprint(exit as Vector2i, type.size):
			errors.append("'%s': la salida de 'climb' cae dentro de la huella" % label)
		else:
			type.has_climb = true
			type.climb_exit = exit as Vector2i
			if type.use_spots.is_empty():
				errors.append("'%s': una escalera necesita un punto de uso (la entrada)" % label)

	return type if errors.size() == count_before else null


## Gira `offset` (relativo al origen de un marco `size`) `rotation` cuartos de vuelta.
static func rotate_offset(offset: Vector2i, size: Vector2i, rotation: int) -> Vector2i:
	var result: Vector2i = offset
	var frame: Vector2i = size
	for _i in range(posmod(rotation, 4)):
		result = Vector2i(frame.y - 1 - result.y, result.x)
		frame = Vector2i(frame.y, frame.x)
	return result


## Tamaño de la huella tras girar.
func rotated_size(rotation: int) -> Vector2i:
	return size if posmod(rotation, 2) == 0 else Vector2i(size.y, size.x)


## Celdas que ocupa colocado con su esquina en `origin`, ordenadas por y y luego x.
func footprint(origin: Vector2i, rotation: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(size.y):
		for x in range(size.x):
			cells.append(origin + rotate_offset(Vector2i(x, y), size, rotation))
	_sort_cells(cells)
	return cells


## Celdas desde las que se usa, ordenadas por y y luego x.
func use_cells(origin: Vector2i, rotation: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for spot: Vector2i in use_spots:
		cells.append(origin + rotate_offset(spot, size, rotation))
	_sort_cells(cells)
	return cells


## Celda del empleado (solo si `has_staff_spot`).
func staff_cell(origin: Vector2i, rotation: int) -> Vector2i:
	return origin + rotate_offset(staff_spot, size, rotation)


## Celda de salida en la planta de encima (solo si `has_climb`).
func exit_cell(origin: Vector2i, rotation: int) -> Vector2i:
	return origin + rotate_offset(climb_exit, size, rotation)


static func _sort_cells(cells: Array[Vector2i]) -> void:
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or (a.y == b.y and a.x < b.x))


static func _in_footprint(cell: Vector2i, frame: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < frame.x and cell.y < frame.y


static func _is_int(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	return typeof(value) == TYPE_FLOAT and is_equal_approx(float(value), roundf(float(value)))


static func _read_pair(value: Variant) -> Variant:
	if typeof(value) != TYPE_ARRAY or (value as Array).size() != 2:
		return null
	if not _is_int(value[0]) or not _is_int(value[1]):
		return null
	return Vector2i(int(value[0]), int(value[1]))


static func _read_int(data: Dictionary, key: String, default_value: int, label: String, errors: Array[String]) -> int:
	if not data.has(key):
		return default_value
	if not _is_int(data[key]) or int(data[key]) < 0:
		errors.append("'%s': '%s' debe ser un entero >= 0" % [label, key])
		return default_value
	return int(data[key])


static func _read_bool(data: Dictionary, key: String, default_value: bool, label: String, errors: Array[String]) -> bool:
	if not data.has(key):
		return default_value
	if typeof(data[key]) != TYPE_BOOL:
		errors.append("'%s': '%s' debe ser true o false" % [label, key])
		return default_value
	return data[key] as bool
