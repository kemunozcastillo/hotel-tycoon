extends TestCase
## Pruebas de SoundStyle: están todos los efectos de la spec, todos suenan, son cortos, y la caché.

const SPEC_IDS: Array[StringName] = [
	&"place_floor", &"place_wall", &"place_door", &"place_furniture", &"remove", &"remove_big",
	&"error", &"cash", &"coins", &"guest_arrived", &"desk_bell", &"guest_left", &"good_review",
	&"bad_review", &"hired", &"speed", &"pause", &"click", &"star_earned", &"goal_completed",
]
const LONG_IDS: Array[StringName] = [&"remove_big", &"goal_completed"]


func _seconds(stream: AudioStreamWAV) -> float:
	return float(stream.data.size()) / 2.0 / SoundSynth.MIX_RATE


func test_all_spec_ids_exist() -> void:
	var ids: Array[StringName] = SoundStyle.classic().ids()
	assert_eq(ids.size(), SPEC_IDS.size())
	for id in SPEC_IDS:
		assert_true(ids.has(id), "falta %s" % id)


func test_constants_match_ids() -> void:
	assert_eq(SoundStyle.PLACE_FLOOR, &"place_floor")
	assert_eq(SoundStyle.REMOVE_BIG, &"remove_big")
	assert_eq(SoundStyle.DESK_BELL, &"desk_bell")
	assert_eq(SoundStyle.GOAL_COMPLETED, &"goal_completed")


func test_every_effect_renders_sound() -> void:
	var style: SoundStyle = SoundStyle.classic()
	for id in SPEC_IDS:
		var stream: AudioStreamWAV = style.stream(id)
		assert_true(stream != null and stream.data.size() > 0, "%s tiene datos" % id)
		if stream == null:
			continue
		var loud: bool = false
		for i in range(0, stream.data.size(), 2):
			if absi(stream.data.decode_s16(i)) > 1000:
				loud = true
				break
		assert_true(loud, "%s se oye" % id)


func test_short_effects_are_short() -> void:
	var style: SoundStyle = SoundStyle.classic()
	for id in SPEC_IDS:
		if LONG_IDS.has(id):
			continue
		var seconds: float = _seconds(style.stream(id))
		assert_true(seconds <= SoundStyle.MAX_SHORT_SECONDS, "%s dura %f s" % [id, seconds])


func test_remove_upgrades_to_big() -> void:
	var effect: SoundStyle.Effect = SoundStyle.classic().effect(SoundStyle.REMOVE)
	assert_eq(effect.upgrade_id, SoundStyle.REMOVE_BIG)
	assert_eq(effect.upgrade_count, 12)


func test_error_cooldown() -> void:
	var style: SoundStyle = SoundStyle.classic()
	assert_near(style.effect(SoundStyle.ERROR).cooldown, 0.4)
	for id in SPEC_IDS:
		assert_true(style.effect(id).cooldown >= SoundStyle.DEFAULT_COOLDOWN, "%s pausa mínima" % id)


func test_brush_effects_cooldown() -> void:
	var style: SoundStyle = SoundStyle.classic()
	for id: StringName in [&"place_floor", &"place_wall", &"place_door", &"place_furniture", &"remove", &"coins"]:
		assert_near(style.effect(id).cooldown, 0.1, "%s como mucho 10 por segundo" % id)


func test_priorities() -> void:
	var style: SoundStyle = SoundStyle.classic()
	assert_eq(style.effect(SoundStyle.CLICK).priority, 1)
	assert_eq(style.effect(SoundStyle.PLACE_WALL).priority, 3)
	assert_eq(style.effect(SoundStyle.CASH).priority, 5)
	assert_eq(style.effect(SoundStyle.BAD_REVIEW).priority, 7)
	assert_eq(style.effect(SoundStyle.ERROR).priority, 8)


func test_stream_is_cached() -> void:
	var style: SoundStyle = SoundStyle.classic()
	assert_true(style.stream(SoundStyle.CLICK) == style.stream(SoundStyle.CLICK))
	assert_true(SoundStyle.current() == SoundStyle.current())


func test_warm_up_generates_one_at_a_time() -> void:
	var style: SoundStyle = SoundStyle.classic()
	assert_eq(style.generated_count(), 0, "nada generado al empezar")
	assert_true(style.warm_up_next())
	assert_eq(style.generated_count(), 1, "uno por llamada")
	var calls: int = 1
	while style.warm_up_next():
		calls += 1
	assert_eq(calls, SPEC_IDS.size())
	assert_eq(style.generated_count(), SPEC_IDS.size())
	assert_false(style.warm_up_next(), "ya no queda nada")


func test_warm_up_skips_already_generated() -> void:
	var style: SoundStyle = SoundStyle.classic()
	style.stream(SoundStyle.CLICK)
	var calls: int = 0
	while style.warm_up_next():
		calls += 1
	assert_eq(calls, SPEC_IDS.size() - 1)


func test_unknown_id() -> void:
	var style: SoundStyle = SoundStyle.classic()
	assert_true(style.effect(&"nada") == null)
	assert_true(style.stream(&"nada") == null)
