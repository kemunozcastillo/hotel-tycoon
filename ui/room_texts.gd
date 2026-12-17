class_name RoomTexts
extends RefCounted
## Textos en español de las habitaciones, sus requisitos y sus problemas. Funciones puras,
## compartidas por el panel de información y las etiquetas del mapa.

const OK_COLOR: String = "#7bd88f"
const FAIL_COLOR: String = "#ff8a6b"


## Tamaño legible: "ancho×alto" si es rectangular, si no, el número de celdas.
static func size_text(room: Room) -> String:
	if room.is_rectangular():
		var size: Vector2i = room.get_bounds().size
		return "%d×%d" % [size.x, size.y]
	return "%d celdas" % room.get_area()


## Motivo corto por el que un requisito no se cumple (para la etiqueta del mapa).
static func problem_text(check: RoomCheck) -> String:
	match check.kind:
		RoomCheck.Kind.MIN_AREA:
			return "Muy pequeña (%d de %d celdas)" % [check.actual, check.required]
		RoomCheck.Kind.MAX_AREA:
			return "Demasiado grande (%d de %d celdas)" % [check.actual, check.required]
		RoomCheck.Kind.MIN_SHORT_SIDE:
			return "Demasiado estrecha (lado %d, mín. %d)" % [check.actual, check.required]
		RoomCheck.Kind.MIN_DOORS:
			if check.required == 1:
				return "Falta puerta"
			return "Faltan puertas (%d de %d)" % [check.actual, check.required]
		RoomCheck.Kind.COMPLETE_FLOOR:
			if check.actual == 1:
				return "Falta suelo (1 celda)"
			return "Falta suelo (%d celdas)" % check.actual
		RoomCheck.Kind.REQUIRED_FURNITURE:
			var furniture_label: String = check.furniture_name.to_lower()
			if check.present == 0:
				return "Falta %s" % furniture_label
			if check.staff_side_blocked:
				return "%s: no se llega detrás" % check.furniture_name
			if check.furniture_feminine:
				return "No se llega a la %s" % furniture_label
			return "No se llega al %s" % furniture_label
	return ""


## Descripción del requisito con lo que tiene la habitación (para el panel).
static func requirement_text(check: RoomCheck) -> String:
	match check.kind:
		RoomCheck.Kind.MIN_AREA:
			return "Área mínima: %d celdas (tiene %d)" % [check.required, check.actual]
		RoomCheck.Kind.MAX_AREA:
			return "Área máxima: %d celdas (tiene %d)" % [check.required, check.actual]
		RoomCheck.Kind.MIN_SHORT_SIDE:
			return "Lado corto mínimo: %d (tiene %d)" % [check.required, check.actual]
		RoomCheck.Kind.MIN_DOORS:
			return "Puertas: mínimo %d (tiene %d)" % [check.required, check.actual]
		RoomCheck.Kind.COMPLETE_FLOOR:
			if check.passed:
				return "Suelo completo"
			if check.actual == 1:
				return "Suelo completo (falta 1 celda)"
			return "Suelo completo (faltan %d celdas)" % check.actual
		RoomCheck.Kind.REQUIRED_FURNITURE:
			var text: String = "%s: %d/%d" % [check.furniture_name, check.actual, check.required]
			if check.staff_side_blocked:
				text += " (no se llega detrás)"
			return text
	return ""


## Líneas de la etiqueta flotante de una habitación. Sin tipo: solo el tamaño (y el aviso de
## suelo). Con tipo: el nombre y el tamaño, y el primer problema si no cumple los requisitos.
static func label_lines(room: Room, type: RoomType, status: RoomStatus) -> Array[String]:
	var lines: Array[String] = []
	if type == null:
		var text: String = size_text(room)
		if not room.has_complete_floor:
			text += " · falta suelo"
		lines.append(text)
		return lines
	lines.append("%s %s" % [type.display_name, size_text(room)])
	var failed: RoomCheck = status.get_first_failed() if status != null else null
	if failed != null:
		lines.append(problem_text(failed))
	return lines


