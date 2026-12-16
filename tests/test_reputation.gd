extends TestCase
## Pruebas de Reputation: la media de las últimas notas, su efecto en las llegadas, el resumen de
## motivos y el guardado.


func _result(score: int, motives: Array = []) -> GuestReview.Result:
	var result := GuestReview.Result.new()
	result.score = score
	for pair: Array in motives:
		var item := GuestReview.Item.new()
		item.motive = pair[0]
		item.points = pair[1]
		item.label = pair[2] if pair.size() > 2 else ""
		result.items.append(item)
	return result


func _reputation(rules: GuestRules = null) -> Reputation:
	return Reputation.new(rules if rules != null else GuestRules.new(), GameClock.new())


func test_a_new_hotel_starts_at_the_initial_value() -> void:
	var reputation := _reputation()
	assert_near(reputation.get_value(), 5.0)
	assert_true(reputation.is_initial())
	assert_near(reputation.arrival_factor(), 1.0)
	assert_eq(reputation.total_reviews, 0)
	assert_eq(reputation.get_entries().size(), 0)


func test_empty_slots_count_as_initial() -> void:
	var reputation := _reputation()
	reputation.add(1, _result(1))
	assert_near(reputation.get_value(), (19.0 * 5.0 + 1.0) / 20.0)
	assert_false(reputation.is_initial())
	for i in range(20):
		reputation.add(10 + i, _result(9))
	assert_near(reputation.get_value(), 9.0, "la primera ya salió de la ventana")
	assert_eq(reputation.total_reviews, 21)
	assert_eq(reputation.get_entries().size(), 20)
	assert_eq(reputation.get_entries()[0].guest_id, 29, "la más reciente primero")


func test_the_signal_fires_on_each_review() -> void:
	var reputation := _reputation()
	var fired: Array[int] = [0]
	reputation.reputation_changed.connect(func() -> void: fired[0] += 1)
	reputation.add(1, _result(7))
	reputation.add(2, _result(3))
	assert_eq(fired[0], 2)


func test_arrival_factor_follows_the_value_and_can_be_off() -> void:
	var reputation := _reputation()
	for i in range(20):
		reputation.add(i + 1, _result(10))
	assert_near(reputation.arrival_factor(), 0.6)
	var rules := GuestRules.new()
	rules.reputation_affects_arrivals = false
	var off := _reputation(rules)
	for i in range(20):
		off.add(i + 1, _result(0))
	assert_near(off.arrival_factor(), 1.0)


func test_motive_summary_puts_the_worst_first() -> void:
	var reputation := _reputation()
	for i in range(3):
		reputation.add(i + 1, _result(6, [[GuestReview.Motive.BATH_FAR, -1]]))
	reputation.add(4, _result(1, [[GuestReview.Motive.LEFT_NO_ROOM, 0]]))
	reputation.add(5, _result(9, [[GuestReview.Motive.COMFORT, 2, "Lujosa"]]))
	reputation.add(6, _result(8, [[GuestReview.Motive.COMFORT, 1, "Cómoda"]]))
	var summary: Array[Dictionary] = reputation.motive_summary()
	assert_eq(summary.size(), 4)
	assert_eq(summary[0]["motive"], GuestReview.Motive.LEFT_NO_ROOM)
	assert_eq(summary[0]["points"], -6, "base 7 a nota 1")
	assert_eq(summary[0]["count"], 1)
	assert_eq(summary[1]["motive"], GuestReview.Motive.BATH_FAR)
	assert_eq(summary[1]["count"], 3)
	assert_eq(summary[1]["points"], -3)
	assert_eq(summary[2]["label"], "Cómoda", "los de confort, en filas separadas por nivel")
	assert_eq(summary[3]["label"], "Lujosa")


func test_round_trip() -> void:
	var reputation := _reputation()
	reputation.add(3, _result(4, [[GuestReview.Motive.WAIT_LONG, -2], [GuestReview.Motive.BATH_FAR, -1]]))
	reputation.add(8, _result(10, [[GuestReview.Motive.COMFORT, 2, "Lujosa"], [GuestReview.Motive.PRIVATE_BATH, 1]]))
	var data: Dictionary = JSON.parse_string(JSON.stringify(reputation.serialize()))
	var copy := _reputation()
	var reader := SaveReader.new()
	copy.restore(data, reader)
	assert_true(reader.is_ok(), str(reader.errors))
	assert_eq(JSON.stringify(copy.serialize()), JSON.stringify(reputation.serialize()))
	assert_near(copy.get_value(), reputation.get_value())
	assert_eq(copy.total_reviews, 2)
	assert_eq(copy.get_entries()[1].result.items[0].label, "")
	assert_eq(copy.get_entries()[0].result.items[0].label, "Lujosa")

	var bad_score: Dictionary = data.duplicate(true)
	bad_score["notes"][0]["score"] = 11
	var reader2 := SaveReader.new()
	_reputation().restore(bad_score, reader2)
	assert_false(reader2.is_ok(), "nota fuera de 0..10")
	var bad_motive: Dictionary = data.duplicate(true)
	bad_motive["notes"][0]["motives"][0][0] = "inventado"
	var reader3 := SaveReader.new()
	_reputation().restore(bad_motive, reader3)
	assert_false(reader3.is_ok(), "motivo desconocido")
