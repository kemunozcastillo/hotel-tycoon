extends TestCase
## Pruebas de los textos de las estrellas (botón, panel de metas y avisos), sin dibujar nada.


func _goal(data: Dictionary) -> StarGoal:
	var errors: Array[String] = []
	var goal: StarGoal = StarGoal.from_dict(data, errors)
	assert_eq(errors.size(), 0, str(errors))
	return goal


func _line(data: Dictionary, value: float, done: bool = false) -> String:
	return StarTexts.goal_line(_goal(data), value, done, RoomTypeCatalog.load_default(), StaffRules.load_default())


func test_button_text() -> void:
	assert_eq(StarTexts.button_text(2, 5), "★★☆☆☆  [G]")
	assert_eq(StarTexts.button_text(0, 5), "☆☆☆☆☆  [G]")
	assert_eq(StarTexts.button_text(5, 5), "★★★★★  [G]")


func test_title() -> void:
	assert_eq(StarTexts.title(0, 5), "Hotel sin estrellas")
	assert_eq(StarTexts.title(1, 5), "Hotel de 1 estrella")
	assert_eq(StarTexts.title(3, 5), "Hotel de 3 estrellas")


func test_goal_lines_by_kind() -> void:
	assert_eq(_line({"kind": "operational_rooms", "room_type": "bedroom", "target": 6}, 4.0),
			"○ Habitaciones «Dormitorio» operativas: 4/6")
	assert_eq(_line({"kind": "operational_rooms", "room_type": "bedroom", "target": 6, "text": "Dormitorios operativos"}, 4.0),
			"○ Dormitorios operativos: 4/6")
	assert_eq(_line({"kind": "staff_count", "staff_type": "receptionist", "target": 1}, 0.0),
			"○ Recepcionista: 0/1 contratados")
	assert_eq(_line({"kind": "guests_served", "target": 10}, 3.0), "○ Huéspedes atendidos: 3/10")
	assert_eq(_line({"kind": "reputation", "target": 6}, 5.84), "○ Reputación: 5,8 / 6,0")
	assert_eq(_line({"kind": "reputation", "target": 5.5}, 5.46), "○ Reputación: 5,4 / 5,5",
			"el valor no se redondea hacia arriba: no parece cumplida sin estarlo")
	assert_eq(_line({"kind": "day_income", "target": 400}, 320.0),
			"○ Mejor día de ingresos: %s / %s" % [MoneyTexts.format(320), MoneyTexts.format(400)])
	assert_eq(_line({"kind": "comfort_rooms", "comfort_level": "Cómoda", "target": 1}, 0.0),
			"○ Dormitorios Cómoda o mejor: 0/1")
	assert_eq(_line({"kind": "reception_reachable", "target": 1}, 0.0), "○ Una puerta une la recepción con la acera")
	assert_eq(_line({"kind": "reception_reachable", "target": 1}, 1.0, true), "✓ Una puerta une la recepción con la acera")
	assert_eq(_line({"kind": "guests_served", "target": 1}, 1.0, true), "✓ Huéspedes atendidos: 1/1")


func test_goal_completed_notice() -> void:
	var goal: StarGoal = _goal({"kind": "operational_rooms", "room_type": "reception", "target": 1, "text": "Recepción operativa"})
	assert_eq(StarTexts.goal_completed_notice(goal, RoomTypeCatalog.load_default(), StaffRules.load_default()),
			"Meta cumplida: Recepción operativa: 1/1")


func test_star_earned_notice() -> void:
	var catalog: FurnitureCatalog = FurnitureCatalog.load_default()
	var wardrobe: Array[FurnitureType] = [catalog.get_type(&"wardrobe")]
	assert_eq(StarTexts.star_earned_notice(3, wardrobe, 1000, 5),
			"¡Tu hotel ya tiene ★★★! Desbloqueado: Armario. Premio: %s" % MoneyTexts.signed(1000))
	assert_eq(StarTexts.star_earned_notice(1, [] as Array[FurnitureType], 0, 5), "¡Tu hotel ya tiene ★!")
	assert_eq(StarTexts.star_earned_notice(5, [] as Array[FurnitureType], 2500, 5),
			"¡Hotel de 5 estrellas! Premio: %s" % MoneyTexts.signed(2500))


func test_unlocked_by() -> void:
	var catalog: FurnitureCatalog = FurnitureCatalog.load_default()
	var names: Array[String] = []
	for type: FurnitureType in StarTexts.unlocked_by(2, catalog):
		names.append(type.display_name)
	assert_eq(names, ["Mesilla", "Alfombra"] as Array[String], "en el orden del catálogo")
	assert_eq(StarTexts.unlocked_by(1, catalog).size(), 0)
	assert_eq(StarTexts.furniture_list(StarTexts.unlocked_by(2, catalog)), "Mesilla, Alfombra")


func test_stars_panel_lists_the_next_star() -> void:
	var state := GameState.new_hotel_game()
	var panel := StarsPanel.new()
	panel.setup(state.stars, state.furniture, state.room_types, state.staff_rules)
	panel.set_open(true)
	var text: String = panel.get_plain_text()
	assert_true(text.contains("Hotel sin estrellas"), text)
	assert_true(text.contains("Siguiente: ★ Primeros pasos"), text)
	assert_true(text.contains("○ Recepción operativa: 0/1"), text)
	assert_true(text.contains("Premio: %s" % MoneyTexts.signed(300)), text)
	state.stars.debug_set_stars(1)
	panel.set_open(true)
	text = panel.get_plain_text()
	assert_true(text.contains("Desbloquea: Mesilla, Alfombra"), text)
	state.stars.debug_set_stars(5)
	panel.set_open(true)
	assert_true(panel.get_plain_text().contains("¡Hotel de 5 estrellas! Has cumplido todas las metas"),
			panel.get_plain_text())
	panel.free()


func test_stars_button_follows_the_progress() -> void:
	var state := GameState.new_hotel_game()
	var button := StarsButton.new()
	button.setup(state.stars)
	assert_true(button.visible)
	assert_eq(button.text, "☆☆☆☆☆  [G]")
	state.stars.debug_complete_goals()
	state.stars.update()
	assert_eq(button.text, "★☆☆☆☆  [G]", "se refresca con star_earned")
	button.free()
	var hidden := StarsButton.new()
	hidden.setup(GameState.new().stars)
	assert_false(hidden.visible, "oculto sin progreso por estrellas")
	hidden.free()
