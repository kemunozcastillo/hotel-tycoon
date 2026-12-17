# Sonido — diseño

## Para qué

Hoy el juego no tiene sonido. El objetivo es que construir, cobrar o recibir una mala nota **se
oigan**: que el jugador note sin mirar lo que pasa en el hotel, con un fondo de jazz suave de
vestíbulo que acompañe sin cansar.

**Objetivos**
- Efectos breves y discretos para lo que hace el jugador y para lo importante que pasa en el hotel.
- Música de fondo tranquila y elegante (jazz de vestíbulo) que alterna dos pistas.
- Volumen de música y de efectos, y silencio, en el menú de pausa y en el de inicio, guardados aparte
  de la partida.

**No son objetivos (por ahora)**
- Sonido posicional (que suene más fuerte lo que está cerca de la cámara).
- Ambiente de fondo aparte de la música (murmullo, pasos de los agentes...).
- Más pistas, música distinta según la hora o según el estado del hotel.

**Antiobjetivos** (fallaría aunque funcionara)
- Que un derribo grande o pintar suelo arrastrando suene como una ametralladora.
- Que el audio toque `sim/` o el formato de guardado, o que los tests headless dejen de correr sin
  dispositivo de audio.
- Que la música sea protagonista: debe poder sonar horas sin molestar.

## Decisiones del usuario

- **Origen**: los efectos se **generan por código** (síntesis al arrancar, coherente con el arte por
  código) y la **música son dos pistas CC0** descargadas con su permiso, una a una:
  - «Mocha Frapp», de Pro Sensory (`assets/music/mocha_frapp.mp3`, 3,1 MB)
  - «Blue Intermission», de congusbongus (`assets/music/blue_intermission.ogg`, 1,5 MB)

  Su procedencia, licencia y huella están en `assets/music/CREDITS.md`.
- **Música**: jazz suave de lobby; las dos pistas **se alternan**.
- **Montaje**: opción A (abajo).

## Enfoques considerados

- **A. Nodo de audio por partida y música colgada de la raíz (elegido).** Un nodo `GameAudio` lo crea
  `main.gd` en `_build()` y escucha las señales de `sim/`. La música vive en un nodo que se cuelga de
  la raíz del árbol la primera vez, así que no se corta al pasar del menú a la partida, y no hace
  falta tocar `project.godot`. Apenas toca código ajeno.
- **B. Autoload.** Es más cómodo de llamar, pero obliga a tocar `project.godot` y existiría también
  en tests y comprobaciones.
- **C. Llamadas a mano en cada panel.** Da control fino, pero toca mucha lógica de `ui/` y `view/` y
  chocaría con la sesión de objetivos.

## Diseño

Todo en **`view/audio/`**. Nada de audio en `sim/`.

- **`SoundSynth`** (funciones puras): convierte una receta en muestras PCM de 16 bits mono, a
  22 050 Hz, y en un `AudioStreamWAV`. Una receta es una lista de **voces**, cada una con:
  - forma de onda (seno, triángulo, cuadrada suave o ruido) y frecuencia inicial y final;
  - instante de inicio, ataque, caída y ganancia.

  Se normaliza para no saturar.
- **`SoundStyle`** (como `ArtStyle`): el id del efecto → la receta, su volumen, la pausa mínima
  entre repeticiones y la prioridad. Guarda en caché los `AudioStreamWAV` ya generados. Efectos:

  | id | cuándo | idea del sonido |
  |---|---|---|
  | `place_floor` | se pone suelo | golpecito de madera grave |
  | `place_wall` | se pone pared | golpe seco más lleno |
  | `place_door` | se pone puerta | clic de picaporte |
  | `place_furniture` | se pone un mueble | golpe sordo de madera |
  | `remove` | se quita cualquier pieza | golpe con ruido, descendente |
  | `remove_big` | un derribo de 12 piezas o más en el mismo fotograma | lo mismo, más grave y largo |
  | `error` | fondos insuficientes, contratar sin dinero, horario rechazado | dos zumbidos graves cortos |
  | `cash` | entra un anticipo o una liquidación de un huésped | campanita de caja registradora |
  | `coins` | venta de piezas, del inventario o de montones | tintineo de monedas |
  | `guest_arrived` | llega un huésped | dos notas suaves ascendentes |
  | `desk_bell` | check-in | timbre de recepción («ding») |
  | `guest_left` | se va un huésped | dos notas suaves descendentes |
  | `good_review` | nota de 9 o más | arpegio ascendente brillante |
  | `bad_review` | nota de 4 o menos | dos notas menores descendentes |
  | `hired` | se contrata a alguien | acorde corto y amable |
  | `speed` | cambia la velocidad (x1, x2, x3) | tic, más agudo cuanto más rápido |
  | `pause` | se pausa el reloj | blip grave |
  | `click` | se pulsa cualquier botón de la interfaz | clic muy corto |
  | `star_earned` | (para la sesión de objetivos) | destello ascendente |
  | `goal_completed` | (para la sesión de objetivos) | pequeña fanfarria de tres notas |

