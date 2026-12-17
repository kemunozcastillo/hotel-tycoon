# Fase de varias plantas — diseño

Fecha: 2026-12-17. Estado: borrador para revisión.

## Intención

Hoy el hotel tiene una sola planta. El mapa (`GridMap2D`) ya guarda varios niveles y casi todo lo
de `sim/` recibe el nivel como parámetro, pero los agentes tienen el nivel fijo, el pathfinder busca
dentro de un nivel y la vista y la interfaz solo dibujan el 0.

El usuario quiere **realismo**: casi ningún hotel tiene una sola planta. Esta fase añade:

- **plantas sobre la baja y un sótano**, donde se construye como hoy;
- **escaleras** y **ascensores de verdad** (cabina que se mueve, capacidad, cola en el rellano,
  llamadas por planta), con **varios modelos de ascensor ligados a la progresión del hotel**;
- huéspedes y personal que **se mueven entre plantas** (dormitorios arriba, baño en otra planta,
  limpieza arriba, operario bajando piezas al almacén del sótano);
- una vista **al estilo de Project Hospital**: la planta actual en color y la de debajo atenuada.

## Objetivos

- Plantas −1 (sótano) a 4 en una partida real; se cambia de planta con botones y `AvPág`/`RePág`.
- Suelo arriba solo con suelo debajo; sótano solo bajo el césped y más caro.
- Escalera (mueble de 1x2 que une una planta con la siguiente).
- Ascensores de cuatro modelos (`data/elevator_types.json`), construidos planta a planta, con
  cabina simulada, capacidad, velocidad, uso solo del personal (montacargas), extra de nota
  (panorámico), precio por planta, mantenimiento diario y `required_stars`.
- Un único buscador de rutas sobre (celda, planta): escaleras y ascensores son pasos más del
  grafo. Todas las búsquedas de «lo más cercano» miran todas las plantas.
- Esperar al ascensor más de 5 min en total resta 1 a la nota; el panorámico suma.
- Guardado versión 7 con su paso propio en `SaveGame.migrate`.

## Fuera de alcance

- Averías, ascensores exteriores, escaleras mecánicas.
- Plantas desbloqueadas por estrellas (la altura máxima es fija: −1..4).
- Que el personal se reparta por plantas (cada empleado coge la tarea más cercana en cualquier
  planta).
- Que el jugador edite el terreno o los puntos de llegada (siguen solo en la planta 0).
- Varios sótanos; terreno en las plantas que no son la 0.
- Ampliar o recortar un ascensor por el medio sin derribar (ver «Ascensores: construir», se parte).

## Lo que haría que fallara aunque funcione

- Que con una sola planta cambie algo: los tests de otras fases no deben cambiar, y
  `GameState.new(...)` sigue con solo el nivel 0.
- Que una partida cargada no continúe exactamente igual (el test de los dos archivos debe pasar,
  también con gente en el ascensor o en la escalera).
- Que la gente quede atascada sin explicación (esperando un ascensor que nunca llega, en una
  escalera quitada): el panel del agente siempre dice qué espera.
- Que el jugador no vea dónde puede construir arriba o abajo.
- Que tres plantas de 32x32 vayan lentas.

## Enfoques considerados

Conexión entre plantas (elegido por el usuario: **C**):

- A. Solo escaleras: barato, poco realista en un hotel alto.
- B. Escaleras y ascensor sencillo (espera fija, sin cabina ni capacidad).
- **C. Escaleras y ascensor de verdad** (cabina, capacidad, cola, llamadas), con varios modelos
  desbloqueados por la progresión.

Vista (elegido: **B**):

- A. Solo la planta actual (la de debajo, una silueta punteada).
- **B. La actual en color y la de debajo atenuada** (como Project Hospital).
- C. Todas las inferiores en color, como una maqueta.

Rutas (elegido: **1**):

1. **Un único buscador de rutas sobre (celda, planta)**: escaleras y ascensores son pasos del
   grafo; todas las búsquedas usan el mismo. Hay que adaptar a quienes lo llaman.
