class_name HelpTexts
extends RefCounted
## Textos de las ayudas al pasar el ratón por los botones del HUD, con su atajo entre corchetes.


## Qué hace una herramienta de la barra y cómo se usa con el ratón.
static func tool_tip(build_tool: BuildController.Tool) -> String:
	match build_tool:
		BuildController.Tool.FLOOR:
			return "Suelo: izq. pinta, der. quita (arrastrando). Con Mayús al empezar, un rectángulo"
		BuildController.Tool.WALL:
			return "Pared: izq. pone, der. quita (arrastrando por las aristas). Con Mayús, el perímetro de un rectángulo"
		BuildController.Tool.DOOR:
			return "Puerta: izq. pone una puerta en la arista, der. la quita"
		BuildController.Tool.ROOM:
			return "Habitación: arrastra un rectángulo y crea suelo y paredes; der. la derriba"
		BuildController.Tool.AGENT:
			return "Agente (pruebas): izq. crea o selecciona, der. lo envía a una celda, Supr lo elimina"
	return ""


## «Asignar tipo: Dormitorio» con sus requisitos (área, lado, puertas, muebles).
static func room_type_tip(type: RoomType, furniture: FurnitureCatalog) -> String:
	var lines: Array[String] = ["Asignar tipo: %s (izq. asigna, der. quita)" % type.display_name]
	var size: String = "Área: %d celdas o más" % type.min_area
	if type.max_area > 0:
		size = "Área: de %d a %d celdas" % [type.min_area, type.max_area]
	if type.min_short_side > 1:
		size += ", lado mínimo %d" % type.min_short_side
	lines.append(size)
	if type.min_doors > 0:
		lines.append("Puertas: %d o más" % type.min_doors)
	var needed: Array[String] = []
	var ids: Array = type.required_furniture.keys()
	ids.sort()
	for id: StringName in ids:
		var piece: FurnitureType = furniture.get_type(id) if furniture != null else null
		var label: String = piece.display_name if piece != null else String(id)
		needed.append("%s ×%d" % [label, int(type.required_furniture[id])])
	if not needed.is_empty():
		lines.append("Muebles: %s" % ", ".join(needed))
	return "\n".join(lines)


## Un mueble: tamaño, precio y confort, o las estrellas que pide si está bloqueado.
static func furniture_tip(type: FurnitureType, unlocked: bool) -> String:
	if not unlocked:
		return "%s: %s" % [type.display_name, FurnitureTexts.locked_text(type.required_stars)]
	var text: String = "Colocar: %s · %d×%d · %s" % [type.display_name, type.size.x, type.size.y,
			MoneyTexts.format(type.price)]
	if type.comfort > 0:
		text += " · confort +%d" % type.comfort
	return text + "\nIzq.: colocar   Der.: quitar   R: girar"


## Un modelo de ascensor: capacidad, velocidad y precio por planta, o lo que pide si está bloqueado.
static func elevator_tip(type: ElevatorType, unlocked: bool) -> String:
	if not unlocked:
		return "%s: %s" % [type.display_name, FurnitureTexts.locked_text(type.required_stars)]
	var text: String = "%s · %d personas · %s plantas/min · %s €/planta" % [type.display_name, type.capacity,
			String.num(type.speed, 1).replace(".", ","), MoneyTexts.format(type.price_per_level).trim_suffix(" €")]
	if type.staff_only:
		text += " · solo personal"
	return text + "\nIzq.: construir esta planta   Der.: quitarla   R: girar la puerta"


## La ayuda de Deshacer (`undoing`) o Rehacer con lo que haría: «Deshacer [Ctrl+Z]: 3 suelos (+30 €)».
static func undo_tip(preview: BuildCommands.UndoResult, undoing: bool) -> String:
	var head: String = "Deshacer [Ctrl+Z]" if undoing else "Rehacer [Ctrl+Y]"
	if preview.reason == BuildCommands.REASON_NOTHING_TO_UNDO or preview.reason == BuildCommands.REASON_NOTHING_TO_REDO:
		return "%s: %s" % [head, preview.reason.to_lower()]
	var text: String = "%s: %s" % [head, preview.description]
	if not preview.reason.is_empty():
		return text + " (%s)" % preview.reason.to_lower()
	if preview.net_money != 0:
		text += " (%s)" % MoneyTexts.signed(preview.net_money)
	return text


## «Personal [P]».
static func panel_tip(title: String, key: String) -> String:
	return "%s [%s]" % [title, key]
