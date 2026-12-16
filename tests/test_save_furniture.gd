extends TestCase
## Pruebas del guardado de la versión 4: muebles en el mapa, paleta de piezas (inventario, montones
## y lo que lleva el operario) y migración de las partidas de la versión 3, que no tenían muebles.

const HANDYMAN: StringName = &"handyman"
## Almacén (puerta al norte de (22,9)) y celdas de montón del hotel de prueba.
const STORAGE_RECT: Rect2i = Rect2i(Vector2i(22, 9), Vector2i(3, 3))
const PILE_CELL: Vector2i = Vector2i(14, 11)
const OTHER_PILE_CELL: Vector2i = Vector2i(18, 6)
## Un sofá suelto en el vestíbulo (huella de 1x2).
const SOFA_ORIGIN: Vector2i = Vector2i(20, 5)


func _rules() -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	return rules


func _text(state: GameState) -> String:
	return SaveGame.to_text(SaveGame.serialize(state))


## Pasa los datos por el texto (como un archivo de verdad) y los restaura.
func _restore(data: Dictionary, staff_rules: StaffRules = null,
		furniture: FurnitureCatalog = null) -> SaveGame.LoadResult:
	var errors: Array[String] = []
	var parsed: Dictionary = SaveGame.parse_text(SaveGame.to_text(data), errors)
	assert_eq(errors, [] as Array[String], "el texto guardado se puede leer")
	return SaveGame.restore(parsed, _rules(), null, staff_rules, furniture)


func _reload(state: GameState, furniture: FurnitureCatalog = null) -> GameState:
	var result: SaveGame.LoadResult = _restore(SaveGame.serialize(state), state.staff_rules, furniture)
	assert_eq(result.errors, [] as Array[String], "se restaura sin errores")
	return result.state


func _kind(state: GameState, id: StringName) -> int:
	return state.piece_kinds.kind_of_id(id)


func _furniture_rows(state: GameState) -> Array:
	var rows: Array = []
	for item: PlacedFurniture in state.grid.get_furniture_list(0):
		rows.append([item.id, item.type.id, item.origin, item.rotation])
	return rows


## El hotel de prueba amueblado y con un sofá de más en el vestíbulo.
func _furnished_hotel(seed_value: int = 3, auto_arrivals: bool = false) -> GameState:
	var state := HotelFixture.build(2, seed_value, auto_arrivals, _rules())
	assert_true(state.build.place_furniture(&"sofa", SOFA_ORIGIN, 1, 0), "cabe el sofá")
	return state


## Hotel con personal exigido, un almacén y un operario que lleva al almacén una mesilla usada;
## además hay una cama en el inventario y otra en un montón que aún nadie ha recogido.
func _hauling_furniture_hotel() -> GameState:
	var state := HotelFixture.build(0, 1, false, _rules(), HotelFixture.staffed_rules())
	state.build.build_room(STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STORAGE_RECT.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(STORAGE_RECT.position, 0).id, &"storage")
	state.piles.add(PILE_CELL, 0, _kind(state, &"nightstand"), BuildItem.Condition.USED, 1)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.CARRYING, 40.0) >= 0.0,
			"el operario recoge la mesilla")
	HotelFixture.run(state, 1.0)
	state.inventory.add(_kind(state, &"bed"), BuildItem.Condition.NEW, 1)
	state.piles.add(OTHER_PILE_CELL, 0, _kind(state, &"bed"), BuildItem.Condition.USED, 1)
	return state


## El catálogo de muebles del juego con sus tipos en el orden inverso.
func _reversed_catalog() -> FurnitureCatalog:
	var root: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FurnitureCatalog.DEFAULT_PATH))
	var types: Array = root["furniture_types"]
	types.reverse()
	var catalog: FurnitureCatalog = FurnitureCatalog.parse(JSON.stringify(root))
	assert_eq(catalog.warnings, [] as Array[String])
	return catalog


func _diff(a: String, b: String) -> String:
	var lines_a: PackedStringArray = a.split("\n")
	var lines_b: PackedStringArray = b.split("\n")
	for i in range(mini(lines_a.size(), lines_b.size())):
		if lines_a[i] != lines_b[i]:
			return "línea %d: '%s' != '%s'" % [i, lines_a[i].strip_edges(), lines_b[i].strip_edges()]
	return "longitudes distintas: %d y %d líneas" % [lines_a.size(), lines_b.size()]


