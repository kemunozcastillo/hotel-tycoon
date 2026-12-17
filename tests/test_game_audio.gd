extends TestCase
## Pruebas de GameAudio: qué efecto pide cada señal de la partida (a un sumidero que los anota; el
## límite por fotograma es cosa de SoundLimiter, no de aquí).


## Anota lo que se pide: [[id, pitch], ...].
class Sink extends RefCounted:
	var calls: Array = []

	func play(id: StringName, pitch: float = 1.0) -> void:
		calls.append([id, pitch])

	func ids() -> Array[StringName]:
		var result: Array[StringName] = []
		for call: Array in calls:
			result.append(call[0])
		return result

	func count(id: StringName) -> int:
		return ids().count(id)


func _audio(state: GameState, sink: Sink) -> GameAudio:
	var audio := GameAudio.new()
	audio.setup(state, 0, sink.play)
	return audio


func test_floor_place_and_remove() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	state.build.place_floor(Vector2i(2, 2), 0)
	assert_eq(sink.ids(), [SoundStyle.PLACE_FLOOR] as Array[StringName])
	state.build.remove_floor(Vector2i(2, 2), 0)
	assert_eq(sink.ids(), [SoundStyle.PLACE_FLOOR, SoundStyle.REMOVE] as Array[StringName])
	audio.free()


func test_wall_door_and_clear() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	var edge: Edge = Edge.from_side(Vector2i(3, 3), Edge.Side.NORTH)
	state.build.place_wall(edge, 0)
	state.build.place_door(edge, 0)
	state.build.clear_edge(edge, 0)
	assert_eq(sink.ids(), [SoundStyle.PLACE_WALL, SoundStyle.PLACE_DOOR, SoundStyle.REMOVE] as Array[StringName])
	audio.free()


func test_furniture_place_and_remove() -> void:
	var state := GameState.new()
	state.build.fill_rect_floor(Rect2i(0, 0, 4, 4), 0)
	var sink := Sink.new()
	var audio := _audio(state, sink)
	assert_true(state.build.place_furniture(&"plant", Vector2i(1, 1), 0, 0))
	assert_eq(sink.ids(), [SoundStyle.PLACE_FURNITURE] as Array[StringName])
	var item: PlacedFurniture = state.grid.get_furniture_at(Vector2i(1, 1), 0)
	state.build.remove_furniture(item.id)
	assert_eq(sink.ids(), [SoundStyle.PLACE_FURNITURE, SoundStyle.REMOVE] as Array[StringName])
	audio.free()


func test_big_rectangle_requests_per_cell() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	state.build.fill_rect_floor(Rect2i(0, 0, 5, 5), 0)
	assert_eq(sink.count(SoundStyle.PLACE_FLOOR), 25)
	audio.free()


func test_funds_insufficient_is_error() -> void:
	var state := GameState.new(GameState.DEFAULT_MAP_SIZE, null, EconomyRules.load_default())
	state.ledger.record(Ledger.Category.UPKEEP, -state.ledger.balance, "sin dinero")
	var sink := Sink.new()
	var audio := _audio(state, sink)
	assert_false(state.build.place_floor(Vector2i(1, 1), 0))
	assert_eq(sink.ids(), [SoundStyle.ERROR] as Array[StringName])
	audio.free()


func test_money_categories() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	state.ledger.record(Ledger.Category.STAY_DEPOSIT, 50, "anticipo")
	state.ledger.record(Ledger.Category.STAY_FINAL, 50, "liquidación")
	state.ledger.record(Ledger.Category.SALE, 10, "venta")
	state.ledger.record(Ledger.Category.WAGES, -30, "sueldos")
	state.ledger.record(Ledger.Category.UPKEEP, -5, "mantenimiento")
	state.ledger.record(Ledger.Category.DEPOSIT_REFUND, -25, "devolución")
	assert_eq(sink.ids(), [SoundStyle.CASH, SoundStyle.CASH, SoundStyle.COINS] as Array[StringName])
	audio.free()


