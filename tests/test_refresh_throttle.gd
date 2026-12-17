extends TestCase
## Pruebas de `RefreshThrottle`: un panel se rehace en el primer fotograma tras marcarlo sucio (una
## sola vez) y, si nada lo marca, cada `INTERVAL` segundos.

const FRAME: float = 1.0 / 60.0


func test_starts_dirty() -> void:
	var throttle := RefreshThrottle.new()
	assert_true(throttle.should_refresh(FRAME), "el primer fotograma se rehace")
	assert_false(throttle.should_refresh(FRAME))


func test_dirty_refreshes_next_call_once() -> void:
	var throttle := RefreshThrottle.new()
	throttle.should_refresh(FRAME)
	throttle.mark_dirty()
	throttle.mark_dirty()
	assert_true(throttle.should_refresh(FRAME))
	assert_false(throttle.should_refresh(FRAME), "dos marcas, un solo refresco")


func test_refreshes_every_interval_without_marks() -> void:
	var throttle := RefreshThrottle.new()
	throttle.should_refresh(FRAME)
	var refreshes: int = 0
	for i in range(60): # un segundo
		if throttle.should_refresh(FRAME):
			refreshes += 1
	assert_eq(refreshes, 4, "4 veces por segundo")
	assert_near(RefreshThrottle.INTERVAL, 0.25)


func test_mark_resets_the_timer() -> void:
	var throttle := RefreshThrottle.new()
	throttle.should_refresh(FRAME)
	for i in range(10):
		throttle.should_refresh(FRAME)
	throttle.mark_dirty()
	assert_true(throttle.should_refresh(FRAME))
	assert_false(throttle.should_refresh(0.2), "el temporizador vuelve a empezar tras refrescar")