# --- Ida y vuelta ------------------------------------------------------------------------------------

func test_round_trip_keeps_furniture_and_ids() -> void:
	var state := _furnished_hotel()
	var data: Dictionary = SaveGame.serialize(state)
	assert_eq(data["version"], SaveGame.VERSION)
	assert_eq(data["piece_palette"], state.piece_kinds.palette())
	var level: Dictionary = ((data["grid"] as Dictionary)["levels"] as Dictionary)["0"]
	assert_eq((level["furniture"] as Array).size(), 4, "mostrador, dos camas y el sofá")
	var loaded: GameState = _reload(state)
	assert_eq(_furniture_rows(loaded), _furniture_rows(state), "mismos ids, tipos, orígenes y giros")
	assert_eq(loaded.grid.next_furniture_id, state.grid.next_furniture_id)
	assert_eq(loaded.pieces.record_count(), state.pieces.record_count(), "las piezas colocadas, muebles incluidos")
	var sofa: PlacedFurniture = state.grid.get_furniture_at(SOFA_ORIGIN, 0)
	assert_eq(loaded.pieces.furniture_condition(sofa.id), state.pieces.furniture_condition(sofa.id))
	assert_true(_text(loaded) == _text(state), "guardar lo cargado da el mismo archivo: " + _diff(_text(state), _text(loaded)))


func test_round_trip_continues_identically() -> void:
	var state := _furnished_hotel(11, true)
	HotelFixture.run(state, 150.0)
	assert_true(state.guests.total_checked_in >= 1, "algún huésped ya duerme en su cama")
	var loaded: GameState = _reload(state)
	for step in range(48):
		state.tick(2.5)
		loaded.tick(2.5)
		if step % 12 == 11:
			assert_true(_text(loaded) == _text(state), "paso %d: siguen idénticas: %s" % [step, _diff(_text(state), _text(loaded))])
	assert_eq(loaded.ledger.balance, state.ledger.balance)


func test_inventory_piles_and_carrying_with_furniture_round_trip() -> void:
	var state := _hauling_furniture_hotel()
	var member: StaffMember = state.staff.get_members()[0]
	var nightstand: int = _kind(state, &"nightstand")
	var bed: int = _kind(state, &"bed")
	assert_eq(member.carrying[Inventory.stock_index(nightstand, BuildItem.Condition.USED)], 1, "lleva la mesilla")
	var loaded: GameState = _reload(state)
	assert_true(_text(loaded) == _text(state), "recién cargada: " + _diff(_text(state), _text(loaded)))
	assert_eq(loaded.inventory.count(bed, BuildItem.Condition.NEW), 1, "la cama del inventario")
	assert_eq(loaded.piles.contents(OTHER_PILE_CELL, 0)[Inventory.stock_index(bed, BuildItem.Condition.USED)], 1,
			"la cama del montón")
	assert_eq(loaded.staff.get_member(member.id).carrying, member.carrying, "la mesilla en la mano")
	HotelFixture.run(state, 40.0)
	HotelFixture.run(loaded, 40.0)
	assert_true(_text(loaded) == _text(state), "tras 40 min: " + _diff(_text(state), _text(loaded)))
	assert_eq(loaded.inventory.count(nightstand, BuildItem.Condition.USED), 1, "la mesilla llegó al almacén")
	assert_eq(loaded.inventory.count(bed, BuildItem.Condition.USED), 1, "y la cama del montón también")


func test_reordered_catalog_keeps_pieces() -> void:
	var state := _hauling_furniture_hotel()
	assert_true(state.build.place_furniture(&"sofa", SOFA_ORIGIN, 1, 0))
	var catalog: FurnitureCatalog = _reversed_catalog()
	var loaded: GameState = _reload(state, catalog)
	assert_true(loaded != null)
	if loaded == null:
		return
	assert_true(_kind(loaded, &"bed") != _kind(state, &"bed"), "en el otro catálogo la cama es otro tipo de pieza")
	for id: StringName in [&"bed", &"nightstand", &"floor", &"wall", &"door"]:
		for condition: BuildItem.Condition in [BuildItem.Condition.NEW, BuildItem.Condition.USED]:
			assert_eq(loaded.inventory.count(_kind(loaded, id), condition), state.inventory.count(_kind(state, id), condition),
					"inventario: %s" % id)
			assert_eq(loaded.piles.contents(OTHER_PILE_CELL, 0)[Inventory.stock_index(_kind(loaded, id), condition)],
					state.piles.contents(OTHER_PILE_CELL, 0)[Inventory.stock_index(_kind(state, id), condition)],
					"montón: %s" % id)
	var member: StaffMember = state.staff.get_members()[0]
	var twin: StaffMember = loaded.staff.get_member(member.id)
	assert_eq(twin.carrying[Inventory.stock_index(_kind(loaded, &"nightstand"), BuildItem.Condition.USED)], 1,
			"sigue llevando la mesilla")
	assert_eq(twin.carried_items(), member.carried_items())
	assert_eq(_furniture_rows(loaded), _furniture_rows(state), "los muebles colocados, por id de tipo")