2. Dos capas (rutas por planta + grafo de conexiones encima): menos cambios en lo de una planta,
   pero cada búsqueda de «lo más cercano» combina las capas por su cuenta (dos sitios que deciden el
   movimiento).

## Decisiones del usuario

- Realismo como motivo; sótano incluido.
- Ascensor con cabina real; varios modelos ligados a la progresión, con la tabla de modelos de
  abajo tal cual.
- Construcción: suelo arriba solo con suelo debajo (no se quita un suelo que sostiene otro); un solo
  sótano, excavable bajo el césped y no bajo acera ni calle, más caro; plantas −1 a 4.
- Vista B; selector de planta con `AvPág`/`RePág`.
- Huéspedes y personal: llegadas solo en la planta 0; búsquedas en todas las plantas; dormitorios en
  cualquier planta; baño propio en la misma planta, público en cualquiera («baño lejos» ya
  penaliza); escaleras el triple de caras para el huésped; «esperó al ascensor» −1 con más de
  5 min en total; personal en cualquier planta, operario preferentemente en montacargas;
  precio al construir y mantenimiento diario de los ascensores.

## Diseño

### Plantas

- Constantes en `GridMap2D`: `MIN_HOTEL_LEVEL = -1`, `MAX_HOTEL_LEVEL = 4`.
- `GameState.new(...)` no cambia (solo el nivel 0). `GameState.new_hotel_game()` crea además los
  niveles −1 y 1..4 vacíos (sin terreno).
- Nombres para la interfaz (`ui/`): −1 «Sótano», 0 «Planta baja», n «Planta n».
- **Apoyo** (`GridMap2D.is_buildable_cell`, la regla de siempre amplía):
  - nivel 0: como hoy (el terreno lo permite);
  - nivel n > 0: la celda tiene suelo en n − 1;
  - nivel −1: el terreno de esa celda **en el nivel 0** es construible (césped sí; acera y calle no).
  - `is_buildable_edge` sigue igual (basta con que una de las dos celdas sea construible).
- **No se quita un suelo que sostiene otro**: `BuildCommands._floor_op` devuelve null al quitar el
  suelo de (celda, n) con n ≥ 0 si (celda, n + 1) tiene suelo. Las formas (rectángulo, derribar
  habitación) se saltan esas celdas, como hoy con la acera. Quitar el suelo del sótano siempre se
  puede.
- **Sótano más caro**: `economy.json` gana `build_prices.basement_floor` (25). El suelo en el
  nivel −1 se cobra a ese precio. Como la pieza de suelo es una sola (`BuildItem.Kind.FLOOR`), se
  hace con un **suplemento de excavación**: `BuildOp.extra_cost` = `basement_floor − floor`, que se
  paga siempre aunque la pieza salga del inventario y no se devuelve al quitar. `BuildQuote` lo
  suma a `cost`.
- Sin suelo construido, en el sótano y en las plantas altas no se pisa (no hay terreno).
- **Paredes y puertas sin apoyo** (decisión del constructor): quitar el suelo de (celda, n) retira
  antes, en cascada, las paredes y puertas de la planta n + 1 que se quedan sin apoyo (ninguna de sus
  dos celdas sería construible después), igual que hoy se retiran los muebles bajo un suelo; entran
  en el presupuesto y se venden o guardan como siempre. Se repasan tras la retirada de muebles y
  antes de las operaciones de suelo.

### Escaleras (un mueble más)

La escalera es un tipo de `data/furniture_types.json` (`stairs`, «Escalera», 1x2, 120 €, confort 0)
con un campo nuevo opcional **`climb`**: `{"exit": [x, y]}`, la celda de salida en la planta de
arriba, relativa al origen sin girar y fuera de la huella. Así hereda presupuesto, inventario,
montones, venta, guardado y giro.

- Sin girar: huella (0,0) y (0,1); se entra por su `use_spots` (0,2) en la planta n y se sale por
  `climb.exit` (0,−1) en la planta n + 1. Se sube hacia −y.
