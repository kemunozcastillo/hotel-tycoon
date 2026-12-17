class_name SaveGame
extends RefCounted
## Guardar y cargar la partida entera. El archivo es un JSON legible con una `version`; contiene
## todo el estado de la simulación (mapa, habitaciones, dinero, inventario, reloj, agentes,
## huéspedes, personal (con lo que llevan los operarios en la mano), dormitorios sucios, montones de
## piezas, muebles (con el mapa) y el estado de cada generador de azar, para que una partida cargada
## siga exactamente igual que la original). No contiene las reglas ni los catálogos de tipos (se
## leen de data/*.json) ni nada de la vista (cámara, herramienta, paneles).
## Tampoco el tablón de tareas del personal: se rehace al cargar y cada empleado guarda cuál tenía.
##
## Cargar no modifica ningún estado: construye un `GameState` nuevo y lo devuelve; si el archivo
## está roto, devuelve los errores y no hay nada que sustituir.
##
## Los recuentos por tipo de pieza (inventario, montones, lo que lleva un operario) se guardan en el
## orden de la paleta `piece_palette` (los ids de `PieceKinds`), así que reordenar el catálogo de
## muebles no rompe el archivo; las piezas de un tipo que ya no existe se pierden con un aviso.
##
## Para cambiar el formato: sube `VERSION` y añade en `migrate` el paso de la versión anterior.

const VERSION: int = 7
const GAME_ID: String = "hotel-tycoon"
const SAVE_DIR: String = "user://saves"
const MANUAL_SLOT: StringName = &"manual"
const AUTO_SLOT: StringName = &"auto"
## Lado máximo de mapa que se acepta al cargar (cota de cordura). No puede pasar de
## `PiecePiles.KEY_SPAN`, o dos montones podrían compartir clave.
const MAX_MAP_SIDE: int = 256
## Categorías del libro hasta la versión 2 (antes de los sueldos y la contratación).
const V2_LEDGER_CATEGORY_COUNT: int = 6
## La paleta de piezas de las partidas de antes de los muebles (versión 3 y anteriores).
const BASIC_PIECE_PALETTE: Array = ["floor", "wall", "door"]
## Tipos de pieza que se aceptan en la paleta guardada (cota de cordura).
const MAX_PIECE_PALETTE: int = 1024
## El primer aviso al cargar una partida de antes de los muebles con habitaciones de un tipo que
## ahora los exige (quedan no operativas hasta amueblarlas).
const FURNITURE_MIGRATION_WARNING: String = "Partida de una versión anterior: los dormitorios, recepciones y baños necesitan muebles"
## El aviso al cargar una partida de antes de las estrellas a la que se le reconocen algunas.
const STARS_MIGRATION_WARNING_FORMAT: String = "Partida de una versión anterior: se le reconocen %d estrella(s)"
## Categorías del libro de las versiones 3 a 5 (antes de los premios).
const V5_LEDGER_CATEGORY_COUNT: int = 8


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
		"elevators": state.elevators.serialize(),
		"guests": state.guests.serialize(),
		"spawner": state.spawner.serialize(),
		"wander": state.wander.serialize(),
		"economy": state.economy.serialize(),
		"staff": state.staff.serialize(),
		"cleanliness": state.guests.cleanliness.serialize(),
		"piles": state.piles.serialize(),
		"piece_palette": _plain_array(state.piece_kinds.palette()),
		"reputation": state.reputation.serialize(),
		"stars": state.stars.serialize(),
	}


