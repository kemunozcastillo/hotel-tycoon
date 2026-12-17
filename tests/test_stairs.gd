extends TestCase
## La escalera: un mueble de 1x2 que une una planta con la de encima. Ocupa su huella en las dos
## plantas, se entra por su punto de uso abajo y se sale por `climb.exit` arriba.

const STAIRS: StringName = &"stairs"
const ORIGIN := Vector2i(5, 5) # huella (5,5) y (5,6); entrada (5,7) abajo; salida (5,4) arriba


## Dos plantas con suelo en un rectángulo de 10x10.
func _two_levels() -> GameState:
	var state := GameState.new(Vector2i(16, 16))
	state.grid.add_level(1)
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), 0)
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), 1)
	return state


func _type(state: GameState) -> FurnitureType:
	return state.furniture.get_type(STAIRS)


func test_stairs_type_reads_its_exit() -> void:
	var type: FurnitureType = FurnitureCatalog.load_default().get_type(STAIRS)
	assert_true(type != null)
	assert_true(type.has_climb)
	assert_eq(type.climb_exit, Vector2i(0, -1))
	assert_eq(type.exit_cell(ORIGIN, 0), ORIGIN + Vector2i(0, -1))
	assert_eq(type.use_cells(ORIGIN, 0), [ORIGIN + Vector2i(0, 2)] as Array[Vector2i])
	assert_eq(type.exit_cell(ORIGIN, 1), ORIGIN + Vector2i(2, 0), "girada: se sale por el otro extremo")
	assert_eq(type.price, 120)
	assert_false(FurnitureCatalog.load_default().get_type(&"bed").has_climb)


func test_a_bad_climb_is_rejected() -> void:
	var errors: Array[String] = []
	var type := FurnitureType.from_dict({"id": "x", "name": "X", "size": [1, 2], "climb": {"exit": [0, 1]}}, errors)
	assert_true(type == null, "la salida dentro de la huella")
	errors.clear()
	type = FurnitureType.from_dict({"id": "x", "name": "X", "size": [1, 2], "climb": "arriba"}, errors)
	assert_true(type == null, "climb mal formado")


func test_stairs_occupy_both_levels() -> void:
	var state := _two_levels()
	assert_true(state.build.place_furniture(STAIRS, ORIGIN, 0, 0))
	var stairs: PlacedFurniture = state.grid.get_furniture_at(ORIGIN, 0)
	assert_true(stairs != null and stairs.has_climb())
	assert_eq(stairs.upper_level(), 1)
	assert_eq(stairs.exit_cell(), Vector2i(5, 4))
	assert_eq(stairs.entry_cell(), Vector2i(5, 7))
	assert_true(state.grid.get_furniture_at(Vector2i(5, 6), 1) == stairs, "el hueco de arriba")
	assert_false(state.grid.is_walkable(Vector2i(5, 6), 1))
	assert_true(state.grid.is_walkable(Vector2i(5, 4), 1), "la salida se pisa")
	assert_eq(state.grid.get_furniture_list(1).size(), 0)
	assert_eq(state.grid.get_upper_parts(1), [stairs] as Array[PlacedFurniture])
	assert_eq(state.grid.get_stairs(), [stairs] as Array[PlacedFurniture])
	assert_true(state.grid.get_stairs_exiting_at(Vector2i(5, 4), 1) == stairs)
	assert_true(state.grid.get_stairs_exiting_at(Vector2i(5, 4), 0) == null)
	assert_true(state.build.remove_furniture(stairs.id))
	assert_true(state.grid.get_furniture_at(Vector2i(5, 6), 1) == null, "quitarla libera las dos plantas")


