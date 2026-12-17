class_name ClassicWarmFurniture
extends RefCounted
## Recetas de muebles del estilo «clásico cálido» (ver FurnitureRecipe). Coordenadas del mueble sin
## girar: x, y en celdas dentro de su marco (ancho x alto del catálogo) y z en píxeles. El frente de
## cada mueble está donde se usa: la cama por +x (la almohada y el cabecero en la celda origen), el
## mostrador con el cliente en +y y el empleado en -y, el inodoro y el lavabo por +y; la mesilla y el
## armario abren por +y y el sofá tiene el respaldo en -x. El color principal es el del catálogo
## (`FurnitureType.color`).

const LINEN: Color = Color(0.95, 0.93, 0.87)
const PILLOW: Color = Color(0.99, 0.98, 0.95)
const PAPER: Color = Color(0.97, 0.96, 0.92)
const BRASS: Color = Color(0.80, 0.64, 0.30)
const LAMPSHADE: Color = Color(0.98, 0.91, 0.72)
const WATER: Color = Color(0.62, 0.78, 0.86)
const MIRROR: Color = Color(0.74, 0.86, 0.92)
const CHROME: Color = Color(0.78, 0.80, 0.82)
const TERRACOTTA: Color = Color(0.72, 0.40, 0.25)
const SOIL: Color = Color(0.30, 0.22, 0.15)
const LEAF: Color = Color(0.24, 0.58, 0.26)
const LEAF_LIGHT: Color = Color(0.38, 0.72, 0.34)
const LEAF_DARK: Color = Color(0.14, 0.40, 0.18)


## Tamaño (sin girar) para el que está pensada cada receta: si el catálogo cambia el tamaño de un
## mueble, se usa la caja por defecto en vez de una receta que no cabría.
const SIZES: Dictionary = {
	&"bed": Vector2i(1, 2), &"desk": Vector2i(2, 1), &"toilet": Vector2i(1, 1), &"sink": Vector2i(1, 1),
	&"nightstand": Vector2i(1, 1), &"wardrobe": Vector2i(1, 1), &"sofa": Vector2i(1, 2),
	&"plant": Vector2i(1, 1), &"rug": Vector2i(1, 1), &"stairs": Vector2i(1, 2),
}
## Peldaños de la escalera y altura que gana cada uno (sube hacia −y: el último, en la celda origen,
## llega a la mitad de una planta; el resto de la subida es el hueco de la planta de encima).
const STAIR_STEPS: int = 6
const STAIR_STEP_RISE: float = 5.0


## La receta de un tipo del catálogo, o null si este estilo no tiene una para él (o no es del
## tamaño previsto). El color principal es el del tipo.
static func recipe_for(style: ArtStyle, type: FurnitureType) -> FurnitureRecipe:
	if SIZES.get(type.id, Vector2i(-1, -1)) != type.size:
		return null
	match type.id:
		&"bed":
			return _bed(style, type.color)
		&"desk":
			return _desk(style, type.color)
		&"toilet":
			return _toilet(type.color)
		&"sink":
			return _sink(type.color)
		&"nightstand":
			return _nightstand(style, type.color)
		&"wardrobe":
			return _wardrobe(style, type.color)
		&"sofa":
			return _sofa(type.color)
		&"plant":
			return _plant()
		&"rug":
			return _rug(type.color)
		&"stairs":
			return _stairs(style, type.color)
	return null


## Escalera de 1 x 2: peldaños de madera que suben hacia −y (de la entrada, en +y, a la celda origen)
## entre dos zancas oscuras.
static func _stairs(style: ArtStyle, tread: Color) -> FurnitureRecipe:
	var recipe := FurnitureRecipe.new()
	for i in range(STAIR_STEPS):
		var y_low: float = 2.0 - float(i + 1) * 2.0 / STAIR_STEPS
		var y_high: float = 2.0 - float(i) * 2.0 / STAIR_STEPS
		recipe.add(Vector3(0.12, y_low, 0.0), Vector3(0.88, y_high, float(i + 1) * STAIR_STEP_RISE), tread)
	recipe.add(Vector3(0.0, 0.0, 0.0), Vector3(0.12, 2.0, 6.0), style.wood_dark)
	recipe.add(Vector3(0.88, 0.0, 0.0), Vector3(1.0, 2.0, 6.0), style.wood_dark)
	return recipe


## El hueco de una escalera en la planta de encima (misma huella y giro que la escalera): un agujero
## oscuro con barandilla a los lados largos.
static func stairwell_recipe(style: ArtStyle) -> FurnitureRecipe:
	return FurnitureRecipe.new() \
		.add(Vector3(0.0, 0.0, 0.0), Vector3(1.0, 2.0, 1.0), style.stairwell) \
		.add(Vector3(0.0, 0.0, 0.0), Vector3(0.08, 2.0, 16.0), style.wood_mid) \
		.add(Vector3(0.92, 0.0, 0.0), Vector3(1.0, 2.0, 16.0), style.wood_mid)


