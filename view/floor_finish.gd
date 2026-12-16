class_name FloorFinish
extends RefCounted
## Un acabado de suelo de un estilo visual (tarima, moqueta, baldosa...): el patrón con que se
## dibuja su rombo y sus dos colores. Lo pinta `GroundPainter`.

enum Pattern {
	PLANKS, ## Tablas a lo largo del eje X con juntas escalonadas.
	CARPET, ## Moqueta: color con grano y un motivo de puntos.
	TILES, ## Baldosas de 2 x 2 por celda, alternando los dos colores, con junta.
	PARQUET, ## Parqué en cesta: bloques de 2 x 2 con tiras alternando la dirección.
	CONCRETE, ## Hormigón: color con motas.
}

var id: StringName = &""
var pattern: Pattern = Pattern.PLANKS
var base: Color = Color.WHITE
var accent: Color = Color.WHITE


func _init(p_id: StringName, p_pattern: Pattern, p_base: Color, p_accent: Color) -> void:
	id = p_id
	pattern = p_pattern
	base = p_base
	accent = p_accent
