class_name RoomInfoPanel
extends PanelContainer
## Panel con el tipo, el tamaño y los requisitos de la habitación bajo el cursor y, si es un
## dormitorio, quién lo ocupa y si está limpio. Solo lee el RoomRegistry y la ocupación; no captura el ratón para
## no estorbar a la construcción.

const PANEL_WIDTH: float = 330.0
const MARGIN: float = 8.0

var _registry: RoomRegistry
var _occupancy: RoomOccupancy
var _staff: StaffRegistry
var _cleanliness: RoomCleanliness
var _grid: GridMap2D
var _needs: GuestNeeds
var _guest_rules: GuestRules
var _label: RichTextLabel
var _shown_room: Room = null
var _shown_extra: String = ""


## Con `needs` y `guest_rules` (las necesidades de los huéspedes), un dormitorio dice si tiene baño
## propio y un baño qué clase de baño es y quién lo usa.
func setup(registry: RoomRegistry, occupancy: RoomOccupancy, staff: StaffRegistry,
		cleanliness: RoomCleanliness, grid: GridMap2D = null, needs: GuestNeeds = null,
		guest_rules: GuestRules = null) -> void:
	_grid = grid
	_needs = needs
	_guest_rules = guest_rules
	_registry = registry
	_occupancy = occupancy
	_staff = staff
	_cleanliness = cleanliness
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Anclado abajo a la izquierda; al crecer el contenido el panel sube.
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = MARGIN
	# Por encima de la fila de abajo (Planta, Al quitar, Paredes).
	offset_top = -MARGIN - MenuStyle.BOTTOM_BAR_HEIGHT
	offset_bottom = -MARGIN - MenuStyle.BOTTOM_BAR_HEIGHT
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	custom_minimum_size = Vector2(PANEL_WIDTH, 0)

	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	visible = false
	occupancy.occupancy_changed.connect(_on_occupancy_changed)
	cleanliness.cleanliness_changed.connect(_on_occupancy_changed)
	staff.staff_state_changed.connect(_on_staff_state_changed)
	if needs != null:
		needs.bath_reservations_changed.connect(_on_occupancy_changed)


## Muestra la información de una habitación (null oculta el panel).
## Describe la habitación (null = ninguna). `extra` son líneas que se añaden al final (el ascensor bajo
## el cursor); sin habitación y con `extra`, solo se muestra eso. Fuera de la planta baja se dice la
## planta.
func show_room(room: Room, extra: String = "") -> void:
	_shown_room = room
	_shown_extra = extra
	if room == null:
		visible = not extra.is_empty()
		_label.text = extra
		return
	var type: RoomType = _registry.get_type_of(room)
	var status: RoomStatus = _registry.get_status(room)
	var text: String = RoomTexts.panel_bbcode(room, type, status)
	if room.level != 0:
		text += "\n" + FloorTexts.level_name(room.level)
	if type != null and _grid != null:
		text += "\n" + RoomTexts.comfort_line(
				RoomComfort.evaluate(room, type, _grid, _registry, _shows_baths()), type)
	if room.type_id == GuestRegistry.BEDROOM_TYPE:
		text += "\n" + RoomTexts.occupancy_line(_occupancy.occupant_of(room.id))
		text += "\n" + RoomTexts.cleanliness_line(_cleanliness.is_dirty(room.id))
		if _shows_baths() and type != null:
			text += "\n" + RoomTexts.private_bath_line(BathroomFinder.private_bath_of(room, _registry) != null,
					type.private_bath_bonus)
	if room.type_id == BathroomFinder.BATHROOM_TYPE and _shows_baths():
		var kind_line: String = RoomTexts.bath_kind_line(BathroomFinder.kind_of(room, _registry))
		if not kind_line.is_empty():
			text += "\n" + kind_line + " · " + RoomTexts.bath_use_line(_needs.bath_user(room.id))
	if room.type_id == GuestRegistry.RECEPTION_TYPE:
		var receptionist: StaffMember = _staff.receptionist_at(room.id)
		text += "\n" + RoomTexts.desk_line(receptionist.name if receptionist != null else "",
				_staff.is_desk_staffed(room.id))
	if not extra.is_empty():
		text += "\n" + extra
	_label.text = text
	visible = true


## true si los huéspedes usan los baños (hay necesidades).
func _shows_baths() -> bool:
	return _needs != null and _guest_rules != null and _guest_rules.needs_enabled


## Texto actual sin formato (para comprobaciones).
func get_plain_text() -> String:
	return _label.get_parsed_text()


func _on_staff_state_changed(_member: StaffMember) -> void:
	_on_occupancy_changed()


func _on_occupancy_changed() -> void:
	if _shown_room != null:
		show_room(_shown_room, _shown_extra)
