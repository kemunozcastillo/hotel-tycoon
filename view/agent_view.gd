class_name AgentView
extends Node2D
## Dibujo de un agente: sombra, piernas, torso, brazos y cabeza con pelo, con los colores del estilo
## activo (`ArtStyle`); los huéspedes llevan sombrero (y maleta al llegar o irse) y el personal, el
## uniforme de su puesto. Su posición es el punto de los pies, que es lo que usa la ordenación por Y
## con las paredes. Solo lee el Agent; no lo modifica.

## Puntos del dibujo respecto a los pies (los usan las comprobaciones por píxeles): el centro del
## torso, siempre del color de la ropa (o del chaleco del recepcionista); el del cubo de la
## limpiadora; y el del cuerpo de un huésped tumbado.
const BODY_CENTER_OFFSET: Vector2 = Vector2(0, -9.5)
const BUCKET_POINT: Vector2 = Vector2(10.5, -3.0)
const LYING_CENTER: Vector2 = Vector2(0.0, -12.0)
## Torso (rectángulo desde los pies), piernas y cabeza.
const TORSO: Rect2 = Rect2(-6.0, -19.0, 12.0, 13.0)
const LEG_HEIGHT: float = 7.0
const HEAD_CENTER: Vector2 = Vector2(0.0, -24.0)
const HEAD_RADIUS: float = 5.0
## Parte del torso, a la derecha, que va en sombra.
const SHADE_FROM_X: float = 3.0
## Base de la caja que lleva el operario (delante del cuerpo, a la altura de las manos) y su escala.
const CARRIED_CRATE_BASE: Vector2 = Vector2(0, -5)
const CARRIED_CRATE_SCALE: float = 0.8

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
var _last_lying: bool = false
## Dónde está el nodo respecto a los pies del agente (solo tumbado, ver _follow_agent).
var _draw_shift: Vector2 = Vector2.ZERO


## `_level` se conserva por compatibilidad: la planta es siempre la del agente.
func setup(p_agent: Agent, guests: GuestRegistry, staff: StaffRegistry, grid: GridMap2D = null, _level: int = 0) -> void:
	_grid = grid
	agent = p_agent
	_guests = guests
	_staff = staff
	_last_state = agent.state
	_last_look = _look()
	_follow_agent()


func _process(_delta: float) -> void:
	sync_with_agent()


## Sigue al agente y se redibuja si cambió algo de su aspecto. Dentro de la cabina de un ascensor no
## se ve.
func sync_with_agent() -> void:
	visible = agent.state != Agent.State.RIDING
	var shift_before: Vector2 = _draw_shift
	_follow_agent()
	var look: int = _look()
	var lying: bool = is_lying()
	if agent.state != _last_state or look != _last_look or lying != _last_lying or _draw_shift != shift_before:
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
	return not _grid.is_walkable(Vector2i(floori(agent.position.x), floori(agent.position.y)), agent.level)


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


## Sigue al agente. Tumbado en una cama, el nodo (y su punto de ordenación) pasa al centro de la
## celda de la almohada (la celda origen de la cama sin girar), esté el agente en esa celda o en la de
## los pies: el cuerpo se dibuja desde ahí, lo que hay delante de esa celda (paredes, muebles) lo tapa
## y, si la celda de los pies queda delante, su colcha le cubre las piernas. En una escalera se dibuja
## a la altura a la que va (`Agent.climb`).
func _follow_agent() -> void:
	var world: Vector2 = IsoProjection.grid_to_world(agent.position)
	_draw_shift = Vector2.ZERO
	if is_lying():
		var bed: PlacedFurniture = _bed_under()
		if bed != null:
			_draw_shift = IsoProjection.grid_to_world(Vector2(_pillow_cell(bed)) + Vector2(0.5, 0.5)) - world
	position = world + _draw_shift - Vector2(0.0, agent.climb * IsoProjection.LEVEL_HEIGHT)


