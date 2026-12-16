class_name AgentView
extends Node2D
## Dibujo de un agente: sombra, cuerpo y cabeza con formas simples (arte provisional). Su
## posición es el punto de los pies, que es lo que usa la ordenación por Y con las paredes.
## Solo lee el Agent; no lo modifica.

const SHADOW_COLOR: Color = Color(0, 0, 0, 0.35)
const OUTLINE_COLOR: Color = Color(0.1, 0.1, 0.12, 0.9)
const SKIN_COLOR: Color = Color(0.96, 0.8, 0.66)
const SELECTION_COLOR: Color = Color(1.0, 0.92, 0.4, 0.95)
const BLOCKED_COLOR: Color = Color(1.0, 0.35, 0.3)
const HAT_COLOR: Color = Color(0.32, 0.22, 0.16)
const BAG_COLOR: Color = Color(0.62, 0.4, 0.2)
const HELMET_COLOR: Color = Color(0.95, 0.8, 0.15)
const VEST_COLOR: Color = Color(0.16, 0.16, 0.2)
const TIE_COLOR: Color = Color(0.97, 0.97, 0.97)
const APRON_COLOR: Color = Color(0.96, 0.96, 0.98)
const BUCKET_COLOR: Color = Color(0.55, 0.62, 0.7)
const BUCKET_WATER_COLOR: Color = Color(0.4, 0.75, 0.95)
const BODY_SIZE: Vector2 = Vector2(10, 15)
## Base de la caja que lleva el operario (delante del cuerpo, a la altura de las manos) y su escala.
const CARRIED_CRATE_BASE: Vector2 = Vector2(0, -4)
const CARRIED_CRATE_SCALE: float = 0.8
const HEAD_RADIUS: float = 4.5

var agent: Agent
var selected: bool = false:
	set(value):
		if selected != value:
			selected = value
			queue_redraw()

## Para saber si el agente es un huésped (lleva sombrero y, al llegar o irse, una maleta).
var _guests: GuestRegistry
## Para saber si es un empleado (y de qué tipo): lleva uniforme con el color de su tipo.
var _staff: StaffRegistry
var _last_state: Agent.State = Agent.State.IDLE
var _last_look: int = 0
## Para saber si el agente está sobre una celda no pisable (un huésped alojado, sobre su cama).
var _grid: GridMap2D
var _level: int = 0
var _last_lying: bool = false


func setup(p_agent: Agent, guests: GuestRegistry, staff: StaffRegistry, grid: GridMap2D = null, level: int = 0) -> void:
	_grid = grid
	_level = level
	agent = p_agent
	_guests = guests
	_staff = staff
	_last_state = agent.state
	_last_look = _look()
	_follow_agent()


func _process(_delta: float) -> void:
	_follow_agent()
	var look: int = _look()
	var lying: bool = is_lying()
	if agent.state != _last_state or look != _last_look or lying != _last_lying:
		_last_state = agent.state
		_last_look = look
		_last_lying = lying
		queue_redraw()


## Si es un huésped alojado sobre una celda no pisable (su cama): se dibuja tumbado.
func is_lying() -> bool:
	if _grid == null or _guests == null:
		return false
	var guest: Guest = _guests.get_guest_by_agent(agent.id)
	if guest == null or guest.state != Guest.State.STAYING:
		return false
	return not _grid.is_walkable(Vector2i(floori(agent.position.x), floori(agent.position.y)), _level)


## 0 = agente normal, 1 = huésped, 2 = huésped de viaje (llegando o yéndose, con maleta),
## 3 = recepcionista, 4 = limpieza, 5 = operario, 6 = limpieza fregando (con cubo), 7 = operario con
## piezas en la mano (con una caja). Un empleado despedido que aún sale andando ya no tiene ficha: se
## dibuja como un agente normal.
func _look() -> int:
	var member: StaffMember = _staff.get_member_by_agent(agent.id)
	if member != null:
		var type: StaffType = _staff.get_rules().get_type(member.type_id)
		if type != null:
			match type.job:
				Job.Kind.DESK:
					return 3
				Job.Kind.CLEAN:
					var scrubbing: bool = member.state == StaffMember.State.WORKING \
							and member.job_kind == Job.Kind.CLEAN
					return 6 if scrubbing else 4
				Job.Kind.HAUL:
					# Con piezas en la mano lleva la caja.
					return 7 if member.carried_items() > 0 else 5
		return 0
	var guest: Guest = _guests.get_guest_by_agent(agent.id)
	if guest == null:
		return 0
	return 2 if guest.state == Guest.State.ARRIVING or guest.state == Guest.State.LEAVING else 1


func _follow_agent() -> void:
	position = IsoProjection.grid_to_world(agent.position)


