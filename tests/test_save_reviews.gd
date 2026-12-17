extends TestCase
## Pruebas del guardado (versión 5) de las necesidades de los huéspedes, sus notas y la reputación:
## ida y vuelta exacta, continuidad a mitad de una visita al baño, migración desde la versión 4 y
## archivos rotos.

## Un baño público junto al dormitorio 0 (puerta al oeste de (3,6)).
const NEAR_BATH_RECT: Rect2i = Rect2i(Vector2i(3, 6), Vector2i(3, 2))


func _money() -> EconomyRules:
	var rules := EconomyRules.new()
	rules.start_money = 100000
	return rules


## Hotel con 3 dormitorios (el 0 con baño propio), un baño público, llegadas automáticas y las reglas
## reales de huéspedes, jugado hasta que alguien está en plena visita al baño y ya hay notas. Las
## estancias y las ganas se acortan para llegar antes.
func _needs_hotel(seed_value: int = 4) -> GameState:
	var state := HotelFixture.build(3, seed_value, true, _money(), null, GuestRules.load_file(GuestRules.DEFAULT_PATH, false))
	state.guests.needs.set_seed(seed_value)
	assert_true(HotelFixture.add_private_bath(state, 0) != null)
	assert_true(HotelFixture.add_public_bath(state, NEAR_BATH_RECT) != null)
	for step in range(30000):
		state.tick(0.1)
		for guest: Guest in state.guests.get_guests():
			if guest.state == Guest.State.STAYING:
				guest.timer_minutes = minf(guest.timer_minutes, 40.0)
				guest.urge_minutes_left = minf(guest.urge_minutes_left, 8.0)
		if state.reputation.total_reviews >= 2 and _someone_in_the_bath(state):
			return state
	assert_true(false, "el escenario no llegó a tener a alguien en el baño con notas")
	return state


func _someone_in_the_bath(state: GameState) -> bool:
	for guest: Guest in state.guests.get_guests():
		if guest.bath_phase == Guest.BathPhase.GOING or guest.bath_phase == Guest.BathPhase.TOILET \
				or guest.bath_phase == Guest.BathPhase.SINK:
			return true
	return false


func _text(state: GameState) -> String:
	return SaveGame.to_text(SaveGame.serialize(state))


func _data(state: GameState) -> Dictionary:
	return SaveGame.parse_text(_text(state), [] as Array[String])


func _restore(data: Dictionary, rules: GuestRules) -> SaveGame.LoadResult:
	return SaveGame.restore(data, _money(), null, null, null, rules)


func _reload(state: GameState) -> GameState:
	var result: SaveGame.LoadResult = _restore(_data(state), state.guest_rules)
	assert_eq(result.errors, [] as Array[String], "se restaura sin errores")
	return result.state


func _first_line_diff(a: String, b: String) -> String:
	var lines_a: PackedStringArray = a.split("\n")
	var lines_b: PackedStringArray = b.split("\n")
	for i in range(mini(lines_a.size(), lines_b.size())):
		if lines_a[i] != lines_b[i]:
			return "línea %d: '%s' != '%s'" % [i, lines_a[i].strip_edges(), lines_b[i].strip_edges()]
	return "longitudes distintas"


func _guest_rows(data: Dictionary) -> Array:
	return (data["guests"] as Dictionary)["guests"] as Array


func test_a_game_with_needs_and_reviews_round_trips() -> void:
	var state := _needs_hotel()
	var first: String = _text(state)
	assert_eq(SaveGame.serialize(state)["version"], SaveGame.VERSION)
	var loaded: GameState = _reload(state)
	assert_true(loaded != null)
	assert_true(_text(loaded) == first, _first_line_diff(first, _text(loaded)))
	assert_eq(loaded.reputation.total_reviews, state.reputation.total_reviews)
	assert_near(loaded.reputation.get_value(), state.reputation.get_value())
	for guest: Guest in state.guests.get_guests():
		if guest.bath_room_id != 0:
			assert_eq(loaded.guests.needs.bath_user(guest.bath_room_id), guest.id, "la reserva del baño se rehace")