func test_guest_events() -> void:
	var state := HotelFixture.build(1)
	var sink := Sink.new()
	var audio := _audio(state, sink)
	var guest: Guest = state.guests.arrive(0)
	assert_eq(sink.count(SoundStyle.GUEST_ARRIVED), 1)
	var at_desk: Callable = func() -> bool: return guest.state == Guest.State.CHECKING_IN
	HotelFixture.run_until(state, at_desk)
	assert_eq(sink.count(SoundStyle.DESK_BELL), 1, "el timbre suena al llegar al mostrador")
	var checked_in: Callable = func() -> bool: return guest.state >= Guest.State.WAITING_ROOM
	HotelFixture.run_until(state, checked_in)
	assert_eq(sink.count(SoundStyle.DESK_BELL), 1, "y no otra vez al darle el dormitorio")
	state.guests.guest_checked_in.emit(guest) # como al recuperar un dormitorio tras perderlo
	assert_eq(sink.count(SoundStyle.DESK_BELL), 1, "reasignar habitación no toca el timbre")
	state.guests.guest_left.emit(guest)
	assert_eq(sink.count(SoundStyle.GUEST_LEFT), 1)
	audio.free()


func test_review_scores() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	for score: int in [9, 6, 3, 4, 10]:
		var guest := Guest.new(score, score, 0)
		guest.review = GuestReview.Result.new()
		guest.review.score = score
		state.guests.guest_reviewed.emit(guest)
	assert_eq(sink.ids(), [SoundStyle.GOOD_REVIEW, SoundStyle.BAD_REVIEW, SoundStyle.BAD_REVIEW,
			SoundStyle.GOOD_REVIEW] as Array[StringName])
	audio.free()


func test_speed_and_pause() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	state.clock.set_speed(GameClock.Speed.X3)
	assert_eq(sink.calls[0][0], SoundStyle.SPEED)
	assert_near(sink.calls[0][1], 1.25)
	state.clock.toggle_pause()
	assert_eq(sink.calls[1][0], SoundStyle.PAUSE)
	state.clock.toggle_pause()
	assert_eq(sink.calls[2][0], SoundStyle.SPEED, "al reanudar vuelve el tic")
	audio.free()


func test_staff_events() -> void:
	var state := GameState.new(GameState.DEFAULT_MAP_SIZE, null, EconomyRules.load_default())
	var sink := Sink.new()
	var audio := _audio(state, sink)
	assert_true(state.staff.hire(&"cleaner") != null)
	assert_eq(sink.ids(), [SoundStyle.HIRED] as Array[StringName])
	state.ledger.record(Ledger.Category.UPKEEP, -state.ledger.balance, "sin dinero")
	assert_true(state.staff.hire(&"cleaner") == null)
	assert_eq(sink.ids(), [SoundStyle.HIRED, SoundStyle.ERROR] as Array[StringName])
	state.staff.schedule_rejected.emit(1, "demasiadas horas")
	assert_eq(sink.count(SoundStyle.ERROR), 2)
	audio.free()


func test_play_event_forwards() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	audio.play_event(SoundStyle.STAR_EARNED)
	audio.play_event(SoundStyle.GOAL_COMPLETED, 1.1)
	assert_eq(sink.calls, [[SoundStyle.STAR_EARNED, 1.0], [SoundStyle.GOAL_COMPLETED, 1.1]])
	audio.free()


func test_rebuilt_game_audio_does_not_double() -> void:
	var state := GameState.new()
	var sink := Sink.new()
	var old := _audio(state, sink)
	old.free()
	var audio := _audio(state, sink)
	state.build.place_floor(Vector2i(4, 4), 0)
	assert_eq(sink.count(SoundStyle.PLACE_FLOOR), 1, "el GameAudio liberado ya no escucha")
	audio.free()


## Las señales del progreso por estrellas suenan: meta cumplida y estrella ganada.
func test_star_events() -> void:
	var state := GameState.new_hotel_game()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	state.stars.debug_complete_goals()
	state.stars.update()
	assert_eq(state.stars.get_stars(), 1)
	assert_eq(sink.count(SoundStyle.STAR_EARNED), 1)
	state.stars.goal_completed.emit(2, 0)
	assert_eq(sink.count(SoundStyle.GOAL_COMPLETED), 1)
	audio.free()


## Suena lo que cambia en la planta que se está viendo, no en las demás.
func test_follows_the_current_floor() -> void:
	var state := GameState.new_hotel_game()
	var sink := Sink.new()
	var audio := _audio(state, sink)
	state.build.place_floor(Vector2i(10, 10), 0)
	state.build.place_floor(Vector2i(10, 10), 1)
	assert_eq(sink.count(SoundStyle.PLACE_FLOOR), 1)
	audio.set_level(1)
	state.build.place_floor(Vector2i(11, 10), 0)
	state.build.place_floor(Vector2i(11, 10), 1)
	assert_eq(sink.count(SoundStyle.PLACE_FLOOR), 2)
	audio.free()
