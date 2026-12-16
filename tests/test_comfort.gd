extends TestCase
## Pruebas del confort de una habitación (suma del de sus muebles) y de las categorías de precio.

const MAP := Vector2i(30, 14)


func test_comfort_sums_all_furniture_in_room() -> void:
	var state := GameState.new(MAP)
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP), 0)
	state.build.build_room(Rect2i(3, 9, 3, 3), 0)
	state.build.place_door(Edge.from_side(Vector2i(3, 9), Edge.Side.NORTH), 0)
	state.build.place_furniture(&"bed", Vector2i(5, 10), 2, 0)
	state.build.place_furniture(&"nightstand", Vector2i(5, 9), 0, 0)
	state.build.place_furniture(&"plant", Vector2i(3, 11), 0, 0)
	state.build.place_furniture(&"plant", Vector2i(10, 10), 0, 0) # fuera
	var room: Room = state.rooms.get_room_at(Vector2i(3, 9), 0)
	assert_eq(RoomFurniture.comfort(room, state.grid), 4)


func test_comfort_levels_from_json() -> void:
	var bedroom: RoomType = RoomTypeCatalog.load_default().get_type(&"bedroom")
	assert_true(bedroom.comfort_level_for(3) == null)
	assert_eq(bedroom.comfort_level_for(4).name, "Cómoda")
	assert_eq(bedroom.comfort_level_for(9).stay_bonus, 25)
	assert_eq(bedroom.next_comfort_level(4).name, "Lujosa")
	assert_true(bedroom.next_comfort_level(9) == null)
	assert_eq(bedroom.next_comfort_level(0).name, "Cómoda")


func test_stay_price_includes_level_bonus() -> void:
	var state: GameState = HotelFixture.build(1)
	var room: Room = HotelFixture.bedroom(state, 0)
	assert_eq(state.economy.stay_price_of(room), 40)
	# Cama (1) + mesilla (2) + planta (1) = 4: Cómoda.
	state.build.place_furniture(&"bed", Vector2i(5, 9), 2, 0)
	state.build.place_furniture(&"nightstand", Vector2i(3, 10), 0, 0)
	state.build.place_furniture(&"plant", Vector2i(3, 9), 0, 0)
	assert_eq(RoomFurniture.comfort(room, state.grid), 4)
	assert_eq(state.economy.stay_price_of(room), 50)
	# La sala es pequeña: se sube el confort de la planta (1 -> 6) para llegar a 9: Lujosa.
	state.furniture.get_type(&"plant").comfort = 6
	assert_eq(RoomFurniture.comfort(room, state.grid), 9)
	assert_eq(state.economy.stay_price_of(room), 65)


func test_comfort_levels_must_increase() -> void:
	var catalog := RoomTypeCatalog.parse("""{"room_types": [
		{"id": "x", "name": "X", "comfort_levels": [
			{"name": "A", "min_comfort": 5, "stay_bonus": 1}, {"name": "B", "min_comfort": 3, "stay_bonus": 2}]}]}""")
	assert_false(catalog.has_type(&"x"))
	assert_eq(catalog.warnings.size(), 1)
