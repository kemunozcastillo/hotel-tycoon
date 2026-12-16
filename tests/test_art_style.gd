extends TestCase
## Pruebas del estilo visual (ArtStyle): el estilo por defecto, los acabados de suelo por tipo de
## habitación y la fuente de suelo del TileSet, con un rombo por acabado.


func test_current_is_classic_warm_by_default() -> void:
	var style: ArtStyle = ArtStyle.current()
	assert_true(style != null, "hay un estilo activo")
	if style == null:
		return
	assert_true(style.floor_finishes.size() > 0, "con acabados de suelo")
	assert_eq(style.floor_finishes[0].id, &"corridor", "el primero (por defecto) es el de pasillo")


func test_every_room_type_of_the_data_has_a_known_finish() -> void:
	var style: ArtStyle = ArtStyle.current()
	var catalog: RoomTypeCatalog = RoomTypeCatalog.load_default()
	var seen: Dictionary = {}
	for type: RoomType in catalog.get_types():
		var index: int = style.floor_index_for(type.id)
		assert_true(index > 0 and index < style.floor_finishes.size(), "%s tiene un acabado propio (%d)" % [type.id, index])
		seen[index] = true
	assert_eq(seen.size(), catalog.get_types().size(), "cada tipo del archivo con un acabado distinto")


func test_unknown_room_type_uses_the_default_finish() -> void:
	var style: ArtStyle = ArtStyle.current()
	assert_eq(style.floor_index_for(&"spa"), 0, "un tipo sin entrada usa el de pasillo")
	assert_eq(style.floor_index_for(&""), 0, "sin tipo, el de pasillo")


func test_set_current_replaces_the_active_style() -> void:
	var before: ArtStyle = ArtStyle.current()
	var other: ArtStyle = ArtStyle.classic_warm()
	ArtStyle.set_current(other)
	assert_true(ArtStyle.current() == other, "el estilo nuevo queda activo")
	ArtStyle.set_current(before)
	assert_true(ArtStyle.current() == before, "y se puede volver al de antes")


func test_ground_source_has_one_tile_per_finish() -> void:
	var style: ArtStyle = ArtStyle.current()
	var source := TilesetFactory.build().get_source(TilesetFactory.GROUND_SOURCE_ID) as TileSetAtlasSource
	assert_eq(source.get_tiles_count(), style.floor_finishes.size(), "un tile por acabado")
	var image: Image = source.texture.get_image()
	for i in range(style.floor_finishes.size()):
		assert_eq(TilesetFactory.floor_coords(i), Vector2i(i, 0))
		assert_eq(image.get_pixel(i * 64 + 32, 16).a, 1.0, "el centro de %s es opaco" % style.floor_finishes[i].id)
		assert_eq(image.get_pixel(i * 64 + 1, 1).a, 0.0, "y la esquina, transparente")
	assert_eq(TilesetFactory.GROUND_BASIC_COORDS, TilesetFactory.floor_coords(0), "el suelo básico es el de pasillo")


func test_finishes_are_textured() -> void:
	# Un patrón, no un color plano: dentro del rombo hay al menos dos colores distintos.
	var style: ArtStyle = ArtStyle.current()
	var image: Image = (TilesetFactory.build().get_source(TilesetFactory.GROUND_SOURCE_ID) as TileSetAtlasSource).texture.get_image()
	for i in range(style.floor_finishes.size()):
		var colors: Dictionary = {}
		for y in range(8, 24):
			for x in range(20, 44):
				colors[image.get_pixel(i * 64 + x, y).to_rgba32()] = true
		assert_true(colors.size() >= 2, "%s tiene textura (%d colores)" % [style.floor_finishes[i].id, colors.size()])