func test_stairs_need_a_level_and_floor_above() -> void:
	var state := GameState.new(Vector2i(16, 16))
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), 0)
	assert_eq(state.build.placement_problem(_type(state), ORIGIN, 0, 0), FurniturePlacement.Problem.NO_UPPER_LEVEL)
	state.grid.add_level(1)
	assert_eq(state.build.placement_problem(_type(state), ORIGIN, 0, 0), FurniturePlacement.Problem.NO_UPPER_FLOOR)
	state.build.place_floor(Vector2i(5, 5), 1)
	state.build.place_floor(Vector2i(5, 6), 1)
	assert_eq(state.build.placement_problem(_type(state), ORIGIN, 0, 0), FurniturePlacement.Problem.NO_UPPER_FLOOR,
			"falta el suelo de la salida")
	state.build.place_floor(Vector2i(5, 4), 1)
	assert_eq(state.build.placement_problem(_type(state), ORIGIN, 0, 0), FurniturePlacement.Problem.NONE)
	state.build.place_wall(Edge.new(Vector2i(5, 5), Edge.Axis.X), 1) # entre la salida y la huella
	assert_eq(state.build.placement_problem(_type(state), ORIGIN, 0, 0), FurniturePlacement.Problem.EXIT_BLOCKED)
	state.build.remove_wall(Edge.new(Vector2i(5, 5), Edge.Axis.X), 1)
	state.build.place_furniture(&"wardrobe", Vector2i(5, 4), 0, 1)
	assert_eq(state.build.placement_problem(_type(state), ORIGIN, 0, 0), FurniturePlacement.Problem.EXIT_BLOCKED)


func test_upper_part_counts_as_occupied() -> void:
	var state := _two_levels()
	state.build.place_furniture(&"plant", Vector2i(5, 6), 0, 1)
	assert_eq(state.build.placement_problem(_type(state), ORIGIN, 0, 0), FurniturePlacement.Problem.OCCUPIED)
	state.build.remove_furniture(state.grid.get_furniture_at(Vector2i(5, 6), 1).id)
	assert_true(state.build.place_furniture(STAIRS, ORIGIN, 0, 0))
	var wardrobe: FurnitureType = state.furniture.get_type(&"wardrobe")
	assert_eq(state.build.placement_problem(wardrobe, Vector2i(5, 4), 0, 1), FurniturePlacement.Problem.COVERS_SPOT,
			"no se tapa la salida")
	assert_eq(state.build.placement_problem(wardrobe, Vector2i(5, 6), 0, 1), FurniturePlacement.Problem.OCCUPIED)
	assert_eq(state.build.placement_problem(state.furniture.get_type(&"rug"), Vector2i(5, 4), 0, 1),
			FurniturePlacement.Problem.NONE, "la alfombra sí")


func test_removing_floor_above_removes_stairs() -> void:
	var state := _two_levels()
	state.inventory.removal_mode = Inventory.RemovalMode.SELL
	state.build.place_furniture(STAIRS, ORIGIN, 0, 0)
	var plan: Array[BuildOp] = state.build.plan_remove_floor(Vector2i(5, 6), 1)
	assert_eq(plan.size(), 2)
	assert_true(plan[0].is_furniture, "la escalera antes que el suelo")
	state.build.execute(plan)
	assert_true(state.grid.get_furniture_at(ORIGIN, 0) == null)
	state.build.place_floor(Vector2i(5, 6), 1)
	state.build.place_furniture(STAIRS, ORIGIN, 0, 0)
	plan = state.build.plan_remove_floor(Vector2i(5, 4), 1)
	assert_eq(plan.size(), 2, "también al quitar el suelo de la salida")
	assert_true(plan[0].is_furniture)


func test_rooms_above_are_told_about_stairs() -> void:
	var state := _two_levels()
	state.build.build_room(Rect2i(Vector2i(3, 3), Vector2i(5, 6)), 1)
	state.rooms.refresh()
	var upper: Room = state.rooms.get_room_at(Vector2i(5, 6), 1)
	var changed: Array[int] = []
	state.rooms.room_changed.connect(func(room: Room) -> void: changed.append(room.id))
	state.build.place_furniture(STAIRS, ORIGIN, 0, 0)
	state.rooms.refresh()
	assert_true(changed.has(upper.id))


func test_problem_texts_for_stairs() -> void:
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.NO_UPPER_LEVEL, null), "No hay planta encima")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.NO_UPPER_FLOOR, null), "Falta suelo arriba")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.EXIT_BLOCKED, null), "La salida está tapada")