## Copia sin tipo de una lista: lo guardado es como lo que se lee del JSON (cualquier valor cabe).
static func _plain_array(values: Array) -> Array:
	var plain: Array = []
	plain.append_array(values)
	return plain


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
## Hasta la 3 no había muebles: cada nivel queda sin muebles y la paleta de piezas tiene solo suelo,
## pared y puerta (los recuentos de 6 cifras de entonces). No toca el personal (su hora devengada
## ya la fija el paso de la 2). Hasta la 4 no había necesidades ni notas: cada huésped queda sin
## ganas (le entrarán a los `urge_interval_min` minutos, 120 por defecto), sin visita al baño y sin
## nada anotado para su nota, y la reputación empieza sin notas (la inicial). Hasta la 5 no había
## estrellas: la partida pasa a tenerlas activas (con `recognize`, para que al cargar se le reconozcan
## las que ya cumple, sin premios) y cada día del libro gana un 0 en la categoría de premios.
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
		_pad_ledger_days(migrated, V2_LEDGER_CATEGORY_COUNT)
	if from_version < 4:
		var grid: Variant = migrated.get("grid")
		if typeof(grid) == TYPE_DICTIONARY:
			(grid as Dictionary)["next_furniture_id"] = 1
			var levels: Variant = (grid as Dictionary).get("levels")
			if typeof(levels) == TYPE_DICTIONARY:
				for level_data: Variant in (levels as Dictionary).values():
					if typeof(level_data) == TYPE_DICTIONARY:
						(level_data as Dictionary)["furniture"] = []
		migrated["piece_palette"] = BASIC_PIECE_PALETTE.duplicate()
	if from_version < 5:
		_add_guest_needs(migrated)
		migrated["reputation"] = {"notes": [], "total_reviews": 0}
	if from_version < 6:
		# Siempre con el progreso por estrellas activo: se le reconocen al cargar las que ya cumple.
		migrated["stars"] = {"enabled": true, "stars": 0, "done": [], "best_day_income": 0, "recognize": true}
		_pad_ledger_days(migrated, V5_LEDGER_CATEGORY_COUNT)
	if from_version < 7:
		_add_floors(migrated)
	return migrated


## Paso a la versión 7 (plantas, escaleras y ascensores). Es autocontenido: solo mira lo que ya había
## en la versión 5 (no depende de lo que añada la 6), así que se puede encadenar detrás de otros
## pasos. Deja la partida con solo la planta baja construida y las demás disponibles:
## - mapa: añade los niveles de GridMap2D.MIN_HOTEL_LEVEL a MAX_HOTEL_LEVEL que falten, vacíos (capas a
##   cero del tamaño del mapa y sin muebles), sin ascensores y con `next_elevator_id` = 1;
## - agentes: la ruta pasa a tríos [x, y, su planta], `destination_level` = su planta, sin escalera
##   (`climb` 0, `on_stairs` false) y el perfil según de quién es el cuerpo: «guest» si es de un
##   huésped, «staff» si es de un empleado (o de un despedido que sale) y «default» si no;
## - huéspedes y empleados: `target_level` = su planta; los huéspedes, sin espera de ascensor ni extra;
## - cabinas: ninguna (`elevators` vacía).
static func _add_floors(data: Dictionary) -> void:
	var grid: Variant = data.get("grid")
	if typeof(grid) == TYPE_DICTIONARY:
		(grid as Dictionary)["elevators"] = []
		(grid as Dictionary)["next_elevator_id"] = 1
		var levels: Variant = (grid as Dictionary).get("levels")
		var size: Vector2i = _map_size_of(data)
		if typeof(levels) == TYPE_DICTIONARY and size.x > 0 and size.y > 0:
			for level in range(GridMap2D.MIN_HOTEL_LEVEL, GridMap2D.MAX_HOTEL_LEVEL + 1):
				if not (levels as Dictionary).has(str(level)):
					(levels as Dictionary)[str(level)] = _empty_level_data(size)
	data["elevators"] = {"next_order": 1, "cabins": []}
	var guest_agents: Dictionary = {}
	var guests: Variant = data.get("guests")
	if typeof(guests) == TYPE_DICTIONARY and typeof((guests as Dictionary).get("guests")) == TYPE_ARRAY:
		for row: Variant in (guests as Dictionary)["guests"]:
			if typeof(row) == TYPE_DICTIONARY:
				(row as Dictionary)["target_level"] = (row as Dictionary).get("level", 0)
				(row as Dictionary)["elevator_wait_minutes"] = SaveReader.float_data(0.0)
				(row as Dictionary)["elevator_bonus"] = 0
				guest_agents[str((row as Dictionary).get("agent_id"))] = true
	var staff_agents: Dictionary = {}
	var staff: Variant = data.get("staff")
	if typeof(staff) == TYPE_DICTIONARY:
		if typeof((staff as Dictionary).get("members")) == TYPE_ARRAY:
			for row: Variant in (staff as Dictionary)["members"]:
				if typeof(row) == TYPE_DICTIONARY:
					(row as Dictionary)["target_level"] = (row as Dictionary).get("level", 0)
					staff_agents[str((row as Dictionary).get("agent_id"))] = true
		if typeof((staff as Dictionary).get("departing")) == TYPE_ARRAY:
			for row: Variant in (staff as Dictionary)["departing"]:
				if typeof(row) == TYPE_ARRAY and not (row as Array).is_empty():
					staff_agents[str((row as Array)[0])] = true
				elif typeof(row) == TYPE_DICTIONARY:
					staff_agents[str((row as Dictionary).get("agent_id"))] = true
	var agents: Variant = data.get("agents")
	if typeof(agents) != TYPE_DICTIONARY or typeof((agents as Dictionary).get("agents")) != TYPE_ARRAY:
		return
	for row: Variant in (agents as Dictionary)["agents"]:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var agent: Dictionary = row
		var level: Variant = agent.get("level", 0)
		var path: Array = []
		if typeof(agent.get("path")) == TYPE_ARRAY:
			for node: Variant in agent["path"]:
				if typeof(node) == TYPE_ARRAY and (node as Array).size() == 2:
					path.append([(node as Array)[0], (node as Array)[1], level])
				else:
					path.append(node) # que restore lo rechace como antes
		agent["path"] = path
		agent["destination_level"] = level
		agent["climb"] = SaveReader.float_data(0.0)
		agent["on_stairs"] = false
		agent["stairs_from"] = [0, 0, 0]
		var key: String = str(agent.get("id"))
		agent["profile"] = "guest" if guest_agents.has(key) else ("staff" if staff_agents.has(key) else "default")