# --- Tipos que ya no existen y archivos rotos ---------------------------------------------------

## Renombra el tipo `from` a `to` en los muebles del mapa y en la paleta de piezas.
func _rename_type(data: Dictionary, from: String, to: String) -> void:
	var palette: Array = data["piece_palette"]
	palette[palette.find(from)] = to
	for level_data: Variant in ((data["grid"] as Dictionary)["levels"] as Dictionary).values():
		for row: Variant in (level_data as Dictionary)["furniture"]:
			if (row as Array)[1] == from:
				(row as Array)[1] = to


func test_unknown_furniture_type_is_dropped_with_warning() -> void:
	var state := _furnished_hotel()
	var sofa: int = _kind(state, &"sofa")
	state.inventory.add(sofa, BuildItem.Condition.USED, 2)
	state.inventory.add(BuildItem.Kind.WALL, BuildItem.Condition.NEW, 3)
	state.piles.add(PILE_CELL, 0, sofa, BuildItem.Condition.NEW, 1)
	state.piles.add(PILE_CELL, 0, BuildItem.Kind.DOOR, BuildItem.Condition.USED, 1)
	state.piles.add(OTHER_PILE_CELL, 0, sofa, BuildItem.Condition.USED, 1) # solo sofás: desaparece
	var sofa_id: int = state.grid.get_furniture_at(SOFA_ORIGIN, 0).id
	var data: Dictionary = SaveGame.serialize(state)
	_rename_type(data, "sofa", "jacuzzi")
	var result: SaveGame.LoadResult = _restore(data)
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	var loaded: GameState = result.state
	var warned: bool = false
	for warning: String in result.warnings:
		warned = warned or warning.contains("jacuzzi")
	assert_true(warned, "avisa del mueble perdido: %s" % str(result.warnings))
	assert_true(loaded.grid.get_furniture_by_id(sofa_id) == null, "sin el mueble")
	assert_true(loaded.grid.get_furniture_at(SOFA_ORIGIN, 0) == null)
	assert_eq(loaded.grid.get_furniture_list(0).size(), 3, "los demás muebles siguen")
	assert_eq(loaded.pieces.record_count(), state.pieces.record_count() - 1, "ni su registro de pieza colocada")
	assert_eq(loaded.inventory.count(sofa, BuildItem.Condition.USED), 0, "ni sus piezas en el inventario")
	assert_eq(loaded.inventory.count(BuildItem.Kind.WALL, BuildItem.Condition.NEW), 3, "el resto del inventario sigue")
	assert_eq(loaded.piles.count_at(PILE_CELL, 0), 1, "del montón solo queda la puerta")
	assert_eq(loaded.piles.contents(PILE_CELL, 0)[Inventory.stock_index(BuildItem.Kind.DOOR, BuildItem.Condition.USED)], 1)
	assert_eq(loaded.piles.count_at(OTHER_PILE_CELL, 0), 0, "un montón que solo tenía sofás desaparece")
	assert_eq(loaded.piles.total_items(), 1)
	HotelFixture.run(loaded, 10.0) # sigue funcionando


