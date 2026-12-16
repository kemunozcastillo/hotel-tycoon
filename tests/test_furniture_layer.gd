extends TestCase
## Pruebas de FurnitureLayer sin ventana: un nodo por celda de la huella, colgado del nodo con
## ordenación por Y, que sigue a `furniture_changed`; y el huésped tumbado de AgentView. El dibujo
## se comprueba en ventana.


func _grid() -> GridMap2D:
	var grid := GridMap2D.new(Vector2i(10, 10))
	for x in range(10):
		for y in range(10):
			grid.set_floor_type(Vector2i(x, y), 0, CellTypes.FloorType.BASIC)
	return grid


func _type(grid: GridMap2D, id: StringName) -> FurnitureType:
	return grid.furniture.get_type(id)


func _layer(grid: GridMap2D, entities: Node2D) -> FurnitureLayer:
	var layer := FurnitureLayer.new()
	layer.setup(grid, entities, 0)
	return layer


func test_one_piece_node_per_footprint_cell() -> void:
	var grid: GridMap2D = _grid()
	var entities := Node2D.new()
	grid.add_furniture(_type(grid, &"bed"), Vector2i(2, 2), 0, 0) # huella (2,2) y (2,3)
	var layer: FurnitureLayer = _layer(grid, entities)
	grid.add_furniture(_type(grid, &"plant"), Vector2i(6, 6), 0, 0)
	assert_eq(layer.get_piece_count(), 3, "dos de la cama y una de la planta")
	var node: Node2D = layer.get_piece_node(Vector2i(2, 3))
	assert_true(node != null, "hay un nodo para la celda de la cama")
	if node != null:
		assert_true(node.get_parent() == entities, "cuelga del nodo con ordenación por Y")
	assert_true(layer.get_piece_node(Vector2i(0, 0)) == null)
	layer.free()
	entities.free()


func test_layer_follows_furniture_changes() -> void:
	var grid: GridMap2D = _grid()
	var entities := Node2D.new()
	var layer: FurnitureLayer = _layer(grid, entities)
	var bed: PlacedFurniture = grid.add_furniture(_type(grid, &"bed"), Vector2i(2, 2), 0, 0)
	grid.add_furniture(_type(grid, &"plant"), Vector2i(6, 6), 0, 0)
	assert_eq(layer.get_piece_count(), 3)
	grid.remove_furniture(bed.id)
	assert_eq(layer.get_piece_count(), 1, "sin la cama solo queda la planta")
	assert_eq(entities.get_child_count(), 1)
	grid.add_furniture(_type(grid, &"sofa"), Vector2i(4, 4), 0, 0)
	assert_eq(layer.get_piece_count(), 3)
	layer.free()
	entities.free()


func test_piece_positions_sort_with_cells() -> void:
	var grid: GridMap2D = _grid()
	var entities := Node2D.new()
	grid.add_furniture(_type(grid, &"bed"), Vector2i(2, 2), 0, 0)
	var layer: FurnitureLayer = _layer(grid, entities)
	var back: Node2D = layer.get_piece_node(Vector2i(2, 2))
	var front: Node2D = layer.get_piece_node(Vector2i(2, 3))
	assert_true(front.position.y > back.position.y, "la celda de delante se ordena después")
	var center: Vector2 = IsoProjection.grid_to_world(Vector2(2.5, 2.5))
	assert_near(back.position.x, center.x)
	assert_true(back.position.y < center.y and back.position.y > center.y - 2.0)
	layer.free()
	entities.free()


func test_top_point_is_raised_by_the_height() -> void:
	var grid: GridMap2D = _grid()
	var plant: FurnitureType = _type(grid, &"plant")
	var center: Vector2 = IsoProjection.grid_to_world(Vector2(3.5, 3.5))
	assert_near(FurnitureLayer.top_point(Vector2i(3, 3), plant).y, center.y - plant.height)


func test_staying_guest_on_a_bed_is_drawn_lying() -> void:
	var state: GameState = HotelFixture.build(1)
	var guest: Guest = state.guests.arrive(0)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	var view := AgentView.new()
	view.setup(agent, state.guests, state.staff, state.grid, 0)
	assert_false(view.is_lying(), "recién llegado, de pie")
	guest.state = Guest.State.STAYING
	agent.position = Vector2(5.5, 9.5) # celda de la cama: ocupada, no pisable
	assert_false(state.grid.is_walkable(Vector2i(5, 9), 0))
	assert_true(view.is_lying(), "alojado sobre la cama, tumbado")
	agent.position = Vector2(4.5, 9.5) # celda libre del dormitorio
	assert_false(view.is_lying(), "alojado en suelo libre, de pie")
	view.free()


func test_lying_guest_sorts_at_the_pillow_cell() -> void:
	# Tumbado, se dibuja y se ordena en la celda de la almohada (la origen sin girar): lo que esté
	# delante de esa celda (paredes, muebles) lo tapa, y la celda de los pies, si está delante, le cubre
	# las piernas. Nunca se ordena más adelante (pasaría por encima de la pared de delante). De pie, en
	# sus pies.
	var state: GameState = HotelFixture.build(1)
	var guest: Guest = state.guests.arrive(0)
	var agent: Agent = state.agents.get_agent(guest.agent_id)
	var view := AgentView.new()
	view.setup(agent, state.guests, state.staff, state.grid, 0)
	guest.state = Guest.State.STAYING
	var bed_type: FurnitureType = state.furniture.get_type(&"bed")
	for rotation: int in [2, 0]:
		for item: PlacedFurniture in state.grid.get_furniture_list(0):
			if item.type == bed_type:
				state.grid.remove_furniture(item.id)
		var bed: PlacedFurniture = state.grid.add_furniture(bed_type, Vector2i(5, 9), rotation, 0)
		var pillow: Vector2i = bed.origin + FurnitureType.rotate_offset(Vector2i.ZERO, bed_type.size, rotation)
		for rest: Vector2i in bed.cells():
			agent.position = Vector2(rest) + Vector2(0.5, 0.5)
			view._process(0.0)
			var pillow_center: Vector2 = IsoProjection.grid_to_world(Vector2(pillow) + Vector2(0.5, 0.5))
			assert_true(absf(view.position.y - pillow_center.y) <= 1.0, "giro %d, en %s: se ordena en la almohada (%.1f vs %.1f)" % [rotation, str(rest), view.position.y, pillow_center.y])
			assert_true(view.position.y < pillow_center.y + IsoProjection.HALF_H + TilesetFactory.WALL_Y_SORT_ORIGIN, "y antes que las paredes de delante de la almohada")
			assert_true(view.position.y > pillow_center.y - FurnitureLayer.SORT_OFFSET, "y después del trozo de cama de la almohada")
			var body: Vector2 = view.lying_body_point()
			assert_eq(IsoProjection.world_to_cell(body + Vector2(0.0, 12.0)), pillow, "giro %d: el cuerpo se dibuja sobre la celda de la almohada" % rotation)
	agent.position = Vector2(4.5, 9.5)
	view._process(0.0)
	assert_eq(view.position, IsoProjection.grid_to_world(agent.position), "de pie, en sus pies")
	view.free()