func test_a_game_saved_mid_bath_trip_continues_identically() -> void:
	var state := _needs_hotel(6)
	var loaded: GameState = _reload(state)
	for step in range(80):
		state.tick(2.5)
		loaded.tick(2.5)
		if step % 10 == 9:
			assert_true(_text(loaded) == _text(state), "paso %d: %s" % [step, _first_line_diff(_text(state), _text(loaded))])
	assert_eq(loaded.ledger.balance, state.ledger.balance)


func test_a_version_4_game_loads_with_initial_reputation() -> void:
	var state := HotelFixture.build(2, 3, false, _money())
	var guest: Guest = state.guests.arrive(0)
	HotelFixture.run_until(state, func() -> bool: return guest.state == Guest.State.STAYING, 300.0)
	var data: Dictionary = _data(state)
	data["version"] = 4
	data.erase("reputation")
	(data["guests"] as Dictionary).erase("needs")
	for row: Dictionary in _guest_rows(data):
		for key: String in ["urge_minutes_left", "urge_minutes", "bath_phase", "bath_room_id", "bath_timer",
				"bath_trip_minutes", "wait_total_minutes", "first_room_assigned", "rooms_lost",
				"noted_bath_queue", "noted_bath_far", "noted_bath_desperate", "left_early", "review"]:
			row.erase(key)
	var result: SaveGame.LoadResult = _restore(data, GuestRules.load_default())
	assert_eq(result.errors, [] as Array[String])
	var loaded: GameState = result.state
	assert_true(loaded.reputation.is_initial())
	var copy: Guest = loaded.guests.get_guest(guest.id)
	assert_eq(copy.urge_minutes_left, 120.0, "tendrá ganas a las 2 h")
	assert_eq(copy.urge_minutes, -1.0)
	assert_eq(copy.bath_phase, Guest.BathPhase.NONE)
	assert_true(copy.first_room_assigned, "ya tenía dormitorio")
	HotelFixture.run(loaded, 130.0)
	assert_true(copy.urge_minutes >= 0.0 or copy.bath_phase != Guest.BathPhase.NONE \
			or copy.state != Guest.State.STAYING, "sigue funcionando: le entran ganas")


func test_broken_needs_and_reviews_are_rejected() -> void:
	var state := _needs_hotel(8)
	var base: Dictionary = _data(state)
	var traveller: int = -1
	var rows: Array = _guest_rows(base)
	for i in range(rows.size()):
		if int((rows[i] as Dictionary)["bath_phase"]) >= Guest.BathPhase.GOING:
			traveller = i
	assert_true(traveller >= 0, "hay alguien de visita en el baño")

	for kind: String in ["fase fuera de rango", "baño que no existe", "fase de baño sin estar alojado",
			"nota fuera de rango", "motivo desconocido", "dos huéspedes con el mismo baño", "falta la reputación"]:
		var broken: Dictionary = base.duplicate(true)
		_break(broken, kind, traveller)
		var result: SaveGame.LoadResult = _restore(broken, state.guest_rules)
		assert_false(result.is_ok(), "se rechaza: %s" % kind)
		assert_false(result.errors.is_empty(), "con errores: %s" % kind)
		if kind == "dos huéspedes con el mismo baño":
			assert_true(" ".join(result.errors).contains("ya es de otro huésped"), str(result.errors))


## Estropea la partida guardada de la forma indicada (`traveller` es la fila de un huésped que está
## de visita en el baño).
func _break(data: Dictionary, kind: String, traveller: int) -> void:
	var rows: Array = _guest_rows(data)
	var row: Dictionary = rows[traveller]
	match kind:
		"fase fuera de rango":
			row["bath_phase"] = 99
		"baño que no existe":
			row["bath_room_id"] = 9999
		"fase de baño sin estar alojado":
			row["state"] = Guest.State.LEAVING
		"nota fuera de rango":
			((data["reputation"] as Dictionary)["notes"] as Array)[0]["score"] = 12
		"motivo desconocido":
			((data["reputation"] as Dictionary)["notes"] as Array)[0]["motives"] = [["inventado", -1, ""]]
		"dos huéspedes con el mismo baño":
			for other: Dictionary in rows:
				if other != row:
					other["state"] = Guest.State.STAYING
					other["bath_phase"] = Guest.BathPhase.TOILET
					other["bath_room_id"] = row["bath_room_id"]
					return
			assert_true(false, "hace falta otro huésped")
		"falta la reputación":
			data.erase("reputation")
