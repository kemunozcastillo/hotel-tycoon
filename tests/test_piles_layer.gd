extends TestCase
## Pruebas de PilesLayer sin ventana: un nodo por celda con montón, colgado del nodo con ordenación
## por Y, que sigue a `piles_changed`. El dibujo se comprueba en ventana (interaction_check).

const FLOOR := BuildItem.Kind.FLOOR
const WALL := BuildItem.Kind.WALL
const NEW := BuildItem.Condition.NEW
const USED := BuildItem.Condition.USED


func _layer(piles: PiecePiles, entities: Node2D) -> PilesLayer:
	var layer := PilesLayer.new()
	layer.setup(piles, entities, 0)
	return layer


func test_one_node_per_pile_cell() -> void:
	var piles := PiecePiles.new()
	piles.add(Vector2i(3, 4), 0, FLOOR, NEW, 2) # ya existía antes de crear la capa
	var entities := Node2D.new()
	var layer: PilesLayer = _layer(piles, entities)
	assert_eq(layer.get_pile_count(), 1, "los montones que ya había")
	assert_eq(entities.get_child_count(), 1, "cuelgan del nodo con ordenación por Y")
	piles.add(Vector2i(3, 4), 0, WALL, USED, 1)
	assert_eq(layer.get_pile_count(), 1, "más piezas en la misma celda: el mismo montón")
	piles.add(Vector2i(7, 2), 0, WALL, NEW, 5)
	piles.add(Vector2i(7, 2), 1, WALL, NEW, 5) # otro nivel: no es de esta capa
	assert_eq(layer.get_pile_count(), 2)
	assert_eq(entities.get_child_count(), 2)
	layer.free()
	entities.free()


func test_the_node_sits_on_its_cell() -> void:
	var piles := PiecePiles.new()
	var entities := Node2D.new()
	var layer: PilesLayer = _layer(piles, entities)
	piles.add(Vector2i(5, 6), 0, FLOOR, NEW, 1)
	var node: Node2D = layer.get_pile_node(Vector2i(5, 6))
	assert_true(node != null, "hay un nodo para la celda")
	if node != null:
		var center: Vector2 = IsoProjection.grid_to_world(Vector2(5.5, 6.5))
		assert_near(node.position.x, center.x)
		assert_true(node.position.y < center.y and node.position.y > center.y - 2.0,
				"un poco por detrás del centro: un agente sobre la celda se dibuja delante")
	assert_true(layer.get_pile_node(Vector2i(1, 1)) == null)
	layer.free()
	entities.free()


func test_the_node_goes_away_when_the_pile_is_emptied() -> void:
	var piles := PiecePiles.new()
	var entities := Node2D.new()
	var layer: PilesLayer = _layer(piles, entities)
	piles.add(Vector2i(3, 4), 0, FLOOR, NEW, 2)
	piles.add(Vector2i(7, 2), 0, WALL, USED, 3)
	piles.take(Vector2i(3, 4), 0, 1)
	assert_eq(layer.get_pile_count(), 2, "con piezas aún, sigue")
	piles.take(Vector2i(3, 4), 0, 5)
	assert_eq(layer.get_pile_count(), 1, "vacío: desaparece")
	assert_eq(entities.get_child_count(), 1)
	assert_true(layer.get_pile_node(Vector2i(3, 4)) == null)
	piles.clear_all()
	assert_eq(layer.get_pile_count(), 0, "al vender los montones no queda ninguno")
	assert_eq(entities.get_child_count(), 0)
	layer.free()
	entities.free()


func test_stack_size_grows_with_the_count() -> void:
	assert_eq(PilesLayer.crate_count(1), 1)
	assert_eq(PilesLayer.crate_count(PilesLayer.PIECES_PER_CRATE), 1)
	assert_eq(PilesLayer.crate_count(PilesLayer.PIECES_PER_CRATE + 1), 2)
	assert_eq(PilesLayer.crate_count(1000), PilesLayer.MAX_CRATES, "con un tope")