- La escalera de la planta n **ocupa también su huella en n + 1** (el hueco): `GridMap2D` marca esas
  celdas en las dos capas con el mismo id. `PlacedFurniture` gana `upper_level()` (n + 1, o sin
  planta superior si no tiene `climb`) y `exit_cell()`. `get_furniture_at(celda, n + 1)` devuelve la
  escalera; `get_furniture_list(nivel)` sigue dando los muebles cuyo `level` es ese (las vistas
  piden aparte `get_upper_parts(nivel)` para dibujar el hueco).
- Colocación (`FurniturePlacement.check`, además de las reglas de siempre en la planta n): existe
  la planta n + 1; la huella en n + 1 tiene suelo, sin mueble ni montón; la salida tiene suelo, no
  está bajo un mueble que bloquee y no la separa pared ni puerta de la huella en n + 1. Problemas
  nuevos: `NO_UPPER_LEVEL` («No hay planta encima»), `NO_UPPER_FLOOR` («Falta suelo arriba»).
- Quitar suelo en n + 1 bajo la huella o bajo la salida retira la escalera (como hoy con un mueble
  bajo un suelo).
- La escalera bloquea el paso en sus dos plantas; las habitaciones de n + 1 la cuentan como mueble
  de la habitación que la contiene (no exige nada y no suma confort).
- Recetas de vista: la escalera con peldaños en la planta n y una barandilla alrededor del hueco en
  la n + 1 (`ClassicWarmFurniture`).

### Ascensores

**Datos: `data/elevator_types.json`** (`ElevatorType`, `ElevatorCatalog`, cargado como los demás
catálogos: lo mal formado se descarta o cae al valor por defecto con un aviso). Campos: `id`,
`name`, `plural`, `feminine`, `color`, `capacity` (personas), `speed` (plantas por minuto de juego),
`door_minutes` (tiempo con las puertas abiertas en cada parada), `staff_only`, `review_bonus`
(puntos de nota a quien viaja en él), `price_per_level` (€ por planta servida), `daily_upkeep`
(€ por planta servida y día) y `required_stars` (0..5). Valores provisionales:

| id | Nombre | Cap. | Velocidad | Solo personal | Nota | € / planta | Mant. / planta·día | Estrellas |
|---|---|---|---|---|---|---|---|---|
| basic | Ascensor básico | 4 | 1 | no | 0 | 300 | 5 | 0 |
| service | Montacargas | 6 | 1 | sí | 0 | 350 | 5 | 1 |
| fast | Ascensor rápido | 6 | 3 | no | 0 | 600 | 10 | 3 |
| panoramic | Ascensor panorámico | 8 | 3 | no | +1 | 1000 | 15 | 5 |

`door_minutes` = 0,5 en todos.

**Desbloqueo**: `BuildCommands.elevator_unlocked: Callable` (`Callable(required_stars: int) -> bool`;
vacío = siempre desbloqueado). Es el **único punto** que decide el bloqueo: hoy nadie lo conecta, y
al juntar con la rama de objetivos la sesión principal lo conectará a `StarProgress.is_unlocked`.
Un modelo bloqueado da el problema `LOCKED` («Se desbloquea con N estrellas»); lo ya construido no
se toca.

**En el mapa** (`Elevator`, en `sim/`, inmutable como `PlacedFurniture`): `id`, `type`, `cell` (el
hueco, 1x1), `rotation` (0..3: hacia dónde da la puerta; giro 0 = +y, girando como los muebles),
`min_level` y `max_level` (las plantas servidas, consecutivas). `landing_cell()` = celda delante de
la puerta (la misma en todas las plantas). `GridMap2D` guarda los ascensores (por id, más
`(celda, nivel) -> id` en `LevelLayer`), con `get_elevator_at(celda, nivel)`,
`get_elevator_by_id`, `get_elevators()`, los cambios crudos `add_elevator / remove_elevator` y la
señal `elevator_changed(ascensor)`; sube `revision`. El hueco **no se pisa** (`is_walkable` false) y
cuenta como celda de la habitación (tiene suelo).

