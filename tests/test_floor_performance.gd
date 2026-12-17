extends TestCase
## Rendimiento con tres plantas llenas de 32x32 (con dos escaleras y un ascensor): las búsquedas de
## rutas entre plantas tienen que ir holgadas. Los límites son generosos (el equipo puede ir cargado);
## sirven para detectar que algo se vuelva diez veces más lento, no para medir con precisión.

const ROUTE_COSTS_LIMIT_MS: float = 250.0
const FIND_ROUTE_LIMIT_MS: float = 60.0


func _tower() -> GameState:
	var state := GameState.new(Vector2i(32, 32))
	for level in range(1, 3):
		state.grid.add_level(level)
	for level in range(0, 3):
		state.build.fill_rect_floor(Rect2i(Vector2i.ZERO, Vector2i(32, 32)), level)
	state.build.place_furniture(&"stairs", Vector2i(5, 5), 0, 0)
	state.build.place_furniture(&"stairs", Vector2i(20, 5), 0, 1)
	for level in range(0, 3):
		state.build.place_elevator(&"basic", Vector2i(15, 15), 0, level)
	return state


func test_route_costs_on_three_full_levels_is_fast() -> void:
	var state := _tower()
	var costs: Dictionary = Pathfinder.route_costs(state.grid, Vector3i(0, 0, 0)) # calienta la caché de pasos
	assert_true(costs.size() > 3000, "llega a las tres plantas (%d celdas)" % costs.size())
	var total: float = 0.0
	for i in range(5):
		var start: int = Time.get_ticks_usec()
		Pathfinder.route_costs(state.grid, Vector3i(0, 0, 0))
		total += float(Time.get_ticks_usec() - start) / 1000.0
	assert_true(total / 5.0 < ROUTE_COSTS_LIMIT_MS, "route_costs de 3 plantas: %.1f ms de media" % (total / 5.0))


func test_find_route_across_levels_is_fast() -> void:
	var state := _tower()
	var total: float = 0.0
	for i in range(5):
		var start: int = Time.get_ticks_usec()
		var route: Array[Vector3i] = Pathfinder.find_route(state.grid, Vector3i(0, 0, 0), Vector3i(31, 31, 2))
		total += float(Time.get_ticks_usec() - start) / 1000.0
		assert_true(route.size() > 0)
	assert_true(total / 5.0 < FIND_ROUTE_LIMIT_MS, "find_route de la planta 0 a la 2: %.1f ms de media" % (total / 5.0))