func test_a_handyman_carrying_only_lost_pieces_is_left_empty_handed() -> void:
	var state := HotelFixture.build(0, 1, false, _rules(), HotelFixture.staffed_rules())
	state.build.build_room(STORAGE_RECT, 0)
	state.build.place_door(Edge.from_side(STORAGE_RECT.position, Edge.Side.NORTH), 0)
	state.rooms.set_room_type(state.rooms.get_room_at(STORAGE_RECT.position, 0).id, &"storage")
	state.piles.add(PILE_CELL, 0, _kind(state, &"sofa"), BuildItem.Condition.NEW, 2)
	var member: StaffMember = state.staff.hire(HANDYMAN)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return member.state == StaffMember.State.CARRYING, 40.0) >= 0.0,
			"el operario lleva los sofás")
	var data: Dictionary = SaveGame.serialize(state)
	_rename_type(data, "sofa", "jacuzzi")
	var result: SaveGame.LoadResult = _restore(data, state.staff_rules)
	assert_true(result.is_ok(), "llevar solo piezas perdidas no rompe la partida: %s" % str(result.errors))
	if not result.is_ok():
		return
	var twin: StaffMember = result.state.staff.get_member(member.id)
	assert_eq(twin.carried_items(), 0, "con las manos vacías")
	assert_true(twin.state != StaffMember.State.CARRYING, "y ya no va al almacén")
	HotelFixture.run(result.state, 30.0)
	assert_eq(result.state.inventory.total_items(), 0, "no aparece nada en el almacén")


func test_overlapping_furniture_fails_load() -> void:
	var data: Dictionary = SaveGame.serialize(_furnished_hotel())
	var rows: Array = (((data["grid"] as Dictionary)["levels"] as Dictionary)["0"] as Dictionary)["furniture"]
	var sofa_row: Array = rows.back()
	sofa_row[2] = (rows[0] as Array)[2]
	sofa_row[3] = (rows[0] as Array)[3]
	var result: SaveGame.LoadResult = _restore(data)
	assert_false(result.is_ok(), "dos muebles en la misma celda")
	assert_true(str(result.errors).contains("encima de otro mueble"), str(result.errors))


func test_broken_piece_palettes_are_rejected() -> void:
	var good: Dictionary = SaveGame.serialize(_furnished_hotel())
	var broken: Dictionary = good.duplicate(true)
	broken.erase("piece_palette")
	assert_false(_restore(broken).is_ok(), "sin paleta")
	broken = good.duplicate(true)
	(broken["piece_palette"] as Array)[1] = 7
	assert_false(_restore(broken).is_ok(), "un id que no es texto")
	broken = good.duplicate(true)
	(broken["piece_palette"] as Array)[1] = "floor"
	var result: SaveGame.LoadResult = _restore(broken)
	assert_false(result.is_ok(), "un id repetido")
	assert_true(str(result.errors).contains("repetid"), str(result.errors))
	broken = good.duplicate(true)
	((broken["inventory"] as Dictionary)["stock"] as Array).append(0)
	result = _restore(broken)
	assert_false(result.is_ok(), "más cifras que la paleta")
	assert_true(str(result.errors).contains("cifras"), str(result.errors))


func test_placed_furniture_records_accept_large_ids() -> void:
	var state := _furnished_hotel()
	var data: Dictionary = SaveGame.serialize(state)
	var level: Dictionary = ((data["grid"] as Dictionary)["levels"] as Dictionary)["0"]
	var sofa_row: Array = (level["furniture"] as Array).back()
	var old_id: int = int(sofa_row[0])
	var big_id: int = 1 << 29
	sofa_row[0] = big_id
	(data["grid"] as Dictionary)["next_furniture_id"] = big_id + 1
	for row: Variant in (data["pieces"] as Dictionary)["records"]:
		if int((row as Array)[3]) == 3 and int((row as Array)[1]) == old_id:
			(row as Array)[1] = big_id
	var result: SaveGame.LoadResult = _restore(data)
	assert_true(result.is_ok(), str(result.errors))
	if result.is_ok():
		assert_eq(result.state.pieces.record_count(), state.pieces.record_count())
		assert_eq(result.state.grid.get_furniture_at(SOFA_ORIGIN, 0).id, big_id)


# --- Partidas de la versión 3 -------------------------------------------------------------------

## Lo que habría guardado la versión 3 de este estado: sin muebles, sin paleta de piezas y con los
## recuentos de piezas de 6 cifras (suelo, pared y puerta, nueva y usada).
func _as_version_3(state: GameState) -> Dictionary:
	var data: Dictionary = SaveGame.serialize(state)
	data["version"] = 3
	data.erase("piece_palette")
	var grid_data: Dictionary = data["grid"]
	grid_data.erase("next_furniture_id")
	for level_data: Variant in (grid_data["levels"] as Dictionary).values():
		(level_data as Dictionary).erase("furniture")
	var records: Array = []
	for row: Variant in (data["pieces"] as Dictionary)["records"]:
		if int((row as Array)[3]) != 3:
			records.append(row)
	(data["pieces"] as Dictionary)["records"] = records
	var old_slots: int = PieceKinds.BASE_COUNT * BuildItem.CONDITION_COUNT
	((data["inventory"] as Dictionary)["stock"] as Array).resize(old_slots)
	for pile: Variant in (data["piles"] as Dictionary)["cells"]:
		((pile as Dictionary)["counts"] as Array).resize(old_slots)
	for member: Variant in (data["staff"] as Dictionary)["members"]:
		var carrying: Array = (member as Dictionary)["carrying"]
		if not carrying.is_empty():
			carrying.resize(old_slots)
	return data