**Construir** (planta a planta, con el selector de planta):

- `BuildCommands.plan_place_elevator(tipo, celda, giro, nivel)`: si en la misma celda, con el mismo
  modelo y giro, hay un ascensor que sirve la planta de encima o la de debajo, lo **amplía** (se
  sustituye por uno con el mismo id y un nivel más); si no, crea uno de una sola planta (no sirve de
  nada hasta ampliarlo; el panel lo dice). Si tiene ascensores pegados arriba y abajo, los **une** en
  uno (el id del de abajo).
- Reglas (`ElevatorPlacement.check`): la celda está en el mapa y tiene suelo en ese nivel, sin
  mueble, montón ni otro ascensor; la celda de rellano tiene suelo, no está bajo un mueble que
  bloquee y no la separa una pared (una puerta sí vale); el modelo está desbloqueado. Problemas en
  palabras (`ElevatorTexts`), como los muebles.
- `plan_remove_elevator(celda, nivel)` quita esa planta del ascensor: en un extremo lo **recorta**;
  en medio lo **parte** en dos (el de abajo conserva el id). Quitar el suelo de una planta bajo un
  hueco quita esa planta del ascensor (como un mueble).
- **Dinero**: cada planta cuesta `price_per_level` y no pasa por el inventario: `BuildOp` gana la
  variante ascensor con `extra_cost` (al poner) y `extra_income` (al quitar: el valor de venta de
  `price_per_level` según sea nueva o usada, con la regla de siempre; nunca se guarda en el
  almacén). `PlacedPieces` anota cuándo se construyó cada planta de cada ascensor
  (`(id, nivel)`). Mantenimiento: `Economy` cobra cada día `daily_upkeep × plantas servidas` de cada
  ascensor en la categoría de mantenimiento («Mantenimiento: ascensores»).

**La cabina** (`ElevatorSystem`, en `sim/`, colgado de `GameState.elevators`):

- Por ascensor, una `ElevatorCabin`: posición (decimal, en plantas), sentido (−1, 0, +1), puertas
  (minutos que les quedan abiertas), pasajeros (agente y planta de destino) y llamadas (por planta:
  agente, destino y orden de llegada).
- Control colectivo (el de los ascensores reales): sigue en su sentido mientras haya pasajeros o
  llamadas por delante; para en una planta si un pasajero baja ahí o alguien espera para ir en su
  sentido (o en cualquiera, si es la última parada antes de dar la vuelta); con las puertas
  abiertas, primero bajan y luego suben por orden de llegada hasta la capacidad (los demás esperan
  la siguiente). Sin nada que hacer se queda donde está. Determinista: los ascensores por id, las
  colas por orden de llegada.
- Al quitar o cambiar un ascensor, sus pasajeros salen en la planta más cercana que siga servida (o
  en el hueco, si ya no hay ascensor) y sus llamadas se anulan: sus agentes recalculan la ruta.
- Señal `cabin_changed(ascensor)` para la vista (al parar, abrir y cerrar puertas, subir y bajar
  gente).

### El buscador de rutas sobre (celda, planta)

Un nodo es un `Vector3i(x, y, nivel)`. `Pathfinder` gana:

- `find_route(grid, desde: Vector3i, hasta: Vector3i, perfil: TravelProfile = null) -> Array[Vector3i]`
- `route_costs(grid, desde: Vector3i, perfil = null, coste_máx = INF) -> Dictionary` (`Vector3i -> float`)
- `is_route_step_legal(grid, a: Vector3i, b: Vector3i, perfil)`

Dentro de una planta usan **los mismos** `can_step` / `_diagonal_is_open` / `get_walk_cost` de hoy.
Al expandir un nodo, después de los pasos de la planta, se relajan sus **enlaces**
(`GridMap2D.get_links(celda, nivel) -> Array[FloorLink]`, con caché por `revision`):

