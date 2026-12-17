class_name Pathfinder
extends RefCounted
## Búsqueda de caminos A* sobre la cuadrícula. Función pura: lee el mapa y devuelve una ruta.
##
## - Se mueve en 8 direcciones. Un paso diagonal solo es válido si los dos pasos ortogonales
##   que lo rodean también lo son (no se cortan esquinas de pared ni celdas sin suelo).
## - Una pared bloquea el paso; una puerta se cruza (GridMap2D.is_blocked_between).
## - Qué celdas se pueden pisar y cuánto cuesta pisarlas lo decide solo el mapa
##   (GridMap2D.is_walkable / get_walk_cost). El coste de un paso es su longitud (1 en recto,
##   √2 en diagonal) por el coste de la celda de destino, con un mínimo de 1.0 para que la
##   heurística siga siendo admisible.
## - Entre plantas (find_route, route_costs) un nodo es un Vector3i (x, y, planta) y, además de los
##   pasos de su planta, se puede tomar un enlace (GridMap2D.get_links): una escalera o un ascensor,
##   con el coste que da `link_cost` según el perfil de quien viaja. Las funciones de una sola planta
##   (find_path, reachable_costs) usan el mismo núcleo sin enlaces y dan lo mismo que antes.

## Si la búsqueda expande más celdas que esto sin llegar, se da por perdida (evita cuelgues). Con
## varias plantas se usa `max_expansions_for`.
const DEFAULT_MAX_EXPANSIONS: int = 4096
## Coste de cada celda de escalera (subir cansa más que andar) y celdas que se recorren de la entrada
## a la salida.
const STAIRS_COST: float = 1.5
const STAIRS_LENGTH: float = 3.0

const DIAGONAL_COST: float = 1.41421356
const ORTHOGONAL_STEPS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const DIAGONAL_STEPS: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
## Los ocho, en el orden de los bits de GridMap2D.StepData.
const ALL_STEPS: Array[Vector2i] = [
	Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]


## Ruta de `from` a `to`, ambas incluidas (si son la misma celda, solo esa). Devuelve un array
## vacío si no hay camino: destino no pisable o fuera del mapa, origen fuera del mapa, destino
## inalcanzable o búsqueda demasiado larga. El origen no tiene que ser pisable: un agente
## puede estar sobre un suelo que acaban de quitar y debe poder salir de ahí.
static func find_path(grid: GridMap2D, level: int, from: Vector2i, to: Vector2i, max_expansions: int = DEFAULT_MAX_EXPANSIONS) -> Array[Vector2i]:
	var route: Array[Vector3i] = _search(grid, Vector3i(from.x, from.y, level), Vector3i(to.x, to.y, level),
			null, false, max_expansions)
	var path: Array[Vector2i] = []
	for node: Vector3i in route:
		path.append(Vector2i(node.x, node.y))
	return path


## Ruta de `from` a `to` entre plantas (nodos (x, y, planta), ambos incluidos), con escaleras y
## ascensores según `profile` (null = DEFAULT). Mismas reglas que find_path; vacía si no hay camino.
## `max_expansions` < 0 = `max_expansions_for(grid)`.
static func find_route(grid: GridMap2D, from: Vector3i, to: Vector3i, profile: TravelProfile = null,
		max_expansions: int = -1) -> Array[Vector3i]:
	var limit: int = max_expansions if max_expansions >= 0 else max_expansions_for(grid)
	return _search(grid, from, to, profile if profile != null else TravelProfile.of(TravelProfile.Kind.DEFAULT), true, limit)


## Límite de expansiones de una búsqueda entre plantas: el de siempre o, si el mapa tiene más celdas
## en total, todas ellas.
static func max_expansions_for(grid: GridMap2D) -> int:
	return maxi(DEFAULT_MAX_EXPANSIONS, grid.size.x * grid.size.y * grid.get_levels().size())


## Coste de tomar un enlace: la escalera, `STAIRS_LENGTH × STAIRS_COST × stairs_factor`; el ascensor,
## sus minutos previstos a la velocidad normal de andar. INF si el perfil no puede usarlo.
static func link_cost(link: FloorLink, profile: TravelProfile) -> float:
	var who: TravelProfile = profile if profile != null else TravelProfile.of(TravelProfile.Kind.DEFAULT)
	if link.kind == FloorLink.Kind.STAIRS:
		return STAIRS_LENGTH * STAIRS_COST * who.stairs_factor
	if not who.elevators or (link.staff_only and not who.staff):
		return INF
	return link.minutes * Agent.DEFAULT_SPEED


## El enlace más barato de `from` a `to` para ese perfil, o null.
static func best_link(grid: GridMap2D, from: Vector3i, to: Vector3i, profile: TravelProfile = null) -> FloorLink:
	var best: FloorLink = null
	var best_cost: float = INF
	for link: FloorLink in grid.get_links(Vector2i(from.x, from.y), from.z):
		var cost: float = link_cost(link, profile)
		if link.to == to and cost < best_cost:
			best = link
			best_cost = cost
	return best


