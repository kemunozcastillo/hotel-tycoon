class_name SaveSlotTexts
extends RefCounted
## Textos en español de las ranuras de partida (menú de inicio y menú de pausa). Funciones puras.


## "Ranura 2" o "Autoguardado".
static func slot_name(info: SaveSlots.SlotInfo) -> String:
	return "Autoguardado" if info.is_auto() else "Ranura %d" % info.number


## Lo que se sabe de la partida: "Día 3 14:05 · 1.234 € · guardada 15/12/2026 18:40", "vacía" o
## "archivo dañado". `utc_offset_minutes` pasa la fecha del archivo a la hora local.
static func detail(info: SaveSlots.SlotInfo, utc_offset_minutes: int = 0) -> String:
	if not info.exists:
		return "vacía"
	if not info.valid:
		return "archivo dañado"
	return "%s · %s · guardada %s" % [MoneyTexts.clock_text(info.total_minutes),
			MoneyTexts.format(info.balance), file_date(info.modified_time, utc_offset_minutes)]


## "Ranura 2 — Día 3 14:05 · 1.234 € · guardada 15/12/2026 18:40".
static func slot_line(info: SaveSlots.SlotInfo, utc_offset_minutes: int = 0) -> String:
	return "%s — %s" % [slot_name(info), detail(info, utc_offset_minutes)]


## Texto del botón Continuar: "Continuar — Ranura 2 · Día 3 14:05", o solo "Continuar" si no hay.
static func continue_text(info: SaveSlots.SlotInfo) -> String:
	if info == null or not info.exists or not info.valid:
		return "Continuar"
	return "Continuar — %s · %s" % [slot_name(info), MoneyTexts.clock_text(info.total_minutes)]


## "15/12/2026 18:40" a partir de segundos Unix y el desfase de la hora local en minutos.
static func file_date(unix_time: int, utc_offset_minutes: int = 0) -> String:
	var date: Dictionary = Time.get_datetime_dict_from_unix_time(unix_time + utc_offset_minutes * 60)
	return "%02d/%02d/%d %02d:%02d" % [date["day"], date["month"], date["year"], date["hour"], date["minute"]]


## Desfase de la hora local del sistema, en minutos.
static func local_utc_offset() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0))


## Los avisos de una partida cargada, para el aviso de carga: los dos primeros, separados por «; »
## (así el de los muebles no tapa el de las estrellas). Vacío si no hay ninguno.
static func load_warnings_text(warnings: Array[String]) -> String:
	return "; ".join(PackedStringArray(warnings.slice(0, 2)))
