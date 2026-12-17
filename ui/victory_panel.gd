class_name VictoryPanel
extends PanelContainer
## Pantalla de final al conseguir todas las estrellas: un panel centrado con un resumen de la partida
## (día, huéspedes atendidos, reputación y saldo) y «Seguir jugando», que lo cierra. Mientras se ve,
## el reloj del juego está en pausa; al cerrarlo vuelve a la velocidad que tenía (si ya estaba en
## pausa, sigue en pausa). Captura el ratón para que no se construya debajo. Solo lee GameState.

const TITLE_FONT_SIZE: int = 36

var _state: GameState
var _title: Label
var _summary: Label
var _continue: Button
var _speed_before: GameClock.Speed = GameClock.Speed.X1


func setup(state: GameState) -> void:
	_state = state
	mouse_filter = Control.MOUSE_FILTER_STOP
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.07, 0.08, 0.10, 0.95)
	background.set_content_margin_all(24.0)
	background.set_corner_radius_all(8)
	background.border_color = StarsButton.STAR_COLOR
	background.set_border_width_all(2)
	add_theme_stylebox_override("panel", background)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	add_child(box)
	_title = MenuStyle.label("¡Hotel de 5 estrellas!", TITLE_FONT_SIZE)
	_title.add_theme_color_override("font_color", StarsButton.STAR_COLOR)
	box.add_child(_title)
	_summary = MenuStyle.label("")
	box.add_child(_summary)
	_continue = MenuStyle.button("Seguir jugando")
	_continue.pressed.connect(close)
	box.add_child(_continue)
	visible = false


func is_open() -> bool:
	return visible


func get_continue_button() -> Button:
	return _continue


## Texto actual (para comprobaciones).
func get_plain_text() -> String:
	return "%s\n%s" % [_title.text, _summary.text]


## Muestra el resumen y para el reloj.
func open() -> void:
	if visible:
		return
	_title.text = "¡Hotel de %d estrellas!" % _state.stars.max_stars()
	_summary.text = "\n".join(PackedStringArray([
		StarTexts.stars_row(_state.stars.get_stars(), _state.stars.max_stars()),
		"Lo has conseguido el día %d." % _state.clock.get_day(),
		"Huéspedes atendidos: %d" % _state.guests.total_left_happy,
		ReviewTexts.reputation_text(_state.reputation.get_value(), _state.reputation.is_initial()),
		"Saldo: %s" % MoneyTexts.format(_state.ledger.balance),
		"Puedes seguir jugando: ya no hay más metas.",
	]))
	_speed_before = _state.clock.speed
	_state.clock.set_speed(GameClock.Speed.PAUSED)
	visible = true


## Cierra el panel y devuelve el reloj a la velocidad que tenía.
func close() -> void:
	if not visible:
		return
	visible = false
	_state.clock.set_speed(_speed_before)
