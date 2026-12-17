# Fase de objetivos y progresión (estrellas) — diseño

Fecha: 2026-12-17. Estado: borrador para revisión.

## Intención

Hoy el hotel funciona entero (construcción, huéspedes, economía, personal, muebles con confort,
baños, notas y reputación), pero **no hay nada que conseguir ni hacia lo que avanzar**: todo está
disponible desde el primer minuto y la partida no tiene meta ni final.

Esta fase añade una **progresión por estrellas**: el hotel empieza sin estrellas y sube de categoría
(hasta 5) al cumplir **metas medibles con lo que ya existe**. Cada estrella **desbloquea muebles**
que hoy están disponibles desde el principio y da un **premio en dinero**. La primera estrella son
los **primeros pasos** (una guía: recepción, puerta a la acera, dormitorio, baño, recepcionista,
primer huésped). Al llegar a 5 estrellas sale una **pantalla de final** y se puede seguir jugando.
No hay derrota.

## Decisiones del usuario

- **Desbloquear = retener lo que ya existe** (no contenido nuevo ni solo premios): se empieza con
  cama, mostrador, inodoro, lavabo y planta; el resto de muebles llega con las estrellas.
- **Final** con pantalla de 5 estrellas y la opción de seguir jugando; **sin bancarrota**.
- **Guía de primeros pasos = metas de la 1.ª estrella** (no un sistema aparte).
- **Partidas viejas**: al cargar reciben las estrellas que les correspondan (metas ya cumplidas
  tachadas, en cascada), **sin cobrar premios** y sin la pantalla de final.
- **Enfoque**: comprobar las metas en cada tick (ver «Enfoques»).
- Cada meta **se tacha al cumplirse y se queda tachada** (una mala racha no quita lo conseguido) y
  las estrellas nunca se pierden. (Propuesto por mí, aceptado sin objeción.)
- **Cambio de la regla del confort** (a raíz de la revisión: hoy el confort se amontona y con
  cama + 8 plantas se llega a Lujosa sin estrellas): **cada tipo de mueble cuenta una vez**, y además
  **cuentan el tamaño de la habitación y tener baño privado**. Las cifras son propuesta mía (ver
  «Confort»).

## Objetivos

- `data/star_levels.json`: por estrella, nombre, metas y premio. Cargado como los demás catálogos.
- `required_stars` en `data/furniture_types.json` (0 = desde el principio).
- Confort nuevo: cada tipo de mueble una vez, más tamaño y baño privado (`RoomComfort`).
- `StarProgress` en `sim/`: estrellas actuales, metas de la siguiente con su progreso, señales.
- `BuildCommands` no deja colocar un mueble bloqueado (problema `LOCKED`), no solo la barra.
- Premio al ganar una estrella: un movimiento nuevo del libro (`AWARD`, «Premios»).
- UI: botón de estrellas junto a la reputación (tecla `G`), panel de metas, avisos de meta cumplida
  y de estrella ganada, muebles bloqueados desactivados en la fila de Muebles con las estrellas que
  piden, pantalla de final.
- Guardado versión 6 con su paso en `migrate`.

## Fuera de alcance

- Bancarrota o cualquier derrota.
- Bloquear tipos de habitación (los cuatro hacen falta desde el principio: el almacén para guardar,
  el baño por las necesidades), piezas de construcción (suelo, pared, puerta) o terreno.
- Contenido nuevo (muebles, habitaciones) y ampliar el terreno edificable.
- Metas después de la 5.ª estrella (la partida sigue, sin más metas).
- Perder estrellas.
- Elegir dificultad o editar metas desde el juego.

## Lo que haría que fallara aunque funcione

- Que el jugador no sepa qué hacer para la siguiente estrella: cada meta tiene un texto claro y su
  progreso («Dormitorios operativos: 4/6»).
- Que una meta se cumpla sola sin hacer nada (p. ej. «reputación ≥ 5» con la reputación inicial 5).
- Que una meta sea imposible con lo desbloqueado hasta ese momento (p. ej. pedir Lujosas antes del
  sofá).
- Que el bloqueo se salte por otro camino (colocar desde el inventario, la API de `BuildCommands`).
- Que cambie el comportamiento de los tests de otras fases (`GameState.new(...)` debe seguir
  neutro: nada bloqueado, sin metas, sin premios).
