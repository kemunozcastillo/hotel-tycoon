class_name StaffSchedule
extends RefCounted
## Horario semanal de un empleado: para cada día (0 = lunes) una máscara de 24 bits, un bit por hora
## (bit h = trabaja en la hora h, es decir, de h:00 a h+1:00).

const DAYS: int = 7
const HOURS: int = 24
const FULL_MASK: int = (1 << HOURS) - 1
const DAY_NAMES: Array[String] = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]

var days: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0, 0, 0])


func is_on(weekday: int, hour: int) -> bool:
	if weekday < 0 or weekday >= DAYS or hour < 0 or hour >= HOURS:
		return false
	return (days[weekday] >> hour) & 1 == 1


## Si trabaja en la hora absoluta del reloj (usa los ayudantes de `GameClock`).
func is_on_hour_index(hour_index: int) -> bool:
	return is_on(GameClock.weekday_of_hour(hour_index), GameClock.hour_of_day(hour_index))


func hours_on(weekday: int) -> int:
	if weekday < 0 or weekday >= DAYS:
		return 0
	var count: int = 0
	var mask: int = days[weekday]
	while mask != 0:
		count += mask & 1
		mask >>= 1
	return count


func hours_per_week() -> int:
	var total: int = 0
	for weekday: int in range(DAYS):
		total += hours_on(weekday)
	return total


## Activa o desactiva las horas [from_hour, to_hour) de un día. No valida límites de jornada.
func set_range(weekday: int, from_hour: int, to_hour: int, on: bool) -> void:
	if weekday < 0 or weekday >= DAYS:
		return
	for hour: int in range(maxi(from_hour, 0), mini(to_hour, HOURS)):
		if on:
			days[weekday] |= 1 << hour
		else:
			days[weekday] &= ~(1 << hour)


func copy_day_to_all(weekday: int) -> void:
	if weekday < 0 or weekday >= DAYS:
		return
	var mask: int = days[weekday]
	for other: int in range(DAYS):
		days[other] = mask


## "" si el horario cumple los límites; si no, el motivo en español.
func violation(max_day: int, max_week: int) -> String:
	for weekday: int in range(DAYS):
		if hours_on(weekday) > max_day:
			return "El %s pasaría de %d h" % [DAY_NAMES[weekday], max_day]
	if hours_per_week() > max_week:
		return "La semana pasaría de %d h" % max_week
	return ""


func copy() -> StaffSchedule:
	var other := StaffSchedule.new()
	other.days = days.duplicate()
	return other


## Horario por defecto de un tipo: sus horas por defecto en sus días por defecto.
static func from_type(type: StaffType) -> StaffSchedule:
	var schedule := StaffSchedule.new()
	for weekday: int in type.default_days:
		schedule.set_range(weekday, type.default_hours.x, type.default_hours.y, true)
	return schedule


func serialize() -> Array:
	var result: Array = []
	for mask: int in days:
		result.append(mask)
	return result


## Lee un horario guardado. Si es inválido anota el error y devuelve un horario vacío.
static func restore(raw: Variant, reader: SaveReader, where: String) -> StaffSchedule:
	var schedule := StaffSchedule.new()
	if typeof(raw) != TYPE_ARRAY or (raw as Array).size() != DAYS:
		reader.fail("%s debe ser una lista de %d enteros" % [where, DAYS])
		return schedule
	var errors_before: int = reader.errors.size()
	var masks := PackedInt32Array([0, 0, 0, 0, 0, 0, 0])
	for weekday: int in range(DAYS):
		masks[weekday] = reader.as_int((raw as Array)[weekday], "%s[%d]" % [where, weekday], 0, FULL_MASK)
	if reader.errors.size() == errors_before:
		schedule.days = masks
	return schedule