- **escalera**: de su entrada (n) a su salida (n + 1) y al revés. Coste = 3 celdas ×
  `STAIRS_COST` (1,5) × `perfil.stairs_factor`;
- **ascensor**: del rellano de cada planta servida al de cada otra (si el rellano se pisa y no lo
  separa una pared del hueco). Coste (en celdas: minutos × `Agent.DEFAULT_SPEED`) = espera prevista
  + viaje = (`plantas servidas − 1` / velocidad + `door_minutes`) + |Δplanta| / velocidad. Es una
  estimación fija (no depende de dónde está la cabina), para que las rutas no cambien a cada
  momento. Los `staff_only` solo para perfiles de personal.

La heurística (octil en x, y) sigue siendo admisible. `DEFAULT_MAX_EXPANSIONS` se escala:
`maxi(4096, celdas_por_planta × plantas)`. **`find_path` y `reachable_costs` actuales** se
mantienen como envoltorios de lo nuevo sin enlaces y en una planta: con una sola planta expanden
exactamente lo mismo en el mismo orden (el montículo desempata por orden de entrada), así que dan
las mismas rutas y costes. Un test lo comprueba sobre mapas de los tests de rutas existentes.

**`TravelProfile`** (`sim/`): `stairs_factor` y `staff`. Perfiles fijos: `GUEST` (3, no),
`STAFF` (1, sí) y `DEFAULT` (= `STAFF`, los agentes de desarrollo). El agente guarda su perfil.

### Agentes

- `Agent.path: Array[Vector3i]`, `destination` + `destination_level`, `profile`.
- `AgentRegistry.set_destination(id, celda, nivel)` (el nivel es obligatorio).
- Estados nuevos: `WAITING_ELEVATOR` (quieto en el rellano, ha pedido el ascensor) y `RIDING`
  (dentro de la cabina; su posición es el centro del hueco y su `level` el de la planta por la que
  pasa la cabina, redondeado).
- Al avanzar: si el siguiente nodo está en otra planta, se mira el enlace. **Escalera**: camina en
  línea recta de la entrada a la salida (pasando por la huella) a `speed / (STAIRS_COST ×
  stairs_factor)`; el `level` cambia al pasar la mitad y `agent.climb` (−0,5..0,5, fracción de
  planta respecto a `level`) le dice a la vista a qué altura dibujarlo. **Ascensor**: pide el
  ascensor a `ElevatorSystem` y espera; al llegar a su planta sale al rellano y sigue la ruta.
- Si el mapa cambia, la ruta se valida con `is_route_step_legal` (también los enlaces) y se
  recalcula como hoy; quien espera un ascensor que ya no vale anula la llamada y recalcula.
- `GameState.tick`: spawner, personal, huéspedes, paseo, agentes, **ascensores**, habitaciones,
  economía.

### Huéspedes

- Llegan y se van por la planta 0. `guest.level` sigue siendo la planta de llegada; la planta
  actual es la del agente. `target_cell` gana `target_level`.
- `_pick_reception`, `_try_assign_room`, la búsqueda de baño (`GuestNeeds`) y la línea de la
  recepción usan `route_costs` y miran **todas las plantas** (por plantas ascendentes y por id,
  desempate igual que hoy).
- `BathroomFinder.usable_baths_for(dormitorio)`: el privado (misma planta) o, si no tiene, los
  públicos de **cualquier** planta y los compartidos con él. `has_operational_bath` mira todas las
  plantas.
- Contadores del resumen (`count_bedrooms`, `get_waiting_count`, `count_dirty_bedrooms`,
  `count_bath_waiting`) pasan a contar el hotel entero (sin parámetro de planta, o con «todas»).
  `arrive` cuenta los que esperan en todo el hotel.
- Notas (`GuestReview`, `guest_rules.json`): `guest.elevator_wait_minutes` suma el tiempo en
  `WAITING_ELEVATOR`; con más de `elevator_wait_minutes` (5) se añade el motivo
  «esperó al ascensor» (`elevator_wait_points`, −1). `guest.elevator_bonus` = el mayor
  `review_bonus` de los ascensores en que ha viajado; si es > 0, motivo «subió en el panorámico»
  (+1). Con `GuestRules.disabled()` los motivos se calculan igual (solo informan), como los demás.
