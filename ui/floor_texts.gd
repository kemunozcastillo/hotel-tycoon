class_name FloorTexts
extends RefCounted
## Textos en español de las plantas del hotel. Funciones puras.


## El nombre de una planta: «Sótano», «Planta baja», «Planta 2».
static func level_name(level: int) -> String:
	if level < 0:
		return "Sótano" if level == -1 else "Sótano %d" % -level
	if level == 0:
		return "Planta baja"
	return "Planta %d" % level


## El nombre corto para un botón: «Sótano», «Baja», «1».
static func short_name(level: int) -> String:
	if level < 0:
		return "Sótano" if level == -1 else "S%d" % -level
	if level == 0:
		return "Baja"
	return str(level)


## Adónde se va: «al sótano», «a la planta baja», «a la planta 2».
static func to_level_text(level: int) -> String:
	if level < 0:
		return "al " + level_name(level).to_lower()
	return "a la " + level_name(level).to_lower()
