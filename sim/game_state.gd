class_name GameState
extends RefCounted
## Raíz de la simulación: agrupa todo el estado del juego. No conoce ninguna vista.

const DEFAULT_MAP_SIZE: Vector2i = Vector2i(32, 32)

var grid: GridMap2D
var furniture: FurnitureCatalog
var build: BuildCommands
var clock: GameClock
var rules: EconomyRules
var ledger: Ledger
var inventory: Inventory
## Montones de piezas en el suelo, camino del almacén (solo se llenan con personal exigido).
var piles: PiecePiles
var pieces: PlacedPieces
var room_types: RoomTypeCatalog
var rooms: RoomRegistry
var agents: AgentRegistry
## Las cabinas de los ascensores (quién espera, quién va dentro y dónde están).
var elevators: ElevatorSystem
var wander: WanderBehavior
var entrances: EntrancePoints
var guests: GuestRegistry
var spawner: GuestSpawner
var economy: Economy
var piece_kinds: PieceKinds
var storage: StorageCapacity
var staff_rules: StaffRules
var jobs: JobBoard
var job_sources: JobSources
var staff: StaffRegistry
## Reglas de necesidades, notas y reputación de los huéspedes.
var guest_rules: GuestRules
## La reputación del hotel (media de las últimas notas de los huéspedes).
var reputation: Reputation
## Progreso por estrellas (metas, premios y muebles bloqueados). Desactivado salvo en
## `new_hotel_game` o si se pasa un catálogo.
var stars: StarProgress


## `catalog` permite probar con otros tipos; por defecto se carga data/room_types.json.
## `economy_rules` son las reglas de dinero; por defecto no cuesta nada (así los tests pueden
## construir sin límite) y el juego pasa EconomyRules.load_default().
## El mapa empieza sin terreno (solo se pisa lo construido); el trazado del exterior lo pone
## `new_hotel_game` o la partida cargada.
## `staff_rules` son las reglas del personal; por defecto no se exige personal
## (StaffRules.not_required()) y el juego pasa StaffRules.load_default().
## `p_guest_rules` son las reglas de los huéspedes; por defecto no tienen efectos (sin ganas de ir al
## baño, sin cambiar las llegadas ni descuentos: GuestRules.disabled()) y el juego pasa
## GuestRules.load_default().
## `p_star_levels` es el catálogo de estrellas; por defecto está desactivado (StarLevels.disabled():
## nada bloqueado, sin metas ni premios) y el juego pasa StarLevels.load_default().
func _init(map_size: Vector2i = DEFAULT_MAP_SIZE, catalog: RoomTypeCatalog = null,
		economy_rules: EconomyRules = null, terrain_catalog: TerrainCatalog = null,
		p_staff_rules: StaffRules = null, furniture_catalog: FurnitureCatalog = null,
		p_guest_rules: GuestRules = null, p_star_levels: StarLevels = null) -> void:
	furniture = furniture_catalog if furniture_catalog != null else FurnitureCatalog.load_default()
	grid = GridMap2D.new(map_size, terrain_catalog if terrain_catalog != null else TerrainCatalog.load_default(), furniture)
	clock = GameClock.new()
	rules = economy_rules if economy_rules != null else EconomyRules.without_costs()
	ledger = Ledger.new(rules.start_money, clock)
	piece_kinds = PieceKinds.new(rules, furniture)
	inventory = Inventory.new(piece_kinds)
	piles = PiecePiles.new(piece_kinds)
	pieces = PlacedPieces.new(grid, clock, rules)
	build = BuildCommands.new(grid, rules, ledger, inventory, pieces)
	build.piles = piles # la regla del montón de la colocación de muebles
	room_types = catalog if catalog != null else RoomTypeCatalog.load_default()
	room_types.check_furniture(furniture)
	rooms = RoomRegistry.new(grid, room_types)
	build.typed_rooms_provider = _typed_rooms
	agents = AgentRegistry.new(grid)
	elevators = ElevatorSystem.new(grid, agents)
	agents.ride_requested = elevators.request
	agents.ride_cancelled = elevators.cancel
	wander = WanderBehavior.new(grid, agents)
	entrances = EntrancePoints.new(grid)
	guest_rules = p_guest_rules if p_guest_rules != null else GuestRules.disabled()
	guests = GuestRegistry.new(grid, agents, rooms, entrances)
	guests.rules = guest_rules
	reputation = Reputation.new(guest_rules, clock)
	guests.guest_reviewed.connect(reputation.add_review_of)
	elevators.agent_boarded.connect(guests.note_elevator_ride)
	spawner = GuestSpawner.new(guests)
	spawner.interval_factor = reputation.arrival_factor
	economy = Economy.new(rules, ledger, inventory, rooms, room_types, grid, guests, clock, piles, guest_rules)
	storage = StorageCapacity.new(rooms, room_types, grid)
	staff_rules = p_staff_rules if p_staff_rules != null else StaffRules.not_required()
	jobs = JobBoard.new()
	job_sources = JobSources.new(jobs, rooms, guests, grid, piles)
	staff = StaffRegistry.new(grid, agents, rooms, entrances, guests, jobs, job_sources, clock,
			staff_rules, rules, ledger)
	staff.set_hauling(piles, inventory, storage)
	# Con personal exigido, el check-in necesita a alguien en el mostrador.
	if staff_rules.staff_required:
		guests.desk_staffed = staff.is_desk_staffed
	# Con personal exigido, un dormitorio usado queda sucio hasta que alguien lo limpie.
	guests.dirties_rooms = staff_rules.staff_required
	# Con personal exigido, «Guardar» deja las piezas en un montón que ya ocupa sitio en el almacén.
	if staff_rules.staff_required:
		# La clave de un montón (`PiecePiles.key`) solo distingue celdas hasta KEY_SPAN por eje: en un
		# mapa mayor dos montones compartirían clave sin avisar. (Al cargar nunca pasa:
		# SaveGame.MAX_MAP_SIDE no es mayor.)
		if not PiecePiles.fits_map(map_size):
			push_error("GameState: un mapa de %s no cabe en las claves de los montones" % str(map_size))
			assert(false, "mapa demasiado grande para los montones")
		build.pile_sink = piles
		inventory.in_transit_provider = _pieces_in_transit
	if rules.limited_storage:
		inventory.capacity_provider = storage.get_capacity
	var star_levels: StarLevels = p_star_levels if p_star_levels != null else StarLevels.disabled()
	if star_levels.enabled:
		star_levels.check_catalogs(room_types, staff_rules)
	stars = StarProgress.new(star_levels, rooms, guests, staff, reputation, ledger, clock, grid, guest_rules)
	if stars.enabled:
		build.stars_provider = stars.unlocked_stars
		# Los modelos de ascensor se desbloquean con las mismas estrellas que los muebles.
		build.elevator_unlocked = stars.is_unlocked