- Panel: «Esperando el ascensor (planta 3)», «En el ascensor», «Subiendo la escalera».

### Personal

- `JobBoard.pick(clase, costes)` con costes de `route_costs` (todas las plantas); `has_free(clase)`
  sin planta. `JobSources.sync()` sincroniza todas las plantas.
- Almacén, montones y operario: las celdas de almacén de todas las plantas; `_gather_limit` y
  «juntar» usan `route_costs`. El operario va con perfil de personal, así que puede usar el
  montacargas, y si el montacargas sale más barato lo coge (preferencia natural por coste: no hay
  colas de huéspedes; no se añade regla especial).
- Llegan y se van por la planta 0. `member.target_cell` gana `target_level`.

### Interfaz

- **Selector de planta** (`ui/floor_bar.gd`, `FloorBar`): abajo en el centro, junto al de paredes:
  `▼ AvPág`, un botón por planta (Sótano, Baja, 1..4; resaltada la actual) y `▲ RePág`. Emite
  `level_selected(nivel)`. Teclas `AvPág` (bajar) y `RePág` (subir).
- **Ascensores en la barra**: botón «Ascensores» que abre una fila con un botón por modelo
  («Ascensor básico (300 €/planta)»; bloqueado: desactivado con «★3»), como la fila de muebles.
  Con uno elegido: vista previa del hueco y del rellano en verde (coste) o rojo (motivo), `R` gira,
  clic izquierdo construye en la planta actual, clic derecho quita esa planta del ascensor bajo el
  cursor.
- **Escalera**: aparece en la fila de Muebles (es un mueble). Su vista previa marca también la
  salida.
- **Panel del ascensor** al pasar el ratón por un hueco: modelo, plantas servidas, ocupación
  («2/4»), esperando por planta.
- **Resumen** (`HotelStatusLabel`): cuenta todo el hotel; nuevo aviso «N esperando el ascensor»
  si hay alguien esperando más de 5 min.
- Paneles de habitación y de agente dicen la planta.

### Vista

- **Todas las plantas se dibujan en la misma posición de pantalla** (decisión del constructor): la
  celda (x, y) de la planta 1 cae justo encima de la (x, y) de la planta 0, así que la planta de
  debajo atenuada enseña exactamente qué hay bajo cada celda (dónde hay apoyo). Un desplazamiento
  vertical por planta haría que bajo el cursor se viera la celda vecina en diagonal. Cambiar de
  planta no mueve la cámara. Solo la escalera usa altura: `IsoProjection.LEVEL_HEIGHT` = 64 px para
  dibujar a quien sube (`climb × 64 px`) y los peldaños.
- `main.gd` crea **una `LevelView` por nivel** (con sus capas de muebles, montones, agentes y
  ascensores), todas hijas de un nodo `Levels`. Planta actual: normal. Planta de debajo: visible,
  gris y semitransparente (`modulate`), con paredes en `LOW`, sin interacción. Resto: ocultas
  (`visible = false`).
- El modo de paredes se aplica a la planta actual. El cursor, la vista previa, la rejilla y el tinte de habitaciones
  son de la planta actual.
- Celdas construibles sin suelo: en el sótano, bajo el césped, un rombo de tierra oscura; en las
  plantas altas, se ve la de debajo atenuada (no hace falta más).
- `AgentsLayer` por nivel: un agente se dibuja en la capa de su `level` y cambia de capa al cambiar
  de planta; en la escalera se dibuja con el desplazamiento `climb × 64 px`. Los que van en la
  cabina no se dibujan.
- `ElevatorLayer` por nivel: el hueco con puertas (cerradas o abiertas si la cabina está parada en
  esa planta) y una luz con la planta de la cabina; colores del modelo (`ArtStyle`).

### Guardado (versión 7)