- Que una partida cargada no continúe exactamente igual.

## Enfoques considerados

1. **Comprobar las metas en cada tick** (elegido por el usuario): `StarProgress.update()` se llama
   desde `GameState.tick` y mira solo las metas de la siguiente estrella preguntando a lo que ya
   existe. Simple y determinista; la migración de partidas viejas es la misma evaluación en
   cascada. Coste: unas pocas consultas, casi todas con caché.
2. **Reaccionar a señales**: cada meta escucha las suyas (`guest_reviewed`, `room_changed`,
   `transaction_recorded`, `staff_hired`...) y se recalcula al cambiar algo. Algo más eficiente pero
   más código y riesgo de perder una señal (una meta que no se tacha).
3. **Metas como expresiones en el JSON** (un mini lenguaje): demasiado para cinco estrellas.

## Diseño

### Datos: `data/star_levels.json`

```json
{
	"star_levels": [
		{
			"name": "Primeros pasos",
			"reward": 300,
			"goals": [
				{"kind": "operational_rooms", "room_type": "reception", "target": 1},
				{"kind": "reception_reachable", "target": 1},
				{"kind": "operational_rooms", "room_type": "bedroom", "target": 1},
				{"kind": "operational_rooms", "room_type": "bathroom", "target": 1},
				{"kind": "staff_count", "staff_type": "receptionist", "target": 1},
				{"kind": "guests_served", "target": 1}
			]
		},
		{
			"name": "Hostal",
			"reward": 500,
			"goals": [
				{"kind": "operational_rooms", "room_type": "bedroom", "target": 3},
				{"kind": "guests_served", "target": 10},
				{"kind": "reputation", "target": 5.5}
			]
		},
		{
			"name": "Hotel acogedor",
			"reward": 1000,
			"goals": [
				{"kind": "operational_rooms", "room_type": "bedroom", "target": 6},
				{"kind": "reputation", "target": 6.0},
				{"kind": "day_income", "target": 400},
				{"kind": "comfort_rooms", "comfort_level": "Cómoda", "target": 1}
			]
		},
		{
			"name": "Gran hotel",
			"reward": 1500,
			"goals": [
				{"kind": "operational_rooms", "room_type": "bedroom", "target": 10},
				{"kind": "reputation", "target": 7.0},
				{"kind": "day_income", "target": 800},
				{"kind": "comfort_rooms", "comfort_level": "Cómoda", "target": 3}
			]
		},
		{
			"name": "Hotel de lujo",
			"reward": 2500,
			"goals": [
				{"kind": "operational_rooms", "room_type": "bedroom", "target": 14},
				{"kind": "reputation", "target": 8.0},
				{"kind": "day_income", "target": 1500},
				{"kind": "comfort_rooms", "comfort_level": "Lujosa", "target": 2}
			]
		}
	]
}
```

La posición en la lista es la estrella (la 1.ª entrada da la 1.ª estrella). Las cifras son
provisionales. Cambio sobre la tabla hablada: las metas de reputación son 5,5 / 6 / 7 / 8 (no 5 /
6 / 7 / 8) porque la reputación inicial ya es 5 y «≥ 5» se cumpliría sola.

**Tipos de meta** (`StarGoal.Kind`, lista fija en código; `target` siempre >= 1, o > 0 en
reputación):

| `kind` | Parámetro | Valor medido (nivel 0) |
|---|---|---|
| `operational_rooms` | `room_type` (id) | habitaciones operativas de ese tipo |
| `reception_reachable` | — | 1 si `GuestRegistry.is_reception_reachable(0)`, si no 0 |
| `staff_count` | `staff_type` (id) | empleados contratados de ese tipo (en turno o no) |
| `guests_served` | — | `GuestRegistry.total_left_happy` (huéspedes que completaron su estancia y se fueron) |
| `reputation` | — | `Reputation.get_value()` (decimal) |
| `day_income` | — | el mejor día de ingresos por estancias: máximo, sobre los días del libro (el actual incluido), de `STAY_DEPOSIT + STAY_FINAL` |
| `comfort_rooms` | `comfort_level` (nombre de un nivel del dormitorio) | dormitorios operativos cuyo nivel de confort (`RoomComfort`, regla nueva) es ese o uno mayor |

