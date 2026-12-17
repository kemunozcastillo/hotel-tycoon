# Hotel Tycoon

Juego de gestión de hotel con vista isométrica, hecho en **Godot 4.7** con **GDScript** (sin C#).
Referencias de género: Project Hospital y Prison Architect.

## Regla de oro: simulación separada de la vista

- `sim/` contiene la **lógica pura**: cuadrícula, habitaciones, agentes, economía, tiempo.
  Solo clases `RefCounted` / `Resource`. **Prohibido** usar nodos visuales, la cámara o la
  proyección isométrica. Debe poder ejecutarse sin ventana (headless).
- `view/` contiene todo lo **visual**: `TileMapLayer`, sprites, cámara, cursor.
  Solo **lee** el estado de `sim/` y reacciona a sus **señales**. Nunca guarda estado de juego.
- `ui/` contiene los controles de interfaz (botones, etiquetas). Habla con `sim/` solo a
  través de los comandos (`BuildCommands`) y reacciona a señales.
- Todo cambio del mundo pasa primero por `sim/` (comandos) y la vista lo refleja por señal.
  La vista nunca modifica sus tiles "por su cuenta".

## Modelo de la cuadrícula

- Una celda es un `Vector2i`; el piso (nivel) es un `int` aparte. `GameState.new(...)` solo tiene el
  nivel 0 (los tests de otras fases siguen igual); la partida real (`new_hotel_game`) tiene el sótano
  y cuatro plantas (−1..4, `GridMap2D.MIN_HOTEL_LEVEL` / `MAX_HOTEL_LEVEL`). Ver «Plantas, escaleras
  y ascensores».
- **Suelo** por celda. **Paredes y puertas por arista** (no por celda), para que una habitación
  de 2x2 ocupe 2x2. Cada celda "posee" su arista norte (eje X) y su arista oeste (eje Y); las
  aristas sur y este son las de la celda vecina. Ver `sim/edge.gd`. Una arista es
  `CellTypes.EdgeType` `NONE`, `WALL` o `DOOR`.
- **Dos nociones de bloqueo** en `GridMap2D`: `is_blocked_between` (movimiento: solo lo bloquea
  una pared, la puerta se cruza) e `is_room_boundary` (separa habitaciones: pared o puerta).
- **Habitaciones**: derivadas del mapa, nunca se editan a mano. `RoomDetector` (función pura)
  encuentra las regiones cerradas; `RoomRegistry` las guarda con **ids estables** (una habitación
  que se amplía o se divide conserva el id en la parte con más celdas en común), recalcula
  de forma perezosa (el mapa solo marca "sucio"; `GameState.tick` llama a `refresh()`) y emite
  `room_created/changed/removed`. Una región cerrada sin suelo completo también es habitación
  (`has_complete_floor = false`).
- **Tipos de habitación** (dormitorio, baño...): los define `data/room_types.json` (id, nombre,
  color y requisitos: `min_area`, `max_area` (0 = sin límite), `min_short_side`, `min_doors`,
  `requires_complete_floor` y `required_furniture`, más `comfort_levels`; ver Muebles). `RoomTypeCatalog` lo carga y descarta las entradas mal formadas
  con un aviso en `warnings` (nunca rompe el arranque). El **jugador asigna** el tipo
  (`RoomRegistry.set_room_type`); se guarda en `Room.type_id` y sigue al id estable: se conserva
  al ampliar, la parte nueva de una división queda sin tipo y al derribar se pierde.
  `RoomValidator.evaluate(room, type, grid)` devuelve un `RoomStatus` con un `RoomCheck` por requisito
  definido; una habitación que deja de cumplir **conserva el tipo** y se marca no operativa.
  El lado corto mínimo se mide sobre el rectángulo que contiene a la habitación (una en L
  de 3 celdas cuenta como lado 2). Para añadir un tipo basta con una entrada nueva en el JSON.
  Al exportar el juego hay que incluir `data/*.json` en el filtro de exportación del preset.
- **Terreno exterior**: cada celda tiene, bajo el suelo construido, un terreno (calle, acera,
  césped...) definido en `data/terrain_types.json` (`id`, `name`, `color`, `walkable`, `cost` >= 1,
  `buildable`). `TerrainCatalog` lo carga como los demás catálogos (descarta lo mal formado con un
  aviso); su **índice 0 es siempre "sin terreno"** (no se pisa, se puede construir, no se dibuja):
  es lo que tiene cualquier celda de un mapa sin trazado. `LevelLayer` guarda el índice de cada
  celda; `GridMap2D.get_terrain_type / set_terrain_index` (emite `terrain_changed` y sube
  `revision`). **`GameState.new(...)` no trae terreno** (los tests de otras fases siguen pisando
  solo lo construido); el juego real usa `GameState.new_hotel_game()`, que aplica
  `TerrainGenerator.apply_default_layout` (calle de 2 filas en el borde sur, acera de 1 fila y
  césped en el resto de un mapa 32x32) y registra como puntos de llegada los dos extremos de la
  acera. El terreno aún no lo edita el jugador.
- **Caminar**: `GridMap2D.is_walkable(celda, nivel)` es la **única** función que decide si se
  puede pisar una celda (tiene suelo construido o su terreno es caminable, y no la ocupa un mueble
  que bloquee) y `get_walk_cost` su
  coste (1.0 con suelo construido; si no, el del terreno: acera 1, césped 1,4, calle 4; siempre
  >= 1.0). Pathfinder, agentes y paseo preguntan solo ahí y nunca miran el suelo ni el terreno. La
  construcción respeta `buildable`: `is_buildable_cell` para suelos y `is_buildable_edge` para
  paredes y puertas (basta con que una de las dos celdas que separa se pueda construir, así una
  puerta puede dar de un edificio sobre césped a la acera); quitar piezas siempre se puede. Los
  agentes de desarrollo pueden pasear por la calle: limitar por zonas o tareas adónde pasea cada
  agente queda para cuando haya personal. `GridMap2D.revision` sube con cada cambio del mapa (para
  invalidar rutas guardadas).
- **Muebles** (`FurnitureType`, `FurnitureCatalog`, `PlacedFurniture`, `FurniturePlacement`,
  `RoomFurniture`, `PieceKinds`, todo en `sim/`): objetos que se compran, se colocan sobre el suelo,
  ocupan celdas y cortan el paso. Catálogo en `data/furniture_types.json` (`id`, `name`, `plural`,
  `feminine` (para los textos), `color`, `size` = `[ancho, alto]` sin girar (1..4), `price` en €,
  `comfort`, `blocks` (por defecto true), `height` (px: la altura con que se dibuja), `use_spots` (celdas
  desde las que se usa, relativas al origen sin girar y fuera de la huella), `staff_spot` opcional
  (solo el mostrador) y `required_stars` (0..5, por defecto 0: las estrellas que pide para colocarse;
  ver «Objetivos y estrellas»)); `FurnitureCatalog` lo carga como los demás catálogos (descarta lo mal
  formado con un aviso) y da a cada tipo un `index` (orden del archivo). Hoy: cama 1x2 (120 €,
  confort 1, se usa por un lado largo), mostrador 2x1 (150 €, el cliente delante y el empleado
  detrás), inodoro y lavabo (se usan por delante), mesilla, armario, sofá, planta y alfombra (la
  única que no bloquea), y la escalera (ver «Plantas, escaleras y ascensores»). Precios y confort son
  provisionales. Desde el principio: cama, mostrador, inodoro, lavabo, planta y escalera; mesilla y
  alfombra piden 2 estrellas, el armario 3 y el sofá 4. **Giro** 0..3 en cuartos de vuelta:
  (x, y) de un marco ancho x alto pasa a (alto - 1 - y, x) y el marco a alto x ancho;
  `FurnitureType.footprint / use_cells / staff_cell(origen, giro)` dan las celdas ya giradas (la
  huella empieza en el origen, la celda bajo el cursor). Un `PlacedFurniture` tiene id estable,
  tipo, nivel, origen y giro, y es inmutable: calcula sus celdas una vez al crearse y `cells()` /
  `use_cells()` devuelven sus propias listas (no modificarlas). **En el mapa**: `GridMap2D` guarda los muebles por nivel
  (`LevelLayer`: celda → id) con `get_furniture_at / get_furniture_by_id / get_furniture_list` y
  los cambios crudos `add_furniture / remove_furniture` (solo `BuildCommands` y los tests); emite
  `furniture_changed(mueble, nivel)` y sube `revision`. `is_walkable` es false en una celda con un
  mueble que bloquea (`get_walk_cost` no cambia; la alfombra cuesta como el suelo). Los muebles no
  cuentan para detectar habitaciones. `GameState.new` recibe el catálogo como **6.º parámetro**
  (`GameState.new(tamaño, tipos, reglas_de_economía, terreno, reglas_de_personal, muebles,
  reglas_de_huéspedes, estrellas)`; null = `FurnitureCatalog.load_default()`; el 7.º, ver «Necesidades
  y baños»; el 8.º, «Objetivos y estrellas»).
- **Colocar y quitar muebles**: `FurniturePlacement.check` (función pura) devuelve el primer
  `Problem`: la huella está en el mapa, con suelo, sin otro mueble ni montón; no hay pared ni puerta
  entre dos celdas de la huella (un mueble queda siempre en una sola habitación); cada punto de uso
  y el del empleado tiene suelo, no está bajo un mueble que bloquee y no lo separa pared ni puerta
  de la huella; y un mueble que bloquea no tapa un punto de uso de otro (la alfombra sí puede).
  `FurnitureTexts.problem_text` lo pone en palabras para la vista previa («Hace falta suelo»,
  «Ocupado», «Tapa el acceso de otro mueble»...). `BuildCommands.place_furniture / remove_furniture`
  (`plan_place_furniture / plan_remove_furniture`, `placement_problem`) siguen el flujo plan →
  presupuesto → ejecución de las demás piezas. **Quitar suelo bajo un mueble quita el mueble** (los
  planes de quitar suelo, rectángulos y `demolish_room` incluidos, retiran antes cada mueble
  afectado, una vez por mueble); una pared o puerta entre dos celdas de un mueble se omite. Una
  pared sí puede tapar un punto de uso: la colocación no lo impide, la habitación deja de cumplir y
  el panel lo dice.
- **Piezas variables** (`PieceKinds`, el único que sabe cuántos tipos de pieza hay: ya no existe
  `BuildItem.KIND_COUNT`): suelo, pared y puerta siguen siendo `BuildItem.Kind` 0..2 y cada mueble
  es la pieza `3 + index`; da el nombre (singular, plural y género) y el precio (los muebles, el del
  catálogo; con `without_costs()` también gratis). Inventario, montones, lo que lleva el operario y
  `BuildQuote` se dimensionan con `PieceKinds.count()`. Así un mueble es una pieza como las demás:
  nuevo o usado (`PlacedPieces` también los anota, por id), Vender/Guardar, ocupa 1 sitio del
  almacén, su montón queda en la celda origen y el operario lo lleva (cuenta 1 de sus 10).
- **Requisitos y confort**: cada tipo de `data/room_types.json` puede exigir muebles
  (`required_furniture`: `{"bed": 1}` el dormitorio, `{"desk": 1}` la recepción,
  `{"toilet": 1, "sink": 1}` el baño; el almacén nada; un id que no está en el catálogo se ignora
  con un aviso, `RoomTypeCatalog.check_furniture`) y definir `comfort_levels` (`name`,
  `min_comfort`, `stay_bonus`; el dormitorio: Cómoda con 6, +6 €, y Lujosa con 13, +15 €; sin
  alcanzar ninguno es «Básica»). `RoomValidator` añade, tras los demás, un `RoomCheck`
  `REQUIRED_FURNITURE` por mueble exigido (ordenados por id): cumple si hay tantos
  **utilizables**, es decir, con un punto de uso (y el del empleado, si tiene) pisable al que se
  llega **desde una puerta andando por dentro de la habitación** (`RoomFurniture.reachable_cells`,
  búsqueda en anchura; `RoomFurniture.furniture_in` mira solo las celdas de la habitación). Un
  mostrador que parte la recepción en dos o una cama encerrada entre muebles no cuentan: el panel
  dice «Cama: 0/1» y la etiqueta «Falta cama» o «No se llega a la cama»; un mostrador al que se llega
  por delante pero no por detrás (`RoomCheck.staff_side_blocked`), «Mostrador: no se llega detrás».
  **Cachés** (no se guardan y nunca cambian un resultado): `RoomRegistry.get_status` guarda el
  `RoomStatus` por id y lo recalcula solo si cambia el objeto `Room`, `GridMap2D.revision` (suelo,
  paredes, terreno, muebles) o el tipo (no modificar el estado devuelto);
  `RoomFurniture.first_open_spot` (lo que usan las cuatro consultas de mostrador y cama de abajo) se
  guarda en la propia `Room` para una revisión del mapa; y `GuestRegistry` no repite la comprobación
  de la cama de un huésped (`_keep_in_bed`, `_follow_bed`) mientras no cambien su estado, la revisión
  y su celda. Los requisitos de muebles **se aplican siempre** (no son opcionales como el personal).
  **Confort** (`RoomComfort`, función pura con su desglose `Breakdown`): la suma de tres partes,
  (1) el confort de cada **tipo** de mueble presente **una vez** (dos plantas suman lo de una;
  utilizables o no), (2) el tamaño: +1 por cada `comfort_cells_step` celdas por encima de `min_area`
  (dormitorio: 5) y (3) el baño propio: +`private_bath_comfort` (dormitorio: 2) si tiene baño privado,
  **solo con las necesidades activas** (como su plus de precio). Los dos campos son de
  `room_types.json` (enteros >= 0, por defecto 0). Lo usan el precio, la nota, el panel («Confort 7
  (muebles 5 · tamaño 1 · baño propio 1) · Cómoda (+6 €) · Lujosa con 13») y las metas de
  estrellas. Así Cómoda llega con lo de la 2.ª estrella y Lujosa necesita el sofá (4.ª) y además un
  dormitorio grande o con baño propio. `Economy.stay_price_of` suma el `stay_bonus` del nivel más alto alcanzado y el precio queda
  fijado al asignar el dormitorio. `RoomRegistry` escucha `furniture_changed` y emite `room_changed`
  de la habitación afectada, así que huéspedes, tablón, almacén y vista reaccionan como a un cambio
  de forma.
- **Mostrador, cola y cama** (funciones estáticas de `GuestRegistry`; ya no existe `far_cell`):
  `desk_staff_cell` es el puesto del recepcionista, **detrás** del primer mostrador utilizable (ahí
  está la tarea `DESK`); `desk_guest_cell`, su punto de uso, donde se hace el check-in y empieza la
  cola, que sigue por las demás celdas alcanzables de la recepción de la más cercana al mostrador a
  la más lejana (nunca en el puesto del recepcionista); `bed_use_cell`, el punto de uso libre de la
  primera cama utilizable (adónde va el huésped y donde limpia la limpiadora); y `bed_rest_cell`, la
  celda de la cama junto a ese punto: el huésped alojado se tumba ahí (una celda no pisable; al irse
  sale desde ella) y la vista lo dibuja tumbado. Si el punto de uso cambia mientras va hacia él
  (otra cama, un mueble o una pared), va al nuevo en vez de quedarse bloqueado. El huésped está ligado
  a la habitación, no a una cama: si su cama desaparece o deja de poder usarse y queda otra, se levanta y va a ella; si no
  queda ninguna, el dormitorio deja de ser operativo y la pierde como siempre. Una recepción sin
  mostrador utilizable no es operativa: su cola no se recoloca (esperan y la paciencia corre).
- **Pathfinder** (`sim/pathfinder.gd`): A* de 8 direcciones sobre `is_walkable` y paredes. Un
  paso diagonal solo es válido si los dos pasos ortogonales que lo rodean también lo son (no se
  cortan esquinas). La puerta se cruza, la pared no. `find_path` devuelve la ruta con origen y
  destino incluidos (vacía si no hay camino o se supera `DEFAULT_MAX_EXPANSIONS`). El origen
  puede no ser pisable (un agente sobre suelo recién quitado debe poder salir). Entre plantas:
  `find_route` / `route_costs` / `is_route_step_legal` sobre nodos `Vector3i(x, y, nivel)`, con los
  enlaces de escaleras y ascensores (ver «Plantas, escaleras y ascensores»); `find_path` y
  `reachable_costs` son el mismo núcleo sin enlaces y dan exactamente lo de siempre. **Caché de
  pasos**: `GridMap2D.step_data(nivel)` guarda por revisión qué pasos (8 bits) se pueden dar desde
  cada celda y su coste, preguntando una vez por celda a `is_walkable` / `get_walk_cost`; el buscador
  solo lee eso (un Dijkstra de 3 plantas de 32x32 pasó de ~650 ms a ~60 ms).
- **Agentes** (`Agent`, `AgentRegistry`): se mueven por una ruta a `Agent.DEFAULT_SPEED` = 2
  celdas por **minuto de juego** (el reloj manda: pausa = quietos, x3 = el triple). Posición
  continua en coordenadas de cuadrícula (centro de celda = x+0.5, y+0.5). Si el mapa cambia
  (`revision`) comprueban su ruta, la recalculan si hace falta y quedan `BLOCKED` (reintentando
  al cambiar el mapa) si ya no hay camino. Sin colisiones entre agentes. `WanderBehavior` es el
  comportamiento **provisional**: los agentes libres con `wanders` esperan 1-4 minutos y van a
  una celda alcanzable a <= 12 celdas; se sustituirá por necesidades y tareas. Tiene semilla
  (`state.wander.set_seed`) para pruebas reproducibles. Con varias plantas, la ruta es `path` (celdas)
  más `path_levels` (la planta de cada una); `set_destination(id, celda, nivel)` (sin nivel, el suyo).
- **Plantas, escaleras y ascensores** (`TravelProfile`, `FloorLink`, `Elevator`, `ElevatorType`,
  `ElevatorCatalog`, `ElevatorPlacement`, `ElevatorCabin`, `ElevatorSystem`, todo en `sim/`):
  - **Apoyo**: `is_buildable_cell` en una planta n > 0 exige suelo en (celda, n − 1); en el sótano,
    que el terreno de esa celda en la planta 0 se pueda construir (césped sí, acera y calle no). No
    se quita un suelo que sostiene otro (`GridMap2D.supports_above`); quitar suelo retira antes, en
    cascada, las paredes y puertas de la planta de encima que se quedan sin apoyo
    (`BuildCommands._with_dependents`). El suelo del sótano cuesta `build_prices.basement_floor`
    (40): la diferencia con el suelo normal es un suplemento (`BuildOp.extra_cost`, «excavación»)
    que se paga aunque la pieza salga del inventario.
  - **Escalera**: un mueble más (`stairs` en `furniture_types.json`, 1x2, 240 €) con
    `"climb": {"exit": [0, -1]}`: se entra por su punto de uso en la planta n y se sale por la salida
    en la n + 1, donde ocupa la misma huella (el hueco: `get_furniture_at` la devuelve en las dos
    plantas; `get_upper_parts(nivel)`, `get_stairs_exiting_at`). Colocación: problemas
    `NO_UPPER_LEVEL`, `NO_UPPER_FLOOR`, `EXIT_BLOCKED`; quitar el suelo de arriba bajo la huella o la
    salida la retira.
  - **Ascensores**: modelos en `data/elevator_types.json` (básico, montacargas solo personal, rápido
    y panorámico +1 a la nota: capacidad, velocidad en plantas por minuto, `door_minutes`,
    `price_per_level`, `daily_upkeep` por planta y día, `required_stars`). Un `Elevator` (inmutable)
    es un hueco 1x1 que ocupa la misma celda de `min_level` a `max_level`, con la puerta hacia
    `rotation` y el rellano delante (`landing_cell`). Se construye planta a planta
    (`BuildCommands.place_elevator / remove_elevator_at`): amplía o une el del mismo modelo y giro
    pegado arriba o abajo, y quitar una planta lo recorta o lo parte (la parte de abajo conserva el
    id; `GridMap2D.reshape_elevators`, señales `elevator_changed` y `shaft_changed`). No pasa por el
    inventario: cada planta cuesta `price_per_level` y al quitarla se vende siempre (nueva o usada,
    `PlacedPieces.elevator_condition`). El mantenimiento entra en `Economy.daily_upkeep`. **Desbloqueo**:
    un único punto, `BuildCommands.elevator_unlocked: Callable(required_stars) -> bool` (vacío =
    todos desbloqueados); con el progreso por estrellas activo `GameState` lo conecta a
    `StarProgress.is_unlocked` (básico 0, montacargas 1, rápido 3, panorámico 5 estrellas) y la
    barra pone al día la fila de ascensores al ganar una estrella.
  - **Rutas**: `GridMap2D.get_links(celda, nivel)` (caché por revisión) da los enlaces: escalera
    (entrada ↔ salida, si se pisan y no los separa una pared de la huella) y ascensor (rellano ↔
    rellano de cada otra planta servida). Coste (`Pathfinder.link_cost`): escalera
    `STAIRS_LENGTH` (3) × `STAIRS_COST` (1,5) × `stairs_factor` del perfil; ascensor, los minutos
    previstos (`Elevator.travel_estimate`: espera media fija + viaje) × 2. Perfiles
    (`TravelProfile`, guardado en `Agent.profile`): huésped (escalera ×3, sin montacargas), personal
    y por defecto (×1); sin `ElevatorSystem` enganchado (`AgentRegistry.ride_requested` vacío) no se
    usan ascensores.
  - **Agentes**: en una escalera caminan en línea recta de la entrada a la salida más despacio
    (`on_stairs`, `stairs_from`; la planta cambia a mitad y `climb` dice la altura para la vista);
    ante un ascensor piden la cabina (`ride_requested`) y esperan en el rellano (`WAITING_ELEVATOR`);
    `ElevatorSystem` los sube (`board`, `RIDING`, su posición es el hueco), los lleva (`ride_to`) y
    los deja (`alight`). Si el mapa cambia, la ruta se valida con los enlaces; si el ascensor ya no
    vale, anulan la llamada (`ride_cancelled`) y recalculan.
  - **Cabina** (`ElevatorSystem`, `GameState.elevators`): control colectivo: con gente dentro sigue
    en su sentido y para donde alguien baja o espera para ir en ese sentido (si cabe); vacía, va a la
    llamada más cercana por delante en su sentido (o a la más lejana, donde da la vuelta); sin
    llamadas se queda quieta. Bajan, suben por orden de llamada hasta `capacity` y abre
    `door_minutes`. Al quitar, recortar o partir un ascensor, quien va dentro sale en la planta servida
    más cercana (al rellano del ascensor unido si se unieron; si no, al hueco) y recalcula; las
    llamadas que ya no se atienden se olvidan avisando al agente (`AgentRegistry.ride_dropped`: deja de
    esperar y vuelve a pedir el ascensor que le toque o busca otro camino). Cambiar el destino de quien
    va en la cabina se aplica al bajar (`alight` recalcula si la ruta ya no lleva a él). `GameState.tick`: …, agentes, **ascensores**, habitaciones…
  - **Huéspedes y personal**: llegan y se van por la planta 0 (`guest.level` / `member.level` es la
    planta de llegada; la actual es la del agente) y todas sus búsquedas (recepción, dormitorio, baño,
    tareas, almacén) usan `route_costs` sobre **todas** las plantas (de abajo arriba y por id). Los
    objetivos llevan planta (`target_level`). Un baño propio está en la planta de su dormitorio; los
    públicos de cualquier planta valen (`BathroomFinder.usable_baths_for`). Notas: más de
    `elevator_wait_minutes` (5) esperando el ascensor en total resta `motives.elevator_wait` (−1);
    viajar en el panorámico suma su `review_bonus` (`guest.elevator_bonus`, motivo `elevator_bonus`).
    Contadores del hotel entero: `count_bedrooms_all`, `get_waiting_count_all`,
    `count_bath_waiting_all`, `count_elevator_waiting`, `StaffTexts.cleaning_warning_all`...
- **Huéspedes** (`Guest`, `GuestRegistry`, `RoomOccupancy`, `GuestSpawner`, `EntrancePoints`): un
  `Guest` es la parte "de hotel" de un `Agent` (su cuerpo; `wanders = false`). Ciclo: llega por un
  **punto de llegada** (`EntrancePoints`: hoy los dos extremos de la acera, que pone
  `new_hotel_game`; el jugador no los edita) → camina a la **recepción** (tipo `reception`, la
  operativa más cercana por coste de ruta) **entrando por una puerta del edificio** → espera en un
  puesto propio de la recepción (la cola empieza **delante del mostrador**, en `desk_guest_cell`, y
  nunca ocupa el puesto del recepcionista, detrás; ver Muebles) → **check-in** de
  uno en uno, por orden de llegada, 3 min (con personal exigido, solo empieza y avanza mientras la
  recepción esté atendida: `GuestRegistry.desk_staffed`) → se le asigna el dormitorio
  (`bedroom`) **libre, limpio, operativo y alcanzable más cercano** (`Pathfinder.reachable_costs` desde donde
  está) y se **reserva** en `RoomOccupancy` en ese instante (nunca dos huéspedes en una
  habitación) → camina al lado de la cama (`bed_use_cell`) y se tumba en ella (`bed_rest_cell`) →
  se aloja 2-6 h de juego → se va por donde llegó, liberando la habitación, que queda **sucia** si llegó a alojarse
  (`GuestRegistry._dirty_if_stayed` llama a `RoomCleanliness.mark_dirty` cuando un huésped en estado
  STAYING se va o pierde la habitación, y solo si `dirties_rooms` está activo; ver Personal). Sin
  una recepción alcanzable desde la calle no llegan huéspedes (`GuestRegistry.is_reception_reachable`,
  con caché que se invalida al cambiar el mapa, las habitaciones o las entradas; la etiqueta de
  estado avisa de que falta una puerta al exterior). Sin
  dormitorio libre espera en la recepción y se reintenta cuando cambia el mapa, las habitaciones o
  la ocupación; a los 60 min de espera se marcha enfadado. Si su habitación deja de ser válida
  (derribada, sin tipo, no operativa) la pierde, recupera la paciencia y busca otra. Sin camino al
  irse (o sin entrada válida) desaparece en el sitio. Los ids `bedroom` y `reception` están en
  `GuestRegistry` y deben existir en `data/room_types.json`. `GuestSpawner` hace llegar un huésped
  cada `arrival_interval_min`-`_max` min de juego (`guest_rules.json`: 20-60; por el factor de la
  reputación) mientras haya entrada válida y recepción operativa y haya menos de 4 esperando, y,
  **con personal exigido, solo si alguien atiende el mostrador** de la recepción a la que iría
  (`GuestRegistry.arrive(nivel, only_if_open = true)`; si no, el hotel está «cerrado» y esa llegada
  se pierde: antes esperaban 60 min y se iban con mala nota, lo que hundía a quien no cubre las 24 h;
  `arrive` a mano no lo mira). La estancia dura `stay_min_minutes`-`stay_max_minutes` (120-360).
  `GuestRules.disabled()` usa siempre 15-45 y 120-360 (las constantes `GuestSpawner.MIN/MAX_INTERVAL_
  MINUTES` y `GuestRegistry.STAY_MIN/MAX_MINUTES`), así las pruebas de otras fases no dependen del
  equilibrio. Los demás tiempos (paciencia 60, check-in 3, cola de 4, limpieza 20) siguen siendo
  constantes provisionales en el código (la interfaz lee las de paciencia y limpieza).
  `GuestRegistry.wait_reason(huésped)` dice por qué está parado o esperando (`WaitReason`: sin
  camino, nadie en el mostrador, ningún dormitorio operativo, todos ocupados, los libres sucios o
  ninguno libre alcanzable, y alojado con ganas de ir al baño: sin baño al que llegar o todos
  ocupados; sin rutas, barata) y el panel del agente lo explica. Al irse deja una nota (ver «Notas y
  reputación»). `GameState.tick` ordena: spawner, **personal**, huéspedes, paseo, agentes, ascensores,
  habitaciones, economía y **estrellas** (`stars.update()`, al final). Los sueldos no los cobra la
  economía sino `StaffRegistry` (en `tick` / `_pay_day`).
  `JobSources.sync` llama a `rooms.refresh()` dentro de `staff.tick`, así que si el mapa cambió las
  habitaciones se refrescan antes de `guests.tick` aunque no haya personal (inofensivo y determinista).
- **Necesidades y baños** (`GuestRules`, `BathroomFinder`, `GuestNeeds`, `sim/`): reglas en
  `data/guest_rules.json` (`GuestRules`, se carga como los demás catálogos: lo mal formado cae al
  valor por defecto con un aviso): ganas cada 120-180 min de estancia, 5 min de inodoro y 2 de
  lavabo, «baño lejos» con más de 10 min de camino, «no pudo ir» a los 30 min con ganas y se va a los
  60; los puntos de la nota, la reputación y la queja (abajo). **Es opcional** como el personal:
  `GameState.new(...)` usa `GuestRules.disabled()` (sin ganas, sin cambiar las llegadas y sin
  descuentos; las notas se calculan igual, solo informan) como **7.º parámetro**, y
  `new_hotel_game()` usa `GuestRules.load_default()`; `GuestRegistry.rules` las comparte con
  `GuestRegistry.needs`. `BathroomFinder` (funciones puras) clasifica cada baño **operativo** por
  adónde dan sus puertas: **privado** de un dormitorio (todas dan a él: solo lo usa su huésped),
  **público** (alguna da a algo que no es un dormitorio: vestíbulo, otra habitación, exterior) o
  **entre dormitorios** (solo a dormitorios, pero a varios: lo comparten ellos);
  `usable_baths_for(dormitorio)` = su privado o, si no tiene, los públicos y los que están entre él y
  otro. `GuestNeeds` lleva la visita (`Guest.BathPhase`: NONE, WAITING, GOING, TOILET, SINK) **sin
  salir de STAYING** (limpieza, ocupación, economía y la vista siguen igual; la estancia sigue
  contando): al tumbarse sortea `urge_minutes_left`; con ganas, busca el baño libre más cercano con
  inodoro y lavabo alcanzables (un Dijkstra; en WAITING solo se repite cuando cambia el mapa, las
  habitaciones o una reserva). Las búsquedas de cada paso se hacen al final de `GuestRegistry.tick`
  (`needs.assign_pending`), **primero quien lleva más tiempo con ganas**: un baño que queda libre es
  para el que más ha esperado. Encuentra uno, lo **reserva** (un baño, una persona, aunque tenga varios inodoros) y va
  al inodoro (`toilet_use_cell`), luego al lavabo (`sink_use_cell`), lo suelta, sortea las próximas
  ganas y `GuestRegistry._keep_in_bed` lo devuelve a la cama. Sin baño libre espera en la cama
  (WAITING) y anota «tuvo que esperar al baño» si había alguno alcanzable pero ocupado. Si el baño
  deja de valer o se bloquea 30 min, lo suelta y vuelve a buscar con las mismas ganas. Con ganas
  `give_up_minutes` se va antes de tiempo (`left_early`: enfadado, deja nota, ensucia el dormitorio,
  no paga el resto y **no se le devuelve el anticipo**). Perder la habitación, irse o desaparecer
  sueltan la reserva y olvidan las ganas (`needs.release`). `bath_user(baño)` y
  `GuestRegistry.count_bath_waiting(nivel)` (sin baño / ocupados) para la interfaz; `waiting_reason`
  lo averigua sin reservar nada si aún no lo sabe (recién cargada la partida). Con necesidades,
  un dormitorio con baño privado suma `private_bath_bonus` (10 €, `room_types.json`) al precio.
- **Notas y reputación** (`GuestReview`, `Reputation`, `sim/`): al irse (`_start_leaving`, **antes**
  de pagar y de soltar la habitación) cada huésped deja una nota de 0 a 10 (`GuestReview.evaluate`,
  función pura) en `guest.review`, y `GuestRegistry` emite `guest_reviewed`. Quien se va enfadado sin
  habitación pone `left_no_room_score` (3); los demás parten de 7 y suman o restan, en este orden: confort del dormitorio
  (+1 por nivel: Cómoda +1, Lujosa +2), baño propio +1, espera hasta tener habitación (más de 15
  min −1, más de 30 −2; `guest.wait_total_minutes` suma desde que llega hasta su primer dormitorio),
  tuvo que esperar al baño −1, baño lejos −1, no pudo ir −3 y −2 por cada habitación perdida
  (`rooms_lost`); se recorta a 0..10 y quien se fue antes por no tener baño se queda en 3 como mucho.
  Cada motivo es un `GuestReview.Item` (motivo, puntos y el nombre del nivel de confort);
  `GuestRegistry.preview_review` da la nota prevista sin guardarla. Limpieza y precio no son motivos
  (un dormitorio sucio nunca se asigna; el precio sale de la habitación). `Reputation`
  (`GameState.reputation`) guarda las últimas `reputation_window` (50) notas: su valor es la media **con los huecos a la
  reputación inicial (5)**, así que una nota sola no la dispara; `motive_summary()` agrupa los motivos
  (lo que más resta primero; «se fue sin habitación» cuenta 3 − 7 = −4). La reputación multiplica el
  intervalo entre llegadas (`GuestSpawner.interval_factor` = `Reputation.arrival_factor`:
  interpolación de 0 → ×3, 5 → ×1, 10 → ×0,8; con la inicial llegan igual que antes, con la misma
  secuencia del azar). **Queja**: con nota de 4 o menos el huésped paga la mitad de lo que le quedaba
  (`Economy._on_stay_completed`, «Liquidación del huésped N (queja: −X €)»).
- **Objetivos y estrellas** (`StarGoal`, `StarLevel`, `StarLevels`, `StarProgress`, `sim/`): el hotel
  empieza sin estrellas y sube hasta 5 cumpliendo metas; cada estrella da un **premio** en el libro
  (`Ledger.Category.AWARD`, «Premios», nota «Premio: N estrella(s)»; 300/500/1000/1500/2500 €) y
  **desbloquea muebles** (`FurnitureType.required_stars`). La 1.ª son los **primeros pasos** (recepción
  operativa, puerta a la acera, dormitorio, baño, recepcionista y un huésped atendido). Con 5 sale la
  pantalla de final y se sigue jugando; no hay derrota. Catálogo en `data/star_levels.json` (la
  posición es la estrella; `name`, `reward`, `goals` con `kind`, su parámetro, `target` y un `text`
  opcional para el panel); `StarLevels` lo carga como los demás (una meta mal formada se descarta con
  aviso, un nivel sin metas válidas entero y los siguientes suben un puesto, más de `MAX_STARS` = 5
  sobran, un `reward` mal escrito cae a 0) y `check_catalogs(tipos, reglas_de_personal)` (lo llama
  `GameState`) descarta las que nombran un tipo de habitación, un puesto o un nivel de confort del
  dormitorio que no existen. Tipos de meta (`StarGoal.Kind`; las habitaciones cuentan en todas las plantas):
  `operational_rooms` (habitaciones operativas de un `room_type`), `reception_reachable`
  (`GuestRegistry.is_reception_reachable`), `staff_count` (contratados de un `staff_type`, en turno o
  no), `guests_served` (`total_left_happy`), `reputation` (`Reputation.get_value()`; 5,5 / 6 / 7 / 8,5
  porque la inicial ya es 5), `day_income` (el mejor día de **anticipos + liquidaciones**: ni ventas ni
  devoluciones) y `comfort_rooms` (dormitorios operativos con ese nivel de confort o uno mayor, con
  `RoomComfort`). `StarProgress.update()` (al final de `GameState.tick`, en **cada** tick para que
  sea determinista) mide solo las metas no tachadas de la siguiente estrella; una meta cumplida **se
  tacha y se queda tachada** aunque el valor baje, las estrellas nunca se pierden y se gana **una
  estrella por llamada**. El mejor día se guarda y cada tick mira los días desde el último visto
  (`_last_seen_day`, no se guarda) hasta hoy, así que un cobro anotado en el día que acaba de terminar
  cuenta. **Señales** (para la interfaz y el sonido): `goal_completed(star, goal_index)` (meta
  tachada; `star` es la que se persigue, 1..5) y `star_earned(stars)` (con `stars == max_stars()`, el
  final). `recognize_existing()` da en cascada, sin premios ni señales, las que ya se cumplen (la
  migración); `debug_set_stars(n)` y `debug_complete_goals()` son solo para las comprobaciones con
  ventana. **Es opcional**: `GameState.new(...)` usa `StarLevels.disabled()` (nada bloqueado, sin
  metas ni premios; `is_unlocked` siempre true) como **8.º parámetro** y `new_hotel_game()` usa
  `StarLevels.load_default()`. **Bloqueo**: con el progreso activo, `GameState` pone
  `BuildCommands.stars_provider = stars.unlocked_stars` (las que tiene o, con todas las del
  catálogo, 5: un catálogo más corto o vacío no deja nada bloqueado para siempre; lo mismo
  `is_unlocked`) y `BuildCommands.placement_problem` devuelve
  `FurniturePlacement.Problem.LOCKED` (al final del enum; `FurniturePlacement.check` no lo devuelve)
  **antes** que las demás reglas si el mueble pide más estrellas, así que ni la tienda ni el inventario
  ni la API se lo saltan (lo colocado no se toca; quitar y vender sigue igual); la vista previa dice
  «Se desbloquea con ★★★★» (`FurnitureTexts.locked_text`).
- **Personal** (`StaffRules`, `StaffType`, `StaffSchedule`, `StaffMember`, `StaffRegistry`, `Job`,
  `JobBoard`, `JobSources`, `RoomCleanliness`, `PiecePiles`, todo en `sim/`): empleados que el
  jugador contrata y programa, y sin los que el hotel se bloquea. Tres puestos definidos en
  `data/staff_types.json` (id, nombre, color, `job` = `desk`/`clean`/`haul`, `hire_cost`,
  `hourly_wage`, horario por defecto): **recepcionista** (mostrador), **limpieza** (dormitorios
  sucios) y **operario** (lleva montones al almacén). `StaffRules` lo carga como los demás
  catálogos (descarta lo mal formado con un aviso) y trae `staff_required`, `max_hours_per_day`
  (10) y `max_hours_per_week` (48). **Es opcional**: `GameState.new(...)` usa
  `StaffRules.not_required()` (el check-in no necesita a nadie, nada se ensucia y «Guardar» mete en
  el inventario al instante, como antes, así que los tests de otras fases no cambian) y
  `new_hotel_game()` usa `StaffRules.load_default()` (`staff_required = true`; el valor por defecto
  en código es false). La partida real empieza sin empleados. `GameClock.get_weekday()` da 0..6
  (día 1 = lunes).
- **Horario y sueldos**: `StaffSchedule` es una cuadrícula 7 x 24 de horas marcadas (la hora h cubre
  h:00-h+1:00; se guarda como 7 enteros). Se edita solo con `StaffRegistry.set_hours` y
  `copy_day_to_all`; un cambio que pasaría de las horas máximas por día o por semana se rechaza
  entero (`schedule_rejected`). Los turnos cruzan la medianoche y cada hora cuenta para su día.
  Contratar (`hire`) cobra `hire_cost` (categoría `HIRING`; sin saldo falla con `hire_failed`;
  despedir es gratis y cobra el sueldo acumulado) y deja el horario por defecto (08-16, lunes a
  viernes). **Sueldo por hora programada**: cada hora del reloj se devenga `hourly_wage` a quien la
  tenía marcada, esté o no en el hotel (el horario es el contrato); `StaffRegistry` suma el día y
  él mismo lo cobra al cambiar de día (`_pay_day`, no `Economy.update`) en un movimiento `WAGES` («Sueldos»). Con
  `without_costs()` no se cobra nada. `Ledger` tiene ya 9 categorías (la última, `AWARD`, «Premios»); los sueldos y el
  mantenimiento pueden dejar el saldo en negativo, contratar no.
- **Empleados** (`StaffMember.State`): `OFF_DUTY` (sin agente), `ARRIVING`, `IDLE` (se queda
  quieto, no pasea), `GOING_TO_JOB`, `WORKING`, `CARRYING` (el operario lleva piezas al almacén) y
  `LEAVING`. Al empezar su hora aparecen en un punto
  de llegada válido (si no hay, siguen fuera y el estado lo dice); al acabar el turno terminan lo
  que «se termina» (un check-in en curso, una limpieza empezada, piezas en la mano) y se van por la
  entrada; si no llegan en `BLOCKED_PATIENCE_MINUTES` (30) desaparecen en el sitio. Su agente
  (`wanders = false`) no lo mueven las herramientas de desarrollo (`StaffRegistry.is_staff_agent`).
  Despedir suelta la tarea, cobra el acumulado y el agente sale como un visitante que se va.
- **Tablón** (`JobBoard`, `JobSources`): guarda solo `Job`s (clase `DESK`/`CLEAN`/`HAUL`, nivel,
  referencia, celda, quién la tiene reservada y una prioridad) y sus reservas. `JobSources` las
  crea y quita escuchando señales (perezoso: `StaffRegistry.tick` llama a `sync` si algo cambió):
  una `DESK` por recepción operativa, detrás del mostrador (`GuestRegistry.desk_staff_cell`); una
  `CLEAN` por dormitorio operativo sucio, junto a su cama (`GuestRegistry.bed_use_cell`); una `HAUL`
  por montón. Cada empleado `IDLE` o `ARRIVING`
  reserva la tarea libre **de su clase** con menor coste de ruta (`Pathfinder.reachable_costs`;
  lo inalcanzable se ignora). **Los mostradores van por demanda**: prioridad 1 si hay cola, así que
  el recepcionista va donde hay huéspedes esperando y, si está en un mostrador sin cola ni check-in
  y otro tiene cola, se cambia. Fuera de turno, un mostrador cuenta como atendido
  (`StaffRegistry.is_desk_staffed`) solo mientras dura un check-in ya empezado; la limpiadora y el
  operario fuera de turno no cogen tareas nuevas.
- **Limpieza**: `RoomCleanliness` (colgado de `GuestRegistry.cleanliness`) guarda los dormitorios
  sucios. Con personal exigido, un dormitorio se ensucia al dejarlo un huésped que llegó a alojarse
  (termine o pierda la habitación) y no se asigna a nadie hasta limpiarse. La limpiadora va junto a
  la cama (su punto de uso) y trabaja `CLEAN_MINUTES` = 20 (`StaffMember.work_minutes` cuenta los minutos trabajados,
  desde 0). Derribar una habitación la limpia; si se divide, la parte que conserva el id sigue
  sucia; sin tipo sigue sucio pero sin tarea. Solo se limpian dormitorios.
- **Montones y operario** (`PiecePiles`): con personal exigido, quitar en modo «Guardar» deja la
  pieza en un **montón** (pieza de suelo en su celda; de pared o puerta, en la celda pisable de su
  arista, y si ninguna de las dos se pisa (muebles a ambos lados) se vende; un mueble, en su celda
  origen; `BuildCommands.quote` lo decide antes del presupuesto con el mapa como lo dejan las
  operaciones anteriores de la orden, así que el presupuesto y la ejecución coinciden) y no en el inventario, y no se puede reutilizar para construir hasta llegar al almacén.
  **Los montones ya ocupan sitio**: la capacidad libre es la de los almacenes menos inventario,
  montones y piezas en manos de operarios (`Inventory.in_transit_provider`, lo conecta `GameState`),
  así que `BuildQuote` y `execute` siguen igual por dentro. El operario reserva un montón alcanzable,
  recoge hasta `CARRY_CAPACITY` = 10 piezas (las usadas primero) en `PICKUP_MINUTES` = 1 y, si le
  queda hueco en la mano y en el almacén (`_gather_limit`: lo que cabe de verdad, descontando lo que
  llevan los demás) y sigue en turno, **junta** el montón libre más cercano a menos de
  `GATHER_RADIUS` = 6 de coste de ruta desde donde está (va con las piezas en la mano y la tarea del
  nuevo montón, GOING_TO_JOB), y así hasta llenar la mano o no tener ninguno cerca; si acaba su
  turno o pierde ese montón mientras junta, entrega lo que lleva. Después las lleva
  a la celda más cercana de un almacén operativo y las entrega (lo que no cabe queda en un montón
  allí). Solo carga si el almacén tiene sitio real (las `HAUL` no se reservan sin almacén operativo
  alcanzable ni sin hueco); si pierde el almacén por el camino deja las piezas en un montón. Los
  montones en celdas no pisables se ignoran. `PiecePiles.key(celda, nivel)` usa 8 bits por eje (mapas
  <= 256). **Vender montones** (`Economy.sell_piles`, botón del inventario) los vende al valor de su
  estado; es la salida si no hay operario.
- **Economía** (`sim/`, todo enteros en €): reglas en `data/economy.json` (`EconomyRules`: dinero
  inicial 4000, precio de construir suelo 15 / pared 12 / puerta 35 (los muebles, el de
  `data/furniture_types.json`), venta 100% si la pieza es
  **nueva** y 85% si es **usada**, ventana de "nueva" 60 min, anticipo 50%; `load_default` cae a
  valores por defecto con avisos en `warnings` si el JSON está mal). Los precios de estancia y el
  mantenimiento diario viven en `data/room_types.json` (`stay_price`, `stay_price_per_extra_cell`
  sobre el área mínima, `daily_upkeep`, más el `stay_bonus` de la categoría de confort alcanzada).
  **`GameState` usa por defecto `EconomyRules.without_costs()`**
  (construir gratis, sin cobros) para que los tests de otras fases no necesiten dinero; el juego real
  pasa `EconomyRules.load_default()` (`view/main.gd`) y los tests de economía pasan sus reglas
  (`HotelFixture.build(..., reglas)`). `Ledger` guarda el saldo y los movimientos por categoría
  (construcción, venta, anticipo, liquidación, anticipo devuelto, mantenimiento, sueldos, contratación
  y premios) con totales por
  día; el saldo solo baja de 0 por mantenimiento o devoluciones, nunca por construir.
- **Construir cuesta**: `BuildCommands` funciona en tres pasos, **plan → presupuesto → ejecución**:
  cada orden se convierte en una lista de `BuildOp`, `BuildQuote.evaluate` la simula en orden (coste,
  ingresos, piezas del inventario, vendidas, guardadas, saldo necesario) y `execute` aplica
  exactamente esa lista. Las formas son **atómicas**: si no hay saldo no se construye ni una celda y
  se emite `funds_insufficient`. La vista previa (`ShapePreview`; `FurniturePreview` la de un mueble)
  muestra el presupuesto de la misma lista. Se usan primero las piezas del `Inventory` (gratis, las usadas antes). Nunca se gana dinero
  construyendo y vendiendo (el valor de venta es <= el precio y la marca de "usada" persiste).
- **Piezas nuevas y usadas**: `PlacedPieces` anota cuándo se colocó cada pieza (por señales de la
  cuadrícula; los muebles, por id). Una pieza es nueva si lleva menos de `new_window_minutes` colocada y no es una pieza
  usada que salió del inventario; si no, usada (lo desconocido también). Una pieza nueva guardada y
  recolocada cuenta como recién colocada. Al quitar, `Inventory.removal_mode` decide: **SELL** (entra
  su valor) o **STORE** (va al inventario con su estado; lo que no cabe se vende). `Economy.sell_stock(
  tipo, estado, cantidad)` vende existencias.
- **Almacén**: el inventario es un **fondo compartido** de piezas (todos los tipos juntos).
  `StorageCapacity` suma, sobre las habitaciones de tipo almacén **operativas**, su área por
  `RoomType.storage_capacity_per_cell` (almacén: 12 por celda, mínimo 4 celdas y lado 2) y emite
  `capacity_changed`. `GameState` la conecta a `Inventory.capacity_provider` (un `Callable() -> int`)
  solo si `EconomyRules.limited_storage` es true (lo es en `data/economy.json`; por defecto en código
  es false, como `without_costs()`, y entonces el inventario no tiene límite). Sin almacén operativo
  no cabe nada y «Guardar» equivale a vender. Con más piezas que capacidad (almacén derribado) no se
  pierde nada: solo no se guarda más. `BuildQuote` y `BuildCommands.execute` toman la capacidad **una
  vez al empezar** la orden (derribar un almacén guarda lo previsto aunque desaparezca durante la
  orden); `BuildQuote.no_room` cuenta lo que se vende por falta de sitio. Con personal exigido,
  «Guardar» deja las piezas en montones y un operario las lleva andando al almacén (ver Personal);
  sin personal exigido entran al inventario al instante.
- **Pagos**: el huésped paga el 50% (`deposit_of`) al asignarle dormitorio y el resto al terminar la
  estancia; si no la completa, se devuelve el anticipo (y al reasignarle otra habitación paga uno
  nuevo). Quien se va enfadado antes de tener habitación no paga. El mantenimiento diario de cada
  habitación con tipo se cobra al cambiar de día (`Economy.update` cobra cada día pendiente).
- **Deshacer y rehacer** (`BuildHistory`, `sim/`; en `BuildCommands.history`): cada `execute` que
  cambia el mapa apila un `BuildRecord` con sus `BuildChange` (suelo, arista, mueble o planta de
  ascensor; el estado de antes y el de después, si la pieza nueva salió del inventario o de un montón
  (`from_stock`), si la retirada quedó en un montón (`piled`, `pile_cell`) y la excavación pagada).
  `BuildCommands.begin_group()` / `end_group()` juntan varias órdenes en un registro: `BuildController`
  los llama en cada trazo de pincel (Suelo, Pared, Puerta), así que un arrastre es un paso. Como mucho
  `MAX_RECORDS` = 50; una orden nueva vacía la pila de rehacer; **no se guarda** (una partida cargada
  empieza sin historial). `undo()` / `redo()` (y `preview_undo/redo`, que no cambian nada) planifican
  la orden contraria, del último cambio al primero, con los `_raw_*_op` (las operaciones sin las
  comprobaciones de colocación: el mapa vuelve a un estado que ya fue válido) y la pasan por `quote`
  + `execute` de siempre, así que el dinero, el inventario y la atomicidad son los de cualquier
  orden; si algo ya no está como lo dejó la orden («El mapa ha cambiado»), hay un montón ajeno en la
  huella («Hay un montón en medio»), no hay dinero o hay un grupo abierto, no se hace nada y el
  registro se queda. **Vuelve a su origen**: al deshacer, lo que la orden puso se retira con
  `BuildOp.disposal` forzado (`RESTOCK`: al inventario, sin montón, si salió de él; `SELL`: se vende a
  su valor si se compró; la excavación se devuelve) y lo que quitó se vuelve a poner pagando como
  siempre, recogiendo antes la misma pieza del montón que dejó (`BuildOp.take_pile`) si sigue allí.
  Rehacer usa el modo «Al quitar» normal. Nunca se gana dinero (un test mide saldo + inventario +
  montones + lo construido en 200 pasos al azar). `GameState.undo_build()` / `redo_build()` (lo que
  llama la UI) además devuelven el tipo a las habitaciones que tocaba la orden si lo perdieron
  (`RoomRegistry.typed_rooms_snapshot`, sin refrescar, se toma al abrir el registro) y, si eran
  dormitorios sucios, vuelven sucios (si no, quitar una pared y deshacerlo limpiaría gratis). Solo se
  deshace lo que pasa por `BuildCommands` (no los tipos asignados a mano, el personal ni las ventas).
- **Guardar y cargar** (`SaveGame`, `SaveReader`, `sim/`): un JSON legible en `user://saves/` con
  `version` (hoy 7; la 1 no tenía terreno y se carga sin él, y hasta la 2 no había personal:
  `SaveGame.migrate` las deja sin empleados, dormitorios sucios ni montones y con ceros en las
  categorías nuevas del libro; subirla y añadir el paso en `migrate` si cambia el formato). La 3
  añade las secciones `staff` (empleados, horarios, estados, agentes, tareas reservadas, piezas en
  la mano, sueldos acumulados y última hora devengada), `cleanliness` y `piles`; el tablón **no** se
  guarda, se reconstruye de ellas. La 4 añade los **muebles** (en `grid`, por nivel, filas
  `[id, tipo (texto), x, y, giro]`, y `next_furniture_id`) y la **paleta de piezas**
  (`piece_palette`: `floor`, `wall`, `door` y los ids de mueble): los recuentos por tipo de pieza
  (inventario, montones, lo que lleva un operario) van en ese orden, así que reordenar
  `furniture_types.json` no rompe los archivos. Un tipo de mueble que ya no existe: los colocados
  desaparecen y sus piezas guardadas se pierden, con un aviso (no es un error). `migrate` desde la 3
  deja cada nivel sin muebles y la paleta con solo suelo, pared y puerta (no toca
  `staff.last_hour_index`). **Partidas viejas**: se cargan tal cual, sin muebles; si tienen
  habitaciones de un tipo que ahora exige muebles, `LoadResult.warnings` empieza con
  `SaveGame.FURNITURE_MIGRATION_WARNING` («Partida de una versión anterior: los dormitorios,
  recepciones y baños necesitan muebles», que se ve en el aviso de carga): quedan no operativas hasta
  amueblarlas y los huéspedes alojados pierden la habitación (se les devuelve el anticipo).
  La 5 añade las **necesidades y notas** (por huésped: ganas, fase y baño de la visita, lo que cuenta
  para la nota y `review` si ya la dejó; `guests.needs` con el azar de las ganas; las reservas de los
  baños no se guardan, se rehacen de los huéspedes) y la sección `reputation` (las notas de la
  ventana con sus motivos como `[id de texto, puntos, etiqueta]` y `total_reviews`). `migrate` desde la
  4 deja a cada huésped sin ganas (le entrarán a los 120 min), sin visita ni anotaciones
  (`first_room_assigned` si ya tenía dormitorio) y la reputación sin notas. Es un error una fase de
  baño sin estar alojado, un baño reservado que no existe o que tiene otro huésped, una nota fuera de
  0..10 o un motivo desconocido. `SaveGame.restore` y `load_slot` reciben también las `GuestRules`
  (último parámetro; null = sin efectos): **todas** las cargas del juego pasan
  `GuestRules.load_default()`.
  La 6 añade la sección `stars` (`enabled`, `stars`, `done` (las metas tachadas de la siguiente) y
  `best_day_income`); el catálogo no se guarda: `SaveGame.restore` lee `enabled` **antes** de crear
  el `GameState` y le pasa `StarLevels.load_default()` o `StarLevels.disabled()` (sin parámetros
  nuevos), y restaura `stars` al final. Es un error lo mal escrito (estrellas fuera de 0..5, metas
  negativas o repetidas, mejor día negativo, falta la sección); si el catálogo cambió se recorta con
  un aviso (más estrellas que niveles, y entonces sin metas tachadas; metas que la siguiente ya no
  tiene). `migrate` desde la 5 activa siempre las estrellas con `recognize: true` (al cargar se mira
  todo el libro para el mejor día y `recognize_existing()` reconoce en cascada las que ya cumple,
  **sin premios ni señales**; si reconoce alguna, `LoadResult.warnings` empieza con
  «Partida de una versión anterior: se le reconocen N estrella(s)»,
  `SaveGame.STARS_MIGRATION_WARNING_FORMAT`; el aviso de carga muestra los dos primeros avisos,
  `SaveSlotTexts.load_warnings_text`, también al cargar desde la pantalla de inicio, que se los pasa a
  `HotelGame.initial_notice`) y rellena con un 0 los días del libro de 8 categorías
  (`_pad_ledger_days(datos, tamaño_anterior)`: 6 desde la 2, 8 desde la 5; otro tamaño se rechaza).
  **Orden de restauración**: el mapa (con sus muebles) antes que piezas colocadas, habitaciones e
  inventario; `cleanliness` y `piles` antes que `staff` (la reconstrucción del tablón las necesita). Un tipo de empleado que ya no existe es un
  error, y también una última hora devengada (`last_hour_index`) por delante del reloj o más de
  `StaffRegistry.MAX_RESTORED_HOURS_BEHIND` (24) horas por detrás (cobraría de golpe muchas horas
  de sueldo). `SaveGame.restore` recibe también las `StaffRules`. El terreno se guarda como índices del catálogo más una
  **paleta de ids** (`terrain_palette`), así que cambiar el orden de `terrain_types.json` no rompe
  los archivos y un terreno que ya no existe deja esas celdas sin terreno con un aviso. Cada pieza
  con estado tiene `serialize()` y `restore(data, reader)`: mapa (`GridMap2D`/`LevelLayer`, con sus
  muebles y su `revision`, porque las rutas de los agentes se refieren a ella), habitaciones (solo id estable y
  tipo, identificadas por una celda: el resto se deduce del mapa), piezas colocadas, libro de
  cuentas, inventario, reloj, entradas, agentes, huéspedes (con `RoomOccupancy` y contadores),
  llegadas, paseo y economía. **No se guarda** lo visual (cámara, herramienta, paneles) ni las
  reglas/catálogo (se leen de `data/*.json`). Dos trampas del formato: los **decimales** se escriben
  con `SaveReader.float_data` (8 bytes en hexadecimal) porque el lector de JSON de Godot falla en la
  última cifra en ~2% de los casos, y las **semillas y estados de los generadores** (`rng_data`)
  como texto porque JSON lee todos los números como decimales y perdería cifras de los enteros de
  64 bits. Con eso, una partida cargada continúa exactamente igual que la original (hay un test que
  lo comprueba comparando los archivos de ambas tras seguir jugando). `SaveGame.restore` construye
  un `GameState` **nuevo** y nunca toca el actual: todo error de lectura (campo que falta, tipo
  erróneo, rango, ids repetidos, huésped sin agente...) se acumula en `SaveReader.errors` y se
  descarta la partida entera; un tipo de habitación que ya no existe solo da un aviso. El guardado
  escribe un `.tmp` y lo renombra. Las funciones que tocan disco aceptan una carpeta (los tests usan
  `user://test_saves`).
  La **7** añade las plantas: en `grid`, `elevators` (`[id, tipo, x, y, giro, planta mín, planta
  máx]`) y `next_elevator_id` (las escaleras van con los muebles); los agentes guardan la ruta como
  tríos `[x, y, planta]`, `destination_level`, `profile` (texto), `climb`, `on_stairs` y
  `stairs_from`; los huéspedes y empleados, `target_level`; los huéspedes, `elevator_wait_minutes` y
  `elevator_bonus`; y la sección `elevators` (las cabinas: posición, sentido, puertas, pasajeros
  `[agente, destino]`, llamadas `[agente, planta, destino, orden]`), restaurada después de los
  agentes. El paso de `migrate` a la 7 es autocontenido (no depende de la 6): añade los niveles −1 y
  1..4 vacíos que falten, sin ascensores ni cabinas, pasa las rutas a tríos con la planta del agente
  y pone el perfil según de quién es el cuerpo (huésped, empleado o despedido que sale, o por
  defecto). Es un error un pasajero o una llamada de un agente que no existe o no está en ese estado,
  una planta que el ascensor no sirve o un agente en un ascensor que no figura en ninguna cabina; un
  modelo de ascensor que ya no existe quita el ascensor con un aviso.
- Convención de ejes de la cuadrícula: X crece hacia abajo-derecha en pantalla, Y hacia
  abajo-izquierda (rombo 2:1 de 64x32, `TileSet.TILE_LAYOUT_DIAMOND_DOWN`).

## Convenciones de GDScript

- **Tipado estático en todo**: variables, parámetros, retornos y arrays (`Array[Vector2i]`).
- Nombres (clases, funciones, variables, señales, archivos) **en inglés**; `snake_case` para
  funciones/variables/archivos, `PascalCase` para `class_name`, `UPPER_CASE` para constantes.
- **Comentarios en español.**
- Variables privadas con prefijo `_`. Señales en pasado (`cell_changed`).
- Escenas (`.tscn`) y `project.godot`: tocarlos a mano solo cuando sea imprescindible; las
  escenas se construyen por código siempre que sea simple.
- Cada pieza de `sim/` tiene su test en `tests/`.

## Estructura de carpetas

```
sim/     lógica pura: GridMap2D (niveles, suelo, paredes y puertas por arista), Edge, LevelLayer,
         GridShapes (rectángulos), BuildCommands, Room / RoomDetector / RoomRegistry,
         RoomType / RoomTypeCatalog / RoomValidator (RoomStatus, RoomCheck),
         MinHeap, Pathfinder, Agent / AgentRegistry / WanderBehavior,
         EntrancePoints, Guest / GuestRegistry / RoomOccupancy / GuestSpawner,
         GuestRules / BathroomFinder / GuestNeeds (necesidades y baños),
         GuestReview / Reputation (notas y reputación), RoomComfort (confort de una habitación),
         StarGoal / StarLevel / StarLevels / StarProgress (objetivos y estrellas),
         StaffRules / StaffType / StaffSchedule / StaffMember / StaffRegistry (personal),
         Job / JobBoard / JobSources (tablón de tareas), RoomCleanliness (dormitorios sucios),
         PiecePiles (montones de piezas),
         FurnitureType / FurnitureCatalog / PlacedFurniture / FurniturePlacement / RoomFurniture
         (muebles), PieceKinds (tipos de pieza: suelo, pared, puerta y un tipo por mueble),
         BuildHistory (deshacer y rehacer),
         EconomyRules / Ledger / BuildItem / PlacedPieces / Inventory / BuildOp / BuildQuote /
         Economy (dinero, costes, inventario y pagos), StorageCapacity (capacidad del almacén),
         SaveGame / SaveReader (guardar y cargar la partida), SaveSlots (ranuras de partida),
         TerrainType / TerrainCatalog / TerrainGenerator (terreno exterior),
         TravelProfile / FloorLink (rutas entre plantas), ElevatorType / ElevatorCatalog / Elevator /
         ElevatorPlacement / ElevatorCabin / ElevatorSystem (ascensores),
         GameClock, GameState (raíz de la simulación)
view/    main.tscn/main.gd (`HotelGame`, la partida), IsoProjection (única que conoce el rombo 64x32),
         ArtStyle (estilo visual: paleta, acabados de suelo, recetas de muebles), FloorFinish,
         GroundPainter (rombos de suelo y terreno), WallPainter (paredes y puertas con volumen),
         IsoBox (cajas isométricas), FurnitureRecipe / ClassicWarmFurniture (cómo se dibuja cada
         mueble), TilesetFactory (TileSet generado por código), LevelView (TileMapLayer), GridLines,
         IsoCamera, CellCursor, ShapePreview, RoomOverlay, EntranceLayer, PilesLayer (montones),
         AgentsLayer / AgentView (uniformes del personal, huésped tumbado),
         FurnitureLayer (muebles), FurniturePreview (vista previa de un mueble),
         BuildController, WallStyle / WallViewMode / WallVisibility (alturas y modo corte de
         paredes), LevelStack (todas las plantas: la actual y la de debajo atenuada),
         ElevatorLayer (huecos y puertas de ascensor), DisplaySettings (pantalla completa, escala de
         la interfaz y velocidad de la cámara, en settings.cfg); view/audio/: SoundSynth, SoundStyle,
         SoundLimiter, GameAudio, EffectsPlayer, MusicPlayer, HotelAudio, AudioBuses, AudioSettings
         (sonido, ver «Sonido»)
ui/      BuildToolbar (herramientas, filas de Tipos, Muebles y Ascensores, Agente, Deshacer y Rehacer),
         WallModeBar, FloorBar (selector de planta), BottomBar (la fila de abajo con los dos y
         RemovalModeBar), FloorTexts y ElevatorTexts (textos de plantas y ascensores),
         RoomInfoPanel, AgentInfoPanel, HotelStatusLabel, RoomTexts, GuestTexts y FurnitureTexts
         (textos en español), ClockLabel
         (día, hora y velocidad), MoneyTexts (importes y textos de dinero), MoneyButton (saldo),
         FinancePanel, NoticeLabel (avisos), RemovalModeBar (Vender/Guardar), InventoryPanel,
         StaffPanel (contratar, despedir, avisos de cobertura), ScheduleEditor (horario 7 x 24),
         StaffTexts (textos del personal), ReviewTexts (textos de notas, reputación y baños),
         ReputationButton (reputación junto al saldo), ReputationPanel (opiniones, tecla O),
         StarTexts (textos de las estrellas), StarsButton (estrellas junto al reloj), StarsPanel
         (metas de la siguiente estrella, tecla G), VictoryPanel (pantalla de 5 estrellas),
         StartMenu (pantalla de inicio, escena principal),
         PauseMenu, SlotPicker, SaveSlotTexts y MenuStyle (menús y ranuras de partida),
         SoundSettingsBox (volumen de música y efectos y silencio), OptionsBox (Opciones: sonido,
         pantalla y cámara, en la pausa y en el inicio), RefreshThrottle (cuándo rehacer un panel),
         HelpTexts (ayudas al pasar el ratón), ShortcutTexts y ShortcutsPanel (ventana de atajos, F1),
         UndoTexts (avisos de deshacer y rehacer)
data/    room_types.json (tipos de habitación, requisitos, muebles exigidos, niveles de confort,
         precios de estancia, mantenimiento y capacidad de almacén),
         furniture_types.json (muebles: tamaño, precio, confort, puntos de uso, estrellas que piden),
         star_levels.json (estrellas: nombre, premio y metas),
         economy.json (reglas de economía), terrain_types.json (terrenos exteriores),
         staff_types.json (puestos, sueldos, horario por defecto, máximos de horas y nombres),
         elevator_types.json (modelos de ascensor: capacidad, velocidad, precio, desbloqueo),
         guest_rules.json (ganas de ir al baño, puntos de la nota, reputación y queja)
assets/  music/ (las dos pistas de música, CC0, con su procedencia en assets/music/CREDITS.md); el arte
         y los efectos de sonido se generan por código (ver «Estilo visual» y «Sonido»)
tests/   suites headless de sim/ y view/ más herramientas de verificación con ventana;
         tests/tools/: partidas simuladas sin ventana para equilibrar cifras (ver «Partidas simuladas»)
```

## Cómo ejecutar

El ejecutable de Godot está en una carpeta llamada `Godot_v4.7.2-stable_win64.exe`; para la
terminal se usa el `_console.exe` que contiene:

```bash
GODOT="C:/Proyectos/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"

# Jugar (abre ventana)
"$GODOT" --path .

# Comprobar errores de parseo
"$GODOT" --headless --path . --quit

# Pruebas headless (sin ventana). Si se añaden clases con class_name, primero
# hay que regenerar la caché de clases globales:
"$GODOT" --headless --path . --import
timeout 600 "$GODOT" --headless --path . --script res://tests/run_tests.gd
```

Usar siempre `timeout`: si un script tiene un error de parseo, Godot no termina solo. La suite
completa tarda unos 3 min, de ahí `timeout 600`.
Código de salida 1 si algún test falla. Para añadir una suite: crear `tests/test_xxx.gd`
(`extends TestCase`, métodos `test_*`) y registrarla en `SUITES` de `tests/run_tests.gd`. Para
correr solo algunas suites, sus nombres de archivo tras `--`
(`... run_tests.gd -- test_guest_needs.gd test_reputation.gd`). **Trampa**: una suite que no compila
no cuenta como fallo (sale con 0 y un `SCRIPT ERROR` en la salida, y con un error de parseo Godot no
termina hasta el `timeout`): mirar siempre si hay `SCRIPT ERROR`.

### Partidas simuladas (equilibrio de cifras)

`tests/tools/sim_playthrough.gd` juega partidas enteras sin ventana desde
`GameState.new_hotel_game()` (las reglas reales de `data/`) y escribe un informe. Sirve para ver si
la economía y las estrellas están equilibradas antes y después de tocar `data/*.json`.

```bash
timeout 1800 "$GODOT" --headless --path . --script res://tests/tools/sim_playthrough.gd -- \
    --days 30 --seeds 1,2,3 --strategy all --out docs/balance/actual
```

- Opciones: `--days` (30), `--seeds` (1; cada semilla es otra partida, reproducible: misma semilla y
  estrategia → mismo `days.csv`), `--strategy` (`basica`, `24h`, `confort` o `all`), `--step` (0,5
  min de juego por tick; con 0,1 tarda el doble y da cifras parecidas), `--out` (carpeta relativa al
  proyecto o absoluta) y `--title`. Una partida de 30 días tarda de 30 s a 4 min (más cuanto más
  grande es el hotel); se pueden lanzar varias en paralelo con la misma `--out` (una por estrategia
  o semilla): el `README.md` junta todas las de la carpeta.
- Salida: por partida, `<estrategia>-s<semilla>/report.md` (resumen, dinero por categoría, estrellas
  con su día, rachas en negativo, motivos de las notas, cuellos de botella, lo que falta para la
  siguiente estrella, tabla por día y lo que hizo el jugador), `days.csv` (una fila por día) y
  `summary.json`; y un `README.md` comparativo de toda la carpeta. Los informes del ajuste de cifras
  están en `docs/balance/` (`antes/`, `despues/` y su `README.md` con las conclusiones).
- El jugador (`tests/tools/playthrough_strategy.gd`) solo usa los comandos del jugador
  (`BuildCommands`, `RoomRegistry.set_room_type`, `StaffRegistry.hire / set_hours`) y decide una vez
  por hora de juego; construye por «proyectos» (recepción, cada dormitorio, cada baño) que empieza si
  el saldo cubre su coste más una reserva (300 € más un día de mantenimiento y sueldos; la apertura,
  recepción + baño + 3 dormitorios, sin reserva) y que reintenta a la hora siguiente si un paso falla.
  `basica`: no toca los horarios (1 recepcionista y limpiadoras de 08 a 16 de lunes a viernes);
  `24h`: con 3 dormitorios cubre mostrador y limpieza las 24 h con turnos de 8 h (un equipo de
  limpieza por cada 6 dormitorios); `confort`: como `24h` con dormitorios de 6x3 y los muebles de
  confort en cuanto se desbloquean. Todas hacen hasta 14 dormitorios y un baño por cada 5.
- Los planos (`tests/tools/playthrough_layout.gd`): recepción de 6x5 junto a la acera, pasillo de 2
  hacia el norte y ranuras de 3 filas a cada lado; los giros de los muebles se buscan para que la
  huella y los puntos de uso queden donde dice el plano. `tests/test_playthrough_layout.gd` comprueba
  (sin dinero ni reloj) que las estrategias dejan todo operativo.
- `tests/tools/playthrough_report.gd` mide (una muestra por hora y totales por día) y escribe.
- Para probar cifras sin tocar `data/`: copiar el proyecto a otra carpeta, cambiar allí los JSON e
  importar (`--import`) antes de lanzar las partidas con `--path` a esa copia.

### Verificación con ventana (necesita GPU, no es headless)

- `tests/interaction_check.gd`: inyecta ratón y teclado en la escena real y comprueba hover,
  cámara, construcción (un baño de 2x2 con 8 clics), formas con Mayús, herramienta Habitación,
  puertas, detección de habitaciones, asignación de tipos con clics reales sobre la barra, panel
  de información, herramienta Agente (crear, seleccionar, enviar, bloqueo, Supr), la ordenación
  de los agentes con las paredes (comprobada por el color real de los píxeles, en los dos ejes), los
  muebles (la fila «Muebles» con clics reales y cómo se cierra, la vista previa con el coste o el
  motivo, `R`, colocar y quitar una cama con su coste, «Ocupado», el color de la cama por píxeles y
  el dormitorio que sin cama no es operativo), las necesidades y valoraciones (el botón de
  reputación inicial, la tecla `O` real abre y cierra el panel de opiniones, un dormitorio con baño
  propio y su panel, un huésped que se levanta de la cama y llega al inodoro (la vista deja de
  dibujarlo tumbado), los paneles del huésped y del baño, y su nota en el botón y en el panel), el
  ciclo completo de un huésped (tipos Recepción y
  Dormitorio, mostrador y camas, llegada por la acera y entrada por una puerta, check-in,
  alojamiento tumbado en la cama comprobado por la vista y por píxeles, paneles, salida; con un baño
  público para que no se vaya antes de tiempo), el exterior (color de cada terreno, construir
  solo sobre el césped), las estrellas (al empezar el panel de metas está abierto y la tecla `G` real
  lo cierra y lo abre; luego se fijan 5 estrellas para que las demás comprobaciones coloquen
  cualquier mueble (`debug_set_stars` + `BuildToolbar.refresh_locks`); con 1 el sofá sale
  desactivado, la vista previa dice «Se desbloquea con ★★★★» y un clic real no lo coloca; ganar la
  2.ª da el premio, el aviso y la mesilla; la 5.ª abre la pantalla de final, que para el reloj, y
  «Seguir jugando» con clic real la cierra), el modo corte de paredes (tecla C, botones, y la
  visibilidad de un agente por píxeles en los cuatro modos), el dinero (saldo, vista previa con
  coste, fondos insuficientes, demoler), el inventario (V, I, almacén y su capacidad, guardar,
  reutilizar gratis, vender, derribar el almacén), guardar y cargar (F5, F9, Mayús+F9, archivo roto,
  autoguardado; usa `user://test_saves` vía `main.save_directory`), el personal (contratar desde el
  panel con `P`, editar el horario con clics reales, el aviso al rechazarlo, el recepcionista que
  desbloquea el check-in detrás del mostrador y el uniforme por color de píxeles), la limpieza
  (dormitorio sucio, la limpiadora y el aviso de cobertura), el operario (un montón que llega al
  almacén, «Vender montones» y las cajas), el sonido (un solo `HotelAudio` también tras cargar, la
  música sonando, un derribo de 6x6 que suena una vez como `remove_big`, el clic de un botón real y
  el error sin fondos, mirando `EffectsPlayer.played`) y reloj. Las habitaciones con tipo se amueblan con
  `HotelFixture.furnish` (o con el mueble en un sitio fijo cuando importan las celdas). Admite
  hasta treinta y nueve rutas de PNG tras `--` (en el orden en que las guarda cada comprobación; ver
  las llamadas `_save_args`; la 30.ª es el huésped tumbado, la 31.ª el panel de opiniones, la 32.ª el
  panel de metas al empezar, la 33.ª la pantalla de final, la 34.ª la planta de debajo atenuada, la
  35.ª la escalera recién puesta, la 36.ª el ascensor de tres plantas, la 37.ª el huésped tumbado en
  la planta 1, la 38.ª la disposición del HUD y la 39.ª la interfaz al 120 %). Tras el sonido:
  deshacer (`_check_undo`: un trazo de 3 suelos con el ratón, Ctrl+Z, Ctrl+Y, Ctrl+Mayús+Z y el
  botón, con su ayuda y el aviso), ayuda (`_check_help`: F1, el botón Ayuda, Esc, Inventario y los
  paneles del centro excluyentes), la disposición (`_check_layout`: la regla de no solaparse con cada
  fila abierta, un saldo de −99.999.999 € y cada panel abierto de uno en uno) y la escala
  (`_check_ui_scale`: al 120 % la cámara compensa, nada se solapa y un clic real cae en su celda). Los
  eventos inyectados van en píxeles de la ventana (`_to_window`): con la escala distinta de 100 % no
  coinciden con los de la vista. Usa unos ajustes de pantalla de prueba
  (`DisplaySettings.set_current`), igual que `menu_check` y `ui_showcase`. Las plantas (`_check_floors`, después de `_check_stars`):
  `AvPág`/`RePág` y los botones del selector, suelo arriba con y sin apoyo, la planta de debajo
  atenuada por píxeles, el sótano bajo el césped y no bajo la acera, una escalera y un ascensor de 3
  plantas con clics (vista previa con coste) y un huésped con dormitorio en la planta 1 que sube en
  ascensor (el panel lo dice, no se dibuja dentro de la cabina y se le ve tumbado arriba). La escena real tiene economía activa, así que
  la comprobación del dinero fija un saldo de prueba y deja fondos de sobra al terminar para las
  demás.
  Las comprobaciones de ordenación con las paredes fijan el modo Arriba (con paredes bajas no
  tapan al agente).
- `tests/hotel_fixture.gd` (`HotelFixture.build(n_dormitorios, semilla, llegadas_automaticas, reglas_de_economia, reglas_de_personal, reglas_de_huéspedes, estrellas)`;
  `HotelFixture.staffed_rules()` da las reglas reales de personal, con personal exigido):
  hotel de prueba (vestíbulo de suelo, un punto de llegada, recepción y N dormitorios con puerta,
  amueblados: el mostrador en (10,3) y una cama girada 2 en la columna del este de cada dormitorio;
  sin terreno exterior) para los tests de huéspedes. `HotelFixture.furnish(state, habitación)`
  coloca los muebles que exige el tipo de una habitación construida a mano (prueba las celdas por y
  y x y los giros 0..3, y se queda con el primer reparto en el que todos los muebles son
  utilizables; devuelve false si no caben o la habitación no tiene tipo; al probar sube
  `next_furniture_id` y `revision`). `add_private_bath(state, i)` construye y amuebla el baño privado
  del dormitorio i (debajo, puerta al punto de uso de la cama) y `add_public_bath(state, rect)` uno
  público (puerta al oeste; por defecto en (14,2), a unos 10 min de camino del dormitorio 0: justo
  «lejos»). Las llegadas automáticas vienen desactivadas;
  cada test llama a `guests.arrive`. **Trampa**: los tests (e `interaction_check`) que ponen el reloj a
  mano deben llamar después a `state.staff.sync_clock()`; si no, se devenga y se paga cada hora saltada. `tests/test_street_arrivals.gd` prueba las llegadas desde la
  acera sobre `GameState.new_hotel_game()` (con `GuestRules.disabled()`: su hotel no tiene baños).
- `tests/capture_view.gd`: captura una escena de demostración con varias habitaciones y agentes
  paseando.
- `tests/ui_showcase.gd`: captura la interfaz de la partida real a 1280x720 en una carpeta (inicio,
  filas de Muebles, Ascensores y Tipos, saldo grande y negativo, personal y horario, inventario,
  finanzas, opiniones, panel de habitación, atajos, pausa y Opciones). Sirve para comparar la
  interfaz antes y después de un cambio.
- `tests/art_showcase.gd`: monta un hotel completo (recepción, dormitorios amueblados, baño, almacén,
  personal, huéspedes alojados y llegando, montones y una galería con cada mueble en sus 4 giros),
  simula un rato y guarda 8 capturas en una carpeta (vista general en Corte y en Arriba, primeros
  planos de dormitorios, recepción, baño y almacén, galería, paredes en Arriba y en Bajas). Sirve
  para comparar el arte antes y después de un cambio.

```bash
"$GODOT" --path . --script res://tests/interaction_check.gd -- captura0.png captura1.png
"$GODOT" --path . --script res://tests/capture_view.gd -- demo.png
"$GODOT" --path . --script res://tests/art_showcase.gd -- carpeta_de_capturas
"$GODOT" --path . --script res://tests/ui_showcase.gd -- carpeta_de_capturas
```

Mientras corre `interaction_check.gd` conviene no mover el ratón sobre su ventana ni pulsar teclas
(la ventana toma el foco al abrirse y WASD o las flechas mueven la cámara de verdad): los eventos
reales se mezclan con los inyectados y pueden dar fallos falsos (si pasa, repetir).

Nota: el ratón inyectado no mueve el cursor real del sistema, por eso `CellCursor` guarda la
última posición recibida por `_input` en vez de consultar el ratón del viewport.

## Estilo visual

- Todo el arte se genera por código (no hay imágenes en `assets/`). Los colores y las recetas viven
  en **`ArtStyle`** (`view/art_style.gd`); los dibujos (`TilesetFactory`, `GroundPainter`,
  `WallPainter`, `FurnitureLayer`, `AgentView`, `PilesLayer`) piden todo a `ArtStyle.current()` y
  no tienen colores propios. Hoy hay un estilo, **«clásico cálido»** (`ArtStyle.classic_warm()`:
  tarima, moqueta, baldosa, parqué, paredes crema con zócalo de madera). Para añadir otro (moderno,
  lujo...): una función que construya otro `ArtStyle` (y, si cambian los muebles, otro constructor
  de recetas como `ClassicWarmFurniture.recipe_for`) y `ArtStyle.set_current`. Elegirlo desde el
  juego o guardarlo en la partida tocaría `sim/` y el guardado: aún no se hace. Cambiar de estilo
  exige rehacer la vista (`main.gd: _build()`), como al cargar.
- **Suelos según el tipo de habitación**: `ArtStyle.floor_finishes` (`FloorFinish`: id, patrón
  `PLANKS/CARPET/TILES/PARQUET/CONCRETE` y dos colores; el 0 es el de por defecto) y
  `room_floors` (id de tipo → id de acabado: dormitorio moqueta, baño baldosa, recepción parqué,
  almacén hormigón). `LevelView.setup(grid, nivel, rooms)` escucha las señales de `RoomRegistry`
  y pinta cada celda con el acabado del tipo de su habitación (`floor_index_for`; sin habitación,
  sin tipo o con un tipo que el estilo no conoce, el 0). **No pregunta al registro al pintar**
  (lo obligaría a recalcular en mitad de una construcción): guarda por señales qué habitación tiene
  cada celda. Sin `rooms` (tests antiguos) todo va con el acabado por defecto.
  `LevelView.get_floor_coords(celda)` dice qué se muestra. Con suelo con textura, `RoomOverlay`
  tiñe muy poco una habitación con tipo que funciona (`OPERATIONAL_TINT_ALPHA` = 0,06); el naranja
  de «no cumple» y el resalte al pasar el ratón siguen igual.
- **Rombos de suelo y terreno** (`GroundPainter`): patrones en coordenadas de la celda (0..1 en cada
  eje) con periodos que dividen la celda, para que casen entre vecinas; juntas suaves en las
  aristas norte y oeste. El terreno deja su centro con el color exacto del terreno (lo miran las
  comprobaciones); la acera lleva bordillo en su lado sur (el de la calle) y la calle, una línea
  discontinua en su arista norte. Pintar un rombo píxel a píxel cuesta unos 3 ms, así que las
  imágenes se guardan (por acabado y por estilo + terreno), igual que el atlas de paredes.
- **Muebles por recetas** (`FurnitureRecipe`): cajas en coordenadas del mueble sin girar (x, y en
  celdas del marco ancho x alto; z en píxeles) más un dibujo de detalles opcional (`decorate`: las
  hojas de la planta). Se giran con la regla de la huella (cuarto de vuelta: (u, v) → (alto − v, u))
  y se parten por celdas; cada trozo sabe qué lados son cortes (sin contorno) y los de una celda se
  ordenan de atrás adelante (`IsoBox` dibuja cada caja). `ClassicWarmFurniture.recipe_for` tiene
  la receta de los 9 muebles del catálogo con su frente donde se usan (la cama por +x con la
  almohada y el cabecero en la celda origen sin girar; el mostrador con faldón del lado del
  cliente; inodoro y lavabo por +y); el color principal es el del catálogo. Un tipo sin receta (o
  con un tamaño distinto del previsto) se dibuja como una caja de su tamaño, altura y color
  (`FurnitureRecipe.default_for`): un mueble nuevo en el JSON se ve sin tocar código.
  `ArtStyle.furniture_recipe(tipo)` las guarda.

## Sonido

- Todo en `view/audio/`; **nada de audio en `sim/`** (sigue siendo headless): el audio solo escucha
  señales. Los efectos se **generan por código** y la música son **dos pistas CC0** descargadas
  (`assets/music/`, procedencia, licencia y huella en `assets/music/CREDITS.md`).
- **Efectos** (`SoundSynth`, `SoundStyle`): `SoundSynth` (funciones puras) mezcla una receta (voces
  seno/triángulo/cuadrada suave/ruido con barrido de frecuencia, ataque lineal y caída exponencial;
  22 050 Hz, mono, 16 bits; pico normalizado a 0,9; el ruido con semilla) y la convierte en
  `AudioStreamWAV`. `SoundStyle` (como `ArtStyle`) tiene, por id, la receta, el volumen, la pausa
  mínima entre repeticiones (0,06 s; 0,1 s lo que se repite al arrastrar: construir, quitar y `coins`, como mucho 10 por segundo; `error` 0,4) y la prioridad (0..10), y guarda los sonidos
  generados. Ids: `place_floor/wall/door/furniture`, `remove`, `remove_big`, `error`, `cash`,
  `coins`, `guest_arrived`, `desk_bell`, `guest_left`, `good_review`, `bad_review`, `hired`,
  `speed`, `pause`, `click`, `star_earned`, `goal_completed`. Los efectos duran ≤ 0,6 s salvo
  `remove_big` y `goal_completed`. Para añadir uno: una constante y una entrada en `classic()`.
- **Límite** (`SoundLimiter`, lógica pura): un mismo efecto suena **una vez por fotograma** aunque se
  pida cien veces (`remove` pedido 12 veces o más en un fotograma suena como `remove_big`), respeta su
  pausa mínima (lo que llega antes se pierde, no se retrasa: arrastrar suelo suena con ritmo), varía
  el tono ±4 % y deja pasar como mucho 8 a la vez, por prioridad; `pick_voice` quita la voz de menos
  prioridad si están todas ocupadas.
- **Qué suena** (`GameAudio`, un nodo por partida que crea `main.gd` en `_build()`): suelo puesto o
  quitado (mira el mapa tras `cell_changed`), pared/puerta/arista vacía (`edge_changed`), mueble
  puesto o quitado (`furniture_changed`), `funds_insufficient`, `hire_failed` y `schedule_rejected`
  (`error`), anticipo y liquidación (`cash`), venta de piezas (`coins`; sueldos, mantenimiento y
  devoluciones no suenan), llegada, timbre al empezar el check-in en el mostrador (`desk_bell`, por
  `guest_state_changed` a CHECKING_IN; no por `guest_checked_in`, que también salta al reasignar
  dormitorio) y salida de huéspedes, nota ≥ 9
  (`good_review`) o ≤ 4 (`bad_review`), contratar (`hired`) y la velocidad (`speed`, más agudo cuanto
  más rápido; `pause`). Pide los efectos a un `Callable` sumidero `(id, pitch)`: en el juego
  `HotelAudio.play_effect`, en los tests uno que los anota. Conecta con métodos, así que al cargar
  (F9) el `GameAudio` viejo se libera y no quedan sonidos dobles. **Para enganchar señales nuevas**:
  `game_audio.play_event(id)`. Ya conectadas: `StarProgress.star_earned` (`star_earned`) y
  `goal_completed` (`goal_completed`). Los cambios del mapa solo suenan en la planta que se ve
  (`GameAudio.set_level`, que llama `main.gd` al cambiar de planta).
- **Reproducción** (`HotelAudio`): un nodo que vive mientras dura el programa, colgado de la raíz
  del árbol (no de una escena) con `HotelAudio.ensure(get_tree())` (lo llaman el menú de inicio y
  `main.gd`; una sola instancia en `static var`; se añade diferido). Así la música no se corta al
  pasar del menú a la partida y no hace falta autoload ni tocar `project.godot`. `process_mode =
  ALWAYS`: suena con el menú de pausa abierto. Dentro: `EffectsPlayer` (8 `AudioStreamPlayer` en el
  canal `Effects`; genera un sonido por fotograma hasta tenerlos todos (`SoundStyle.warm_up_next`: de golpe paraban el menú ~0,4 s), y el que se pide antes se genera al pedirlo; `played` guarda lo último que sonó con su
  fotograma, para las comprobaciones), `MusicPlayer` (las pistas en orden, alternas, con 3 s de
  silencio entre una y otra; se importan **sin bucle** (`loop=false` en sus `.import`); baja 6 dB
  con el árbol en pausa) y los **clics**: escucha `SceneTree.node_added` y conecta `pressed` de cada
  `BaseButton` (sin tocar `ui/`).
- **Canales y ajustes** (`AudioBuses`, `AudioSettings`): los canales `Music` y `Effects` (hacia
  `Master`) se crean por código. `AudioSettings` lee y escribe `user://settings.cfg` (`ConfigFile`,
  sección `audio`: `music_volume` 0,4, `effects_volume` 0,7, `muted`; la sección `display` es de
  `DisplaySettings` y cada uno, al guardar, lee el archivo y solo cambia la suya), aparte de las partidas: lo que
  no vale (texto, NaN...) vuelve al valor por defecto y lo que se sale de 0..1 se recorta. Volumen y silencio van en
  `Music` y `Effects`, **nunca en `Master`** (las comprobaciones con ventana silencian `Master` sin
  tocar los ajustes); volumen 0 = canal silenciado. `SoundSettingsBox` (`ui/`) guarda en cada cambio.
- **Tests headless**: `run_tests` corre sin árbol ni fotogramas, así que no prueba los nodos de
  `HotelAudio` (lo hacen las comprobaciones con ventana) y una barra (`Range`) fuera del árbol no
  emite `value_changed` (el test la emite a mano). El controlador de audio vacío de `--headless` no
  da errores.
- **Exportación**: las pistas son recursos importados y el preset exporta `all_resources`, así que
  van dentro del `.pck` sin tocar el filtro.

## Detalles a tener en cuenta

- `IsoProjection` coincide con `TileMapLayer.map_to_local()` (la caja de la celda (0,0) empieza en
  el origen); `tests/test_iso_projection.gd` lo comprueba contra un `TileMapLayer` real.
- Las paredes y puertas de la vista viven en una sola `TileMapLayer` con `y_sort_enabled`; cada
  celda dibuja las aristas que posee (norte = X, oeste = Y) con un tile por combinación de estados.
  Una arista tiene 7 estados visuales (nada, o pared/puerta en cada altura de `WallStyle.Height`:
  FULL 48 px, LOW 14 px, FLAT 3 px), así que hay 7 x 7 - 1 = 48 tiles (`TilesetFactory.wall_coords`).
  Se necesita una sola capa y no una por eje porque solo así se ordena bien por Y con los agentes.
  Los tiles los dibuja `WallPainter` por columnas con `fill_rect` (`fill_convex`: un tramo
  vertical por columna; dibujarlos probando cada píxel contra un polígono sería unas cien veces más
  lento). **Volumen**: cada pared tiene un grosor (`WallPainter.THICKNESS` = 0,12 de celda) hacia
  dentro de la celda dueña, así que se ven su cara de delante (con base, zócalo de madera hasta
  12 px, moldura y color de pared), su remate y el canto del extremo que mira al jugador; si la
  otra arista del tile tiene algo, la cara empieza tras su grosor (esquina interior). La pared X se
  alarga un grosor más allá de su vértice derecho para cerrar la esquina de delante, por eso el
  tile mide 80 px de ancho (`WALL_MARGIN` = 8 a cada lado, el rombo sigue centrado y alineado).
  Las puertas llevan marco, umbral en el suelo del hueco, dintel en FULL y una hoja abierta junto a
  la jamba del principio; en FLAT, el umbral de madera marca el hueco. El canto de una pared mira
  hacia donde miran las caras de la otra arista (en una esquina de delante queda en su mismo plano),
  así que lleva sus bandas. Colores planos por banda (`ArtStyle.wall_colors_x/_y` lista los de la
  cara visible, para las comprobaciones por píxeles). Dibujar el atlas cuesta unos 20 ms: se guarda
  por estilo (`TilesetFactory._wall_images`), así que el TileSet tarda ~25 ms la primera vez y
  menos de 1 ms después.
- **Modo corte de paredes** (solo vista; no está en `sim/` ni se guarda): `WallViewMode` (Arriba,
  Corte, Bajas, Ocultas; por defecto Corte), `WallVisibility.height_for` (lógica pura) y
  `LevelView.set_wall_mode`. En Corte, una pared se baja si la celda de **atrás** (norte para una
  arista X, oeste para una Y) tiene suelo, porque le tapa algo; si no, es una pared del fondo y se
  deja entera. Así, en un edificio sobre terreno sin suelo, las paredes norte y oeste quedan altas y
  las sur y este bajas; pero si hay suelo alrededor (un vestíbulo, un pasillo) todas las que dan a
  él bajan. Solo se mira la celda inmediatamente detrás. Al cambiar el suelo de una celda solo se
  redibujan las dos celdas cuyas paredes dependen de ella (`WallVisibility.dependent_wall_cells`);
  los tests comprueban que la actualización incremental coincide con un redibujado completo. Las
  vistas previas de construcción y las etiquetas usan siempre la altura completa.
- El terreno se dibuja en su propia `TileMapLayer` (la más baja de `LevelView`, bajo la rejilla y el
  suelo): `TilesetFactory.build(catalogo)` añade una fuente `TERRAIN_SOURCE_ID` con un rombo por
  terreno (`GroundPainter.paint_terrain`) en `terrain_coords(indice)` = (índice - 1, 0). La fuente de
  suelo tiene un rombo por acabado del estilo en `floor_coords(indice)` = (índice, 0).
  `EntranceLayer` marca los puntos de llegada.
- El tinte de habitaciones (`RoomOverlay`) se inserta entre el suelo y las paredes
  (`LevelView.add_ground_overlay`) para no teñir las paredes; su etiqueta flota por encima.
- Los comandos de forma (`fill_rect_floor`, `outline_rect_walls`, `build_room`, ...) solo añaden
  lo que falta, respetan las puertas existentes y devuelven cuántas celdas o aristas cambiaron.
  `demolish_room` sí quita puertas.
- Los botones de la barra comparten un `ButtonGroup` con `allow_unpress`. Al pasar de un botón a
  otro, Godot avisa primero de que el anterior se soltó cuando el nuevo ya está pulsado:
  `BuildToolbar` no deselecciona la herramienta en ese caso (`_another_button_is_pressed`), o la
  sincronización de botones desmarcaría el recién pulsado.
- **Agentes y paredes**: los `AgentView` cuelgan de `LevelView.get_entities_root()`, un nodo con
  `y_sort_enabled` que también contiene la capa de paredes. La posición del nodo es el punto de
  los pies. Los tiles de pared llevan `y_sort_origin = -8` (el punto medio de sus aristas está 8 px
  sobre el centro de la celda), que ordena bien al agente dentro de la celda y al otro lado de la
  pared. Con las paredes completas (modo Arriba) los agentes dentro de una habitación quedan
  tapados por sus paredes frontales; el modo Corte lo resuelve.
- **Muebles en la vista** (`FurnitureLayer`): un `Node2D` por **celda de la huella** de cada mueble,
  también colgado de `get_entities_root()` para ordenarse por Y con paredes y agentes; cada nodo
  dibuja los trozos de la receta del mueble que caen en su celda (ver «Estilo visual»). El nodo está
  `SORT_OFFSET` = 1 px por detrás del centro de la celda, así que un agente sobre la misma celda se
  dibuja delante (el huésped tumbado sobre la cama). Se rehace entero con `furniture_changed`. Los
  muebles se dibujan siempre enteros: el modo corte solo afecta a las paredes.
  `FurnitureLayer.top_point(celda, tipo)` da el punto de la cara de arriba (para comprobar por
  píxeles; en la cama, en su celda de los pies se ve la colcha, del color de la cama).
  `AgentView.is_lying()` es true para un huésped STAYING sobre una celda no pisable (su cama) y
  entonces se dibuja tumbado a lo largo de la cama, con la cabeza en la almohada: su nodo (y su
  punto de ordenación) pasa al centro de la celda de la almohada (la origen sin girar), esté el
  agente en esa celda o en la de los pies, así que lo que hay delante de esa celda (paredes,
  muebles) lo tapa y, si la celda de los pies queda delante, su colcha le cubre las piernas
  (`AgentView.lying_body_point()` da el punto del cuerpo que miran las comprobaciones). No
  ordenarlo más adelante: pasaría por encima de la pared de delante. Las personas (`AgentView`) tienen piernas, torso con
  un lado en sombra, brazos y cabeza con pelo (piel y pelo por id, de las listas del estilo); el
  centro del torso (`BODY_CENTER_OFFSET`, pies − 9,5 px) es siempre del color de la ropa (o del
  chaleco del recepcionista): lo miran las comprobaciones, igual que `BUCKET_POINT` y
  `lying_body_point()`. `FurniturePreview` dibuja la huella y los puntos de uso (y el del empleado) en
  verde o rojo con el coste o el motivo.
- Los paneles de información (`RoomInfoPanel`, `AgentInfoPanel`) ignoran el ratón para no tapar la
  construcción.
- En los tests, una función conectada a una señal de `GameState` no debe capturar el propio
  `state` (crea un ciclo de referencias y Godot avisa de fugas al cerrar): capturar solo lo
  necesario (por ejemplo `state.clock`).
- Un huésped alojado queda dentro de su dormitorio; en el modo Corte (por defecto) se ve, y en
  Arriba lo tapan las paredes frontales.
- En el modo arista, el punto del ratón se interpreta sobre el plano del suelo, no sobre la
  altura de la pared.
- **Vista por plantas** (`LevelStack`, en `main.gd`): una `LevelView` por nivel con su tinte de
  habitaciones, muebles, montones y huecos de ascensor (`ElevatorLayer`); se ve la planta actual y,
  gris y semitransparente (`ArtStyle.lower_level_modulate`) y con las paredes en Bajas, la de debajo;
  las demás se ocultan. **Todas se dibujan en la misma posición de pantalla** (bajo cada celda se ve
  la misma celda de la planta de debajo: así se ve dónde hay apoyo) y cambiar de planta no mueve la
  cámara. El modo de paredes elegido es el de la planta actual. `AgentsLayer.setup_levels` cuelga
  cada `AgentView` del nodo de entidades de la planta de su agente y lo cambia al cambiar de planta;
  dentro de la cabina no se dibuja y en la escalera sube `climb × IsoProjection.LEVEL_HEIGHT` (64 px).
  `FurnitureLayer` dibuja en cada planta el hueco con barandilla de las escaleras que suben a ella. En
  el sótano, lo que se puede excavar se ve como tierra (`TilesetFactory.DIRT_SOURCE_ID`,
  `LevelView.is_dirt`). `main.gd` mantiene `level_view`, `room_overlay`, `piles_layer` y
  `furniture_layer` apuntando a la planta actual.
- **Rendimiento** (hoy va bien en 32x32). Ya resuelto: `PiecePiles.total_items_on` lleva la cuenta
  por nivel y `StaffRegistry` no calcula rutas si no hay ninguna tarea libre de la clase del
  empleado (`JobBoard.has_free`); el estado de las habitaciones y las celdas de mostrador y cama
  van con caché (ver «Requisitos y confort»); los paneles (`HotelStatusLabel`, `AgentInfoPanel`,
  `StaffPanel`, `MoneyButton`, `ClockLabel`) se rehacen con `RefreshThrottle`: en el fotograma
  siguiente a una señal de lo que muestran y, sin señales, cada 0,25 s (`refresh_now()` para las
  comprobaciones que leen el texto al instante). Pendiente, para mapas grandes o muchos empleados:
  `PilesLayer` se rehace entero con cada `piles_changed` (un derribo grande son
  N señales y N repasos: convendría agruparlas una vez por fotograma, cuidando que las
  comprobaciones lo leen al instante), y lo mismo `FurnitureLayer` con `furniture_changed`; cada empleado libre hace un Dijkstra de todo el mapa en cada
  reparto de tareas, y el reparto se repite con cualquier cambio de estado o del tablón;
  `JobBoard.get_jobs` recorre y ordena todas las tareas en cada `pick` (un índice por clase);
  `GuestRegistry.get_line_length` e `is_checking_in_at` recorren todos los huéspedes; cada huésped
  que busca baño hace un Dijkstra (solo al empezar a tener ganas y, esperando, cuando algo cambia), y
  `BathroomFinder.usable_baths_for` recorre todas las habitaciones del hotel (sin caché). Con varias
  plantas, `route_costs` de 3 plantas llenas de 32x32 tarda ~60 ms (`tests/test_floor_performance.gd`
  vigila que no se dispare).
- Con `class_name` no se pueden calificar los enums con el nombre corto dentro de la propia clase
  en firmas de funciones (`Edge.Side`, no `Side`).

## Controles

- Cámara: `WASD` / flechas, botón central + arrastrar, rueda para zoom.
- Construcción: elegir herramienta en la barra (Suelo / Pared / Puerta / Habitación); clic
  izquierdo coloca, clic derecho quita. Suelo y Pared pintan arrastrando; con `Mayús` pulsado al
  empezar, el arrastre define un rectángulo (suelo relleno o perímetro de paredes). Habitación
  siempre usa rectángulo y crea suelo y paredes (clic derecho la derriba). `Esc` cancela el
  arrastre en curso y, si no hay, deselecciona la herramienta.
- Deshacer: `Ctrl+Z` deshace la última construcción (un trazo de pincel entero es un paso) y
  `Ctrl+Y` o `Ctrl+Mayús+Z` la rehace; también los botones **Deshacer** y **Rehacer** de la barra (a
  la derecha de la línea de ayuda), cuya ayuda dice qué harían y con cuánto dinero («Deshacer
  [Ctrl+Z]: 3 suelos (+30 €)»). Lo puesto vuelve a su origen (lo comprado se devuelve a su valor, lo
  que salió del inventario vuelve a él) y lo quitado se reconstruye pagando; un derribo deshecho
  vuelve con su tipo. Sale un aviso con lo hecho o por qué no se pudo. No funciona a mitad de un
  arrastre y el historial no se guarda en la partida.
- Ayuda: al pasar el ratón, cada botón explica qué hace y su atajo entre corchetes (los tipos, sus
  requisitos; los muebles, tamaño, precio y confort). `F1`, `?` o el botón **Ayuda [F1]** abren la
  ventana de atajos de teclado; `F1` o `Esc` la cierran.
- Tipos de habitación: el botón **Tipos** abre una fila con un botón por tipo (Dormitorio, Baño...,
  generados desde `data/room_types.json`; al abrirla no hay ninguno elegido); elegir uno activa la
  herramienta Tipo; clic izquierdo dentro de una habitación le asigna el tipo, clic derecho se lo
  quita. Pulsar otra vez el tipo elegido lo suelta y deja la fila abierta; `Esc`, otra fila u otra
  herramienta la cierran. Al pasar el cursor sobre una habitación se resalta y
  el panel (abajo a la izquierda) muestra sus requisitos con OK / NO (también los muebles exigidos,
  «Cama: 0/1») y una línea de confort («Confort 5 · Cómoda (+6 €) · Lujosa con 9»).
- Muebles: el botón «Muebles» abre una segunda fila con un botón por mueble del catálogo
  («Cama (120 €)»); al abrirla no hay ninguno elegido. Elegir uno activa la herramienta: la vista previa pinta
  la huella (el origen bajo el cursor) y los puntos de uso en verde con el coste, o en rojo con el
  motivo («Hace falta suelo», «Ocupado», «Tapa el acceso de otro mueble»...); `R` gira 90°; clic
  izquierdo coloca y clic derecho quita el mueble bajo el cursor (de cualquier tipo; se vende o se
  guarda como las demás piezas). Pulsar otra vez el mueble elegido lo suelta y deja la fila abierta;
  «Muebles», `Esc` u otra herramienta cierran la fila.
- Agentes (herramienta de desarrollo, botón Agente): clic izquierdo sobre suelo libre crea un
  agente y lo selecciona; sobre un agente, lo selecciona. Clic derecho envía al seleccionado a esa
  celda (se dibuja su ruta), `Supr` lo elimina. Los agentes libres pasean solos. Al personal solo
  se le puede **seleccionar** (ver su estado y su próximo cambio de turno): clic derecho y `Supr`
  no le hacen nada.
- Arriba a la derecha, un bloque con las estrellas y el reloj; el saldo; los botones **Reputación**,
  **Personal [P]**, **Inventario [I]** y **Ayuda [F1]** (saltan de línea si no caben); y debajo el
  resumen del hotel. Abajo en el centro, una sola fila con Planta, Al quitar y Paredes; los paneles de
  habitación (izquierda) y de agente (derecha) quedan por encima de ella y los avisos salen justo
  encima. Los paneles del centro (finanzas, inventario, opiniones y atajos) se abren de uno en uno:
  abrir uno cierra los demás.
- Personal: el botón «Personal [P]» (en el bloque de la derecha) o la tecla `P` abren el panel: una fila por
  puesto con «Contratar (coste, sueldo/h)», la lista de empleados (estado, horas por semana,
  «Horario», «Despedir», que pide un segundo clic) y arriba los avisos de cobertura. Si no llega el
  dinero para contratar, bajo las filas dice cuánto falta y sugiere vender piezas del inventario o
  montones (o esperar a cobrar si no hay nada que vender). «Horario»
  abre el editor: cuadrícula Lun-Dom x 24 h, clic o arrastre marca o desmarca horas, muestra las
  horas por día y semana frente a los máximos y tiene «Copiar este día a todos»; si se rechaza un
  cambio sale un aviso. Cerrar el panel cierra el editor. El reloj muestra el día de la semana.
  Los empleados llevan uniforme del color de su puesto (recepcionista con chaleco, limpieza con
  cubo al limpiar, operario con casco y una caja al llevar piezas). Las piezas guardadas esperan en
  montones (cajitas en el suelo). La etiqueta de estado avisa de «Ahora no hay recepcionista en turno»,
  suma «N sucio(s)» al resumen, avisa aparte de «Sin limpieza en turno» (hay sucios y nadie limpia) y de
  las piezas que esperan al operario, con el motivo si no puede llevarlas (falta un almacén
  operativo, el almacén está lleno o no hay operario en turno); el panel de un dormitorio dice
  si está limpio y el de una recepción quién la atiende.
- Exterior: el mapa trae una calle (borde sur), una acera y césped; solo se construye sobre el
  césped (la acera y la calle no admiten suelo ni paredes, salvo puertas y paredes en la línea
  entre césped y acera). Los huéspedes aparecen en los extremos de la acera.
- Hotel: para que lleguen huéspedes hacen falta una habitación de tipo **Recepción** operativa (con
  un **Mostrador**) a la que se llegue desde la acera **por una puerta al exterior** y dormitorios
  (tipo **Dormitorio**, cada uno con una **Cama**; un Baño necesita Inodoro y Lavabo), y un
  recepcionista en turno: con el mostrador vacío el hotel está cerrado y no llega nadie (el horario
  por defecto es de 08 a 16 de lunes a viernes; cubrir las 24 h pide unos cuatro recepcionistas).
  Arriba a la derecha, al pie del bloque del reloj y el saldo, un resumen indica qué
  falta o cuántos huéspedes, cuántos esperan y cuántos dormitorios hay libres. Con la herramienta
  Agente se puede seleccionar a un huésped y ver su estado y, si está parado o esperando, por qué
  (nadie en el mostrador, dormitorios ocupados o sucios, sin camino...); el panel de un dormitorio indica quién
  lo ocupa. Los huéspedes llevan sombrero (y maleta al llegar o irse) y, alojados, se ven tumbados
  en la cama.
- Baños y opiniones: los huéspedes alojados van al baño cada 2-3 h de estancia (se levantan de la
  cama, usan inodoro y lavabo y vuelven); un baño al que solo se entra desde un dormitorio es su
  **baño propio** (+10 € al precio y +1 a la nota). El panel de un dormitorio dice «Baño propio: sí
  (+10 €)» o «no»; el de un baño, si es privado, compartido o entre dormitorios y quién lo usa. El
  resumen avisa de «Sin baños: los huéspedes alojados necesitarán uno» (hay dormitorios y ningún baño
  operativo), «Faltan baños: N huéspedes sin poder ir» y «Baños ocupados: N esperando». Bajo el
  saldo, «Reputación 7,4 [O]» (rojo por debajo de 4, verde desde 7; si aún no hay notas su ayuda
  dice que es la inicial): al
  pulsarla o con la tecla `O` se abre el panel de opiniones (reputación, cómo afecta a las
  llegadas, lo que más pesa y las últimas notas con sus motivos). El panel de un huésped dice qué
  hace en el baño o por qué espera para ir, y su nota prevista (o la que dejó) con sus motivos.
- Estrellas: arriba a la derecha, a la izquierda del reloj, «★★☆☆☆ [G]»; al pulsarlo o con la
  tecla `G` se abre el panel de metas (a la izquierda, bajo la barra; en una partida nueva empieza
  abierto: es la guía de primeros pasos) con la siguiente estrella, cada meta con su marca (✓ cumplida, ○ pendiente) y su progreso,
  el premio y lo que desbloquea. Al cumplir una meta o ganar una estrella sale un aviso («¡Tu hotel ya
  tiene ★★★! Desbloqueado: Armario. Premio: +1.000 €»). En la fila de Muebles, lo bloqueado sale
  desactivado con las estrellas que pide («Sofá ★★★★»). Con 5 estrellas sale la pantalla de final
  (resumen de la partida, el reloj en pausa) y «Seguir jugando» la cierra.
- Paredes: «Paredes» en la fila de abajo (Arriba / Corte / Bajas / Ocultas) o la tecla `C`, que
  rota entre los cuatro modos. Corte es el modo por defecto.
- Plantas: «Planta» en la fila de abajo (Sótano, Baja, 1..4), o
  `RePág` / `AvPág` suben y bajan de planta; se construye en la que se ve. Arriba solo hay suelo donde hay suelo debajo; el sótano se
  excava bajo el césped (más caro). La **Escalera** está en la fila de Muebles (une la planta con la
  de encima). Las filas de Tipos, Muebles y Ascensores saltan de línea a los 700 px
  (`BuildToolbar.ROW_MAX_WIDTH`) para no quedar debajo del bloque de la derecha. «Ascensores» abre una fila con un
  botón por modelo («Ascensor básico (300 €/planta)»;
  los bloqueados, desactivados con «★N»): clic izquierdo construye esa planta del ascensor (amplía el
  del mismo modelo y giro de encima o debajo), clic derecho la quita, `R` gira la puerta. Al pasar el
  ratón por un hueco, el panel dice el modelo, las plantas que sirve, la ocupación y quién espera. Los
  huéspedes cogen el ascensor (la escalera, con maleta, les cuesta el triple); el personal, lo que
  le salga más a cuenta. El resumen avisa de «N esperando el ascensor» si llevan más de 5 min.
- Dinero: el saldo (arriba a la derecha, bajo el reloj; rojo en negativo) abre las finanzas (en
  dos columnas: saldo, hoy y últimos días; movimientos recientes), igual que `F`. Al arrastrar una
  forma, la vista previa muestra su coste o lo que devuelve (en rojo si no hay fondos, y entonces no
  se construye nada y sale un aviso). En la fila de abajo, "Al quitar": **Vender** (entra el dinero) o **Guardar** (la pieza va al inventario, o a un
  montón si hay personal exigido); tecla `V` los alterna. `I` o el botón Inventario abren el inventario: capacidad
  (con lo que ocupan los montones y lo que llevan los operarios), piezas nuevas y usadas con su
  valor y un botón para venderlas, más «Vender montones» si hay piezas esperando al operario. Para guardar piezas hace falta una habitación **Almacén** operativa (botón Almacén de
  la fila Tipos); la vista previa avisa de las piezas que no caben y se venden.
- Partida: el juego arranca en la pantalla de inicio (Continuar, Nueva partida, Cargar, Opciones,
  Salir).
  `F5` guarda en la ranura de la partida, `F9` la carga (sustituye la partida actual sin pedir
  confirmación) y `Mayús+F9` carga el autoguardado, que se escribe solo al empezar cada día de juego en otra ranura.
  Al cargar se rehace toda la vista (`main.gd`: `_build()`) y se conservan la cámara, el modo de
  paredes y la planta. Un archivo roto o inexistente avisa y no cambia nada. `Esc`, si no cancela nada de la
  construcción, abre el menú de pausa (ver «Pantalla de inicio, partidas y exportación»).
- Reloj: `Espacio` pausa, `1` / `2` / `3` velocidades.
- Opciones (botón **Opciones** del menú de pausa y del de inicio; «Volver» o `Esc` regresan):
  **Sonido** (barras de Música y Efectos 0-100 % y la casilla Silencio), **Pantalla** (casilla
  Pantalla completa y escala de la interfaz 80 / 90 / 100 / 110 / 120 %, que agranda o reduce el HUD
  sin cambiar el tamaño del mapa: la cámara compensa) y **Cámara** (velocidad con el teclado: Lenta,
  Normal, Rápida, Muy rápida). Se aplican y se guardan al momento en `user://settings.cfg` (secciones
  `audio` y `display`), aparte de las partidas; la pantalla de inicio aplica la pantalla completa y
  la escala al arrancar.

## Pantalla de inicio, partidas y exportación

- **Pantalla de inicio** (`ui/start_menu.tscn` + `StartMenu`, escena principal en `project.godot`):
  Continuar (la partida más reciente; desactivado si no hay ninguna), Nueva partida (elige ranura),
  Cargar partida, Opciones (`OptionsBox`, en el mismo panel) y Salir. La partida se carga y se **valida en el menú** (`SaveGame.load_slot`)
  antes de cambiar de escena; si falla, avisa y se queda en el menú. Entra en la partida con
  `change_scene_to_node` pasando a `view/main.gd` (`HotelGame`) `initial_state` (null = partida
  nueva), `current_slot` y `save_directory`.
- **Ranuras** (`sim/save_slots.gd`, `SaveSlots`): 5 del jugador más el autoguardado (`auto`,
  compartido por todas). La ranura 1 es `SaveGame.MANUAL_SLOT` (`manual.json`, la de antes, y la
  que usa F5 si se arranca `view/main.tscn` directamente); las demás `slot_2`..`slot_5`. El formato
  de archivo no cambia. `SaveSlots.describe/list_all` resumen cada archivo (día y hora de juego,
  saldo, fecha; vacía o dañada) y `most_recent` elige qué se continúa (con la misma fecha gana la
  ranura del jugador de número más bajo). Textos en `ui/save_slot_texts.gd`. `SlotPicker` es la
  lista de ranuras del menú de inicio y de la pausa: empezar o guardar sobre una ranura ocupada por
  otra partida pide confirmación en la propia lista.
- **En la partida**: F5 guarda en `current_slot` y F9 la vuelve a cargar (Mayús+F9, el
  autoguardado). Tras cargar el autoguardado desde el menú la partida no tiene ranura: F5 abre la
  pausa para elegir una.
- **Menú de pausa** (`ui/pause_menu.gd`, `PauseMenu`, lo crea `main.gd` en `_build()`): `Esc` en
  cascada: primero cancela el arrastre, luego deselecciona la herramienta (`BuildController` marca
  el evento como usado y expone `has_cancelable_action()`), y solo si no hay nada de eso abre la
  pausa. Pausa el árbol (`get_tree().paused`; el reloj se para) y el menú sigue vivo con
  `process_mode = ALWAYS`. Volver al juego, Guardar (elige ranura), Opciones y Menú principal (lo no
  guardado se pierde). Dentro, `Esc` vuelve atrás. Con la ventana de atajos abierta, `Esc` la cierra
  antes de abrir la pausa.
- Verificación con ventana propia: `tests/menu_check.gd` (Nueva partida, Esc en cascada, guardar
  desde la pausa, Continuar (con las reglas reales de personal y de huéspedes), Cargar, confirmar al
  sustituir, archivo roto, las Opciones en el inicio y en la pausa (el volumen dentro, la escala de la
  interfaz con clics reales, la velocidad de la cámara, Volver y Esc) y la música sonando en ambos;
  usa `user://test_menu_saves` y `user://test_menu_settings`). Admite cuatro capturas tras `--`. Las dos comprobaciones con ventana
  silencian el canal `Master` al empezar (no escriben ajustes), igual que `art_showcase.gd` y
  `capture_view.gd`.
- **Exportar a Windows**: `export_presets.cfg` tiene el preset «Windows Desktop» (incluye
  `data/*.json`, excluye `tests/*`, pck incrustado en el .exe, salida en `build/windows/`, carpeta
  ignorada por git). La música (`assets/music/`) entra sola por ser un recurso importado.

  **Lo único que hay que instalar (una vez por equipo)** son las *export templates* de Godot
  **4.7.2 estándar** (no las de .NET): son los ejecutables base sobre los que Godot pega el juego.
  No van en el proyecto ni en git. Dos formas:

  1. Desde el editor: abrir `Godot_v4.7.2-stable_win64.exe` (el de la carpeta de Godot, no el
     `_console`), abrir este proyecto y en el menú *Editor → Manage Export Templates…*
     (*Administrar plantillas de exportación…*) pulsar *Download and Install*.
  2. A mano: en la web de Godot, descargar el archivo `Godot_v4.7.2-stable_export_templates.tpz`
     (enlace «Export templates» de la versión 4.7.2 estándar) y, en ese mismo diálogo del editor,
     pulsar *Install from File* y elegir el `.tpz`.

  Quedan en `%APPDATA%\Godot\export_templates\4.7.2.stable\`; para Windows hacen falta
  `windows_release_x86_64.exe` y `windows_debug_x86_64.exe`. Si la carpeta no existe o la versión
  no coincide exactamente, `--export-release` falla con «No export template found». Después:

  ```bash
  "$GODOT" --headless --path . --export-release "Windows Desktop" build/windows/HotelTycoon.exe
  ```

  Sin plantillas se puede comprobar el contenido con `--export-pack "Windows Desktop"
  build/windows/HotelTycoon.pck` y arrancarlo con `"$GODOT" --main-pack build/windows/HotelTycoon.pck`.
  El juego exportado guarda en la misma carpeta `user://` que el editor
  (`%APPDATA%/Godot/app_userdata/Hotel-Tycoon/saves`).