## Un nivel vacío (sin suelo, terreno, paredes ni muebles) de un mapa de ese tamaño, como lo guarda
## LevelLayer.
static func _empty_level_data(size: Vector2i) -> Dictionary:
	var cells := PackedByteArray()
	cells.resize(size.x * size.y)
	var edges := PackedByteArray()
	edges.resize((size.x + 1) * (size.y + 1))
	return {
		"floor": Marshalls.raw_to_base64(cells), "terrain": Marshalls.raw_to_base64(cells),
		"edges_x": Marshalls.raw_to_base64(edges), "edges_y": Marshalls.raw_to_base64(edges), "furniture": [],
	}


## El tamaño del mapa guardado, o (0, 0) si no se puede leer (entonces `restore` ya lo rechazará).
static func _map_size_of(data: Dictionary) -> Vector2i:
	var probe := SaveReader.new()
	var size: Vector2i = probe.read_vec2i(data, "map_size", "partida")
	return size if probe.is_ok() else Vector2i.ZERO


## Completa los huéspedes de una partida de antes de las necesidades (versión 4 y anteriores).
static func _add_guest_needs(data: Dictionary) -> void:
	var guests: Variant = data.get("guests")
	if typeof(guests) != TYPE_DICTIONARY:
		return
	var fixed_rng := RandomNumberGenerator.new()
	fixed_rng.seed = 0
	(guests as Dictionary)["needs"] = {"rng": SaveReader.rng_data(fixed_rng)}
	var rows: Variant = (guests as Dictionary).get("guests")
	if typeof(rows) != TYPE_ARRAY:
		return
	var first_urge: float = GuestRules.new().urge_interval_min
	for row: Variant in rows as Array:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var guest: Dictionary = row
		var room_id: Variant = guest.get("room_id", 0)
		var state: Variant = guest.get("state", -1)
		var had_room: bool = ((typeof(room_id) == TYPE_INT or typeof(room_id) == TYPE_FLOAT) and int(room_id) != 0) \
				or ((typeof(state) == TYPE_INT or typeof(state) == TYPE_FLOAT) \
				and (int(state) == Guest.State.GOING_TO_ROOM or int(state) == Guest.State.STAYING))
		guest["urge_minutes_left"] = SaveReader.float_data(first_urge)
		guest["urge_minutes"] = SaveReader.float_data(-1.0)
		guest["bath_phase"] = Guest.BathPhase.NONE
		guest["bath_room_id"] = 0
		guest["bath_timer"] = SaveReader.float_data(0.0)
		guest["bath_trip_minutes"] = SaveReader.float_data(0.0)
		guest["wait_total_minutes"] = SaveReader.float_data(0.0)
		guest["first_room_assigned"] = had_room
		guest["rooms_lost"] = 0
		guest["noted_bath_queue"] = false
		guest["noted_bath_far"] = false
		guest["noted_bath_desperate"] = false
		guest["left_early"] = false