`day_income` solo cuenta estancias (no ventas de piezas: vender no debe dar estrellas) y no resta
devoluciones (es «ingresos», no beneficio). `comfort_rooms` busca el nivel por nombre en los
`comfort_levels` del tipo `bedroom` (`GuestRegistry.BEDROOM_TYPE` o como se llame la constante).

**Carga** (`StarLevels`, `sim/star_levels.gd`, con `StarLevel` y `StarGoal`): como los demás
catálogos. Una meta mal formada (kind desconocido, falta el parámetro, `target` no válido, tipo de
habitación/empleado/nivel de confort que no existe) se descarta con un aviso en `warnings`; un nivel
sin metas válidas se descarta entero con aviso (las estrellas siguientes suben un puesto). `reward`
mal formado cae a 0 con aviso. Nunca rompe el arranque. Los ids se comprueban contra los catálogos
de habitaciones y de personal en un paso aparte (`check_catalogs(room_types, staff_rules)`, como
`RoomTypeCatalog.check_furniture`), porque `StarLevels` se carga sin ellos.

`StarLevels.load_default()` lee `data/star_levels.json`; `StarLevels.disabled()` es un catálogo
vacío marcado como desactivado.

### `required_stars` en los muebles

`FurnitureType.required_stars: int` (por defecto 0; entero 0..`MAX_STARS` = 5; mal formado → 0 con
aviso). Valores en `data/furniture_types.json`:

| Mueble | `required_stars` |
|---|---|
| cama, mostrador, inodoro, lavabo, planta | 0 |
| mesilla, alfombra | 2 |
| armario | 3 |
| sofá | 4 |

Ninguna meta de la 1.ª estrella pide un mueble bloqueado (cama, mostrador, inodoro y lavabo son 0).
Que Cómoda y Lujosa lleguen cuando toca depende de la nueva regla del confort (abajo).

### Confort (cambio de regla, para todo el juego)

Hoy `RoomFurniture.comfort` suma el confort de todos los muebles de la habitación, sin límite. Pasa
a ser la suma de tres partes (`RoomComfort`, `sim/room_comfort.gd`, función pura que devuelve el
desglose):

- **Muebles**: el confort de cada **tipo** de mueble presente en la habitación, **una vez** por tipo
  (dos plantas suman 1, no 2). Utilizables o no, como hoy.
- **Tamaño**: +1 por cada `comfort_cells_step` celdas por encima de `min_area` del tipo
  (`floor((área − min_area) / paso)`; 0 si el tipo no define el paso).
- **Baño privado**: +`private_bath_comfort` si la habitación tiene baño privado
  (`BathroomFinder.private_bath_of`), **solo con las necesidades activas** (como el plus de precio
  y el punto de la nota: sin necesidades los baños no se usan).

Campos nuevos en `RoomType` (`room_types.json`, opcionales, enteros >= 0, por defecto 0; mal
formados → 0 con aviso): `comfort_cells_step` y `private_bath_comfort`. Dormitorio:
`comfort_cells_step: 5`, `private_bath_comfort: 2`, y los niveles pasan a **Cómoda 6 (+10 €)** y
**Lujosa 13 (+25 €)** (antes 4 y 9). El dormitorio va de 6 a 20 celdas, así que el tamaño da de
0 a +2.

Escalera resultante (confort máximo posible con lo desbloqueado, dormitorio de 20 celdas con baño
privado):

| Estrellas | Muebles disponibles con confort (una vez cada uno) | Máximo | Cómoda (6) | Lujosa (13) |
|---|---|---|---|---|
| 0–1 | cama 1, planta 1 | 2 + 2 + 2 = 6 | solo con 16+ celdas y baño privado | no |
| 2 | + mesilla 2, alfombra 1 | 5 + 4 = 9 | sí (p. ej. 11 celdas + todos, o baño privado) | no |
| 3 | + armario 3 | 8 + 4 = 12 | sí | no |
| 4–5 | + sofá 3 | 11 + 4 = 15 | sí | sí: todos los muebles y tamaño + baño ≥ 2 |

Así la meta de Cómoda (3.ª estrella) se consigue con lo de la 2.ª, y la de Lujosas (5.ª) exige el
sofá de la 4.ª y además un dormitorio grande o con baño propio.

