extends TestCase
## Los enlaces entre plantas que da el mapa: escaleras (en los dos sentidos) y ascensores (entre los
## rellanos de cada par de plantas servidas).

const STAIRS_ORIGIN := Vector2i(5, 5) # entrada (5,7) en la planta 0; salida (5,4) en la 1
const SHAFT := Vector2i(8, 8) # rellano (8,9)


func _tower(levels: int = 3) -> GameState:
	var state := GameState.new(Vector2i(16, 16))
	for level in range(1, levels):
		state.grid.add_level(level)
	for level in range(0, levels):
		state.build.fill_rect_floor(Rect2i(Vector2i(1, 1), Vector2i(10, 10)), level)
	return state


func _targets(links: Array[FloorLink]) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	for link: FloorLink in links:
		result.append(link.to)
	return result


func test_no_links_without_stairs_or_elevators() -> void:
	var state := _tower()
	assert_eq(state.grid.get_links(Vector2i(5, 7), 0).size(), 0)


func test_stairs_link_both_ways() -> void:
	var state := _tower()
	state.build.place_furniture(&"stairs", STAIRS_ORIGIN, 0, 0)
	var stairs: PlacedFurniture = state.grid.get_furniture_at(STAIRS_ORIGIN, 0)
	var up: Array[FloorLink] = state.grid.get_links(Vector2i(5, 7), 0)
	assert_eq(up.size(), 1)
	assert_eq(up[0].kind, FloorLink.Kind.STAIRS)
	assert_eq(up[0].to, Vector3i(5, 4, 1))
	assert_eq(up[0].ref_id, stairs.id)
	var down: Array[FloorLink] = state.grid.get_links(Vector2i(5, 4), 1)
	assert_eq(_targets(down), [Vector3i(5, 7, 0)] as Array[Vector3i])
	assert_true(state.grid.link_between(Vector3i(5, 7, 0), Vector3i(5, 4, 1)) != null)
	assert_true(state.grid.link_between(Vector3i(5, 7, 0), Vector3i(5, 3, 1)) == null)


func test_wall_cuts_a_stairs_link() -> void:
	var state := _tower()
	state.build.place_furniture(&"stairs", STAIRS_ORIGIN, 0, 0)
	state.build.place_wall(Edge.new(Vector2i(5, 7), Edge.Axis.X), 0) # entre la entrada y la escalera
	assert_eq(state.grid.get_links(Vector2i(5, 7), 0).size(), 0)
	assert_eq(state.grid.get_links(Vector2i(5, 4), 1).size(), 0)


func test_elevator_links_every_pair_of_landings() -> void:
	var state := _tower()
	for level in range(0, 3):
		state.build.place_elevator(&"basic", SHAFT, 0, level)
	var elevator: Elevator = state.grid.get_elevator_at(SHAFT, 0)
	var from_ground: Array[FloorLink] = state.grid.get_links(Vector2i(8, 9), 0)
	assert_eq(_targets(from_ground), [Vector3i(8, 9, 1), Vector3i(8, 9, 2)] as Array[Vector3i])
	assert_eq(from_ground[0].kind, FloorLink.Kind.ELEVATOR)
	assert_eq(from_ground[0].ref_id, elevator.id)
	assert_near(from_ground[1].minutes, elevator.travel_estimate(0, 2))
	assert_false(from_ground[0].staff_only)
	assert_eq(_targets(state.grid.get_links(Vector2i(8, 9), 1)), [Vector3i(8, 9, 0), Vector3i(8, 9, 2)] as Array[Vector3i])


func test_a_blocked_landing_has_no_link() -> void:
	var state := _tower()
	for level in range(0, 3):
		state.build.place_elevator(&"service", SHAFT, 0, level)
	assert_true(state.grid.get_links(Vector2i(8, 9), 0)[0].staff_only)
	state.build.place_wall(Edge.new(Vector2i(8, 9), Edge.Axis.X), 1) # pared entre el hueco y el rellano
	assert_eq(state.grid.get_links(Vector2i(8, 9), 1).size(), 0)
	assert_eq(_targets(state.grid.get_links(Vector2i(8, 9), 0)), [Vector3i(8, 9, 2)] as Array[Vector3i])


func test_links_follow_revision() -> void:
	var state := _tower()
	state.build.place_furniture(&"stairs", STAIRS_ORIGIN, 0, 0)
	assert_eq(state.grid.get_links(Vector2i(5, 7), 0).size(), 1)
	state.build.remove_furniture(state.grid.get_furniture_at(STAIRS_ORIGIN, 0).id)
	assert_eq(state.grid.get_links(Vector2i(5, 7), 0).size(), 0)
