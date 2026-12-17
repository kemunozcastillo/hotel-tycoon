class_name StarsButton
extends Button
## Las estrellas del hotel siempre a la vista, a la izquierda del reloj: «★★☆☆☆  [G]». Al pulsarlo se
## abre el panel de metas. Oculto si la partida no tiene progreso por estrellas. Solo lee
## StarProgress y se refresca con su señal.

const STAR_COLOR: Color = Color(1.0, 0.85, 0.35)

var _progress: StarProgress


func setup(progress: StarProgress) -> void:
	_progress = progress
	flat = true
	focus_mode = Control.FOCUS_NONE # que la barra espaciadora siga siendo del reloj
	tooltip_text = "Metas para la siguiente estrella [G]"
	visible = progress.enabled
	add_theme_color_override("font_color", STAR_COLOR)
	add_theme_color_override("font_hover_color", STAR_COLOR.lightened(0.2))
	add_theme_color_override("font_pressed_color", STAR_COLOR)
	progress.star_earned.connect(_on_star_earned)
	_refresh()


func _on_star_earned(_stars: int) -> void:
	_refresh()


func _refresh() -> void:
	text = StarTexts.button_text(_progress.get_stars(), _progress.max_stars())
