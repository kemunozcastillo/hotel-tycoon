class_name StarsPanel
extends PanelContainer
## Las metas de la siguiente estrella: título, la estrella que se persigue, cada meta con su marca y
## su progreso, el premio y lo que desbloquea. A la izquierda, bajo la barra de herramientas (en una
## partida nueva se abre solo: es la guía de primeros pasos y no debe tapar el centro del mapa). Se
## abre y se cierra con la tecla G o pulsando las estrellas. No captura el ratón. Solo lee
## StarProgress y se refresca unas veces por segundo mientras está abierto.

const PANEL_WIDTH: float = 400.0
const MARGIN: float = 8.0
## Posición vertical si no hay nada a lo que anclarse.
const TOP_OFFSET: float = 120.0
const REFRESH_SECONDS: float = 0.25
const DONE_COLOR: String = "#8fe08f"

var _progress: StarProgress
var _furniture: FurnitureCatalog
var _room_types: RoomTypeCatalog
var _staff_rules: StaffRules
var _label: RichTextLabel
var _top_anchor: Control = null
var _refresh_left: float = 0.0


func setup(progress: StarProgress, furniture: FurnitureCatalog, room_types: RoomTypeCatalog,
		staff_rules: StaffRules) -> void:
	_progress = progress
	_furniture = furniture
	_room_types = room_types
	_staff_rules = staff_rules
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(MARGIN, TOP_OFFSET)
	custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	# Fondo casi opaco para que el texto se lea sobre el mapa (como el de opiniones).
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.07, 0.08, 0.10, 0.93)
	background.set_content_margin_all(12.0)
	background.set_corner_radius_all(6)
	add_theme_stylebox_override("panel", background)

	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	visible = false
	progress.star_earned.connect(_on_star_earned)


## El panel se coloca justo debajo de ese control (la barra de herramientas, que crece al abrir la
## fila de muebles).
func set_top_anchor(control: Control) -> void:
	_top_anchor = control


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


func _process(delta: float) -> void:
	if not visible:
		return
	if _top_anchor != null:
		position.y = _top_anchor.get_global_rect().end.y + MARGIN
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh()


func _on_star_earned(_stars: int) -> void:
	if visible:
		_refresh()


func _refresh() -> void:
	_refresh_left = REFRESH_SECONDS
	var stars: int = _progress.get_stars()
	var max_stars: int = _progress.max_stars()
	var text: String = "[b]%s[/b]  %s   [i](G para cerrar)[/i]\n" % [StarTexts.title(stars, max_stars),
			StarTexts.stars_row(stars, max_stars)]
	var level: StarLevel = _progress.next_level()
	if level == null:
		text += "¡Hotel de %d estrellas! Has cumplido todas las metas" % stars
		_label.text = text
		return
	text += "Siguiente: %s %s\n" % [FurnitureTexts.stars_text(stars + 1), level.name]
	for i in range(level.goals.size()):
		var goal: StarGoal = level.goals[i]
		var done: bool = _progress.is_goal_done(i)
		var line: String = StarTexts.goal_line(goal, _progress.goal_value(goal), done, _room_types, _staff_rules)
		text += ("[color=%s]%s[/color]\n" % [DONE_COLOR, line]) if done else line + "\n"
	if level.reward > 0:
		text += "Premio: %s\n" % MoneyTexts.signed(level.reward)
	var unlocked: Array[FurnitureType] = StarTexts.unlocked_by(stars + 1, _furniture)
	if not unlocked.is_empty():
		text += "Desbloquea: %s\n" % StarTexts.furniture_list(unlocked)
	_label.text = text.strip_edges()