Lo que usa el confort pasa a `RoomComfort`: `Economy.stay_price_of`, `GuestReview.context_for`,
`RoomInfoPanel`/`RoomTexts.comfort_line` (que muestra el desglose: «Confort 7 (muebles 5 · tamaño
1 · baño propio 1) · Cómoda (+10 €) · Lujosa con 13») y la meta `comfort_rooms`.
`RoomFurniture.comfort` se elimina (o queda solo como «muebles» del desglose) para que no haya dos
reglas. Necesita `RoomRegistry` (para el baño privado) y saber si las necesidades están activas.

Consecuencias aceptadas: un baño privado cuenta en el precio dos veces (su plus de 15 € y, si sube
el nivel, el de confort) y en la nota también (+1 por baño propio y el nivel de confort). En
partidas viejas, un dormitorio que se apoyaba en muebles repetidos puede bajar de nivel: el precio
de quien ya está alojado no cambia (se fija al asignar), los siguientes pagan según la regla nueva.
Los tests de confort, precio y nota que amontonan muebles se ajustan.

Este campo es el **mecanismo común de bloqueo**: la sesión de plantas (ascensores) usará el mismo
nombre de campo en su catálogo y `StarProgress.is_unlocked(required_stars)`.

### `StarProgress` (`sim/star_progress.gd`)

```gdscript
class_name StarProgress extends RefCounted
signal goal_completed(star: int, goal_index: int)  # star = la estrella a la que pertenece (1..5)
signal star_earned(stars: int)                      # las estrellas que tiene ahora (1..5)

var enabled: bool          # false con StarLevels.disabled()
func get_stars() -> int
func max_stars() -> int                 # niveles del catálogo
func is_complete() -> bool              # tiene todas
func is_unlocked(required_stars: int) -> bool   # desactivado: siempre true
func next_level() -> StarLevel          # null si no queda ninguna
func is_goal_done(goal_index: int) -> bool      # de la siguiente estrella
func goal_value(goal: StarGoal) -> float        # valor medido ahora (para el panel)
func update() -> void                   # evalúa; lo llama GameState.tick
func recognize_existing() -> int        # cascada sin premios; devuelve estrellas reconocidas
func serialize() -> Dictionary
func restore(data: Dictionary, reader: SaveReader) -> void
```

- Depende de `GridMap2D` no directamente: recibe `rooms`, `room_types`, `guests`, `staff`,
  `reputation`, `ledger` (y el nivel 0). Solo lee.
- **`update()`**: si está desactivado o completo, no hace nada. Para cada meta no tachada de la
  siguiente estrella mide su valor; si alcanza el objetivo la tacha y emite `goal_completed`. Si
  quedan todas tachadas: sube `stars`, anota el premio en el libro (`Ledger.Category.AWARD`, nota
  «Premio: N estrellas»; con premio 0 no anota nada), limpia las marcas para la siguiente estrella y
  emite `star_earned(stars)`. **Una estrella por llamada** (la siguiente se mira en el próximo tick).
  Orden en `GameState.tick`: al final, tras `economy.update()`.
- **Se evalúa en cada tick** (no una vez por minuto) para que sea determinista con la misma
  secuencia de ticks: así una partida cargada sigue exactamente igual sin guardar «cuándo se miró
  por última vez».
- **`recognize_existing()`**: repite la evaluación en cascada mientras la siguiente estrella quede
  completa, **sin premio ni señales**. La usa la migración.
- `is_unlocked(r)`: `not enabled or stars >= r`.

**Coste**: `operational_rooms` y `comfort_rooms` recorren las habitaciones del nivel con el estado
en caché (`RoomRegistry.get_status`); el confort suma los muebles de la habitación
(`RoomComfort`); solo se calcula para metas no tachadas de la siguiente estrella.
`day_income` recorre los días del libro: se guarda el mejor día ya visto y solo se mira el día
actual en cada tick (el mejor día no puede bajar: un día pasado no cambia). Barato en 32x32.

### Bloqueo en la construcción