## La hora absoluta del reloj guardado, o 0 si no se puede leer (entonces `restore` ya lo rechazará).
static func _hour_index_of(data: Dictionary) -> int:
	var clock: Variant = data.get("clock")
	if typeof(clock) != TYPE_DICTIONARY or not (clock as Dictionary).has("total_minutes"):
		return 0
	var probe := SaveReader.new()
	var minutes: float = probe.as_float((clock as Dictionary)["total_minutes"], "reloj", 0.0)
	return floori(minutes / float(GameClock.MINUTES_PER_HOUR)) if probe.is_ok() else 0


## Completa con ceros hasta `Ledger.CATEGORY_COUNT` los totales de cada día del libro que tienen
## exactamente `from_size` categorías (las de la versión de la que se migra). Los de otra longitud se
## dejan como están para que `Ledger.restore` los rechace, como antes.
static func _pad_ledger_days(data: Dictionary, from_size: int) -> void:
	var ledger: Variant = data.get("ledger")
	if typeof(ledger) != TYPE_DICTIONARY:
		return
	var days: Variant = (ledger as Dictionary).get("days")
	if typeof(days) != TYPE_DICTIONARY:
		return
	for key: Variant in (days as Dictionary).keys():
		var totals: Variant = (days as Dictionary)[key]
		if typeof(totals) != TYPE_ARRAY or (totals as Array).size() != from_size:
			continue
		while (totals as Array).size() < Ledger.CATEGORY_COUNT:
			(totals as Array).append(0)


## Construye un `GameState` nuevo con lo guardado. Usa las reglas y el catálogo indicados (por
## defecto, el de data/room_types.json), las reglas de personal (por defecto, sin personal exigido,
## como `GameState.new`; el juego pasa las suyas) y el catálogo de muebles (por defecto, el de
## data/furniture_types.json). `guest_rules` son las reglas de los huéspedes (por defecto sin efectos,
## como `GameState.new`; el juego pasa las suyas). Si algo no cuadra devuelve los errores y ningún
## estado.
static func restore(data: Dictionary, rules: EconomyRules, catalog: RoomTypeCatalog = null,
		staff_rules: StaffRules = null, furniture_catalog: FurnitureCatalog = null,
		guest_rules: GuestRules = null) -> LoadResult:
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
	# El catálogo de estrellas no se guarda: activo, el de data/; si no, desactivado.
	var stars_data: Dictionary = reader.read_dict(data, "stars", "partida")
	var stars_enabled: bool = reader.read_bool(stars_data, "enabled", "estrellas")
	if not reader.is_ok():
		return _fail(result, reader)

	var state := GameState.new(map_size, catalog, rules, null, staff_rules, furniture_catalog, guest_rules,
			StarLevels.load_default() if stars_enabled else StarLevels.disabled())
	state.clock.restore(reader.read_dict(data, "clock", "partida"), reader)
	state.reputation.restore(reader.read_dict(data, "reputation", "partida"), reader)
	# El mapa (con los muebles) antes que las piezas colocadas, las habitaciones y el inventario.
	state.grid.restore(reader.read_dict(data, "grid", "partida"), reader, version >= 2)
	# La paleta, antes de todo lo que cuenta piezas por tipo (inventario, montones y personal).
	reader.piece_remap = _read_piece_remap(data, reader, state.piece_kinds)
	if not reader.is_ok():
		return _fail(result, reader)
	state.rooms.restore(reader.read_dict(data, "rooms", "partida"), reader)
	var needs_furniture_warning: bool = version < 4 and _has_rooms_needing_furniture(state)
	state.pieces.restore(reader.read_dict(data, "pieces", "partida"), reader)
	state.ledger.restore(reader.read_dict(data, "ledger", "partida"), reader)
	state.inventory.restore(reader.read_dict(data, "inventory", "partida"), reader)
	state.entrances.restore(reader.read_dict(data, "entrances", "partida"), reader)
	state.agents.restore(reader.read_dict(data, "agents", "partida"), reader)
	# Las cabinas, después de los agentes (sus pasajeros y llamadas son agentes).
	state.elevators.restore(reader.read_dict(data, "elevators", "partida"), reader)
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
	# Las estrellas, al final: miden el mapa, las habitaciones, los huéspedes, el personal, la
	# reputación y el libro.
	state.stars.restore(stars_data, reader)
	if not reader.is_ok():
		return _fail(result, reader)
	state.storage.sync()
	var recognized: int = 0
	if stars_data.get("recognize", false) == true:
		recognized = state.stars.recognize_existing()
	result.state = state
	result.warnings = reader.warnings
	if recognized > 0:
		result.warnings.push_front(STARS_MIGRATION_WARNING_FORMAT % recognized)
	if needs_furniture_warning:
		result.warnings.push_front(FURNITURE_MIGRATION_WARNING)
	return result


