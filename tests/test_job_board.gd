extends TestCase
## Pruebas del tablón de tareas del personal.


func test_add_is_idempotent_per_ref() -> void:
	var board := JobBoard.new()
	var a: Job = board.add(Job.Kind.CLEAN, 0, 7, Vector2i(1, 1))
	var b: Job = board.add(Job.Kind.CLEAN, 0, 7, Vector2i(2, 2))
	assert_true(a == b, "misma tarea")
	assert_eq(b.cell, Vector2i(2, 2), "la celda se actualiza")
	assert_eq(board.get_jobs(Job.Kind.CLEAN).size(), 1)
	var other: Job = board.add(Job.Kind.DESK, 0, 7, Vector2i(3, 3))
	assert_true(other != a, "otra clase con el mismo ref_id es otra tarea")
	assert_true(board.get_job(a.id) == a)
	assert_true(board.find(Job.Kind.DESK, 7) == other)
	assert_true(board.find(Job.Kind.HAUL, 7) == null)


func test_signal_only_on_real_changes() -> void:
	var board := JobBoard.new()
	var count: Array[int] = [0]
	board.jobs_changed.connect(func() -> void: count[0] += 1)
	var job: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 1))
	board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 1))
	assert_eq(count[0], 1, "añadir lo mismo no emite")
	board.set_priority(job, 0)
	assert_eq(count[0], 1, "misma prioridad no emite")
	board.set_priority(job, 2)
	board.reserve(job, 5)
	board.release_staff(5)
	board.release_staff(5)
	board.remove_ref(Job.Kind.CLEAN, 1)
	board.remove_ref(Job.Kind.CLEAN, 1)
	assert_eq(count[0], 5)


func test_reserve_is_exclusive() -> void:
	var board := JobBoard.new()
	var a: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 1))
	var b: Job = board.add(Job.Kind.CLEAN, 0, 2, Vector2i(2, 2))
	assert_true(board.reserve(a, 10))
	assert_false(board.reserve(a, 11), "ya reservada")
	assert_false(board.reserve(b, 10), "el empleado ya tiene otra")
	assert_eq(a.reserved_by, 10)
	assert_true(board.reserved_job_of(10) == a)
	assert_true(board.reserved_job_of(11) == null)


func test_pick_prefers_priority_then_cost_then_ref() -> void:
	var board := JobBoard.new()
	# Se añaden con ref_id decreciente: el id no debe influir.
	var far: Job = board.add(Job.Kind.CLEAN, 0, 3, Vector2i(3, 0))
	var near_hi: Job = board.add(Job.Kind.CLEAN, 0, 2, Vector2i(2, 0))
	var near_lo: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 0))
	var costs: Dictionary = {Vector2i(1, 0): 2.0, Vector2i(2, 0): 2.0, Vector2i(3, 0): 9.0}
	assert_true(board.pick(Job.Kind.CLEAN, 0, costs) == near_lo, "mismo coste: menor ref_id")
	costs[Vector2i(1, 0)] = 5.0
	assert_true(board.pick(Job.Kind.CLEAN, 0, costs) == near_hi, "menor coste")
	board.set_priority(far, 1)
	assert_true(board.pick(Job.Kind.CLEAN, 0, costs) == far, "la prioridad manda")


func test_pick_ignores_unreachable_and_reserved() -> void:
	var board := JobBoard.new()
	var a: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 0))
	var b: Job = board.add(Job.Kind.CLEAN, 0, 2, Vector2i(2, 0))
	var lvl1: Job = board.add(Job.Kind.CLEAN, 1, 3, Vector2i(1, 0))
	board.add(Job.Kind.DESK, 0, 4, Vector2i(1, 0))
	var costs: Dictionary = {Vector2i(1, 0): 1.0}
	assert_true(board.pick(Job.Kind.CLEAN, 0, costs) == a, "b no es alcanzable")
	board.reserve(a, 1)
	assert_true(board.pick(Job.Kind.CLEAN, 0, costs) == null, "a reservada, b inalcanzable")
	assert_true(board.pick(Job.Kind.CLEAN, 1, costs) == lvl1, "otro nivel")
	assert_true(board.pick(Job.Kind.HAUL, 0, costs) == null)
	assert_true(b != null)


func test_has_free_by_kind_and_level() -> void:
	var board := JobBoard.new()
	assert_false(board.has_free(Job.Kind.HAUL, 0), "tablón vacío")
	var a: Job = board.add(Job.Kind.HAUL, 0, 1, Vector2i(1, 0))
	board.add(Job.Kind.CLEAN, 1, 2, Vector2i(1, 0))
	assert_true(board.has_free(Job.Kind.HAUL, 0))
	assert_false(board.has_free(Job.Kind.HAUL, 1), "otro nivel")
	assert_false(board.has_free(Job.Kind.DESK, 0), "otra clase")
	board.reserve(a, 5)
	assert_false(board.has_free(Job.Kind.HAUL, 0), "reservada no está libre")
	board.release_staff(5)
	assert_true(board.has_free(Job.Kind.HAUL, 0))
	board.remove_ref(Job.Kind.HAUL, 1)
	assert_false(board.has_free(Job.Kind.HAUL, 0))


func test_remove_ref_drops_the_reservation() -> void:
	var board := JobBoard.new()
	var a: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 0))
	board.reserve(a, 10)
	board.remove_ref(Job.Kind.CLEAN, 1)
	assert_true(board.find(Job.Kind.CLEAN, 1) == null)
	assert_true(board.get_job(a.id) == null)
	assert_true(board.reserved_job_of(10) == null)
	var b: Job = board.add(Job.Kind.CLEAN, 0, 2, Vector2i(2, 0))
	assert_true(board.reserve(b, 10), "el empleado queda libre")


func test_release_staff() -> void:
	var board := JobBoard.new()
	var a: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 0))
	board.reserve(a, 10)
	board.release_staff(10)
	assert_eq(a.reserved_by, 0)
	assert_true(board.reserved_job_of(10) == null)
	assert_true(board.reserve(a, 11), "vuelve a estar libre")


func test_get_jobs_sorted_by_ref_id() -> void:
	var board := JobBoard.new()
	board.add(Job.Kind.HAUL, 0, 9, Vector2i.ZERO)
	board.add(Job.Kind.HAUL, 0, 2, Vector2i.ZERO)
	board.add(Job.Kind.HAUL, 0, 5, Vector2i.ZERO)
	var ids: Array[int] = []
	for job in board.get_jobs(Job.Kind.HAUL):
		ids.append(job.ref_id)
	assert_eq(ids, [2, 5, 9] as Array[int])


func test_reserve_rejects_invalid_staff_and_removed_jobs() -> void:
	var board := JobBoard.new()
	var a: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 0))
	assert_false(board.reserve(a, 0), "id de empleado 0")
	assert_false(board.reserve(a, -3), "id de empleado negativo")
	assert_eq(a.reserved_by, 0)
	board.remove_ref(Job.Kind.CLEAN, 1)
	var count: Array[int] = [0]
	board.jobs_changed.connect(func() -> void: count[0] += 1)
	assert_false(board.reserve(a, 10), "la tarea ya no está en el tablón")
	assert_eq(a.reserved_by, 0)
	assert_true(board.reserved_job_of(10) == null)
	assert_eq(count[0], 0, "no cambia nada")
	var b: Job = board.add(Job.Kind.CLEAN, 0, 1, Vector2i(1, 0))
	assert_true(board.reserve(b, 10), "la tarea nueva con el mismo ref sí")
