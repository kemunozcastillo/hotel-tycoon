extends TestCase
## Pruebas de SoundLimiter: un efecto por fotograma, derribo grande, pausas mínimas, variación de
## tono, máximo de voces por prioridad y elección de voz.


func _limiter(seed: int = 1) -> SoundLimiter:
	return SoundLimiter.new(SoundStyle.classic(), seed)


func _ids(plays: Array[SoundLimiter.Play]) -> Array[StringName]:
	var result: Array[StringName] = []
	for play in plays:
		result.append(play.id)
	return result


func test_one_play_per_id_per_frame() -> void:
	var limiter := _limiter()
	for i in 100:
		limiter.request(SoundStyle.PLACE_FLOOR)
	var plays: Array[SoundLimiter.Play] = limiter.flush(0.0)
	assert_eq(_ids(plays), [SoundStyle.PLACE_FLOOR] as Array[StringName])
	assert_eq(limiter.flush(1.0).size(), 0, "lo pedido se vacía al reproducir")


func test_big_demolish_upgrades() -> void:
	var limiter := _limiter()
	for i in 12:
		limiter.request(SoundStyle.REMOVE)
	assert_eq(_ids(limiter.flush(0.0)), [SoundStyle.REMOVE_BIG] as Array[StringName])
	for i in 11:
		limiter.request(SoundStyle.REMOVE)
	assert_eq(_ids(limiter.flush(5.0)), [SoundStyle.REMOVE] as Array[StringName])


func test_cooldown_drops_repeats() -> void:
	var limiter := _limiter()
	limiter.request(SoundStyle.PLACE_FLOOR)
	assert_eq(limiter.flush(0.0).size(), 1)
	limiter.request(SoundStyle.PLACE_FLOOR)
	assert_eq(limiter.flush(0.05).size(), 0, "demasiado pronto")
	limiter.request(SoundStyle.PLACE_FLOOR)
	assert_eq(limiter.flush(0.11).size(), 1)


func test_drag_painting_has_rhythm() -> void:
	var limiter := _limiter()
	var played: int = 0
	for frame in 60:
		limiter.request(SoundStyle.PLACE_FLOOR)
		played += limiter.flush(frame / 60.0).size()
	assert_true(played >= 5 and played <= 10, "%d golpes en un segundo (ni ametralladora ni silencio)" % played)


func test_drag_removing_with_sale_has_rhythm() -> void:
	# Quitar arrastrando en modo Vender: cada celda pide `remove` y `coins`.
	var limiter := _limiter()
	var removes: int = 0
	var coins: int = 0
	for frame in 60:
		limiter.request(SoundStyle.REMOVE)
		limiter.request(SoundStyle.COINS)
		for play in limiter.flush(frame / 60.0):
			removes += 1 if play.id == SoundStyle.REMOVE else 0
			coins += 1 if play.id == SoundStyle.COINS else 0
	assert_true(removes <= 10 and coins <= 10, "%d golpes y %d monedas en un segundo" % [removes, coins])


func test_error_cooldown() -> void:
	var limiter := _limiter()
	var played: int = 0
	for time: float in [0.0, 0.2, 0.5]:
		limiter.request(SoundStyle.ERROR)
		played += limiter.flush(time).size()
		if time == 0.2:
			assert_eq(played, 1)
	assert_eq(played, 2)


func test_pitch_jitter_bounded_and_seeded() -> void:
	var first := _limiter(3)
	var second := _limiter(3)
	for i in 200:
		first.request(SoundStyle.CLICK)
		second.request(SoundStyle.CLICK)
		var a: SoundLimiter.Play = first.flush(i * 1.0)[0]
		var b: SoundLimiter.Play = second.flush(i * 1.0)[0]
		assert_true(a.pitch >= 0.96 - 0.000001 and a.pitch <= 1.04 + 0.000001, "pitch %f" % a.pitch)
		assert_eq(a.pitch, b.pitch, "misma semilla, mismo tono")


func test_requested_pitch_is_scaled() -> void:
	var limiter := _limiter()
	limiter.request(SoundStyle.SPEED, 1.25)
	var play: SoundLimiter.Play = limiter.flush(0.0)[0]
	assert_true(play.pitch >= 1.2 and play.pitch <= 1.3, "pitch %f" % play.pitch)


func test_play_carries_volume_and_priority() -> void:
	var style := SoundStyle.classic()
	var limiter := SoundLimiter.new(style)
	limiter.request(SoundStyle.CASH)
	var play: SoundLimiter.Play = limiter.flush(0.0)[0]
	assert_eq(play.volume_db, style.effect(SoundStyle.CASH).volume_db)
	assert_eq(play.priority, style.effect(SoundStyle.CASH).priority)


func test_max_voices_and_priority_order() -> void:
	var limiter := _limiter()
	for id: StringName in [SoundStyle.CLICK, SoundStyle.SPEED, SoundStyle.PAUSE, SoundStyle.PLACE_FLOOR,
			SoundStyle.PLACE_WALL, SoundStyle.COINS, SoundStyle.DESK_BELL, SoundStyle.CASH,
			SoundStyle.GOOD_REVIEW, SoundStyle.ERROR]:
		limiter.request(id)
	var plays: Array[SoundLimiter.Play] = limiter.flush(0.0)
	assert_eq(plays.size(), SoundLimiter.MAX_VOICES)
	assert_eq(plays[0].id, SoundStyle.ERROR)
	assert_false(_ids(plays).has(SoundStyle.CLICK), "el clic es lo primero que sobra")
	assert_false(_ids(plays).has(SoundStyle.PAUSE), "a igual prioridad, gana el que se pidió antes")
	assert_true(_ids(plays).has(SoundStyle.SPEED))
	for i in range(1, plays.size()):
		assert_true(plays[i - 1].priority >= plays[i].priority, "orden por prioridad")


func test_unknown_id_ignored() -> void:
	var limiter := _limiter()
	limiter.request(&"no_existe")
	assert_eq(limiter.flush(0.0).size(), 0)


func test_pick_voice() -> void:
	assert_eq(SoundLimiter.pick_voice([-1, 5] as Array[int], 3), 0, "la libre")
	assert_eq(SoundLimiter.pick_voice([5, 2, 2] as Array[int], 3), 1, "la de menos prioridad, la primera")
	assert_eq(SoundLimiter.pick_voice([5, 5] as Array[int], 5), -1, "a igual prioridad no quita")
	assert_eq(SoundLimiter.pick_voice([5, 5] as Array[int], 8), 0)
	assert_eq(SoundLimiter.pick_voice([] as Array[int], 8), -1, "sin voces no suena")
