extends TestCase
## El buscador de rutas sobre (celda, planta): en una sola planta da exactamente lo mismo que
## `find_path` / `reachable_costs`; entre plantas usa escaleras y ascensores según el perfil.

const STAIRS_ORIGIN := Vector2i(5, 5) # entrada (5,7) en la 0; salida (5,4) en la 1
const SHAFT := Vector2i(8, 5) # rellano (8,6)


static func _flat(route: Array[Vector3i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for node: Vector3i in route:
		result.append(Vector2i(node.x, node.y))
	return result


func test_single_level_routes_match_find_path() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var compared: int = 0
	for map_index in range(12):
		var state: GameState = GridTestHelpers.random_state(rng, Vector2i(10, 9))
		var cells: Array[Vector2i] = GridTestHelpers.walkable_cells(state.grid)
		if cells.size() < 5:
			continue
		for pair_index in range(10):
			var from: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
			var to: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
			var route: Array[Vector3i] = Pathfinder.find_route(state.grid, Vector3i(from.x, from.y, 0), Vector3i(to.x, to.y, 0))
			assert_eq(_flat(route), Pathfinder.find_path(state.grid, 0, from, to), "mapa %d" % map_index)
			for node: Vector3i in route:
				assert_eq(node.z, 0)
			compared += 1
		var origin: Vector2i = cells[0]
		var flat_costs: Dictionary = Pathfinder.reachable_costs(state.grid, 0, origin)
		var costs: Dictionary = Pathfinder.route_costs(state.grid, Vector3i(origin.x, origin.y, 0))
		assert_eq(costs.size(), flat_costs.size())
		for cell: Vector2i in flat_costs.keys():
			assert_eq(costs.get(Vector3i(cell.x, cell.y, 0)), flat_costs[cell])
	assert_true(compared > 80)


## Dos plantas con suelo (0 y 1) en un rectángulo de 12x10.
func _two_levels() -> GameState:
	var state := GameState.new(Vector2i(16, 16))
	state.grid.add_level(1)
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(12, 10)), 0)
	state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(12, 10)), 1)
	return state


func test_route_uses_stairs() -> void:
	var state := _two_levels()
	state.build.place_furniture(&"stairs", STAIRS_ORIGIN, 0, 0)
	var route: Array[Vector3i] = Pathfinder.find_route(state.grid, Vector3i(2, 8, 0), Vector3i(2, 2, 1))
	assert_true(route.size() > 0)
	var index: int = route.find(Vector3i(5, 7, 0))
	assert_true(index >= 0, "pasa por la entrada")
	assert_eq(route[index + 1], Vector3i(5, 4, 1), "y sube a la salida")
	assert_eq(route[0], Vector3i(2, 8, 0))
	assert_eq(route[route.size() - 1], Vector3i(2, 2, 1))
	for i in range(1, route.size()):
		assert_true(Pathfinder.is_route_step_legal(state.grid, route[i - 1], route[i]), "paso %d" % i)
	assert_eq(Pathfinder.find_route(state.grid, Vector3i(2, 8, 0), Vector3i(14, 14, 1)).size(), 0, "sin suelo")


func test_guest_prefers_the_elevator_and_staff_the_stairs() -> void:
	var state := _two_levels()
	state.build.place_furniture(&"stairs", STAIRS_ORIGIN, 0, 0)
	state.build.place_elevator(&"basic", SHAFT, 0, 0)
	state.build.place_elevator(&"basic", SHAFT, 0, 1)
	# Desde un punto entre las dos, a otro entre las dos arriba.
	var from := Vector3i(7, 7, 0)
	var to := Vector3i(7, 4, 1)
	var guest: Array[Vector3i] = Pathfinder.find_route(state.grid, from, to, TravelProfile.of(TravelProfile.Kind.GUEST))
	var staff: Array[Vector3i] = Pathfinder.find_route(state.grid, from, to, TravelProfile.of(TravelProfile.Kind.STAFF))
	assert_true(guest.has(Vector3i(8, 6, 0)) and guest.has(Vector3i(8, 6, 1)), "el huésped en ascensor: %s" % str(guest))
	assert_true(staff.has(Vector3i(5, 7, 0)) and staff.has(Vector3i(5, 4, 1)), "el personal por la escalera: %s" % str(staff))
	var stairs_link: FloorLink = state.grid.link_between(Vector3i(5, 7, 0), Vector3i(5, 4, 1))
	assert_near(Pathfinder.link_cost(stairs_link, TravelProfile.of(TravelProfile.Kind.STAFF)), 4.5)
	assert_near(Pathfinder.link_cost(stairs_link, TravelProfile.of(TravelProfile.Kind.GUEST)), 13.5)
	var elevator_link: FloorLink = state.grid.link_between(Vector3i(8, 6, 0), Vector3i(8, 6, 1))
	assert_near(Pathfinder.link_cost(elevator_link, null), 5.0, "(1 + 0,5 + 1) min a 2 celdas por minuto")


