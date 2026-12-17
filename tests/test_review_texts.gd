extends TestCase
## Pruebas de los textos de las notas, la reputación y los baños (ReviewTexts, y lo que añaden
## GuestTexts y RoomTexts), del botón de reputación y del panel de opiniones.


func _item(motive: GuestReview.Motive, points: int, label: String = "") -> GuestReview.Item:
	var item := GuestReview.Item.new()
	item.motive = motive
	item.points = points
	item.label = label
	return item


func _result(score: int, items: Array[GuestReview.Item] = []) -> GuestReview.Result:
	var result := GuestReview.Result.new()
	result.score = score
	result.items = items
	return result


func test_reputation_text_uses_a_decimal_comma() -> void:
	assert_eq(ReviewTexts.reputation_text(7.44, false), "Reputación 7,4")
	assert_eq(ReviewTexts.reputation_text(5.0, true), "Reputación 5,0 (inicial)")
	assert_eq(ReviewTexts.reputation_text(10.0, false), "Reputación 10,0")
	assert_eq(ReviewTexts.score_text(7), "7")


func test_each_motive_has_its_text() -> void:
	var M := GuestReview.Motive
	assert_eq(ReviewTexts.motive_text(_item(M.COMFORT, 2, "Lujosa")), "Habitación Lujosa +2")
	assert_eq(ReviewTexts.motive_text(_item(M.PRIVATE_BATH, 1)), "Baño propio +1")
	assert_eq(ReviewTexts.motive_text(_item(M.WAIT_MEDIUM, -1)), "Esperó para tener habitación −1")
	assert_eq(ReviewTexts.motive_text(_item(M.WAIT_LONG, -2)), "Esperó mucho para tener habitación −2")
	assert_eq(ReviewTexts.motive_text(_item(M.BATH_QUEUE, -1)), "Tuvo que esperar al baño −1")
	assert_eq(ReviewTexts.motive_text(_item(M.BATH_FAR, -1)), "Baño lejos −1")
	assert_eq(ReviewTexts.motive_text(_item(M.BATH_DESPERATE, -3)), "No pudo ir al baño −3")
	assert_eq(ReviewTexts.motive_text(_item(M.ROOM_LOST, -4)), "Perdió la habitación −4")
	assert_eq(ReviewTexts.motive_text(_item(M.LEFT_NO_ROOM, 0)), "Se fue sin habitación")
	assert_eq(ReviewTexts.motive_text(_item(M.LEFT_NO_BATH, -3)), "Se fue antes por no tener baño")


func test_preview_and_final_review() -> void:
	assert_eq(ReviewTexts.preview_text(_result(7), false), "Nota prevista: 7")
	var items: Array[GuestReview.Item] = [_item(GuestReview.Motive.WAIT_MEDIUM, -1)]
	assert_eq(ReviewTexts.preview_text(_result(6, items), false), "Nota prevista: 6 (Esperó para tener habitación −1)")
	var two: Array[GuestReview.Item] = [_item(GuestReview.Motive.BATH_FAR, -1), _item(GuestReview.Motive.LEFT_NO_BATH, -3)]
	assert_eq(ReviewTexts.preview_text(_result(3, two), true), "Nota: 3 (Baño lejos −1, Se fue antes por no tener baño)")


func test_review_and_summary_lines() -> void:
	var entry := Reputation.Entry.new()
	entry.guest_id = 12
	var items: Array[GuestReview.Item] = [_item(GuestReview.Motive.COMFORT, 2, "Lujosa"), _item(GuestReview.Motive.PRIVATE_BATH, 1)]
	entry.result = _result(10, items)
	assert_eq(ReviewTexts.review_line(entry), "Huésped 12 · 10 · Habitación Lujosa +2, Baño propio +1")
	entry.result = _result(7)
	assert_eq(ReviewTexts.review_line(entry), "Huésped 12 · 7")
	assert_eq(ReviewTexts.summary_line({"motive": GuestReview.Motive.BATH_FAR, "label": "", "count": 5, "points": -5}),
			"Baño lejos ×5 (−5)")
	assert_eq(ReviewTexts.summary_line({"motive": GuestReview.Motive.COMFORT, "label": "Cómoda", "count": 2, "points": 2}),
			"Habitación Cómoda ×2 (+2)")
	assert_eq(ReviewTexts.summary_line({"motive": GuestReview.Motive.LEFT_NO_ROOM, "label": "", "count": 1, "points": -6}),
			"Se fue sin habitación ×1 (−6)")


func test_arrivals_text() -> void:
	assert_eq(ReviewTexts.arrivals_text(0.6), "Llegan huéspedes más a menudo")
	assert_eq(ReviewTexts.arrivals_text(1.0), "Llegan huéspedes como siempre")
	assert_eq(ReviewTexts.arrivals_text(3.0), "Llegan menos huéspedes")


func test_bath_phase_text() -> void:
	var guest := Guest.new(1, 1, 0)
	assert_eq(ReviewTexts.bath_phase_text(guest), "")
	guest.bath_phase = Guest.BathPhase.GOING
	assert_eq(ReviewTexts.bath_phase_text(guest), "Va al baño")
	guest.bath_phase = Guest.BathPhase.TOILET
	assert_eq(ReviewTexts.bath_phase_text(guest), "En el baño")
	guest.bath_phase = Guest.BathPhase.SINK
	assert_eq(ReviewTexts.bath_phase_text(guest), "Lavándose las manos")
	guest.bath_phase = Guest.BathPhase.WAITING
	assert_eq(ReviewTexts.bath_phase_text(guest), "", "la espera la explica el motivo")


