class_name SaveSlots
extends RefCounted
## Las ranuras de partida: 5 que elige el jugador y el autoguardado (compartido por todas). Cada
## ranura es un archivo de `SaveGame` (`<id>.json`); aquí solo se listan y se resumen, sin cambiar
## el formato.
##
## La ranura 1 es `SaveGame.MANUAL_SLOT` (`manual.json`): así las partidas guardadas antes de que
## hubiera ranuras siguen apareciendo y el F5 del juego arrancado directamente guarda en la 1.

const COUNT: int = 5


## Resumen de una ranura para mostrarlo en un menú.
class SlotInfo:
	var id: StringName = &""
	## 1..COUNT para las del jugador; 0 para el autoguardado.
	var number: int = 0
	## Si hay archivo.
	var exists: bool = false
	## Si el archivo se puede leer como partida (solo se mira por encima: el reloj y el saldo).
	var valid: bool = false
	## Fecha del archivo (segundos Unix); 0 si no existe.
	var modified_time: int = 0
	var total_minutes: float = 0.0
	var balance: int = 0

	func is_auto() -> bool:
		return number == 0


## Id de la ranura `number` (1..COUNT).
static func slot_id(number: int) -> StringName:
	assert(number >= 1 and number <= COUNT, "ranura fuera de rango")
	if number == 1:
		return SaveGame.MANUAL_SLOT
	return StringName("slot_%d" % number)


## Los ids de las ranuras del jugador, en orden.
static func manual_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for number in range(1, COUNT + 1):
		ids.append(slot_id(number))
	return ids


## Número (1..COUNT) de una ranura del jugador; 0 si es el autoguardado o no es una ranura.
static func number_of(slot: StringName) -> int:
	for number in range(1, COUNT + 1):
		if slot_id(number) == slot:
			return number
	return 0


## Resumen de una ranura leyendo su archivo.
static func describe(slot: StringName, directory: String = SaveGame.SAVE_DIR) -> SlotInfo:
	var info := SlotInfo.new()
	info.id = slot
	info.number = number_of(slot)
	var path: String = SaveGame.slot_path(slot, directory)
	if not FileAccess.file_exists(path):
		return info
	info.exists = true
	info.modified_time = FileAccess.get_modified_time(path)
	var errors: Array[String] = []
	var data: Dictionary = SaveGame.parse_text(FileAccess.get_file_as_string(path), errors)
	if not errors.is_empty() or data.get("game") != SaveGame.GAME_ID:
		return info
	var reader := SaveReader.new()
	info.total_minutes = reader.read_float(reader.read_dict(data, "clock", "partida"), "total_minutes", "reloj", 0.0)
	info.balance = reader.read_int(reader.read_dict(data, "ledger", "partida"), "balance", "libro")
	info.valid = reader.is_ok()
	return info


## Las 5 ranuras del jugador y, al final, el autoguardado.
static func list_all(directory: String = SaveGame.SAVE_DIR) -> Array[SlotInfo]:
	var infos: Array[SlotInfo] = []
	for slot: StringName in manual_ids():
		infos.append(describe(slot, directory))
	infos.append(describe(SaveGame.AUTO_SLOT, directory))
	return infos


## La ranura más reciente de las que existen y se pueden leer; &"" si no hay ninguna. Con la misma
## fecha (el reloj del archivo va por segundos) gana la del jugador de número más bajo, y el
## autoguardado va el último.
static func most_recent(infos: Array[SlotInfo]) -> StringName:
	var best: SlotInfo = null
	for info: SlotInfo in infos:
		if not info.exists or not info.valid:
			continue
		if best == null or info.modified_time > best.modified_time or (
				info.modified_time == best.modified_time and _ranks_before(info, best)):
			best = info
	return best.id if best != null else &""


## Si hay alguna partida que continuar.
static func has_any(infos: Array[SlotInfo]) -> bool:
	return not most_recent(infos).is_empty()


static func _ranks_before(a: SlotInfo, b: SlotInfo) -> bool:
	if a.is_auto() != b.is_auto():
		return not a.is_auto()
	return a.number < b.number