## Cama de 1 x 2 (altura 10): somier de madera, colchón, colcha del color de la cama desde los pies,
## almohada y cabecero alto en la celda origen.
static func _bed(style: ArtStyle, blanket: Color) -> FurnitureRecipe:
	return FurnitureRecipe.new() \
		.add(Vector3(0.0, 0.0, 0.0), Vector3(1.0, 0.14, 20.0), style.wood_dark) \
		.add(Vector3(0.0, 0.14, 0.0), Vector3(1.0, 2.0, 4.0), style.wood_mid) \
		.add(Vector3(0.06, 0.16, 4.0), Vector3(0.94, 1.96, 7.0), LINEN) \
		.add(Vector3(0.18, 0.22, 7.0), Vector3(0.82, 0.62, 10.0), PILLOW) \
		.add(Vector3(0.04, 0.74, 7.0), Vector3(0.96, 1.98, 10.0), blanket) \
		.add(Vector3(0.04, 0.74, 10.0), Vector3(0.96, 0.84, 10.5), blanket.lightened(0.25))


## Mostrador de 2 x 1 (altura 18): cuerpo con un faldón oscuro por delante (el lado del cliente, +y),
## encimera clara y unos papeles encima.
static func _desk(style: ArtStyle, body: Color) -> FurnitureRecipe:
	return FurnitureRecipe.new() \
		.add(Vector3(0.04, 0.12, 0.0), Vector3(1.96, 0.84, 15.0), body) \
		.add(Vector3(0.0, 0.84, 0.0), Vector3(2.0, 0.96, 15.0), style.wood_dark) \
		.add(Vector3(0.1, 0.9, 4.0), Vector3(1.9, 0.97, 11.0), body.lightened(0.12)) \
		.add(Vector3(0.0, 0.08, 15.0), Vector3(2.0, 0.98, 18.0), style.wood_light) \
		.add(Vector3(1.25, 0.3, 18.0), Vector3(1.6, 0.6, 18.8), PAPER) \
		.add(Vector3(0.35, 0.35, 18.0), Vector3(0.48, 0.48, 21.0), BRASS)


## Inodoro de 1 x 1 (altura 14), con la cisterna atrás (-y) y la taza hacia +y.
static func _toilet(porcelain: Color) -> FurnitureRecipe:
	return FurnitureRecipe.new() \
		.add(Vector3(0.2, 0.06, 0.0), Vector3(0.8, 0.3, 14.0), porcelain.darkened(0.06)) \
		.add(Vector3(0.36, 0.3, 0.0), Vector3(0.64, 0.78, 5.0), porcelain.darkened(0.08)) \
		.add(Vector3(0.26, 0.3, 5.0), Vector3(0.74, 0.86, 9.0), porcelain) \
		.add(Vector3(0.34, 0.4, 9.0), Vector3(0.66, 0.78, 9.4), WATER) \
		.add(Vector3(0.2, 0.06, 14.0), Vector3(0.8, 0.3, 15.0), porcelain.lightened(0.3))


## Lavabo de 1 x 1 (altura 16): pie, pila con el agua, grifo y un espejo en la pared de atrás (-y).
static func _sink(porcelain: Color) -> FurnitureRecipe:
	return FurnitureRecipe.new() \
		.add(Vector3(0.2, 0.0, 20.0), Vector3(0.8, 0.05, 36.0), MIRROR) \
		.add(Vector3(0.4, 0.3, 0.0), Vector3(0.6, 0.55, 11.0), porcelain.darkened(0.08)) \
		.add(Vector3(0.14, 0.18, 11.0), Vector3(0.86, 0.84, 16.0), porcelain) \
		.add(Vector3(0.24, 0.36, 16.0), Vector3(0.76, 0.76, 16.3), WATER) \
		.add(Vector3(0.45, 0.2, 16.0), Vector3(0.55, 0.32, 20.0), CHROME)


## Mesilla de 1 x 1 (altura 10) con un cajón por +y y una lámpara encima.
static func _nightstand(style: ArtStyle, body: Color) -> FurnitureRecipe:
	return FurnitureRecipe.new() \
		.add(Vector3(0.16, 0.16, 0.0), Vector3(0.84, 0.84, 10.0), body) \
		.add(Vector3(0.22, 0.84, 3.0), Vector3(0.78, 0.89, 8.0), style.wood_dark) \
		.add(Vector3(0.46, 0.88, 5.0), Vector3(0.54, 0.92, 6.0), BRASS) \
		.add(Vector3(0.42, 0.42, 10.0), Vector3(0.58, 0.58, 14.0), BRASS) \
		.add(Vector3(0.3, 0.3, 14.0), Vector3(0.7, 0.7, 21.0), LAMPSHADE)


