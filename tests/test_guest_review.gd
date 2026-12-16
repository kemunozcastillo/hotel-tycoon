extends TestCase
## Pruebas de GuestReview: la nota de 0 a 10 que deja un huésped y sus motivos.


func _guest() -> Guest:
	return Guest.new(1, 1, 0)


func _context(comfort_index: int = -1, comfort_name: String = "", private_bath: bool = false) -> GuestReview.Context:
	var context := GuestReview.Context.new()
	context.comfort_index = comfort_index
	context.comfort_name = comfort_name
	context.private_bath = private_bath
	return context


## Los motivos como pares [motivo, puntos] para compararlos de una vez.
func _pairs(result: GuestReview.Result) -> Array:
	var pairs: Array = []
	for item: GuestReview.Item in result.items:
		pairs.append([item.motive, item.points])
	return pairs


func test_a_plain_stay_scores_the_base() -> void:
	var result: GuestReview.Result = GuestReview.evaluate(_guest(), _context(), GuestRules.new())
	assert_eq(result.score, 7)
	assert_eq(result.items.size(), 0)


func test_comfort_and_private_bath_add_points() -> void:
	var rules := GuestRules.new()
	var luxury: GuestReview.Result = GuestReview.evaluate(_guest(), _context(1, "Lujosa", true), rules)
	assert_eq(luxury.score, 10)
	assert_eq(_pairs(luxury), [[GuestReview.Motive.COMFORT, 2], [GuestReview.Motive.PRIVATE_BATH, 1]])
	assert_eq(luxury.items[0].label, "Lujosa")
	var comfy: GuestReview.Result = GuestReview.evaluate(_guest(), _context(0, "Cómoda", false), rules)
	assert_eq(comfy.score, 8)


func test_waiting_costs_points() -> void:
	var rules := GuestRules.new()
	var guest := _guest()
	guest.wait_total_minutes = 15.0
	assert_eq(GuestReview.evaluate(guest, _context(), rules).score, 7, "15 min justos no restan")
	guest.wait_total_minutes = 15.1
	var medium: GuestReview.Result = GuestReview.evaluate(guest, _context(), rules)
	assert_eq(medium.score, 6)
	assert_eq(_pairs(medium), [[GuestReview.Motive.WAIT_MEDIUM, -1]])
	guest.wait_total_minutes = 30.1
	var long: GuestReview.Result = GuestReview.evaluate(guest, _context(), rules)
	assert_eq(long.score, 5)
	assert_eq(_pairs(long), [[GuestReview.Motive.WAIT_LONG, -2]], "sin la espera media")


func test_bath_troubles_and_lost_rooms() -> void:
	var rules := GuestRules.new()
	var guest := _guest()
	guest.noted_bath_queue = true
	guest.noted_bath_far = true
	guest.noted_bath_desperate = true
	var result: GuestReview.Result = GuestReview.evaluate(guest, _context(), rules)
	assert_eq(result.score, 2)
	assert_eq(_pairs(result), [[GuestReview.Motive.BATH_QUEUE, -1], [GuestReview.Motive.BATH_FAR, -1],
			[GuestReview.Motive.BATH_DESPERATE, -3]])
	var lost := _guest()
	lost.rooms_lost = 2
	var lost_result: GuestReview.Result = GuestReview.evaluate(lost, _context(), rules)
	assert_eq(lost_result.score, 3)
	assert_eq(_pairs(lost_result), [[GuestReview.Motive.ROOM_LOST, -4]], "un solo motivo por todas las veces")


func test_the_score_is_clamped() -> void:
	var guest := _guest()
	guest.wait_total_minutes = 90.0
	guest.noted_bath_queue = true
	guest.noted_bath_far = true
	guest.noted_bath_desperate = true
	guest.rooms_lost = 3
	assert_eq(GuestReview.evaluate(guest, _context(), GuestRules.new()).score, 0)
	var generous := GuestRules.new()
	generous.base_score = 10
	assert_eq(GuestReview.evaluate(_guest(), _context(1, "Lujosa", true), generous).score, 10)


func test_leaving_without_a_room_scores_one() -> void:
	var guest := _guest()
	guest.left_unhappy = true
	guest.rooms_lost = 1
	var result: GuestReview.Result = GuestReview.evaluate(guest, _context(1, "Lujosa", true), GuestRules.new())
	assert_eq(result.score, 1)
	assert_eq(_pairs(result), [[GuestReview.Motive.LEFT_NO_ROOM, 0]])


func test_leaving_early_caps_at_three() -> void:
	var rules := GuestRules.new()
	var guest := _guest()
	guest.left_unhappy = true
	guest.left_early = true
	guest.noted_bath_desperate = true
	var result: GuestReview.Result = GuestReview.evaluate(guest, _context(1, "Lujosa", false), rules)
	# 7 + 2 - 3 = 6, recortada a 3.
	assert_eq(result.score, 3)
	assert_eq(_pairs(result), [[GuestReview.Motive.COMFORT, 2], [GuestReview.Motive.BATH_DESPERATE, -3],
			[GuestReview.Motive.LEFT_NO_BATH, -3]])
	var plain := _guest()
	plain.left_unhappy = true
	plain.left_early = true
	plain.noted_bath_desperate = true
	var plain_result: GuestReview.Result = GuestReview.evaluate(plain, _context(), rules)
	assert_eq(plain_result.score, 3)
	assert_eq(_pairs(plain_result), [[GuestReview.Motive.BATH_DESPERATE, -3], [GuestReview.Motive.LEFT_NO_BATH, -1]])
	var low := _guest()
	low.left_unhappy = true
	low.left_early = true
	low.rooms_lost = 3
	var low_result: GuestReview.Result = GuestReview.evaluate(low, _context(), rules)
	assert_eq(low_result.score, 1, "por debajo del tope no cambia")
	assert_eq(_pairs(low_result), [[GuestReview.Motive.ROOM_LOST, -6], [GuestReview.Motive.LEFT_NO_BATH, 0]])


func test_motive_ids_round_trip() -> void:
	for i in range(GuestReview.MOTIVE_IDS.size()):
		assert_eq(GuestReview.motive_from_id(GuestReview.MOTIVE_IDS[i]), i)
	assert_eq(GuestReview.MOTIVE_IDS.size(), GuestReview.Motive.size())
	assert_eq(GuestReview.motive_from_id(&"x"), -1)