- **`SoundLimiter`** (lógica pura, con su test): recibe peticiones y decide qué suena.
  - Un mismo efecto suena **una vez por fotograma**, aunque lleguen 100 peticiones; las cuenta, para
    poder elegir `remove_big`.
  - Cada efecto tiene una **pausa mínima** entre repeticiones (por defecto 60 ms; `error`, 400 ms).
  - Hay un **máximo de voces** a la vez (8). Si están todas ocupadas, el efecto nuevo solo entra si
    tiene más prioridad que la voz más baja, y la sustituye.
  - Una pequeña variación de tono (±4 %), con semilla, para que no suene repetitivo.
- **`GameAudio`** (`Node`, lo crea `main.gd` en `_build()` con una línea): se conecta a las señales y
  pide efectos; en `_process` vacía el limitador y reproduce con un grupo de `AudioStreamPlayer` en el
  canal Efectos.
  - Mapa: `cell_changed` / `edge_changed` / `furniture_changed` (mira el estado nuevo de la celda o la
    arista para saber si se puso o se quitó, y de qué pieza se trata).
  - `funds_insufficient`, `hire_failed`, `schedule_rejected` y `staff_hired`.
  - `Ledger.transaction_recorded`, por categoría.
  - `guest_arrived`, `guest_checked_in`, `guest_left`, `guest_reviewed` (por la nota) y
    `clock.speed_changed`.
  - **Clics**: escucha `SceneTree.node_added` y conecta `pressed` de cada `BaseButton` que aparece,
    sin tocar `ui/`.
  - **Para la sesión de objetivos**: `game_audio.play_event(&"star_earned")` y
    `play_event(&"goal_completed")`; las recetas ya existen. Basta con conectar sus señales en
    `main.gd` con una línea.
- **`MusicPlayer`** (`Node` con `process_mode = ALWAYS`): `MusicPlayer.ensure(tree)` lo cuelga de la
  raíz si no existe, así que sigue sonando al cambiar de escena. Alterna las pistas en orden y deja
  unos 3 s de silencio entre una y otra. Las pistas se importan sin bucle. Con el árbol en pausa (menú
  de pausa) la música baja 6 dB, sin cortarse.
- **`AudioBuses`**: crea por código los canales **Música** y **Efectos** si no existen.
- **`AudioSettings`**: `user://settings.cfg` (`ConfigFile`, sección `audio`) con `music_volume`
  (0..1, por defecto 0,4), `effects_volume` (0..1, por defecto 0,7) y `muted`. Lo que no sea válido
  vuelve al valor por defecto. Se aplica a los canales al arrancar y en cada cambio; se guarda solo
  cuando el jugador toca un ajuste. Admite otra carpeta (para los tests).
- **`ui/sound_settings_box.gd`** (`SoundSettingsBox`): dos barras («Música», «Efectos») y la casilla
  «Silencio». Se añade con una o dos líneas al final de la pausa y del menú de inicio.

**Comprobaciones con ventana**: `interaction_check` y `menu_check` silencian el audio sin guardar
ajustes (un silencio que no se escribe en el archivo) para no tocar los del jugador. Comprueban además
que existen `GameAudio` y la música, que un derribo grande da un solo efecto en su fotograma y que la
caja de sonido aparece en la pausa.

**Exportación**: el preset ya exporta los recursos importados (`all_resources`); los `.import` de las
pistas se versionan. Se comprueba con `--export-pack` que el `.pck` lleva las pistas.

## Lo que queda al constructor

- Los valores exactos de cada receta (frecuencias, duraciones, ganancias): se ajustan de oído;
  ninguno debe pasar de ~0,6 s, salvo `remove_big` y `goal_completed`.
- Los nombres internos de las funciones, mientras se respete lo anterior.
- Si la `SALE` de un derribo suena también como `coins`: sí, el limitador ya evita el exceso.
