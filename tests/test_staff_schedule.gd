extends TestCase
## Pruebas del horario semanal del personal.


func _default_type() -> StaffType:
	var type := StaffType.new()
	type.default_hours = Vector2i(8, 16)
	type.default_days = [0, 1, 2, 3, 4] as Array[int]
	return type


func test_default_schedule_is_8_to_16_monday_to_friday() -> void:
	var schedule: StaffSchedule = StaffSchedule.from_type(_default_type())
	assert_eq(schedule.hours_on(0), 8)
	assert_eq(schedule.hours_on(5), 0)
	assert_eq(schedule.hours_per_week(), 40)
	assert_true(schedule.is_on(0, 8))
	assert_false(schedule.is_on(0, 16), "el fin del intervalo no cuenta")
	assert_false(schedule.is_on(0, 7))


func test_is_on_hour_index_uses_weekday_and_hour() -> void:
	var schedule: StaffSchedule = StaffSchedule.from_type(_default_type())
	assert_true(schedule.is_on_hour_index(9), "lunes 9:00")
	assert_false(schedule.is_on_hour_index(24 * 5 + 9), "sábado 9:00")
	assert_true(schedule.is_on_hour_index(24 * 7 + 9), "el lunes siguiente")


func test_violation_reports_the_day_and_the_week() -> void:
	var schedule := StaffSchedule.new()
	assert_eq(schedule.violation(10, 48), "")
	schedule.set_range(0, 0, 11, true)
	var day_reason: String = schedule.violation(10, 48)
	assert_true(day_reason.contains("lunes"), day_reason)
	assert_true(day_reason.contains("10"), day_reason)
	var week := StaffSchedule.new()
	for day: int in range(7):
		week.set_range(day, 8, 16, true)
	var week_reason: String = week.violation(10, 48)
	assert_true(week_reason.contains("48"), week_reason)
	assert_true(week_reason.contains("semana"), week_reason)


func test_copy_day_to_all() -> void:
	var schedule := StaffSchedule.new()
	schedule.set_range(2, 6, 10, true)
	schedule.copy_day_to_all(2)
	for day: int in range(7):
		assert_eq(schedule.hours_on(day), 4)
		assert_true(schedule.is_on(day, 6))
		assert_false(schedule.is_on(day, 10))


func test_set_range_turns_hours_on_and_off() -> void:
	var schedule := StaffSchedule.new()
	schedule.set_range(1, 0, 24, true)
	assert_eq(schedule.hours_on(1), 24)
	schedule.set_range(1, 10, 12, false)
	assert_eq(schedule.hours_on(1), 22)
	assert_false(schedule.is_on(1, 10))


func test_copy_is_independent() -> void:
	var schedule := StaffSchedule.new()
	schedule.set_range(0, 8, 9, true)
	var other: StaffSchedule = schedule.copy()
	other.set_range(0, 9, 10, true)
	assert_eq(schedule.hours_on(0), 1)
	assert_eq(other.hours_on(0), 2)


func test_serialize_round_trip() -> void:
	var schedule: StaffSchedule = StaffSchedule.from_type(_default_type())
	schedule.set_range(6, 22, 24, true)
	var reader := SaveReader.new()
	var restored: StaffSchedule = StaffSchedule.restore(schedule.serialize(), reader, "horario")
	assert_true(reader.is_ok(), str(reader.errors))
	assert_eq(restored.days, schedule.days)
	assert_eq(schedule.serialize().size(), 7)


func test_restore_rejects_masks_beyond_24_bits() -> void:
	var reader := SaveReader.new()
	var restored: StaffSchedule = StaffSchedule.restore([0, 0, 0, 0, 0, 0, 1 << 24], reader, "horario")
	assert_false(reader.is_ok())
	assert_eq(restored.hours_per_week(), 0)


func test_restore_rejects_wrong_shape() -> void:
	var reader := SaveReader.new()
	var restored: StaffSchedule = StaffSchedule.restore([1, 2, 3], reader, "horario")
	assert_false(reader.is_ok())
	assert_eq(restored.hours_per_week(), 0)
	var reader2 := SaveReader.new()
	StaffSchedule.restore("hola", reader2, "horario")
	assert_false(reader2.is_ok())
