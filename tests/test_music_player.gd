extends TestCase
## Pruebas de MusicPlayer: alterna las pistas, y las pistas existen y se importan sin bucle (la
## alternancia la hace el reproductor al acabar cada una).


func test_next_index_alternates() -> void:
	assert_eq(MusicPlayer.next_index(-1, 2), 0, "empieza por la primera")
	assert_eq(MusicPlayer.next_index(0, 2), 1)
	assert_eq(MusicPlayer.next_index(1, 2), 0)
	assert_eq(MusicPlayer.next_index(0, 1), 0, "con una sola, la repite")
	assert_eq(MusicPlayer.next_index(-1, 0), -1, "sin pistas, nada")


func test_tracks_exist_and_do_not_loop() -> void:
	assert_eq(MusicPlayer.TRACKS.size(), 2)
	for path in MusicPlayer.TRACKS:
		var stream: AudioStream = load(path) as AudioStream
		assert_true(stream != null, "%s carga" % path)
		if stream == null:
			continue
		assert_false(bool(stream.get("loop")), "%s sin bucle" % path)
		assert_true(stream.get_length() > 60.0, "%s dura más de un minuto" % path)
