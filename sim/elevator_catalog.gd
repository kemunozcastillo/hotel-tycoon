class_name ElevatorCatalog
extends RefCounted
## Catálogo de modelos de ascensor cargado desde un JSON. Un modelo mal formado se descarta y queda
## anotado en `warnings`; nunca impide arrancar el juego.
##
## Nota para la exportación: los .json no son recursos de Godot, así que hay que incluir
## `data/*.json` en el filtro de exportación del preset.

const DEFAULT_PATH: String = "res://data/elevator_types.json"
const MAX_TYPES: int = 32

## Problemas encontrados al cargar (vacío si todo estaba bien).
var warnings: Array[String] = []

var _types: Array[ElevatorType] = []
var _by_id: Dictionary = {} # id -> índice


## Carga data/elevator_types.json y muestra los avisos en la consola.
static func load_default() -> ElevatorCatalog:
	return load_file(DEFAULT_PATH)


## Con `report_warnings` los avisos también se escriben en la consola (push_warning).
static func load_file(path: String, report_warnings: bool = true) -> ElevatorCatalog:
	var catalog: ElevatorCatalog
	if not FileAccess.file_exists(path):
		catalog = ElevatorCatalog.new()
		catalog.warnings.append("no existe el archivo de ascensores: %s" % path)
	else:
		catalog = parse(FileAccess.get_file_as_string(path))
	if report_warnings:
		for warning: String in catalog.warnings:
			push_warning("elevator_types: %s" % warning)
	return catalog


## Interpreta el texto de un JSON. No escribe nada en la consola (los avisos van en `warnings`).
static func parse(text: String) -> ElevatorCatalog:
	var catalog := ElevatorCatalog.new()
	var json := JSON.new()
	if json.parse(text) != OK:
		catalog.warnings.append("JSON inválido (línea %d): %s" % [json.get_error_line(), json.get_error_message()])
		return catalog
	var root: Variant = json.data
	if typeof(root) != TYPE_DICTIONARY or typeof((root as Dictionary).get("elevator_types")) != TYPE_ARRAY:
		catalog.warnings.append("se esperaba un objeto con la lista \"elevator_types\"")
		return catalog
	var entries: Array = (root as Dictionary)["elevator_types"]
	for i in range(entries.size()):
		if typeof(entries[i]) != TYPE_DICTIONARY:
			catalog.warnings.append("entrada %d: no es un objeto" % i)
			continue
		var errors: Array[String] = []
		var notes: Array[String] = []
		var type: ElevatorType = ElevatorType.from_dict(entries[i] as Dictionary, errors, notes)
		if type == null:
			for error: String in errors:
				catalog.warnings.append("entrada %d descartada: %s" % [i, error])
		elif catalog._by_id.has(type.id):
			catalog.warnings.append("entrada %d descartada: el id '%s' está repetido" % [i, type.id])
		elif catalog._types.size() >= MAX_TYPES:
			catalog.warnings.append("entrada %d descartada: hay demasiados ascensores (máximo %d)" % [i, MAX_TYPES])
		else:
			for note: String in notes:
				catalog.warnings.append("entrada %d: %s" % [i, note])
			type.index = catalog._types.size()
			catalog._by_id[type.id] = type.index
			catalog._types.append(type)
	return catalog


func count() -> int:
	return _types.size()


func has_type(id: StringName) -> bool:
	return _by_id.has(id)


## El modelo con ese id, o null si no existe.
func get_type(id: StringName) -> ElevatorType:
	if not _by_id.has(id):
		return null
	return _types[_by_id[id]]


## Los modelos, en el orden del archivo.
func get_types() -> Array[ElevatorType]:
	return _types.duplicate()