## A* sobre nodos (x, y, planta). Con `use_links` false no sale de la planta de `from` y expande en el
## mismo orden que la búsqueda de una planta de siempre.
static func _search(grid: GridMap2D, from: Vector3i, to: Vector3i, profile: TravelProfile, use_links: bool,
		max_expansions: int) -> Array[Vector3i]:
	var no_path: Array[Vector3i] = []
	var to_cell := Vector2i(to.x, to.y)
	if not grid.has_level(from.z) or not grid.in_bounds(Vector2i(from.x, from.y)) or not grid.is_walkable(to_cell, to.z):
		return no_path
	if not use_links and from.z != to.z:
		return no_path
	if from == to:
		return [from]

	var open := MinHeap.new()
	var best_cost: Dictionary = {from: 0.0} # nodo -> mejor coste conocido
	var came_from: Dictionary = {}
	var closed: Dictionary = {}
	open.push(from, _heuristic(Vector2i(from.x, from.y), to_cell))

	var expansions: int = 0
	var width: int = grid.size.x
	while not open.is_empty():
		var current: Vector3i = open.pop()
		if closed.has(current):
			continue
		if current == to:
			return _rebuild(came_from, from, to)
		closed[current] = true
		expansions += 1
		if expansions > max_expansions:
			return no_path
		var current_cost: float = best_cost[current]
		var level: int = current.z
		var cell := Vector2i(current.x, current.y)
		var data: GridMap2D.StepData = grid.step_data(level)
		var mask: int = data.masks[cell.y * width + cell.x]
		for bit in range(8):
			if mask & (1 << bit):
				var next: Vector2i = cell + ALL_STEPS[bit]
				var length: float = 1.0 if bit < 4 else DIAGONAL_COST
				_relax(current, Vector3i(next.x, next.y, level), length * maxf(1.0, data.costs[next.y * width + next.x]),
						current_cost, to_cell, open, best_cost, came_from, closed)
		if use_links:
			for link: FloorLink in grid.get_links(cell, level):
				var cost: float = link_cost(link, profile)
				if cost < INF:
					_relax_link(current, link.to, cost, current_cost, to_cell, open, best_cost, came_from, closed)
	return no_path


## Coste mínimo de llegar desde `from` a cada celda alcanzable (Dijkstra con las mismas reglas
## que find_path). Devuelve celda -> coste; `from` figura con 0 aunque no sea pisable. Sirve para
## comparar muchos destinos a la vez (la habitación más cercana, por ejemplo) con una sola
## búsqueda. `max_cost` recorta la búsqueda.
static func reachable_costs(grid: GridMap2D, level: int, from: Vector2i, max_cost: float = INF) -> Dictionary:
	var costs: Dictionary = {}
	var all: Dictionary = _all_costs(grid, Vector3i(from.x, from.y, level), null, false, max_cost)
	for node: Vector3i in all.keys():
		costs[Vector2i(node.x, node.y)] = all[node]
	return costs


## Como reachable_costs, entre plantas: nodo (x, y, planta) -> coste mínimo desde `from`, con
## escaleras y ascensores según `profile` (null = DEFAULT).
static func route_costs(grid: GridMap2D, from: Vector3i, profile: TravelProfile = null, max_cost: float = INF) -> Dictionary:
	return _all_costs(grid, from, profile if profile != null else TravelProfile.of(TravelProfile.Kind.DEFAULT), true, max_cost)


static func _all_costs(grid: GridMap2D, from: Vector3i, profile: TravelProfile, use_links: bool, max_cost: float) -> Dictionary:
	var costs: Dictionary = {}
	if not grid.has_level(from.z) or not grid.in_bounds(Vector2i(from.x, from.y)):
		return costs
	var best_cost: Dictionary = {from: 0.0}
	var open := MinHeap.new()
	open.push(from, 0.0)
	var width: int = grid.size.x
	while not open.is_empty():
		var current: Vector3i = open.pop()
		if costs.has(current):
			continue
		var current_cost: float = best_cost[current]
		costs[current] = current_cost
		var level: int = current.z
		var cell := Vector2i(current.x, current.y)
		var data: GridMap2D.StepData = grid.step_data(level)
		var mask: int = data.masks[cell.y * width + cell.x]
		for bit in range(8):
			if mask & (1 << bit):
				var next: Vector2i = cell + ALL_STEPS[bit]
				var length: float = 1.0 if bit < 4 else DIAGONAL_COST
				_relax_cost(Vector3i(next.x, next.y, level), length * maxf(1.0, data.costs[next.y * width + next.x]),
						current_cost, max_cost, open, best_cost, costs)
		if use_links:
			for link: FloorLink in grid.get_links(cell, level):
				var cost: float = link_cost(link, profile)
				var new_cost: float = current_cost + cost
				if cost == INF or costs.has(link.to) or new_cost > max_cost:
					continue
				if best_cost.has(link.to) and new_cost >= float(best_cost[link.to]):
					continue
				best_cost[link.to] = new_cost
				open.push(link.to, new_cost)
	return costs


