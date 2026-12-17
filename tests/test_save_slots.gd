extends TestCase
## Pruebas de las ranuras de partida (SaveSlots) y sus textos (SaveSlotTexts): ids, resumen de cada
## archivo, cuál se continúa y textos del menú.

const TEST_DIR: String = "user://test_save_slots"


func _clear_dir() -> void:
	if DirAccess.dir_exists_absolute(TEST_DIR):
		for file_name: String in DirAccess.get_files_at(TEST_DIR):
			DirAccess.remove_absolute(TEST_DIR + "/" + file_name)
		DirAccess.remove_absolute(TEST_DIR)


func _state(minutes: float, money: int) -> GameState:
	var rules := EconomyRules.new()
	rules.start_money = money
	var state := GameState.new(Vector2i(8, 8), null, rules)
	state.clock.total_minutes = minutes
	return state


func _info(number: int, exists: bool, valid: bool, modified_time: int) -> SaveSlots.SlotInfo:
	var info := SaveSlots.SlotInfo.new()
	info.number = number
	info.id = SaveGame.AUTO_SLOT if number == 0 else SaveSlots.slot_id(number)
	info.exists = exists
	info.valid = valid
	info.modified_time = modified_time
	return info


func test_slot_ids() -> void:
	assert_eq(SaveSlots.slot_id(1), SaveGame.MANUAL_SLOT, "la ranura 1 es la de siempre")
	assert_eq(SaveSlots.slot_id(3), &"slot_3")
	var ids: Array[StringName] = SaveSlots.manual_ids()
	assert_eq(ids.size(), 5)
	assert_false(ids.has(SaveGame.AUTO_SLOT), "el autoguardado no es una ranura del jugador")
	assert_eq(SaveSlots.number_of(&"slot_5"), 5)
	assert_eq(SaveSlots.number_of(SaveGame.MANUAL_SLOT), 1)
	assert_eq(SaveSlots.number_of(SaveGame.AUTO_SLOT), 0)


func test_most_recent_picks_newest_valid() -> void:
	var infos: Array[SaveSlots.SlotInfo] = [_info(1, true, true, 100), _info(2, true, true, 300),
			_info(3, false, false, 0), _info(4, true, false, 900), _info(0, true, true, 200)]
	assert_eq(SaveSlots.most_recent(infos), &"slot_2", "la más nueva que se puede leer (la dañada no cuenta)")
	infos[4].modified_time = 400
	assert_eq(SaveSlots.most_recent(infos), SaveGame.AUTO_SLOT, "el autoguardado si es el más nuevo")


func test_most_recent_ties_prefer_player_slots() -> void:
	var infos: Array[SaveSlots.SlotInfo] = [_info(0, true, true, 500), _info(3, true, true, 500), _info(2, true, true, 500)]
	assert_eq(SaveSlots.most_recent(infos), &"slot_2", "empate: la ranura del jugador de número más bajo")


func test_nothing_to_continue() -> void:
	var none: Array[SaveSlots.SlotInfo] = []
	assert_eq(SaveSlots.most_recent(none), &"")
	assert_false(SaveSlots.has_any(none))
	var only_broken: Array[SaveSlots.SlotInfo] = [_info(1, true, false, 10), _info(2, false, false, 0)]
	assert_false(SaveSlots.has_any(only_broken), "una partida dañada no se puede continuar")


func test_list_and_describe_from_disk() -> void:
	_clear_dir()
	var empty: Array[SaveSlots.SlotInfo] = SaveSlots.list_all(TEST_DIR)
	assert_eq(empty.size(), 6, "5 ranuras y el autoguardado")
	assert_true(empty[5].is_auto(), "el autoguardado va el último")
	assert_false(SaveSlots.has_any(empty), "sin partidas no hay nada que continuar")

	assert_eq(SaveGame.save_slot(_state(2 * 1440.0 + 14 * 60.0 + 5.0, 1234), SaveSlots.slot_id(3), TEST_DIR), "")
	var info: SaveSlots.SlotInfo = SaveSlots.describe(SaveSlots.slot_id(3), TEST_DIR)
	assert_true(info.exists and info.valid)
	assert_eq(info.number, 3)
	assert_near(info.total_minutes, 2 * 1440.0 + 14 * 60.0 + 5.0)
	assert_eq(info.balance, 1234)
	assert_true(info.modified_time > 0, "lleva la fecha del archivo")
	var infos: Array[SaveSlots.SlotInfo] = SaveSlots.list_all(TEST_DIR)
	assert_eq(SaveSlots.most_recent(infos), &"slot_3", "se continúa la única partida")

	# Un archivo roto aparece como dañado y no se continúa.
	var file: FileAccess = FileAccess.open(SaveGame.slot_path(SaveGame.AUTO_SLOT, TEST_DIR), FileAccess.WRITE)
	file.store_string("{ esto no es json")
	file.close()
	var broken: SaveSlots.SlotInfo = SaveSlots.describe(SaveGame.AUTO_SLOT, TEST_DIR)
	assert_true(broken.exists)
	assert_false(broken.valid)
	file = FileAccess.open(SaveGame.slot_path(SaveSlots.slot_id(2), TEST_DIR), FileAccess.WRITE)
	file.store_string("{\"game\": \"otro-juego\"}")
	file.close()
	assert_false(SaveSlots.describe(SaveSlots.slot_id(2), TEST_DIR).valid, "una partida de otro juego no vale")
	assert_eq(SaveSlots.most_recent(SaveSlots.list_all(TEST_DIR)), &"slot_3")
	_clear_dir()


func test_slot_texts() -> void:
	var empty := _info(2, false, false, 0)
	assert_eq(SaveSlotTexts.slot_line(empty), "Ranura 2 — vacía")
	assert_eq(SaveSlotTexts.slot_line(_info(4, true, false, 0)), "Ranura 4 — archivo dañado")
	var saved := _info(0, true, true, 1765823400) # 15/12/2025 18:30 UTC
	saved.total_minutes = 2 * 1440.0 + 14 * 60.0 + 5.0
	saved.balance = -1500
	assert_eq(SaveSlotTexts.slot_line(saved), "Autoguardado — Día 3 14:05 · -1.500 € · guardada 15/12/2025 18:30")
	assert_eq(SaveSlotTexts.file_date(1765823400, 60), "15/12/2025 19:30", "con el desfase de la hora local")
	assert_eq(SaveSlotTexts.continue_text(saved), "Continuar — Autoguardado · Día 3 14:05")
	assert_eq(SaveSlotTexts.continue_text(null), "Continuar")
	assert_eq(SaveSlotTexts.continue_text(empty), "Continuar")


func test_load_warnings_text() -> void:
	assert_eq(SaveSlotTexts.load_warnings_text([] as Array[String]), "")
	assert_eq(SaveSlotTexts.load_warnings_text(["a"] as Array[String]), "a")
	assert_eq(SaveSlotTexts.load_warnings_text(["a", "b", "c"] as Array[String]), "a; b",
			"los dos primeros: el de los muebles no tapa el de las estrellas")