func test_v3_save_migrates_without_furniture_and_warns() -> void:
	var state := HotelFixture.build(2, 1, false, _rules())
	state.inventory.add(BuildItem.Kind.DOOR, BuildItem.Condition.USED, 2)
	var guest: Guest = state.guests.arrive(0)
	assert_true(HotelFixture.run_until(state,
			func() -> bool: return guest.state == Guest.State.STAYING, 60.0) >= 0.0, "el huésped se aloja")
	var deposit: int = guest.deposit_paid
	assert_true(deposit > 0, "pagó el anticipo")
	var data: Dictionary = _as_version_3(state)
	var result: SaveGame.LoadResult = _restore(data)
	assert_true(result.is_ok(), str(result.errors))
	if not result.is_ok():
		return
	assert_true(result.warnings.size() >= 1 and result.warnings[0] == SaveGame.FURNITURE_MIGRATION_WARNING,
			"el primer aviso explica que faltan muebles: %s" % str(result.warnings))
	var loaded: GameState = result.state
	assert_true(loaded.grid.get_furniture_list(0).is_empty(), "sin muebles")
	assert_eq(loaded.grid.next_furniture_id, 1)
	assert_eq(loaded.inventory.count(BuildItem.Kind.DOOR, BuildItem.Condition.USED), 2, "el inventario antiguo se lee")
	var saved: Dictionary = SaveGame.serialize(loaded)
	assert_eq((saved["staff"] as Dictionary)["last_hour_index"], (data["staff"] as Dictionary)["last_hour_index"],
			"la migración no toca la hora devengada")
	assert_eq(saved["piece_palette"], loaded.piece_kinds.palette())
	for i in range(2):
		assert_false(loaded.rooms.get_status(HotelFixture.bedroom(loaded, i)).is_operational(),
				"el dormitorio %d no tiene cama" % i)
	var twin: Guest = loaded.guests.get_guest(guest.id)
	assert_eq(twin.state, Guest.State.STAYING, "se carga tal cual")
	var refunded: int = -loaded.ledger.get_day_total(loaded.clock.get_day(), Ledger.Category.DEPOSIT_REFUND)
	loaded.tick(0.1)
	assert_true(twin.state != Guest.State.STAYING, "al primer tick pierde la habitación")
	assert_eq(twin.room_id, 0)
	var refunded_after: int = -loaded.ledger.get_day_total(loaded.clock.get_day(), Ledger.Category.DEPOSIT_REFUND)
	assert_eq(absi(refunded_after - refunded), deposit, "y se le devuelve el anticipo")


func test_v3_save_without_typed_rooms_does_not_warn() -> void:
	var state := GameState.new(Vector2i(12, 12), null, _rules())
	state.build.build_room(Rect2i(Vector2i(2, 2), Vector2i(3, 3)), 0)
	var result: SaveGame.LoadResult = _restore(_as_version_3(state))
	assert_true(result.is_ok(), str(result.errors))
	assert_false(result.warnings.has(SaveGame.FURNITURE_MIGRATION_WARNING), "nada necesita muebles")


func test_migrate_adds_the_furniture_fields_and_leaves_staff_alone() -> void:
	var data: Dictionary = _as_version_3(HotelFixture.build(1, 1, false, _rules()))
	var migrated: Dictionary = SaveGame.migrate(data, 3)
	assert_eq(migrated["piece_palette"], ["floor", "wall", "door"])
	assert_eq((migrated["grid"] as Dictionary)["next_furniture_id"], 1)
	for level_data: Variant in ((migrated["grid"] as Dictionary)["levels"] as Dictionary).values():
		assert_eq((level_data as Dictionary)["furniture"], [])
	assert_eq(migrated["staff"], data["staff"], "el personal intacto")
	assert_false(data.has("piece_palette"), "no cambia los datos del llamador")
