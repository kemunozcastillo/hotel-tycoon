class_name ReputationPanel
extends PanelContainer
## Las opiniones de los huéspedes en el centro de la pantalla: la reputación, cómo afecta a las
## llegadas, los motivos que más pesan y las últimas notas. Se abre y se cierra con la tecla O o
## pulsando la reputación. No captura el ratón. Solo lee Reputation.

const PANEL_WIDTH: float = 560.0
## Cuántos motivos y cuántas notas se muestran.
const SUMMARY_ROWS: int = 5
const RECENT_ROWS: int = 10

var _reputation: Reputation
var _label: RichTextLabel


func setup(reputation: Reputation) -> void:
	_reputation = reputation
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	# Fondo casi opaco para que el texto se lea sobre el mapa (como el de finanzas).
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.07, 0.08, 0.10, 0.93)
	background.set_content_margin_all(14.0)
	background.set_corner_radius_all(6)
	add_theme_stylebox_override("panel", background)

	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	visible = false
	reputation.reputation_changed.connect(_on_reputation_changed)


func is_open() -> bool:
	return visible


func set_open(open: bool) -> void:
	visible = open
	if open:
		_refresh()


func toggle() -> void:
	set_open(not visible)


## Texto actual sin formato (para comprobaciones).
func get_plain_text() -> String:
	return _label.get_parsed_text()


func _on_reputation_changed() -> void:
	if visible:
		_refresh()


func _refresh() -> void:
	var entries: Array[Reputation.Entry] = _reputation.get_entries()
	var text: String = "[b]Opiniones de los huéspedes[/b]   [i](O para cerrar)[/i]\n"
	text += "%s\n" % ReviewTexts.reputation_text(_reputation.get_value(), _reputation.is_initial())
	text += "%s\n" % ReviewTexts.arrivals_text(_reputation.arrival_factor())
	if entries.is_empty():
		text += "\nTodavía no hay opiniones: los huéspedes las dan al irse."
		_label.text = text
		return
	text += "%d %s de las últimas %d · %d en total\n" % [entries.size(), "nota" if entries.size() == 1 else "notas",
			_window(), _reputation.total_reviews]
	var summary: Array[Dictionary] = _reputation.motive_summary()
	if not summary.is_empty():
		text += "\n[b]Lo que más pesa:[/b]\n"
		for i in range(mini(summary.size(), SUMMARY_ROWS)):
			text += "  %s\n" % ReviewTexts.summary_line(summary[i])
	text += "\n[b]Últimas opiniones:[/b]\n"
	for i in range(mini(entries.size(), RECENT_ROWS)):
		text += "  %s\n" % ReviewTexts.review_line(entries[i])
	_label.text = text.strip_edges(false, true)


func _window() -> int:
	return _reputation.window_size()
