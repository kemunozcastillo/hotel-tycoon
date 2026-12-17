class_name AudioBuses
extends RefCounted
## Los canales de audio del juego, creados por código (no hay archivo de canales): Música y Efectos,
## ambos hacia Master. El volumen y el silencio de los ajustes van en ellos, nunca en Master (las
## comprobaciones con ventana silencian Master sin tocar los ajustes del jugador).

const MUSIC: StringName = &"Music"
const EFFECTS: StringName = &"Effects"
## Por debajo de este volumen lineal el canal se silencia (linear_to_db(0) sería -inf).
const SILENT_LINEAR: float = 0.001


## Crea los canales que falten. Se puede llamar las veces que haga falta.
static func ensure() -> void:
	for bus: StringName in [MUSIC, EFFECTS]:
		if AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var index: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, &"Master")


## Pone el volumen (0..1) de un canal; con `muted` o volumen casi 0 lo silencia.
static func set_volume(bus: StringName, linear: float, muted: bool) -> void:
	ensure()
	var index: int = AudioServer.get_bus_index(bus)
	var silent: bool = muted or linear <= SILENT_LINEAR
	AudioServer.set_bus_mute(index, silent)
	AudioServer.set_bus_volume_db(index, 0.0 if linear <= SILENT_LINEAR else linear_to_db(linear))
