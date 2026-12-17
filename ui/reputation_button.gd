class_name ReputationButton
extends Button
## La reputación del hotel siempre a la vista, junto al saldo. Al pulsarlo se abre el panel de
## opiniones. En rojo si es mala (< 4) y en verde si es buena (>= 7). Solo lee Reputation y se
## refresca con su señal.

const BAD_BELOW: float = 4.0
const GOOD_FROM: float = 7.0
const BAD_COLOR: Color = Color(1.0, 0.55, 0.5)
const GOOD_COLOR: Color = Color(0.6, 1.0, 0.6)

var _reputation: Reputation


func setup(reputation: Reputation) -> void:
	_reputation = reputation
	flat = true
	focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
	reputation.reputation_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	var value: float = _reputation.get_value()
	# «(inicial)» va en la ayuda: en el botón no cabe junto al saldo.
	text = ReviewTexts.reputation_text(value, false) + "  [O]"
	tooltip_text = "Opiniones de los huéspedes [O]"
	if _reputation.is_initial():
		tooltip_text += "\nReputación inicial: todavía no hay notas"
	var color: Color = Color(1, 1, 1)
	if value < BAD_BELOW:
		color = BAD_COLOR
	elif value >= GOOD_FROM:
		color = GOOD_COLOR
	add_theme_color_override("font_color", color)
	add_theme_color_override("font_hover_color", color.lightened(0.2))
	add_theme_color_override("font_pressed_color", color)
