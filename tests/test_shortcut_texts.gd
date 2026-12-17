extends TestCase
## Pruebas de la lista de atajos (`ShortcutTexts`): una sola fuente para la ventana de atajos.


func _all_keys() -> Array[String]:
	var keys: Array[String] = []
	for group: Dictionary in ShortcutTexts.groups():
		for row: PackedStringArray in group["rows"]:
			keys.append(row[0])
	return keys


func test_groups_have_titles_and_rows() -> void:
	var titles: Array[String] = []
	for group: Dictionary in ShortcutTexts.groups():
		titles.append(group["title"])
		assert_false((group["rows"] as Array).is_empty(), group["title"])
		for row: PackedStringArray in group["rows"]:
			assert_eq(row.size(), 2)
	assert_eq(titles, ["Cámara", "Construcción", "Paneles", "Reloj", "Partida"] as Array[String])


func test_every_main_shortcut_is_listed() -> void:
	var text: String = " | ".join(_all_keys())
	for key: String in ["F1", "F5", "F9", "Mayús+F9", "Ctrl+Z", "Ctrl+Y", "RePág", "AvPág", "Espacio", "1 / 2 / 3",
			"F", "I", "P", "O", "G", "V", "C", "R", "Esc", "Supr", "Mayús+arrastrar", "WASD / flechas"]:
		assert_true(_all_keys().has(key) or text.contains(key), "falta %s" % key)


func test_plain_text_lists_everything() -> void:
	var text: String = ShortcutTexts.plain_text()
	assert_true(text.contains("Atajos de teclado"))
	assert_true(text.contains("Ctrl+Z"))
	assert_true(text.contains("Cámara"))
