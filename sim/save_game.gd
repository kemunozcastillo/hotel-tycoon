class_name SaveGame
extends RefCounted
## Guardar y cargar la partida entera. El archivo es un JSON legible con una `version`; contiene
## todo el estado de la simulación (mapa, habitaciones, dinero, inventario, reloj, agentes,
## huéspedes, personal (con lo que llevan los operarios en la mano), dormitorios sucios, montones de
## piezas y el estado de cada generador de azar, para que una partida cargada siga exactamente igual
## que la original). No contiene las reglas ni los
## catálogos de tipos (se leen de data/*.json) ni nada de la vista (cámara, herramienta, paneles).
## Tampoco el tablón de tareas del personal: se rehace al cargar y cada empleado guarda cuál tenía.
##
## Cargar no modifica ningún estado: construye un `GameState` nuevo y lo devuelve; si el archivo
## está roto, devuelve los errores y no hay nada que sustituir.
##
## Para cambiar el formato: sube `VERSION` y añade en `migrate` el paso de la versión anterior.

const VERSION: int = 3
const GAME_ID: String = "hotel-tycoon"
const SAVE_DIR: String = "user://saves"
const MANUAL_SLOT: StringName = &"manual"
const AUTO_SLOT: StringName = &"auto"
## Lado máximo de mapa que se acepta al cargar (cota de cordura). No puede pasar de
## `PiecePiles.KEY_SPAN`, o dos montones podrían compartir clave.
const MAX_MAP_SIDE: int = 256
## Categorías del libro hasta la versión 2 (antes de los sueldos y la contratación).
const V2_LEDGER_CATEGORY_COUNT: int = 6


## Resultado de cargar: o `state`, o los `errors`.
class LoadResult:
	var state: GameState = null
	var errors: Array[String] = []
	var warnings: Array[String] = []

	func is_ok() -> bool:
		return state != null


# --- Estado <-> diccionario --------------------------------------------------------------------------

static func serialize(state: GameState) -> Dictionary:
	return {
		"game": GAME_ID,
		"version": VERSION,
		"map_size": SaveReader.vec2i_data(state.grid.size),
		"clock": state.clock.serialize(),
		"grid": state.grid.serialize(),
		"rooms": state.rooms.serialize(),
		"pieces": state.pieces.serialize(),
		"ledger": state.ledger.serialize(),
		"inventory": state.inventory.serialize(),
		"entrances": state.entrances.serialize(),
		"agents": state.agents.serialize(),
		"guests": state.guests.serialize(),
		"spawner": state.spawner.serialize(),
		"wander": state.wander.serialize(),
		"economy": state.economy.serialize(),
		"staff": state.staff.serialize(),
		"cleanliness": state.guests.cleanliness.serialize(),
		"piles": state.piles.serialize(),
	}


## El texto del archivo. Los decimales se escriben con toda su precisión.
static func to_text(data: Dictionary) -> String:
	return JSON.stringify(data, "\t", true, true)


