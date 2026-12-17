class_name StarTexts
extends RefCounted
## Textos en español de las estrellas: botón, panel de metas y avisos. Funciones puras.

const FULL_STAR: String = "★"
const EMPTY_STAR: String = "☆"
const DONE_MARK: String = "✓ "
const PENDING_MARK: String = "○ "


## «★★☆☆☆»: las ganadas llenas y el resto vacías.
static func stars_row(stars: int, max_stars: int) -> String:
	return FULL_STAR.repeat(maxi(stars, 0)) + EMPTY_STAR.repeat(maxi(max_stars - stars, 0))


## Texto del botón: «★★☆☆☆  [G]».
static func button_text(stars: int, max_stars: int) -> String:
	return "%s  [G]" % stars_row(stars, max_stars)


## «Hotel sin estrellas», «Hotel de 1 estrella», «Hotel de 3 estrellas».
static func title(stars: int, _max_stars: int) -> String:
	if stars <= 0:
		return "Hotel sin estrellas"
	if stars == 1:
		return "Hotel de 1 estrella"
	return "Hotel de %d estrellas" % stars


## Una meta con su marca (✓ tachada, ○ pendiente) y su progreso.
static func goal_line(goal: StarGoal, value: float, done: bool, room_types: RoomTypeCatalog,
		staff_rules: StaffRules) -> String:
	return (DONE_MARK if done else PENDING_MARK) + goal_text(goal, value, room_types, staff_rules)


## Una meta con su progreso, sin marca: «Dormitorios operativos: 4/6», «Reputación: 5,8 / 6,0». Usa
## el `text` de la meta si lo trae; si no, uno por defecto según su tipo.
static func goal_text(goal: StarGoal, value: float, room_types: RoomTypeCatalog,
		staff_rules: StaffRules) -> String:
	var counts: String = "%d/%d" % [floori(value), floori(goal.target)]
	match goal.kind:
		StarGoal.Kind.RECEPTION_REACHABLE:
			return _label(goal, "Una puerta une la recepción con la acera")
		StarGoal.Kind.OPERATIONAL_ROOMS:
			var type: RoomType = room_types.get_type(goal.room_type) if room_types != null else null
			var room_name: String = type.display_name if type != null else str(goal.room_type)
			return "%s: %s" % [_label(goal, "Habitaciones «%s» operativas" % room_name), counts]
		StarGoal.Kind.STAFF_COUNT:
			if not goal.text.is_empty():
				return "%s: %s" % [goal.text, counts]
			var staff: StaffType = staff_rules.get_type(goal.staff_type) if staff_rules != null else null
			var staff_name: String = staff.display_name if staff != null else str(goal.staff_type)
			return "%s: %s contratados" % [staff_name, counts]
		StarGoal.Kind.GUESTS_SERVED:
			return "%s: %s" % [_label(goal, "Huéspedes atendidos"), counts]
		StarGoal.Kind.REPUTATION:
			# El valor medido se trunca (no se redondea): 5,46 no debe parecer 5,5 cumplido.
			return "%s: %s / %s" % [_label(goal, "Reputación"), _decimal(floorf(value * 10.0) / 10.0),
					_decimal(goal.target)]
		StarGoal.Kind.DAY_INCOME:
			return "%s: %s / %s" % [_label(goal, "Mejor día de ingresos"), MoneyTexts.format(floori(value)),
					MoneyTexts.format(floori(goal.target))]
		StarGoal.Kind.COMFORT_ROOMS:
			return "%s: %s" % [_label(goal, "Dormitorios %s o mejor" % goal.comfort_level), counts]
	return ""


## «Meta cumplida: Recepción operativa: 1/1».
static func goal_completed_notice(goal: StarGoal, room_types: RoomTypeCatalog, staff_rules: StaffRules) -> String:
	return "Meta cumplida: %s" % goal_text(goal, goal.target, room_types, staff_rules)


## «¡Tu hotel ya tiene ★★★! Desbloqueado: Armario. Premio: +1.000 €» (sin desbloqueos ni premio se
## omiten esas partes; con todas las estrellas empieza por «¡Hotel de 5 estrellas!»).
static func star_earned_notice(stars: int, unlocked: Array[FurnitureType], reward: int, max_stars: int) -> String:
	var parts: PackedStringArray = []
	if stars >= max_stars:
		parts.append("¡Hotel de %d estrellas!" % stars)
	else:
		parts.append("¡Tu hotel ya tiene %s!" % FurnitureTexts.stars_text(stars))
	if not unlocked.is_empty():
		parts.append("Desbloqueado: %s." % furniture_list(unlocked))
	if reward > 0:
		parts.append("Premio: %s" % MoneyTexts.signed(reward))
	return " ".join(parts)


## Los muebles que desbloquea esa estrella (los que piden justo esas), en el orden del catálogo.
static func unlocked_by(star: int, furniture: FurnitureCatalog) -> Array[FurnitureType]:
	var result: Array[FurnitureType] = []
	for type: FurnitureType in furniture.get_types():
		if type.required_stars == star:
			result.append(type)
	return result


## «Mesilla, Alfombra».
static func furniture_list(types: Array[FurnitureType]) -> String:
	var names: PackedStringArray = []
	for type: FurnitureType in types:
		names.append(type.display_name)
	return ", ".join(names)


static func _label(goal: StarGoal, default_text: String) -> String:
	return goal.text if not goal.text.is_empty() else default_text


## Un decimal con coma: «5,8».
static func _decimal(value: float) -> String:
	return ("%.1f" % value).replace(".", ",")
