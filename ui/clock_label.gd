class_name ClockLabel
extends Label
## Muestra el día, la hora y la velocidad del reloj. Solo lee GameClock.

const SPEED_TEXT: Dictionary = {
	GameClock.Speed.PAUSED: "Pausa",
	GameClock.Speed.X1: "x1",
	GameClock.Speed.X2: "x2",
	GameClock.Speed.X3: "x3",
}

const WEEKDAYS_SHORT: Array[String] = ["Lun", "Mar", "Mié", "Jue", "Vie", "Sáb", "Dom"]

var _clock: GameClock


func setup(clock: GameClock) -> void:
	_clock = clock
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


## Nombre corto del día de la semana (0 = lunes).
static func weekday_short(i: int) -> String:
	return WEEKDAYS_SHORT[posmod(i, WEEKDAYS_SHORT.size())]


func _refresh() -> void:
	var new_text: String = "%s · Día %d  %02d:%02d   [%s]" % [
		weekday_short(_clock.get_weekday()), _clock.get_day(), _clock.get_hour(), _clock.get_minute(), SPEED_TEXT[_clock.speed]]
	if new_text != text:
		text = new_text
