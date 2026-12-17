extends TestCase
## Pruebas del confort de una habitación (cada tipo de mueble una vez) y de las categorías de precio.
## El desglose completo (tamaño y baño propio) se prueba en test_room_comfort.gd.

const MAP := Vector2i(30, 14)


func test_comfort_counts_the_furniture_in_the_room() -> void:
	var state := GameState.new(MAP)
	state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, MAP), 0)
	state.build.build_room(Rect2i(3, 9, 3, 3), 0)
	state.build.place_door(Edge.from_side(Vector2i(3, 9), Edge.Side.NORTH), 0)
	state.build.place_furniture(&"bed", Vector2i(5, 10), 2, 0)
	state.build.place_furniture(&"nightstand", Vector2i(5, 9), 0, 0)
	state.build.place_furniture(&"plant", Vector2i(3, 11), 0, 0)
	state.build.place_furniture(&"plant", Vector2i(10, 10), 0, 0) # fuera
	var room: Room = state.rooms.get_room_at(Vector2i(3, 9), 0)
	assert_eq(RoomComfort.of(room, null, state.grid, state.rooms, false), 4, "la planta de fuera no cuenta")


func test_comfort_levels_from_json() -> void:
	var bedroom: RoomType = RoomTypeCatalog.load_default().get_type(&"bedroom")
	assert_true(bedroom.comfort_level_for(5) == null)
	assert_eq(bedroom.comfort_level_for(6).name, "Cómoda")
	assert_eq(bedroom.comfort_level_for(6).stay_bonus, 6)
	assert_eq(bedroom.comfort_level_for(13).stay_bonus, 15)
	assert_eq(bedroom.next_comfort_level(6).name, "Lujosa")
	assert_true(bedroom.next_comfort_level(13) == null)
	assert_eq(bedroom.next_comfort_level(0).name, "Cómoda")


func test_stay_price_includes_level_bonus() -> void:
	var state: GameState = HotelFixture.build(1)
	var room: Room = HotelFixture.bedroom(state, 0)
	var base: int = state.room_types.get_type(&"bedroom").stay_price
	assert_eq(state.economy.stay_price_of(room), base)
	var type: RoomType = state.rooms.get_type_of(room)
	# Cama (1) + mesilla (2) + planta (1) = 4: aún Básica (Cómoda pide 6).
	assert_true(state.build.place_furniture(&"nightstand", Vector2i(3, 10), 0, 0))
	assert_true(state.build.place_furniture(&"plant", Vector2i(3, 9), 0, 0))
	assert_eq(RoomComfort.of(room, type, state.grid, state.rooms, false), 4)
	assert_eq(state.economy.stay_price_of(room), base)
	# La sala es mínima (sin puntos por tamaño): se sube el confort de la planta para llegar.
	state.furniture.get_type(&"plant").comfort = 3
	assert_eq(RoomComfort.of(room, type, state.grid, state.rooms, false), 6)
	assert_eq(state.economy.stay_price_of(room), base + type.comfort_levels[0].stay_bonus, "Cómoda")
	state.furniture.get_type(&"plant").comfort = 10
	assert_eq(RoomComfort.of(room, type, state.grid, state.rooms, false), 13)
	assert_eq(state.economy.stay_price_of(room), base + type.comfort_levels[1].stay_bonus, "Lujosa")


func test_comfort_levels_must_increase() -> void:
	var catalog := RoomTypeCatalog.parse("""{"room_types": [
		{"id": "x", "name": "X", "comfort_levels": [
			{"name": "A", "min_comfort": 5, "stay_bonus": 1}, {"name": "B", "min_comfort": 3, "stay_bonus": 2}]}]}""")
	assert_false(catalog.has_type(&"x"))
	assert_eq(catalog.warnings.size(), 1)