## Armario de 1 x 1 (altura 30) con dos puertas por +y, tiradores y cornisa.
static func _wardrobe(style: ArtStyle, body: Color) -> FurnitureRecipe:
	var door: Color = body.lightened(0.12)
	return FurnitureRecipe.new() \
		.add(Vector3(0.06, 0.12, 0.0), Vector3(0.94, 0.86, 28.0), body) \
		.add(Vector3(0.1, 0.86, 2.0), Vector3(0.48, 0.9, 26.0), door) \
		.add(Vector3(0.52, 0.86, 2.0), Vector3(0.9, 0.9, 26.0), door) \
		.add(Vector3(0.42, 0.9, 13.0), Vector3(0.46, 0.93, 17.0), BRASS) \
		.add(Vector3(0.54, 0.9, 13.0), Vector3(0.58, 0.93, 17.0), BRASS) \
		.add(Vector3(0.02, 0.08, 28.0), Vector3(0.98, 0.92, 30.0), style.wood_dark)


## Sofá de 1 x 2 (altura 12): asiento con cojines, respaldo en -x y brazos en los extremos.
static func _sofa(fabric: Color) -> FurnitureRecipe:
	var cushion: Color = fabric.lightened(0.1)
	return FurnitureRecipe.new() \
		.add(Vector3(0.0, 0.0, 0.0), Vector3(0.28, 2.0, 15.0), fabric.darkened(0.12)) \
		.add(Vector3(0.28, 0.16, 0.0), Vector3(0.94, 1.84, 6.0), fabric) \
		.add(Vector3(0.3, 0.2, 6.0), Vector3(0.9, 0.98, 9.0), cushion) \
		.add(Vector3(0.3, 1.02, 6.0), Vector3(0.9, 1.8, 9.0), cushion) \
		.add(Vector3(0.28, 0.0, 0.0), Vector3(0.94, 0.16, 12.0), fabric.darkened(0.06)) \
		.add(Vector3(0.28, 1.84, 0.0), Vector3(0.94, 2.0, 12.0), fabric.darkened(0.06))


## Planta de 1 x 1 (altura 22): maceta de barro con tierra y un follaje de hojas (detalle dibujado).
static func _plant() -> FurnitureRecipe:
	var recipe := FurnitureRecipe.new() \
		.add(Vector3(0.3, 0.3, 0.0), Vector3(0.7, 0.7, 9.0), TERRACOTTA) \
		.add(Vector3(0.27, 0.27, 9.0), Vector3(0.73, 0.73, 10.5), TERRACOTTA.lightened(0.12)) \
		.add(Vector3(0.33, 0.33, 10.5), Vector3(0.67, 0.67, 10.8), SOIL)
	recipe.decorate = _draw_foliage
	return recipe


## Alfombra de 1 x 1, plana: ribete, centro del color de la alfombra y un medallón.
static func _rug(color: Color) -> FurnitureRecipe:
	return FurnitureRecipe.new() \
		.add(Vector3(0.04, 0.04, 0.0), Vector3(0.96, 0.96, 1.0), color.darkened(0.3)) \
		.add(Vector3(0.12, 0.12, 1.0), Vector3(0.88, 0.88, 1.2), color) \
		.add(Vector3(0.38, 0.38, 1.2), Vector3(0.62, 0.62, 1.4), LAMPSHADE)


## Hojas de la planta: unos óvalos verdes por encima de la maceta.
static func _draw_foliage(canvas: CanvasItem, cell_top: Vector2, _local_cell: Vector2i, _rotation: int) -> void:
	var center: Vector2 = IsoBox.point(cell_top, 0.5, 0.5, 16.0)
	for blob: Array in [[Vector2(-6, 2), 7.0, LEAF_DARK], [Vector2(6, 1), 7.0, LEAF_DARK],
			[Vector2(-4, -4), 7.5, LEAF], [Vector2(5, -5), 7.0, LEAF], [Vector2(0, -9), 7.5, LEAF],
			[Vector2(-2, -11), 4.0, LEAF_LIGHT], [Vector2(3, -3), 3.5, LEAF_LIGHT]]:
		var radius: float = blob[1]
		canvas.draw_colored_polygon(_ellipse(center + (blob[0] as Vector2), Vector2(radius, radius * 0.8)), blob[2])


static func _ellipse(center: Vector2, radius: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(14):
		var angle: float = TAU * float(i) / 14.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	return points