- `FurniturePlacement.Problem` gana `LOCKED` **al final** del enum.
- `BuildCommands.stars_provider: Callable` (`Callable() -> int`, vacío = sin límite; lo conecta
  `GameState` solo si el progreso está activo, como `capacity_provider`). `placement_problem`
  devuelve `LOCKED` **antes** de las demás comprobaciones si `type.required_stars` supera las
  estrellas. Así `plan_place_furniture`, `place_furniture`, `BuildQuote` y la vista previa lo
  respetan, venga el mueble de la tienda o del inventario.
- Lo ya colocado no se toca; quitar, vender y guardar muebles bloqueados sigue igual (sus piezas
  pueden quedar en el inventario y venderse).
- `FurnitureTexts.problem_text(LOCKED)`: «Se desbloquea con ★★★» (necesita las estrellas: una
  función aparte `FurnitureTexts.locked_text(required_stars)` que la vista previa usa con el tipo).

### Libro de cuentas

`Ledger.Category.AWARD` («Premios», entra) **al final** del enum; `CATEGORY_COUNT` = 9. La migración
rellena con un 0 los días guardados con 8 categorías (generalizar `_pad_ledger_days` para que
complete hasta `CATEGORY_COUNT` desde cualquier tamaño anterior conocido). `MoneyTexts.category_label`
y `FinancePanel` muestran «Premios».

### `GameState`

- 8.º parámetro `p_star_levels: StarLevels = null` → `StarLevels.disabled()` (neutro: nada
  bloqueado, sin metas, sin premios). `new_hotel_game(...)` gana el mismo parámetro opcional y usa
  `StarLevels.load_default()`.
- `var stars: StarProgress`. Si está activo, `build.stars_provider = stars.get_stars`.
- `tick`: `stars.update()` al final.

### Guardado (versión 6)

- Sección nueva `stars`: `{"enabled": bool, "stars": int, "done": [índices de metas tachadas de la
  siguiente estrella], "best_day_income": int}`.
- **Las reglas no se guardan** (como siempre): al restaurar, si `enabled` es true se usa
  `StarLevels.load_default()`; si es false, `StarLevels.disabled()`. Así ni `SaveGame.restore` ni
  `load_slot` ganan parámetros y las llamadas del menú, de `main.gd` y de los tests no cambian.
  (Decisión mía: difiere del patrón de `GuestRules` pero evita tocar todas las llamadas; con el
  progreso activo siempre son las de `data/`.)
- Errores de lectura (solo lo que está mal escrito): `stars` negativo o mayor que `MAX_STARS` (5),
  índices de `done` negativos o repetidos, `best_day_income` negativo, tipos erróneos. Si los datos
  cambiaron (no es error, se recorta con un aviso en `warnings`): más estrellas que niveles tiene el
  catálogo actual → se recortan y se descarta `done`; índices de `done` fuera de las metas de la
  siguiente estrella → se descartan esos índices.
- **`migrate` desde la 5** (siempre con el progreso activo: las partidas de versiones anteriores
  son de jugadores; los pocos tests que migran partidas a mano se ajustan): añade
  `"stars": {"enabled": true, "stars": 0, "done": [],
  "best_day_income": 0, "recognize": true}` y rellena los días del libro hasta 9 categorías. Al
  restaurar, con `recognize` true se recalcula `best_day_income` desde el libro y se llama a
  `recognize_existing()`; si reconoce alguna estrella, `LoadResult.warnings` añade «Partida de una
  versión anterior: se le reconocen N estrella(s)» (se ve en el aviso de carga). Sin premios ni
  pantalla de final.
- Orden de restauración: `stars` al final (necesita mapa, habitaciones, huéspedes, personal,
  reputación y libro).
- El test de «continúa exactamente igual tras cargar» debe seguir pasando con el progreso activo.

### Interfaz (`ui/`, solo lee y reacciona a señales)

- **`StarsButton`** en la fila del saldo, junto a la reputación: «★★☆☆☆ [G]» (estrellas ganadas
  llenas, el resto vacías; tantas como `max_stars`). Abre/cierra el panel. Se actualiza con
  `star_earned`. Oculto si el progreso está desactivado.
