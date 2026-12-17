class_name AgentInfoPanel
extends PanelContainer
## Panel con el estado del agente seleccionado. Solo lee el AgentRegistry; no captura el ratón.

const PANEL_WIDTH: float = 300.0
const MARGIN: float = 8.0

var _throttle := RefreshThrottle.new()
var _registry: AgentRegistry
var _guests: GuestRegistry
var _staff: StaffRegistry
var _rules: StaffRules
var _label: Label
var _agent_id: int = 0


func setup(registry: AgentRegistry, guests: GuestRegistry, staff: StaffRegistry, rules: StaffRules) -> void:
	_registry = registry
	_guests = guests
	_staff = staff
	_rules = rules
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Anclado abajo a la derecha; al crecer el contenido el panel sube.
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -PANEL_WIDTH - MARGIN
	offset_right = -MARGIN
	# Por encima de la fila de abajo (Planta, Al quitar, Paredes).
	offset_top = -MARGIN - MenuStyle.BOTTOM_BAR_HEIGHT
	offset_bottom = -MARGIN - MenuStyle.BOTTOM_BAR_HEIGHT
	grow_vertical = Control.GROW_DIRECTION_BEGIN

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Con ajuste de línea el texto largo no se sale de la pantalla.
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(PANEL_WIDTH - 24.0, 0.0)
	add_child(_label)
	registry.agent_state_changed.connect(_on_agent_changed)
	# El estado del huésped o del empleado cambia sin que cambie el de su agente (check-in, alojarse).
	guests.guest_state_changed.connect(func(guest: Guest) -> void: _refresh_if_shown(guest.agent_id))
	staff.staff_state_changed.connect(func(member: StaffMember) -> void: _refresh_if_shown(member.agent_id))
	visible = false


## Muestra el agente indicado por id (0 oculta el panel).
func show_agent(agent_id: int) -> void:
	_agent_id = agent_id
	_refresh()


func get_plain_text() -> String:
	return _label.text


## Texto del estado de un agente; si es un huésped, el de su estancia en lugar del de su paseo.
## `reason` es por qué espera el huésped (`GuestRegistry.wait_reason`).
static func describe(agent: Agent, guest: Guest = null, member: StaffMember = null,
		staff: StaffRegistry = null, rules: StaffRules = null,
		reason: GuestRegistry.WaitReason = GuestRegistry.WaitReason.NONE,
		review: GuestReview.Result = null) -> String:
	if member != null and staff != null and rules != null:
		return StaffTexts.describe(member, staff, rules) + "\nSe gestiona en el panel de personal (P)"
	if guest != null:
		return GuestTexts.describe(guest, reason, review, agent) + "\nClic der.: enviarlo a una celda   Supr: eliminarlo"
	var text: String = "Agente %d\n" % agent.id
	var travel: String = GuestTexts.travel_text(agent)
	match agent.state:
		Agent.State.WALKING:
			text += travel if not travel.is_empty() else "Camina hacia (%d, %d)" % [agent.destination.x, agent.destination.y]
		Agent.State.BLOCKED:
			text += "Bloqueado: no hay camino a (%d, %d)" % [agent.destination.x, agent.destination.y]
		Agent.State.WAITING_ELEVATOR, Agent.State.RIDING:
			text += travel
		_:
			text += "Quieto"
	text += "\nClic der.: enviarlo a una celda   Supr: eliminarlo"
	return text


func _refresh_if_shown(agent_id: int) -> void:
	if visible and agent_id == _agent_id:
		_refresh()


func _on_agent_changed(agent: Agent) -> void:
	if agent.id == _agent_id:
		_refresh()


## Rehace el texto ya (las comprobaciones lo leen al instante).
func refresh_now() -> void:
	_refresh()


func _process(delta: float) -> void:
	# Los tiempos de un huésped o un empleado (espera, estancia, turno) cambian con el reloj, sin
	# ninguna señal: unas veces por segundo basta (los cambios de estado llegan por señal al momento).
	if not _throttle.should_refresh(delta):
		return
	if visible and (_guests.get_guest_by_agent(_agent_id) != null or _staff.get_member_by_agent(_agent_id) != null):
		_refresh()


func _refresh() -> void:
	var agent: Agent = _registry.get_agent(_agent_id)
	if agent == null:
		visible = false
		return
	var guest: Guest = _guests.get_guest_by_agent(agent.id)
	var reason: GuestRegistry.WaitReason = _guests.wait_reason(guest) if guest != null \
			else GuestRegistry.WaitReason.NONE
	var review: GuestReview.Result = null
	if guest != null:
		review = guest.review if guest.review != null else _guests.preview_review(guest)
	var new_text: String = describe(agent, guest, _staff.get_member_by_agent(agent.id), _staff, _rules, reason, review)
	# Un empleado despedido que aún sale andando: no se puede mover ni eliminar.
	if _staff.is_staff_agent(agent.id) and _staff.get_member_by_agent(agent.id) == null:
		new_text = "Agente %d\nEmpleado despedido: se va del hotel" % agent.id
	if new_text != _label.text:
		_label.text = new_text
	visible = true
