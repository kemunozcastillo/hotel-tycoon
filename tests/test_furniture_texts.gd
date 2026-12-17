extends TestCase
## Pruebas de los textos de la herramienta de muebles (sin dibujar nada).


func test_problem_texts() -> void:
	var bed: FurnitureType = FurnitureCatalog.load_default().get_type(&"bed")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.NO_FLOOR, bed), "Hace falta suelo")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.OUT_OF_BOUNDS, bed), "Fuera del mapa")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.OCCUPIED, bed), "Ocupado")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.PILE, bed), "Hay piezas en el suelo")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.CROSSES_WALL, bed), "Cruza una pared")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.SPOT_BLOCKED, bed), "No queda sitio para usarlo")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.COVERS_SPOT, bed), "Tapa el acceso de otro mueble")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.NONE, bed), "")
	var sofa: FurnitureType = FurnitureCatalog.load_default().get_type(&"sofa")
	assert_eq(FurnitureTexts.problem_text(FurniturePlacement.Problem.LOCKED, sofa), "Se desbloquea con ★★★★")


func test_star_texts() -> void:
	assert_eq(FurnitureTexts.stars_text(2), "★★")
	assert_eq(FurnitureTexts.stars_text(0), "")
	assert_eq(FurnitureTexts.locked_text(3), "Se desbloquea con ★★★")


func test_button_text() -> void:
	var bed: FurnitureType = FurnitureCatalog.load_default().get_type(&"bed")
	assert_eq(FurnitureTexts.button_text(bed), "Cama (%s)" % MoneyTexts.format(bed.price))