func test_guest_texts_explain_bath_waits() -> void:
	var guest := Guest.new(1, 1, 0)
	guest.state = Guest.State.STAYING
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.NO_BATHROOM),
			"Tiene ganas de ir al baño: no hay ningún baño al que llegar")
	assert_eq(GuestTexts.wait_reason_text(guest, GuestRegistry.WaitReason.BATHROOMS_BUSY),
			"Tiene ganas de ir al baño: los baños están ocupados")
	assert_eq(GuestTexts.bath_warning(0, 0), "")
	assert_eq(GuestTexts.bath_warning(1, 0), "Faltan baños: 1 huésped sin poder ir")
	assert_eq(GuestTexts.bath_warning(2, 3), "Faltan baños: 2 huéspedes sin poder ir\nBaños ocupados: 3 esperando")
	assert_eq(GuestTexts.bath_warning(0, 1), "Baños ocupados: 1 esperando")
	assert_eq(GuestTexts.bath_warning(0, 0, true), "Sin baños: los huéspedes alojados necesitarán uno")
	assert_eq(GuestTexts.bath_warning(2, 0, true), "Faltan baños: 2 huéspedes sin poder ir", "si ya hay quien espera, basta ese aviso")
	guest.bath_phase = Guest.BathPhase.TOILET
	var text: String = GuestTexts.describe(guest, GuestRegistry.WaitReason.NONE, _result(8))
	assert_true(text.contains("En el baño"), text)
	assert_true(text.contains("Nota prevista: 8"), text)
	guest.review = _result(3)
	guest.state = Guest.State.LEAVING
	assert_true(GuestTexts.describe(guest, GuestRegistry.WaitReason.NONE, guest.review).contains("Nota: 3"))


func test_the_status_label_warns_of_a_hotel_without_baths() -> void:
	var state := HotelFixture.build(1, 1, false, null, null, GuestRules.load_file(GuestRules.DEFAULT_PATH, false))
	var label := HotelStatusLabel.new()
	label.setup(state, 0)
	assert_true(label.text.contains("Sin baños"), label.text)
	HotelFixture.add_public_bath(state)
	label._process(0.0)
	assert_false(label.text.contains("Sin baños"), label.text)
	label.free()
	var without_needs := HotelFixture.build(1)
	var quiet := HotelStatusLabel.new()
	quiet.setup(without_needs, 0)
	assert_false(quiet.text.contains("baño"), "sin necesidades no avisa: " + quiet.text)
	quiet.free()


func test_room_texts_for_baths() -> void:
	assert_eq(RoomTexts.private_bath_line(true, 15), "Baño propio: sí (+15 €)")
	assert_eq(RoomTexts.private_bath_line(true, 0), "Baño propio: sí")
	assert_eq(RoomTexts.private_bath_line(false, 15), "Baño propio: no")
	assert_eq(RoomTexts.bath_kind_line(BathroomFinder.Kind.PRIVATE), "Privado del dormitorio")
	assert_eq(RoomTexts.bath_kind_line(BathroomFinder.Kind.PUBLIC), "Compartido")
	assert_eq(RoomTexts.bath_kind_line(BathroomFinder.Kind.BETWEEN_BEDROOMS), "Entre dormitorios")
	assert_eq(RoomTexts.bath_kind_line(BathroomFinder.Kind.NONE), "")
	assert_eq(RoomTexts.bath_use_line(0), "Libre")
	assert_eq(RoomTexts.bath_use_line(4), "En uso por el huésped 4")


func test_reputation_button_and_panel() -> void:
	var reputation := Reputation.new(GuestRules.new(), GameClock.new())
	var button := ReputationButton.new()
	button.setup(reputation)
	assert_eq(button.text, "Reputación 5,0  [O]", "sin «(inicial)»: cabe mejor junto al saldo")
	assert_true(button.tooltip_text.contains("inicial"), "lo dice la ayuda: " + button.tooltip_text)
	var panel := ReputationPanel.new()
	panel.setup(reputation)
	assert_false(panel.visible)
	panel.toggle()
	assert_true(panel.visible)
	assert_true(panel.get_plain_text().contains("Todavía no hay opiniones"), panel.get_plain_text())
	var far: Array[GuestReview.Item] = [_item(GuestReview.Motive.BATH_FAR, -1)]
	reputation.add(3, _result(6, far))
	reputation.add(4, _result(9))
	reputation.add(5, _result(1, [_item(GuestReview.Motive.LEFT_NO_ROOM, 0)] as Array[GuestReview.Item]))
	assert_eq(button.text, ReviewTexts.reputation_text(reputation.get_value(), false) + "  [O]", "se refresca con la señal")
	assert_false(button.text.contains("inicial"))
	assert_false(button.tooltip_text.contains("inicial"), "con notas ya no es la inicial")
	var text: String = panel.get_plain_text()
	assert_true(text.contains("Lo que más pesa:"), text)
	assert_true(text.contains("Se fue sin habitación ×1 (−6)"), text)
	assert_true(text.contains("Huésped 4 · 9"), text)
	assert_true(text.contains("3 notas de las últimas 20 · 3 en total"), text)
	var single := Reputation.new(GuestRules.new(), GameClock.new())
	single.add(1, _result(8))
	var one_panel := ReputationPanel.new()
	one_panel.setup(single)
	one_panel.set_open(true)
	assert_true(one_panel.get_plain_text().contains("1 nota de las últimas 20 · 1 en total"), one_panel.get_plain_text())
	one_panel.free()
	assert_true(text.contains("Llegan huéspedes como siempre"), text)
	panel.toggle()
	assert_false(panel.visible)
	button.free()
	panel.free()