## Una partida nueva del juego real: mapa de tamaño normal con todas las plantas del hotel (vacías),
## el exterior trazado en la planta baja (calle, acera y césped) y los puntos de llegada de los
## huéspedes en los extremos de la acera. Por defecto usa las reglas de economía, de personal, de
## huéspedes y de estrellas de data/.
static func new_hotel_game(economy_rules: EconomyRules = null, p_staff_rules: StaffRules = null,
		p_guest_rules: GuestRules = null, p_star_levels: StarLevels = null) -> GameState:
	var state := GameState.new(DEFAULT_MAP_SIZE, null,
			economy_rules if economy_rules != null else EconomyRules.load_default(), null,
			p_staff_rules if p_staff_rules != null else StaffRules.load_default(), null,
			p_guest_rules if p_guest_rules != null else GuestRules.load_default(),
			p_star_levels if p_star_levels != null else StarLevels.load_default())
	for level in range(GridMap2D.MIN_HOTEL_LEVEL, GridMap2D.MAX_HOTEL_LEVEL + 1):
		state.grid.add_level(level)
	TerrainGenerator.apply_default_layout(state.grid, 0)
	for cell: Vector2i in TerrainGenerator.arrival_cells(state.grid.size):
		state.entrances.add(cell, 0)
	return state


## Las piezas camino del almacén: las de los montones y las que llevan los operarios en la mano.
func _pieces_in_transit() -> int:
	return piles.total_items() + staff.carried_items()


## Avanza la simulación con el tiempo real transcurrido (en segundos).
func tick(real_delta: float) -> void:
	var game_minutes: float = clock.tick(real_delta)
	spawner.tick(game_minutes)
	staff.tick(game_minutes)
	guests.tick(game_minutes)
	wander.tick(game_minutes)
	agents.tick(game_minutes)
	elevators.tick(game_minutes)
	rooms.refresh()
	economy.update()
	stars.update()


# --- Deshacer y rehacer la construcción ----------------------------------------------------------

## Deshace la última orden de construcción (ver `BuildCommands.undo`) y devuelve el tipo a las
## habitaciones que tenía la orden y lo han perdido (un derribo deshecho vuelve con su tipo).
func undo_build() -> BuildCommands.UndoResult:
	var result: BuildCommands.UndoResult = build.undo()
	if result.done:
		_restore_room_types(result.record.room_types)
	return result


## Rehace la última orden deshecha, con lo mismo para los tipos.
func redo_build() -> BuildCommands.UndoResult:
	var result: BuildCommands.UndoResult = build.redo()
	if result.done:
		_restore_room_types(result.record.room_types)
	return result


## La foto de las habitaciones con tipo para el historial (`RoomRegistry.typed_rooms_snapshot`), con
## si estaban sucias: deshacer no debe dejar limpio gratis un dormitorio sucio que la orden borró.
func _typed_rooms() -> Array[Dictionary]:
	var typed: Array[Dictionary] = rooms.typed_rooms_snapshot()
	for entry: Dictionary in typed:
		entry["dirty"] = guests.cleanliness.is_dirty(int(entry["id"]))
	return typed


## A cada habitación anotada, si la hay en alguna de sus celdas y está sin tipo, le pone el suyo (y,
## si estaba sucia, vuelve sucia).
func _restore_room_types(entries: Array[Dictionary]) -> void:
	for entry: Dictionary in entries:
		for cell: Vector2i in entry["cells"]:
			var room: Room = rooms.get_room_at(cell, int(entry["level"]))
			if room == null:
				continue
			if room.type_id == &"":
				rooms.set_room_type(room.id, entry["type_id"])
				if bool(entry.get("dirty", false)):
					guests.cleanliness.mark_dirty(room.id)
			break