## Punto del mundo en el centro del cuerpo de un huésped tumbado (del color de su ropa; lo miran las
## comprobaciones por píxeles).
func lying_body_point() -> Vector2:
	return position + LYING_CENTER


static func _pillow_cell(bed: PlacedFurniture) -> Vector2i:
	return bed.origin + FurnitureType.rotate_offset(Vector2i.ZERO, bed.type.size, bed.rotation)


func _draw() -> void:
	var style: ArtStyle = ArtStyle.current()
	if is_lying():
		_draw_lying(style)
		return
	draw_colored_polygon(_ellipse(Vector2.ZERO, Vector2(10, 5)), style.shadow)
	if selected:
		var ring: PackedVector2Array = _ellipse(Vector2.ZERO, Vector2(14, 7))
		ring.append(ring[0])
		draw_polyline(ring, style.selection, 2.0)

	var clothes: Color = _body_color()
	var skin: Color = _pick(style.skin_tones, agent.id, Color(0.96, 0.8, 0.66))
	# Piernas y zapatos.
	var trousers: Color = style.trousers if _last_look < 3 else clothes.darkened(0.45)
	for x: float in [-4.5, 1.0]:
		draw_rect(Rect2(x, -LEG_HEIGHT, 3.5, LEG_HEIGHT), trousers)
		draw_rect(Rect2(x - 0.5, -1.5, 4.0, 1.5), style.shoes)
	# Brazos (detrás del torso por los lados) con las manos.
	for x: float in [TORSO.position.x - 2.0, TORSO.end.x]:
		draw_rect(Rect2(x, TORSO.position.y + 1.0, 2.0, 9.0), clothes.darkened(0.12))
		draw_rect(Rect2(x, TORSO.position.y + 10.0, 2.0, 2.0), skin)
	# Torso con el lado derecho en sombra.
	draw_rect(TORSO, clothes)
	draw_rect(Rect2(SHADE_FROM_X, TORSO.position.y, TORSO.end.x - SHADE_FROM_X, TORSO.size.y), clothes.darkened(0.15))
	if _last_look >= 3:
		_draw_uniform(style, clothes)
	draw_rect(TORSO, style.outline, false, 1.0)
	# Cabeza con el pelo por arriba.
	draw_circle(HEAD_CENTER, HEAD_RADIUS, skin)
	if _last_look != 1 and _last_look != 2 and _last_look != 5 and _last_look != 7:
		var hair: Color = _pick(style.hair_colors, agent.id * 7 + 3, Color(0.2, 0.15, 0.1))
		draw_colored_polygon(_half_disc(HEAD_CENTER, HEAD_RADIUS + 0.5), hair)
	draw_arc(HEAD_CENTER, HEAD_RADIUS, 0.0, TAU, 18, style.outline, 1.0)
	_draw_headwear(style)
	if _last_look == 2:
		_draw_suitcase(style)
	if _last_look == 7:
		# La caja con las piezas, delante del cuerpo (como las de los montones).
		PilesLayer.draw_crate(self, CARRIED_CRATE_BASE, CARRIED_CRATE_SCALE)

	if agent.state == Agent.State.BLOCKED:
		var font: Font = ThemeDB.fallback_font
		var mark: Vector2 = HEAD_CENTER + Vector2(-3, -10)
		draw_string_outline(font, mark, "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, style.outline)
		draw_string(font, mark, "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, style.blocked)


## Sombrero de huésped (con cinta) o casco del operario.
func _draw_headwear(style: ArtStyle) -> void:
	var top: float = HEAD_CENTER.y - HEAD_RADIUS
	match _last_look:
		1, 2:
			draw_rect(Rect2(-HEAD_RADIUS - 2.0, top + 1.0, HEAD_RADIUS * 2.0 + 4.0, 2.0), style.hat)
			draw_rect(Rect2(-HEAD_RADIUS + 1.0, top - 3.0, HEAD_RADIUS * 2.0 - 2.0, 4.0), style.hat)
			draw_rect(Rect2(-HEAD_RADIUS + 1.0, top - 0.5, HEAD_RADIUS * 2.0 - 2.0, 1.5), style.hat_band)
		5, 7:
			draw_colored_polygon(_half_disc(HEAD_CENTER + Vector2(0, 0.5), HEAD_RADIUS + 1.0), style.helmet)
			draw_rect(Rect2(-HEAD_RADIUS - 2.0, HEAD_CENTER.y - 0.5, HEAD_RADIUS * 2.0 + 4.0, 1.5), style.helmet.darkened(0.2))


## Maleta con asa junto a la mano derecha.
func _draw_suitcase(style: ArtStyle) -> void:
	var bag := Rect2(TORSO.end.x + 2.0, -10.0, 8.0, 8.0)
	draw_rect(Rect2(bag.position + Vector2(2.5, -2.0), Vector2(3.0, 2.0)), style.bag.darkened(0.3), false, 1.0)
	draw_rect(bag, style.bag)
	draw_rect(Rect2(bag.position + Vector2(0, 3.0), Vector2(bag.size.x, 1.0)), style.bag.darkened(0.25))
	draw_rect(bag, style.outline, false, 1.0)


## Huésped tumbado en la cama: a lo largo de ella, con la cabeza en la almohada (la celda origen sin
## girar) y las piernas bajo una colcha. El centro del cuerpo (LYING_CENTER) es del color de su ropa.
func _draw_lying(style: ArtStyle) -> void:
	var head_dir: Vector2 = _bed_head_direction()
	var center: Vector2 = LYING_CENTER
	if selected:
		var ring: PackedVector2Array = _ellipse(center, Vector2(18, 9))
		ring.append(ring[0])
		draw_polyline(ring, style.selection, 2.0)
	var skin: Color = _pick(style.skin_tones, agent.id, Color(0.96, 0.8, 0.66))
	var clothes: Color = body_color_of(agent)
	# Piernas bajo la colcha (un bulto hacia los pies).
	var legs: PackedVector2Array = _oriented_ellipse(center - head_dir * 14.0, head_dir, 10.0, 5.5)
	draw_colored_polygon(legs, _blanket_color().lightened(0.12))
	legs.append(legs[0])
	draw_polyline(legs, Color(style.outline, 0.6), 1.0)
	# Torso (pijama del color de su ropa).
	var torso: PackedVector2Array = _oriented_ellipse(center - head_dir * 1.0, head_dir, 8.0, 5.5)
	draw_colored_polygon(torso, clothes)
	torso.append(torso[0])
	draw_polyline(torso, style.outline, 1.0)
	# Cabeza sobre la almohada, con el pelo hacia la cabecera.
	var head: Vector2 = center + head_dir * 9.5
	draw_circle(head, HEAD_RADIUS - 0.5, skin)
	draw_circle(head + head_dir * 2.0, HEAD_RADIUS - 2.0, _pick(style.hair_colors, agent.id * 7 + 3, Color(0.2, 0.15, 0.1)))
	draw_arc(head, HEAD_RADIUS - 0.5, 0.0, TAU, 16, style.outline, 1.0)


## Dirección en pantalla (unitaria) de los pies a la cabeza de la cama en que está tumbado; hacia la
## izquierda si no encuentra la cama.
func _bed_head_direction() -> Vector2:
	var bed: PlacedFurniture = _bed_under()
	if bed == null:
		return Vector2(-1, 0)
	var head_cell: Vector2i = _pillow_cell(bed)
	var foot_cell: Vector2i = bed.origin + FurnitureType.rotate_offset(Vector2i(0, bed.type.size.y - 1), bed.type.size, bed.rotation)
	var direction: Vector2 = IsoProjection.grid_to_world(Vector2(head_cell)) - IsoProjection.grid_to_world(Vector2(foot_cell))
	return direction.normalized() if direction.length() > 0.01 else Vector2(-1, 0)


func _bed_under() -> PlacedFurniture:
	if _grid == null:
		return null
	return _grid.get_furniture_at(Vector2i(floori(agent.position.x), floori(agent.position.y)), agent.level)


func _blanket_color() -> Color:
	var bed: PlacedFurniture = _bed_under()
	return bed.type.color if bed != null else Color(0.79, 0.42, 0.42)


## Detalles del uniforme sobre el torso: chaleco y pajarita (recepción), delantal y cofia (limpieza,
## con el cubo al fregar) o peto con bolsillo (operario).
func _draw_uniform(style: ArtStyle, clothes: Color) -> void:
	match _last_look:
		3:
			draw_rect(Rect2(-2.5, TORSO.position.y, 5.0, TORSO.size.y), style.vest)
			var neck := Vector2(0.0, TORSO.position.y + 1.5)
			draw_colored_polygon(PackedVector2Array([neck, neck + Vector2(-3, -1.5), neck + Vector2(-3, 1.5)]), style.tie)
			draw_colored_polygon(PackedVector2Array([neck, neck + Vector2(3, -1.5), neck + Vector2(3, 1.5)]), style.tie)
		4, 6:
			var apron := Rect2(-4.5, TORSO.position.y + 5.0, 9.0, TORSO.size.y - 5.0)
			draw_rect(apron, style.apron)
			draw_rect(Rect2(-1.5, TORSO.position.y, 3.0, 5.0), style.apron)
			draw_rect(apron, style.outline, false, 1.0)
			# Cofia.
			draw_rect(Rect2(-HEAD_RADIUS + 0.5, HEAD_CENTER.y - HEAD_RADIUS - 1.0, HEAD_RADIUS * 2.0 - 1.0, 2.5), style.apron)
			if _last_look == 6:
				# Cubo en el suelo, junto a los pies, mientras limpia.
				var bucket := Rect2(TORSO.end.x + 2.5, -7.0, 8.0, 7.0)
				draw_rect(bucket, style.bucket)
				draw_rect(Rect2(bucket.position, Vector2(bucket.size.x, 1.5)), style.bucket_water)
				draw_rect(bucket, style.outline, false, 1.0)
		5, 7:
			draw_rect(Rect2(-4.0, TORSO.position.y + 4.0, 8.0, TORSO.size.y - 4.0), clothes.darkened(0.25))
			draw_rect(Rect2(-2.0, TORSO.position.y + 6.0, 4.0, 3.0), clothes.darkened(0.4))
			# Tirantes del peto.
			draw_rect(Rect2(-4.0, TORSO.position.y, 1.0, 4.0), clothes.darkened(0.25))
			draw_rect(Rect2(3.0, TORSO.position.y, 1.0, 4.0), clothes.darkened(0.25))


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


static func _pick(colors: Array[Color], index: int, fallback: Color) -> Color:
	return colors[posmod(index, colors.size())] if not colors.is_empty() else fallback


## Media circunferencia de arriba (para el pelo y el casco).
static func _half_disc(center: Vector2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(13):
		var angle: float = PI + PI * float(i) / 12.0
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return points


## Elipse con el semieje `along` en la dirección `direction` (unitaria) y `across` perpendicular, en
## perspectiva isométrica (lo perpendicular, aplastado a la mitad).
static func _oriented_ellipse(center: Vector2, direction: Vector2, along: float, across: float) -> PackedVector2Array:
	var normal := Vector2(-direction.y, direction.x)
	normal = Vector2(normal.x, normal.y * 0.5).normalized()
	var points := PackedVector2Array()
	for i in range(16):
		var angle: float = TAU * float(i) / 16.0
		points.append(center + direction * cos(angle) * along + normal * sin(angle) * across)
	return points


static func _ellipse(center: Vector2, radius: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(16):
		var angle: float = TAU * float(i) / 16.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	return points