func _draw() -> void:
	if is_lying():
		_draw_lying()
		return
	draw_colored_polygon(_ellipse(Vector2.ZERO, Vector2(9, 4.5)), SHADOW_COLOR)
	if selected:
		var ring: PackedVector2Array = _ellipse(Vector2.ZERO, Vector2(13, 6.5))
		ring.append(ring[0])
		draw_polyline(ring, SELECTION_COLOR, 2.0)

	var body_rect := Rect2(Vector2(-BODY_SIZE.x * 0.5, -BODY_SIZE.y - 2.0), BODY_SIZE)
	draw_rect(body_rect, _body_color())
	draw_rect(body_rect, OUTLINE_COLOR, false, 1.0)
	var head_center := Vector2(0, body_rect.position.y - HEAD_RADIUS + 1.0)
	draw_circle(head_center, HEAD_RADIUS, SKIN_COLOR)
	draw_arc(head_center, HEAD_RADIUS, 0.0, TAU, 16, OUTLINE_COLOR, 1.0)

	if _last_look >= 3:
		_draw_uniform(body_rect, head_center)
	if _last_look == 1 or _last_look == 2:
		# Sombrero de huésped.
		draw_rect(Rect2(head_center + Vector2(-HEAD_RADIUS - 1.5, -HEAD_RADIUS - 0.5), Vector2(HEAD_RADIUS * 2.0 + 3.0, 2.5)), HAT_COLOR)
		draw_rect(Rect2(head_center + Vector2(-HEAD_RADIUS + 1.0, -HEAD_RADIUS - 3.0), Vector2(HEAD_RADIUS * 2.0 - 2.0, 3.0)), HAT_COLOR)
	if _last_look == 2:
		# Maleta junto a la mano.
		var bag := Rect2(Vector2(BODY_SIZE.x * 0.5 + 0.5, body_rect.position.y + BODY_SIZE.y - 6.0), Vector2(7, 6))
		draw_rect(bag, BAG_COLOR)
		draw_rect(bag, OUTLINE_COLOR, false, 1.0)

	if agent.state == Agent.State.BLOCKED:
		var font: Font = ThemeDB.fallback_font
		draw_string_outline(font, head_center + Vector2(-3, -9), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, OUTLINE_COLOR)
		draw_string(font, head_center + Vector2(-3, -9), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, BLOCKED_COLOR)


## Huésped tumbado sobre la cama: cuerpo horizontal (más ancho que alto) con la cabeza en un extremo,
## a la altura de la cama.
func _draw_lying() -> void:
	var center := Vector2(0.0, -12.0)
	if selected:
		var ring: PackedVector2Array = _ellipse(center, Vector2(17, 8))
		ring.append(ring[0])
		draw_polyline(ring, SELECTION_COLOR, 2.0)
	var body: PackedVector2Array = _ellipse(center, Vector2(11, 4.5))
	draw_colored_polygon(body, body_color_of(agent))
	body.append(body[0])
	draw_polyline(body, OUTLINE_COLOR, 1.0)
	var head_center: Vector2 = center + Vector2(-12.0, 0.0)
	draw_circle(head_center, HEAD_RADIUS, SKIN_COLOR)
	draw_arc(head_center, HEAD_RADIUS, 0.0, TAU, 16, OUTLINE_COLOR, 1.0)


## Detalles del uniforme: chaleco y pajarita (recepción), delantal (limpieza) o casco (operario, con
## una caja si lleva piezas).
func _draw_uniform(body_rect: Rect2, head_center: Vector2) -> void:
	match _last_look:
		3:
			var vest := Rect2(body_rect.position + Vector2(2.5, 0.0), Vector2(BODY_SIZE.x - 5.0, BODY_SIZE.y))
			draw_rect(vest, VEST_COLOR)
			var neck: Vector2 = head_center + Vector2(0.0, HEAD_RADIUS + 1.0)
			draw_colored_polygon(PackedVector2Array([neck, neck + Vector2(-3, -1.5), neck + Vector2(-3, 1.5)]), TIE_COLOR)
			draw_colored_polygon(PackedVector2Array([neck, neck + Vector2(3, -1.5), neck + Vector2(3, 1.5)]), TIE_COLOR)
		4, 6:
			var apron := Rect2(body_rect.position + Vector2(1.5, BODY_SIZE.y * 0.4), Vector2(BODY_SIZE.x - 3.0, BODY_SIZE.y * 0.6))
			draw_rect(apron, APRON_COLOR)
			draw_rect(apron, OUTLINE_COLOR, false, 1.0)
			if _last_look == 6:
				# Cubo en el suelo, junto a los pies, mientras limpia.
				var bucket := Rect2(Vector2(BODY_SIZE.x * 0.5 + 1.0, -6.0), Vector2(7, 6))
				draw_rect(bucket, BUCKET_COLOR)
				draw_rect(bucket, OUTLINE_COLOR, false, 1.0)
				draw_line(bucket.position + Vector2(0, 0.5), bucket.position + Vector2(7, 0.5), BUCKET_WATER_COLOR, 2.0)
		5, 7:
			draw_rect(Rect2(head_center + Vector2(-HEAD_RADIUS - 1.0, -HEAD_RADIUS - 1.0), Vector2(HEAD_RADIUS * 2.0 + 2.0, 3.0)), HELMET_COLOR)
			draw_rect(Rect2(head_center + Vector2(-HEAD_RADIUS + 0.5, -HEAD_RADIUS - 3.5), Vector2(HEAD_RADIUS * 2.0 - 1.0, 3.0)), HELMET_COLOR)
			draw_rect(Rect2(head_center + Vector2(-HEAD_RADIUS - 1.0, -HEAD_RADIUS - 1.0), Vector2(HEAD_RADIUS * 2.0 + 2.0, 3.0)), OUTLINE_COLOR, false, 1.0)
			if _last_look == 7:
				# La caja con las piezas, delante del cuerpo (como las de los montones).
				PilesLayer.draw_crate(self, CARRIED_CRATE_BASE, CARRIED_CRATE_SCALE)


## El color de la ropa: el del tipo para un empleado y, si no, uno estable por agente (derivado de
## su id) para distinguirlos.
func _body_color() -> Color:
	if _last_look >= 3:
		var member: StaffMember = _staff.get_member_by_agent(agent.id)
		if member != null:
			var type: StaffType = _staff.get_rules().get_type(member.type_id)
			if type != null:
				return type.color
	return body_color_of(agent)


static func body_color_of(of_agent: Agent) -> Color:
	return Color.from_hsv(fmod(of_agent.id * 0.21, 1.0), 0.55, 0.9)


static func _ellipse(center: Vector2, radius: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(16):
		var angle: float = TAU * float(i) / 16.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	return points
