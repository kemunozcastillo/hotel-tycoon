class_name FurnitureCatalog
extends RefCounted
## Catálogo de tipos de mueble cargado desde un JSON. Un tipo mal formado se descarta y queda
## anotado en `warnings`; nunca impide arrancar el juego.
##
## El orden del archivo fija el índice de cada tipo (0..n-1), que usan la cuadrícula y el guardado.
##
## Nota para la exportación: los .json no son recursos de Godot, así que hay que incluir
## `data/*.json` en el filtro de exportación del preset.

const DEFAULT_PATH: String = "res://data/furniture_types.json"
const MAX_TYPES: int = 64

## Problemas encontrados al cargar (vacío si todo estaba bien).
var warnings: Array[String] = []

var _types: Array[FurnitureType] = []
var _by_id: Dictionary = {} # id -> índice


## Carga data/furniture_types.json y muestra los avisos en la consola.
static func load_default() -> FurnitureCatalog:
	return load_file(DEFAULT_PATH)


## Con `report_warnings` los avisos también se escriben en la consola (push_warning).
static func load_file(path: String, report_warnings: bool = true) -> FurnitureCatalog:
	var catalog: FurnitureCatalog
	if not FileAccess.file_exists(path):
		catalog = FurnitureCatalog.new()
		catalog.warnings.append("no existe el archivo de muebles: %s" % path)
	else:
		catalog = parse(FileAccess.get_file_as_string(path))
	if report_warnings:
		for warning: String in catalog.warnings:
			push_warning("furniture_types: %s" % warning)
	return catalog


## Interpreta el texto de un JSON. No escribe nada en la consola (los avisos van en `warnings`).
static func parse(text: String) -> FurnitureCatalog:
	var catalog := FurnitureCatalog.new()
	var json := JSON.new()
	if json.parse(text) != OK:
		catalog.warnings.append("JSON inválido (línea %d): %s" % [json.get_error_line(), json.get_error_message()])
		return catalog
	var root: Variant = json.data
	if typeof(root) != TYPE_DICTIONARY or typeof((root as Dictionary).get("furniture_types")) != TYPE_ARRAY:
		catalog.warnings.append("se esperaba un objeto con la lista \"furniture_types\"")
		return catalog

	var entries: Array = (root as Dictionary)["furniture_types"]
	for i in range(entries.size()):
		if typeof(entries[i]) != TYPE_DICTIONARY:
			catalog.warnings.append("entrada %d: no es un objeto" % i)
			continue
		var errors: Array[String] = []
		var type: FurnitureType = FurnitureType.from_dict(entries[i] as Dictionary, errors)
		if type == null:
			for error: String in errors:
				catalog.warnings.append("entrada %d descartada: %s" % [i, error])
		elif catalog._by_id.has(type.id):
			catalog.warnings.append("entrada %d descartada: el id '%s' está repetido" % [i, type.id])
		elif catalog._types.size() >= MAX_TYPES:
			catalog.warnings.append("entrada %d descartada: hay demasiados muebles (máximo %d)" % [i, MAX_TYPES])
		else:
			type.index = catalog._types.size()
			catalog._by_id[type.id] = type.index
			catalog._types.append(type)
	return catalog


func count() -> int:
	return _types.size()


## El tipo con ese índice, o null si no existe.
func get_by_index(index: int) -> FurnitureType:
	if index < 0 or index >= _types.size():
		return null
	return _types[index]


## El índice del tipo con ese id, o -1 si no existe.
func index_of(id: StringName) -> int:
	return int(_by_id.get(id, -1))


func has_type(id: StringName) -> bool:
	return _by_id.has(id)


## El tipo con ese id, o null si no existe.
func get_type(id: StringName) -> FurnitureType:
	if not _by_id.has(id):
		return null
	return _types[_by_id[id]]


## Los tipos, en el orden del archivo.
func get_types() -> Array[FurnitureType]:
	return _types.duplicate()