- **`StarsPanel`** (tecla `G`): título «Hotel de N estrellas» (o «Hotel sin estrellas»); la
  siguiente estrella con su nombre («Siguiente: ★★★ Hotel acogedor»), cada meta en una línea con
  marca (✓ tachada / ○ pendiente) y progreso («Dormitorios operativos: 4/6», «Reputación: 5,8 / 6,0»,
  «Mejor día de ingresos: 320 / 400 €», «Dormitorios Cómoda o mejor: 0/1», «Una puerta une la
  recepción con la acera»), el premio y lo que desbloquea (los muebles con `required_stars` igual a
  la siguiente estrella). Completo: «¡Hotel de 5 estrellas! Has cumplido todas las metas».
  Se refresca unas veces por segundo mientras está abierto. **En una partida nueva se abre solo al
  empezar** (es la guía de primeros pasos).
- **Avisos** (`NoticeLabel`): `goal_completed` → «Meta cumplida: …»; `star_earned` → «¡Tu hotel
  ya tiene ★★★! Desbloqueado: Armario. Premio: +1000 €».
- **Fila de Muebles**: cada botón bloqueado se desactiva y muestra «Sofá ★★★★» en vez del precio,
  con un tooltip «Se desbloquea con 4 estrellas». Se rehace con `star_earned`. Si el mueble elegido
  queda bloqueado (no pasa: las estrellas no bajan), nada.
- **Pantalla de final** (`VictoryPanel`): al recibir `star_earned` con `is_complete()`, un panel
  centrado «¡Hotel de 5 estrellas!» con un resumen (día de juego, huéspedes atendidos, reputación,
  saldo) y el botón «Seguir jugando». Pausa el reloj del juego mientras se ve y lo reanuda al
  cerrarlo (si estaba en pausa antes, sigue en pausa). No sale al cargar una partida.
- Textos en `ui/star_texts.gd` (`StarTexts`).

### Señales para la sesión de sonido

- `StarProgress.goal_completed(star: int, goal_index: int)` — meta tachada.
- `StarProgress.star_earned(stars: int)` — estrella ganada (con `stars == max_stars()`, el final).

## Pruebas

- `tests/test_room_comfort.gd`: cada tipo una vez, tamaño por pasos, baño privado solo con
  necesidades, desglose; ajustar `test_comfort.gd` y los de precio y nota que amontonaban muebles.
- `tests/test_star_levels.gd`: carga del JSON real, descarte de lo mal formado con avisos,
  `check_catalogs`, desactivado.
- `tests/test_star_progress.gd`: cada tipo de meta medido (sobre `HotelFixture` y estados hechos a
  mano), tachado que se queda, una estrella por tick, premio en el libro, señales, `is_unlocked`,
  `recognize_existing` sin premios, desactivado = neutro, `day_income` sin ventas.
- `tests/test_furniture_catalog.gd` / `test_furniture_build.gd`: `required_stars`, `LOCKED` en
  `placement_problem`, `place_furniture` y el inventario; sin `stars_provider` nada se bloquea.
- `tests/test_save_game.gd`: ida y vuelta de `stars`, errores, migración 5 → 6 con reconocimiento y
  aviso, recorte con un catálogo menor; el test de continuidad con el progreso activo.
- `tests/test_ledger.gd` (o donde se pruebe): la categoría nueva y el relleno de días.
- Textos (`StarTexts`, `FurnitureTexts.locked_text`) en sus suites.
- `tests/interaction_check.gd`: el botón de estrellas y la tecla `G` (abre y cierra el panel), la
  guía en una partida nueva, un mueble bloqueado desactivado en la fila y rechazado al colocar con
  clic real, ganar una estrella (premio, aviso, botón, mueble desbloqueado) y la pantalla de final
  con «Seguir jugando» (fijando el progreso a mano). Las comprobaciones existentes que colocan
  muebles bloqueados en la escena real (que ahora usa `new_hotel_game`) necesitan desbloquearlos:
  fijar las estrellas al máximo al principio y bajarlas solo en la sección nueva.
- `tests/menu_check.gd`: sigue pasando (Continuar con una partida de la versión 6).

## Lo que queda a criterio de quien lo construya

- Los nombres exactos de las constantes y textos, el aspecto de los paneles (reutilizar `MenuStyle`
  / el estilo de `ReputationPanel`).
- Cómo forzar el progreso en las comprobaciones con ventana (una función de prueba en
  `StarProgress` como `debug_set_stars(n)` está bien si lleva comentario).
