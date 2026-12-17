class_name BottomBar
extends HBoxContainer
## La fila de abajo del HUD, centrada: selector de planta, «Al quitar» y modo de paredes, cada uno en
## su panel. Solo los coloca; cada selector emite lo suyo.


func setup(bars: Array[Control]) -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_top = -MenuStyle.HUD_MARGIN
	offset_bottom = -MenuStyle.HUD_MARGIN
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	for bar: Control in bars:
		add_child(bar)