## Línea de ocupación de un dormitorio: quién lo ocupa o que está libre.
static func occupancy_line(occupant_id: int) -> String:
	if occupant_id == 0:
		return "Libre"
	return "Ocupado por el huésped %d" % occupant_id


## Línea de una recepción: quién la atiende (ya en el mostrador), quién va de camino o que no hay nadie.
static func desk_line(receptionist_name: String, staffed: bool) -> String:
	if receptionist_name.is_empty():
		return "Sin recepcionista"
	if staffed:
		return "Atendida por %s" % receptionist_name
	return "%s va al mostrador" % receptionist_name


## Línea de un dormitorio sobre su baño propio (con lo que suma al precio, si suma algo).
static func private_bath_line(has_private_bath: bool, bonus: int) -> String:
	if not has_private_bath:
		return "Baño propio: no"
	if bonus > 0:
		return "Baño propio: sí (+%s)" % MoneyTexts.format(bonus)
	return "Baño propio: sí"


## Qué clase de baño es ("" si no es un baño operativo).
static func bath_kind_line(kind: BathroomFinder.Kind) -> String:
	match kind:
		BathroomFinder.Kind.PRIVATE:
			return "Privado del dormitorio"
		BathroomFinder.Kind.PUBLIC:
			return "Compartido"
		BathroomFinder.Kind.BETWEEN_BEDROOMS:
			return "Entre dormitorios"
	return ""


## Quién usa el baño ahora.
static func bath_use_line(user_id: int) -> String:
	return "Libre" if user_id == 0 else "En uso por el huésped %d" % user_id


## Línea de limpieza de un dormitorio.
static func cleanliness_line(dirty: bool) -> String:
	return "Sucio (esperando limpieza)" if dirty else "Limpio"


## Línea de confort de una habitación: total con su desglose (las partes que no son 0), nivel
## actual con su extra y el siguiente (si el tipo tiene niveles).
static func comfort_line(breakdown: RoomComfort.Breakdown, type: RoomType) -> String:
	var comfort: int = breakdown.total()
	var text: String = "Confort %d" % comfort
	var parts: PackedStringArray = []
	if breakdown.furniture != 0:
		parts.append("muebles %d" % breakdown.furniture)
	if breakdown.size != 0:
		parts.append("tamaño %d" % breakdown.size)
	if breakdown.bath != 0:
		parts.append("baño propio %d" % breakdown.bath)
	if not parts.is_empty():
		text += " (%s)" % " · ".join(parts)
	if type == null or type.comfort_levels.is_empty():
		return text
	text += " · "
	var level: RoomType.ComfortLevel = type.comfort_level_for(comfort)
	if level == null:
		text += "Básica"
	else:
		text += "%s (+%s)" % [level.name, MoneyTexts.format(level.stay_bonus)]
	var next: RoomType.ComfortLevel = type.next_comfort_level(comfort)
	if next != null:
		text += " · %s con %d" % [next.name, next.min_comfort]
	return text


## Contenido del panel de información en BBCode.
static func panel_bbcode(room: Room, type: RoomType, status: RoomStatus) -> String:
	var title: String = "Sin tipo" if type == null else type.display_name
	var text: String = "[b]%s[/b]  %s (%d celdas)" % [title, size_text(room), room.get_area()]
	if type == null:
		return text + "\n[i]Elige un tipo en la barra y haz clic en la habitación.[/i]"
	for check: RoomCheck in status.checks:
		var mark: String = "[color=%s]OK[/color]" % OK_COLOR if check.passed else "[color=%s]NO[/color]" % FAIL_COLOR
		text += "\n%s  %s" % [mark, requirement_text(check)]
	if status.is_operational():
		text += "\n[color=%s]Operativa[/color]" % OK_COLOR
	else:
		text += "\n[color=%s]No operativa[/color]" % FAIL_COLOR
	return text