func test_service_elevator_is_staff_only() -> void:
	var state := _two_levels()
	state.build.place_elevator(&"service", SHAFT, 0, 0)
	state.build.place_elevator(&"service", SHAFT, 0, 1)
	var from := Vector3i(8, 6, 0)
	var to := Vector3i(8, 6, 1)
	assert_eq(Pathfinder.find_route(state.grid, from, to, TravelProfile.of(TravelProfile.Kind.GUEST)).size(), 0)
	assert_eq(Pathfinder.find_route(state.grid, from, to, TravelProfile.of(TravelProfile.Kind.STAFF)), [from, to] as Array[Vector3i])
	assert_false(Pathfinder.is_route_step_legal(state.grid, from, to, TravelProfile.of(TravelProfile.Kind.GUEST)))


func test_route_costs_reach_other_levels() -> void:
	var state := _two_levels()
	state.build.place_furniture(&"stairs", STAIRS_ORIGIN, 0, 0)
	var costs: Dictionary = Pathfinder.route_costs(state.grid, Vector3i(5, 8, 0))
	assert_near(float(costs[Vector3i(5, 4, 1)]), 1.0 + 4.5)
	assert_true(costs.has(Vector3i(2, 2, 1)))
	assert_false(costs.has(Vector3i(5, 5, 1)), "el hueco de la escalera no se pisa")
	var limited: Dictionary = Pathfinder.route_costs(state.grid, Vector3i(5, 8, 0), null, 3.0)
	assert_false(limited.has(Vector3i(5, 4, 1)))


func test_profiles() -> void:
	assert_near(TravelProfile.of(TravelProfile.Kind.GUEST).stairs_factor, 3.0)
	assert_false(TravelProfile.of(TravelProfile.Kind.GUEST).staff)
	assert_near(TravelProfile.of(TravelProfile.Kind.STAFF).stairs_factor, 1.0)
	assert_true(TravelProfile.of(TravelProfile.Kind.DEFAULT).staff)
	assert_eq(TravelProfile.id_of(TravelProfile.Kind.GUEST), "guest")
	assert_eq(TravelProfile.kind_from_id("staff"), TravelProfile.Kind.STAFF)
	assert_eq(TravelProfile.kind_from_id("robot"), -1)


func test_max_expansions_grow_with_levels() -> void:
	var state := GameState.new(Vector2i(32, 32))
	assert_eq(Pathfinder.max_expansions_for(state.grid), Pathfinder.DEFAULT_MAX_EXPANSIONS)
	for level in range(1, 6):
		state.grid.add_level(level)
	assert_eq(Pathfinder.max_expansions_for(state.grid), 32 * 32 * 6)


## La caché de pasos de cada planta (lo que usa el buscador) dice lo mismo que las reglas de siempre.
func test_step_data_matches_the_movement_rules() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var steps: Array[Vector2i] = []
	steps.append_array(Pathfinder.ORTHOGONAL_STEPS)
	steps.append_array(Pathfinder.DIAGONAL_STEPS)
	for map_index in range(6):
		var state: GameState = GridTestHelpers.random_state(rng, Vector2i(10, 9))
		state.build.place_furniture(&"wardrobe", Vector2i(rng.randi_range(0, 9), rng.randi_range(0, 8)), 0, 0)
		var data: GridMap2D.StepData = state.grid.step_data(0)
		for y in range(9):
			for x in range(10):
				var cell := Vector2i(x, y)
				var index: int = y * 10 + x
				for bit in range(8):
					var expected: bool = Pathfinder.is_step_legal(state.grid, 0, cell, cell + steps[bit])
					assert_eq((data.masks[index] >> bit) & 1 == 1, expected, "mapa %d, %s, paso %s" % [map_index, str(cell), str(steps[bit])])
				assert_near(data.costs[index], state.grid.get_walk_cost(cell, 0))
	var grid := GameState.new(Vector2i(4, 4)).grid
	var first: GridMap2D.StepData = grid.step_data(0)
	assert_true(grid.step_data(0) == first, "se guarda mientras no cambie el mapa")
	grid.set_floor_type(Vector2i(1, 1), 0, CellTypes.FloorType.BASIC)
	assert_true(grid.step_data(0) != first, "y se rehace al cambiar")