## Interpreta el texto de un archivo. Devuelve un diccionario vacío y un error si no es JSON válido.
static func parse_text(text: String, errors: Array[String]) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("el archivo no es un JSON válido (línea %d): %s" % [json.get_error_line(), json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		errors.append("el archivo no contiene una partida")
		return {}
	return json.data as Dictionary


## Pasa los datos de una versión antigua a la actual (sin tocar los del llamador). La versión 1 no
## tenía terreno exterior: se carga igual, con el mapa sin terreno (`restore` lo sabe por
## `version`). Hasta la 2 no había personal: la partida queda sin empleados, sin dormitorios sucios
## ni montones, y cada día del libro con ceros en las categorías nuevas (sueldos y contratación).
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	var migrated: Dictionary = data.duplicate(true)
	if from_version < 3:
		migrated["staff"] = {
			"members": [], "departing": [], "next_id": 1, "assign_pending": true,
			# Las horas ya pasadas no se devengan (no había nadie contratado).
			"last_hour_index": _hour_index_of(migrated),
		}
		migrated["cleanliness"] = {"dirty": []}
		migrated["piles"] = {"cells": []}
		_pad_ledger_days(migrated)
	return migrated


## La hora absoluta del reloj guardado, o 0 si no se puede leer (entonces `restore` ya lo rechazará).
static func _hour_index_of(data: Dictionary) -> int:
	var clock: Variant = data.get("clock")
	if typeof(clock) != TYPE_DICTIONARY or not (clock as Dictionary).has("total_minutes"):
		return 0
	var probe := SaveReader.new()
	var minutes: float = probe.as_float((clock as Dictionary)["total_minutes"], "reloj", 0.0)
	return floori(minutes / float(GameClock.MINUTES_PER_HOUR)) if probe.is_ok() else 0


## Completa con ceros hasta `Ledger.CATEGORY_COUNT` los totales de cada día del libro que tienen
## exactamente las categorías de la versión 2. Los de otra longitud se dejan como están para que
## `Ledger.restore` los rechace, como antes.
static func _pad_ledger_days(data: Dictionary) -> void:
	var ledger: Variant = data.get("ledger")
	if typeof(ledger) != TYPE_DICTIONARY:
		return
	var days: Variant = (ledger as Dictionary).get("days")
	if typeof(days) != TYPE_DICTIONARY:
		return
	for key: Variant in (days as Dictionary).keys():
		var totals: Variant = (days as Dictionary)[key]
		if typeof(totals) != TYPE_ARRAY or (totals as Array).size() != V2_LEDGER_CATEGORY_COUNT:
			continue
		while (totals as Array).size() < Ledger.CATEGORY_COUNT:
			(totals as Array).append(0)


## Construye un `GameState` nuevo con lo guardado. Usa las reglas y el catálogo indicados (por
## defecto, el de data/room_types.json) y las reglas de personal (por defecto, sin personal exigido,
## como `GameState.new`; el juego pasa las suyas). Si algo no cuadra devuelve los errores y ningún
## estado.
static func restore(data: Dictionary, rules: EconomyRules, catalog: RoomTypeCatalog = null,
		staff_rules: StaffRules = null) -> LoadResult:
	var result := LoadResult.new()
	var reader := SaveReader.new()

	if typeof(data.get("game")) != TYPE_STRING or data["game"] != GAME_ID:
		result.errors.append("no es una partida de Hotel Tycoon")
		return result
	var version: int = reader.read_int(data, "version", "partida", 1)
	if version > VERSION:
		result.errors.append("la partida es de una versión más nueva (%d) que este juego (%d)" % [version, VERSION])
		return result
	if version < VERSION:
		data = migrate(data, version)
	var map_size: Vector2i = reader.read_vec2i(data, "map_size", "partida")
	if map_size.x < 1 or map_size.y < 1 or map_size.x > MAX_MAP_SIDE or map_size.y > MAX_MAP_SIDE:
		reader.fail("partida: el tamaño del mapa %s no es válido" % str(map_size))
	if not reader.is_ok():
		return _fail(result, reader)

	var state := GameState.new(map_size, catalog, rules, null, staff_rules)
	state.clock.restore(reader.read_dict(data, "clock", "partida"), reader)
	state.grid.restore(reader.read_dict(data, "grid", "partida"), reader, version >= 2)
	if not reader.is_ok():
		return _fail(result, reader)
	state.rooms.restore(reader.read_dict(data, "rooms", "partida"), reader)
	state.pieces.restore(reader.read_dict(data, "pieces", "partida"), reader)
	state.ledger.restore(reader.read_dict(data, "ledger", "partida"), reader)
	state.inventory.restore(reader.read_dict(data, "inventory", "partida"), reader)
	state.entrances.restore(reader.read_dict(data, "entrances", "partida"), reader)
	state.agents.restore(reader.read_dict(data, "agents", "partida"), reader)
	state.guests.restore(reader.read_dict(data, "guests", "partida"), reader)
	# Los dormitorios sucios, después de las habitaciones (comprueba que existen) y antes del
	# personal, que rehace con ellos las tareas de limpieza.
	state.guests.cleanliness.restore(reader.read_dict(data, "cleanliness", "partida"), reader, state.rooms)
	# Los montones, antes del personal, que rehace con ellos las tareas de los operarios.
	state.piles.restore(reader.read_dict(data, "piles", "partida"), reader, state.grid)
	# El personal, después de las habitaciones, los dormitorios sucios, los montones, los agentes y
	# los huéspedes: rehace con ellos el tablón de tareas.
	state.staff.restore(reader.read_dict(data, "staff", "partida"), reader)
	state.spawner.restore(reader.read_dict(data, "spawner", "partida"), reader)
	state.wander.restore(reader.read_dict(data, "wander", "partida"), reader)
	state.economy.restore(reader.read_dict(data, "economy", "partida"), reader)
	if not reader.is_ok():
		return _fail(result, reader)
	state.storage.sync()
	result.state = state
	result.warnings = reader.warnings
	return result


static func _fail(result: LoadResult, reader: SaveReader) -> LoadResult:
	result.errors = reader.errors
	result.warnings = reader.warnings
	return result


# --- Archivos ----------------------------------------------------------------------------------------

static func slot_path(slot: StringName, directory: String = SAVE_DIR) -> String:
	return "%s/%s.json" % [directory, str(slot)]


static func has_slot(slot: StringName, directory: String = SAVE_DIR) -> bool:
	return FileAccess.file_exists(slot_path(slot, directory))


## Guarda la partida en una ranura. Devuelve "" si fue bien, o el motivo del fallo. Escribe primero
## un archivo temporal y lo renombra, así un fallo a medias no destruye la partida anterior.
static func save_slot(state: GameState, slot: StringName, directory: String = SAVE_DIR) -> String:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return "no se pudo crear la carpeta de partidas"
	var path: String = slot_path(slot, directory)
	var temp_path: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return "no se pudo escribir el archivo (error %d)" % FileAccess.get_open_error()
	file.store_string(to_text(serialize(state)))
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(temp_path)
		return "falló la escritura del archivo (error %d)" % write_error
	if DirAccess.rename_absolute(temp_path, path) != OK:
		DirAccess.remove_absolute(temp_path)
		return "no se pudo reemplazar la partida anterior"
	return ""


## Carga una ranura. No cambia ningún estado: el resultado trae el `GameState` nuevo o los errores.
static func load_slot(slot: StringName, rules: EconomyRules, catalog: RoomTypeCatalog = null,
		directory: String = SAVE_DIR, staff_rules: StaffRules = null) -> LoadResult:
	var path: String = slot_path(slot, directory)
	if not FileAccess.file_exists(path):
		var missing := LoadResult.new()
		missing.errors.append("no hay ninguna partida guardada")
		return missing
	var result := LoadResult.new()
	var data: Dictionary = parse_text(FileAccess.get_file_as_string(path), result.errors)
	if not result.errors.is_empty():
		return result
	return restore(data, rules, catalog, staff_rules)