## Para cada tipo de pieza de la paleta guardada (`piece_palette`), el tipo actual (-1 si ya no
## existe, con un aviso). Una paleta que no es una lista de ids de texto distintos es un error.
static func _read_piece_remap(data: Dictionary, reader: SaveReader, kinds: PieceKinds) -> PackedInt32Array:
	var remap := PackedInt32Array()
	var palette: Array = reader.read_array(data, "piece_palette", "partida")
	if palette.is_empty() or palette.size() > MAX_PIECE_PALETTE:
		reader.fail("partida: la paleta de piezas debe tener entre 1 y %d ids" % MAX_PIECE_PALETTE)
		return remap
	var seen: Dictionary = {}
	for i in range(palette.size()):
		if typeof(palette[i]) != TYPE_STRING:
			reader.fail("partida.piece_palette[%d] debe ser texto" % i)
			remap.append(-1)
			continue
		var id := StringName(palette[i] as String)
		if seen.has(id):
			reader.fail("partida.piece_palette[%d]: el id '%s' está repetido" % [i, str(id)])
		seen[id] = true
		var kind: int = kinds.kind_of_id(id)
		if kind < 0:
			reader.warn("la pieza '%s' ya no existe: se pierden las guardadas" % str(id))
		remap.append(kind)
	return remap


## true si alguna habitación tiene un tipo que exige muebles (en una partida de antes de los muebles,
## esas habitaciones se cargan sin ellos y dejan de ser operativas).
static func _has_rooms_needing_furniture(state: GameState) -> bool:
	for level: int in state.grid.get_levels():
		for room: Room in state.rooms.get_rooms(level):
			var type: RoomType = state.rooms.get_type_of(room)
			if type != null and not type.required_furniture.is_empty():
				return true
	return false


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
		directory: String = SAVE_DIR, staff_rules: StaffRules = null,
		furniture_catalog: FurnitureCatalog = null, guest_rules: GuestRules = null) -> LoadResult:
	var path: String = slot_path(slot, directory)
	if not FileAccess.file_exists(path):
		var missing := LoadResult.new()
		missing.errors.append("no hay ninguna partida guardada")
		return missing
	var result := LoadResult.new()
	var data: Dictionary = parse_text(FileAccess.get_file_as_string(path), result.errors)
	if not result.errors.is_empty():
		return result
	return restore(data, rules, catalog, staff_rules, furniture_catalog, guest_rules)