## Registra el paso a `next` con su coste (longitud × coste de la celda) si mejora lo conocido.
static func _relax_cost(next: Vector3i, step_cost: float, current_cost: float, max_cost: float,
		open: MinHeap, best_cost: Dictionary, done: Dictionary) -> void:
	if done.has(next):
		return
	var new_cost: float = current_cost + step_cost
	if new_cost > max_cost:
		return
	if best_cost.has(next) and new_cost >= float(best_cost[next]):
		return
	best_cost[next] = new_cost
	open.push(next, new_cost)


## Coste total de una ruta (la suma de sus pasos con la misma fórmula que usa find_path).
static func path_cost(grid: GridMap2D, level: int, path: Array[Vector2i]) -> float:
	var total: float = 0.0
	for i in range(1, path.size()):
		var step: Vector2i = path[i] - path[i - 1]
		var length: float = 1.0 if step.x == 0 or step.y == 0 else DIAGONAL_COST
		total += length * maxf(1.0, grid.get_walk_cost(path[i], level))
	return total


## true si ir del nodo `from` al nodo `to` es un paso válido de find_route: dentro de una planta, como
## is_step_legal; entre plantas, si hay un enlace que ese perfil pueda usar.
static func is_route_step_legal(grid: GridMap2D, from: Vector3i, to: Vector3i, profile: TravelProfile = null) -> bool:
	if from.z == to.z and absi(to.x - from.x) <= 1 and absi(to.y - from.y) <= 1:
		return is_step_legal(grid, from.z, Vector2i(from.x, from.y), Vector2i(to.x, to.y))
	return best_link(grid, from, to, profile) != null


## true si ir de `from` a la celda contigua `to` (ortogonal o diagonal) es un paso válido según
## las reglas de find_path. Sirve para comprobar que una ruta guardada sigue siendo transitable.
static func is_step_legal(grid: GridMap2D, level: int, from: Vector2i, to: Vector2i) -> bool:
	var step: Vector2i = to - from
	if step == Vector2i.ZERO or absi(step.x) > 1 or absi(step.y) > 1:
		return false
	if step.x == 0 or step.y == 0:
		return can_step(grid, level, from, step)
	return _diagonal_is_open(grid, level, from, step)


## true si se puede ir de `from` a la celda contigua `from + step` (ortogonal) sin pared y
## pisando una celda válida.
static func can_step(grid: GridMap2D, level: int, from: Vector2i, step: Vector2i) -> bool:
	var next: Vector2i = from + step
	return grid.is_walkable(next, level) and not grid.is_blocked_between(from, next, level)


## true si el paso diagonal es válido: la celda de destino y las dos que lo flanquean se pueden
## pisar y los cuatro pasos ortogonales alrededor no cruzan paredes.
static func _diagonal_is_open(grid: GridMap2D, level: int, from: Vector2i, step: Vector2i) -> bool:
	var horizontal := Vector2i(step.x, 0)
	var vertical := Vector2i(0, step.y)
	return can_step(grid, level, from, horizontal) \
			and can_step(grid, level, from, vertical) \
			and can_step(grid, level, from + horizontal, vertical) \
			and can_step(grid, level, from + vertical, horizontal)


## Registra el paso `current -> next` (contiguo, en la misma planta; `step_cost` = longitud × coste de
## la celda) si mejora lo conocido. El llamador ya comprobó que el paso es válido.
static func _relax(current: Vector3i, next: Vector3i, step_cost: float, current_cost: float,
		to: Vector2i, open: MinHeap, best_cost: Dictionary, came_from: Dictionary, closed: Dictionary) -> void:
	if closed.has(next):
		return
	_improve(current, next, current_cost + step_cost, to, open, best_cost, came_from)


## Registra el enlace `current -> next` (a otra planta) con su coste si mejora lo conocido.
static func _relax_link(current: Vector3i, next: Vector3i, cost: float, current_cost: float, to: Vector2i,
		open: MinHeap, best_cost: Dictionary, came_from: Dictionary, closed: Dictionary) -> void:
	if closed.has(next):
		return
	_improve(current, next, current_cost + cost, to, open, best_cost, came_from)


static func _improve(current: Vector3i, next: Vector3i, new_cost: float, to: Vector2i, open: MinHeap,
		best_cost: Dictionary, came_from: Dictionary) -> void:
	if best_cost.has(next) and new_cost >= float(best_cost[next]):
		return
	best_cost[next] = new_cost
	came_from[next] = current
	open.push(next, new_cost + _heuristic(Vector2i(next.x, next.y), to))


## Distancia octil: la más corta posible con 8 direcciones y coste mínimo 1.
static func _heuristic(a: Vector2i, b: Vector2i) -> float:
	var dx: int = absi(a.x - b.x)
	var dy: int = absi(a.y - b.y)
	return float(maxi(dx, dy)) + (DIAGONAL_COST - 1.0) * float(mini(dx, dy))


static func _rebuild(came_from: Dictionary, from: Vector3i, to: Vector3i) -> Array[Vector3i]:
	var path: Array[Vector3i] = [to]
	var node: Vector3i = to
	while node != from:
		node = came_from[node]
		path.append(node)
	path.reverse()
	return path