- **Mapa**: por nivel, como hoy (las escaleras son muebles; su parte de arriba se deduce); nueva
  lista `elevators` (`[id, tipo, x, y, giro, planta_mín, planta_máx]`) y `next_elevator_id`. Un
  modelo que ya no existe: el ascensor desaparece con un aviso.
- **Agentes**: `path` como `[x, y, nivel]`, `destination_level`, `profile` (texto), `climb`.
- **Ascensores** (`ElevatorSystem`): por ascensor, la cabina (posición con `float_data`, sentido,
  puertas, pasajeros, llamadas con su orden) y el contador de orden.
- **Huéspedes**: `target_level`, `elevator_wait_minutes`, `elevator_bonus`. **Personal**:
  `target_level`. **Piezas colocadas**: las fechas de cada planta de ascensor.
- **Orden**: mapa (con muebles y ascensores) → … → agentes → ascensores (las llamadas y pasajeros
  apuntan a agentes) → huéspedes → …
- Es un error: un pasajero o una llamada de un agente que no existe, una planta fuera de las que
  sirve el ascensor, un agente `RIDING` o `WAITING_ELEVATOR` sin estar en una cabina o cola.
- Antes de juntar con la rama de objetivos, esta rama escribe la 7 y migra de la 5 a la 7 con este
  paso (no hay 6). Los archivos 7 escritos por esta rama antes de juntar son de desarrollo y se
  pueden descartar; tras juntar, la cadena es 5 → 6 → 7.
- **`SaveGame.migrate`, paso a la 7** (autocontenido; no depende de lo que añada la 6 de la rama de
  objetivos, así que al juntar se encadena detrás): añade al mapa los niveles −1 y 1..4 vacíos que
  falten (capas a cero del tamaño del mapa), `elevators` vacía y `next_elevator_id` = 1; a cada
  agente le pasa la ruta a `[x, y, su nivel]`, `destination_level` = su nivel, `climb` = 0 y
  `profile` = `guest` si es el cuerpo de un huésped, `staff` si lo es de un empleado y `default`
  si no; a cada huésped y empleado, `target_level` = su nivel; a los huéspedes, 0 minutos de espera
  de ascensor y sin extra; `elevators` (sistema) vacío. **Partidas viejas = solo la planta 0
  construida**, con las demás disponibles para construir.

### Rendimiento

Con 3 plantas de 32x32 hay ~3.000 nodos. Las búsquedas siguen siendo por suceso (no por fotograma)
y `get_links` va con caché por revisión. Un test headless mide `route_costs` en un hotel de 3
plantas llenas y falla si pasa de un límite generoso; en la vista, solo se procesan las dos capas
visibles (las ocultas no dibujan). Pendientes conocidos (como hoy): los paneles que se rehacen cada
fotograma.

## Pruebas

- Una suite por pieza nueva de `sim/` (`ElevatorType/Catalog`, `Elevator`, `ElevatorPlacement`,
  `ElevatorSystem`, `TravelProfile`, enlaces del mapa, rutas entre plantas, apoyo, escalera,
  sótano, guardado v7 y migración), registradas en `SUITES`.
- Las suites de otras fases no cambian. Test de equivalencia: `find_path`/`reachable_costs` dan lo
  mismo que antes.
- `HotelFixture` gana ayudas para construir una planta encima, una escalera y un ascensor.
- `tests/interaction_check.gd`: cambiar de planta con teclas y botones; suelo arriba con y sin
  apoyo; sótano bajo el césped y no bajo la acera; colocar una escalera; construir un ascensor
  de 3 plantas con clics; un huésped con dormitorio en la planta 1 que sube en ascensor (la vista
  lo dibuja en la capa correcta) y su panel; la planta de debajo atenuada por píxeles.
- `tests/menu_check.gd` sin fallos.

## Lo que queda al constructor

- Las alturas, colores y formas exactas de la escalera, el hueco y las puertas del ascensor.
- El desplazamiento exacto del texto de los paneles.
- Constantes provisionales (coste de escalera, velocidades) dentro de lo dicho.
