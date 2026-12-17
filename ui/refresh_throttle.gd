class_name RefreshThrottle
extends RefCounted
## Cuándo rehacer un panel: en el primer fotograma tras marcarlo sucio (`mark_dirty`, por una señal de
## lo que muestra; varias marcas, un solo refresco) y, aunque nada lo marque, cada `INTERVAL` segundos
## (lo que cambia con el tiempo: el reloj, las esperas, el estado de los agentes). Así un panel no se
## rehace en cada fotograma pero nunca muestra datos viejos más de un instante.

const INTERVAL: float = 0.25

var _dirty: bool = true
var _elapsed: float = 0.0


func mark_dirty() -> void:
	_dirty = true


## Si hay que rehacer el panel en este fotograma (`delta`: segundos desde el anterior).
func should_refresh(delta: float) -> bool:
	_elapsed += delta
	if not _dirty and _elapsed < INTERVAL - 0.000001:
		return false
	_dirty = false
	_elapsed = 0.0
	return true
