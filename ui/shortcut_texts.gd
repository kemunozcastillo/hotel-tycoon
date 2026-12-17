class_name ShortcutTexts
extends RefCounted
## Los atajos de teclado y ratón del juego, agrupados: la única fuente de la ventana de atajos (F1).
## Si se añade un atajo en `HotelGame._unhandled_key_input`, va también aquí (un test lo comprueba).

const TITLE: String = "Atajos de teclado"


## Grupos `{title: String, rows: Array[PackedStringArray]}`; cada fila es `[tecla, qué hace]`.
static func groups() -> Array[Dictionary]:
	return [
		_group("Cámara", [
			["WASD / flechas", "Mover la cámara"],
			["Botón central", "Arrastrar la cámara"],
			["Rueda", "Acercar y alejar"],
			["RePág / AvPág", "Subir y bajar de planta"],
			["C", "Modo de paredes"],
		]),
		_group("Construcción", [
			["Clic izq. / der.", "Construir / quitar"],
			["Mayús+arrastrar", "Rectángulo de suelo o paredes"],
			["R", "Girar mueble o ascensor"],
			["Ctrl+Z", "Deshacer"],
			["Ctrl+Y / Ctrl+Mayús+Z", "Rehacer"],
			["V", "Al quitar: vender o guardar"],
			["Esc", "Cancelar, soltar o pausa"],
			["Supr", "Eliminar el agente elegido"],
		]),
		_group("Paneles", [
			["F", "Finanzas"],
			["I", "Inventario"],
			["P", "Personal"],
			["O", "Opiniones"],
			["G", "Metas de estrellas"],
			["F1 / ?", "Esta ventana"],
		]),
		_group("Reloj", [
			["Espacio", "Pausar y reanudar"],
			["1 / 2 / 3", "Velocidad"],
		]),
		_group("Partida", [
			["F5", "Guardar"],
			["F9", "Cargar"],
			["Mayús+F9", "Cargar el autoguardado"],
		]),
	]


## Todo en texto plano (para la ventana y las comprobaciones).
static func plain_text() -> String:
	var lines: Array[String] = [TITLE]
	for group: Dictionary in groups():
		lines.append("")
		lines.append(group["title"])
		for row: PackedStringArray in group["rows"]:
			lines.append("%s — %s" % [row[0], row[1]])
	return "\n".join(lines)


static func _group(title: String, rows: Array) -> Dictionary:
	var typed: Array[PackedStringArray] = []
	for row: Array in rows:
		typed.append(PackedStringArray(row))
	return {"title": title, "rows": typed}
