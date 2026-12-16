# Fase de muebles — diseño

Fecha: 2026-12-15. Estado: aprobado.

## Intención

Hoy las habitaciones son solo formas con un tipo: el «mostrador» de la recepción y la «cama» del
dormitorio son la celda más lejana a la puerta (`GuestRegistry.far_cell`) y el Baño cuesta
mantenimiento pero no tiene nada dentro. Esta fase añade **muebles**: objetos que se compran, se
colocan sobre el suelo, ocupan celdas y cortan el paso. Hacen que las habitaciones funcionen de
verdad (un dormitorio necesita una cama, una recepción un mostrador, un baño un inodoro y un lavabo)
y les dan **confort**, que al pasar ciertos umbrales sube la categoría y el precio de la estancia,
como en un hotel real.

## Lo decidido con el usuario

- Muebles **imprescindibles** (cama, mostrador, inodoro, lavabo) y también **opcionales** (mesilla,
  armario, sofá, planta, alfombra).
- Cada mueble da **confort**; el confort de una habitación es la suma. Por tipo de habitación hay
  **umbrales** que dan una categoría y un extra en el precio de la estancia. Se ven en el panel.
- **Partidas viejas: se cargan tal cual**, sin muebles. Sus dormitorios, recepciones y baños dejan
  de ser operativos hasta que el jugador los amueble; los huéspedes alojados pierden la habitación
  (se les devuelve el anticipo, como ya pasa) y un aviso al cargar lo explica. Da igual que sea
  brusco: las partidas de ahora son de prueba.
- **Camino 1**: los muebles son **piezas del mismo flujo** que suelos y paredes (plan → presupuesto
  → ejecución, nuevo/usado, Vender/Guardar, almacén, montones y operario).

## Objetivos

- Catálogo en `data/furniture_types.json`, cargado por un `FurnitureCatalog` que descarta lo mal
  formado con avisos (como los demás catálogos).
- Colocar y quitar muebles con una herramienta de la barra, con giro (`R`) y vista previa con coste.
- Los muebles bloquean el paso salvo los que el catálogo marque como pisables (alfombra).
- Requisitos de muebles por tipo de habitación en `data/room_types.json`, evaluados por
  `RoomValidator`.
- Confort y categorías por tipo de habitación; el precio del dormitorio sube con la categoría.
- El recepcionista trabaja **detrás del mostrador**, la cola se forma **delante**; el huésped
  **duerme en la cama**; la limpiadora limpia **junto a la cama**.
- Guardado **versión 4** con su paso en `SaveGame.migrate`.

## Fuera de alcance

- Que los huéspedes usen el baño, necesidades, valoraciones o reseñas.
- Muebles en la pared, ventanas, decoración exterior, varios pisos.
- Muebles que aumenten la capacidad del almacén (estanterías).
- Que el confort de una habitación afecte a otra, o efectos del confort fuera del dormitorio
  (las demás habitaciones lo suman y lo muestran, sin efecto).
- Llevar el mueble andando del almacén a la obra (construir con piezas del inventario sigue siendo
  instantáneo, como hoy).
- Que el jugador mueva un mueble arrastrándolo: se quita y se vuelve a poner.

## Lo que haría que fallara aunque funcione

- Que un mueble deje a alguien sin poder usar otro (una mesilla delante del lado de la cama) o
  deje una habitación aparentemente bien amueblada que no funciona sin que el jugador sepa por qué.
- Que se pueda ganar dinero colocando y quitando muebles (la regla de hoy se mantiene: vender vale
  <= el precio y la marca de usado persiste).
- Que `view/` guarde estado de juego o que `sim/` toque nodos.
- Que un mueble de varias celdas se vea atravesado por un agente o por una pared al ordenarse por Y.

## Enfoques considerados

- **1. Muebles como piezas del flujo de construcción (elegido por el usuario).** El mapa guarda qué
  mueble ocupa cada celda, así que `GridMap2D.is_walkable` sigue siendo la única que decide qué se
  pisa. Los tipos de pieza pasan de ser fijos (suelo, pared, puerta) a ser esos tres más uno por
  mueble del catálogo. Todo lo que hoy funciona para piezas (presupuesto, fondos, nuevo/usado,
  guardar, almacén, montones, operario, venta del inventario) vale para muebles sin programarlo
  aparte. Coste: tocar inventario, montones y formato de guardado.
- 2. Muebles aparte, con su propia compra, venta e inventario. Descartado: duplica presupuesto y
  venta, los muebles no ocuparían almacén ni los llevaría el operario, y mantener dos inventarios
  sale más caro a la larga.

## Diseño

### Catálogo (`data/furniture_types.json`)

Cada entrada (`FurnitureType`):

| Campo | Significado |
|---|---|
| `id`, `name`, `color` | como los demás catálogos |
| `size` | `[ancho, alto]` en celdas con giro 0 (ancho en el eje X de la cuadrícula, alto en Y) |
| `price` | precio de compra en € (entero >= 0) |
| `comfort` | puntos de confort (entero >= 0) |
| `blocks` | `true` (por defecto) si corta el paso |
| `height` | altura en píxeles del arte provisional (solo vista) |
| `use_spots` | celdas desde las que se usa, relativas al origen con giro 0 (pueden caer fuera de la huella) |
| `staff_spot` | opcional: celda donde se pone el empleado (solo el mostrador) |

Catálogo inicial (precios y confort son valores provisionales, ajustables en el JSON):

| id | Nombre | Tamaño | Precio | Confort | Bloquea | Puntos de uso |
|---|---|---|---|---|---|---|
| `bed` | Cama | 1x2 | 60 | 1 | sí | un lado largo, a lo largo de las dos celdas |
| `desk` | Mostrador | 2x1 | 80 | 0 | sí | delante (cliente) y `staff_spot` detrás |
| `toilet` | Inodoro | 1x1 | 40 | 0 | sí | delante |
| `sink` | Lavabo | 1x1 | 30 | 0 | sí | delante |
| `nightstand` | Mesilla | 1x1 | 20 | 2 | sí | — |
| `wardrobe` | Armario | 1x1 | 45 | 3 | sí | — |
| `sofa` | Sofá | 1x2 | 70 | 3 | sí | — |
| `plant` | Planta | 1x1 | 15 | 1 | sí | — |
| `rug` | Alfombra | 1x1 | 25 | 1 | no | — |

`FurnitureCatalog` asigna a cada tipo un índice (orden del archivo). Un id repetido, un tamaño
fuera de 1..4, un punto de uso dentro de la huella, etc., descarta la entrada con un aviso.

### Giro y huella

Un mueble colocado (`PlacedFurniture`) tiene `id` estable (entero, como los agentes), tipo, nivel,
`origin` (celda) y `rotation` (0..3, en pasos de 90°). Funciones puras del tipo dan, para un origen
y un giro, la **huella** (celdas ocupadas), los **puntos de uso** y el **punto del empleado**: se
giran las coordenadas relativas y se trasladan de modo que la huella empiece en `origin`. La
herramienta muestra la huella con el origen bajo el cursor.

### Dónde vive en `sim/`

- `GridMap2D` guarda los muebles de cada nivel (en `LevelLayer`: mapa celda → id del mueble y
  diccionario de muebles) y expone `get_furniture_at(celda, nivel)`, `get_furniture(id)`,
  `get_furniture_in(celdas, nivel)` y los cambios crudos `add_furniture` / `remove_furniture`
  (solo los usa `BuildCommands`, como `set_floor_type`). Señal nueva `furniture_changed(furniture,
  level)` y `revision += 1` en cada cambio.
- `is_walkable` añade: no se pisa una celda ocupada por un mueble con `blocks`. `get_walk_cost` no
  cambia (la alfombra cuesta como el suelo).
- Los muebles **no** afectan a la detección de habitaciones.

### Reglas de colocación (`BuildCommands.plan_place_furniture(tipo, origen, giro, nivel)`)

Se puede colocar si, con el mapa actual:

1. Todas las celdas de la huella están en el mapa, tienen **suelo construido** y no tienen otro
   mueble ni un **montón** (`PiecePiles`).
2. No hay pared ni puerta **entre** dos celdas de la huella (así un mueble queda siempre dentro de
   una sola habitación).
3. Cada punto de uso y el del empleado tiene suelo, no está ocupado por un mueble que bloquee y no
   hay pared ni puerta entre él y la celda de la huella con la que linda.
4. La huella no tapa un punto de uso o de empleado de otro mueble ya colocado (salvo un mueble que
   no bloquea, como la alfombra, que puede ir encima de esos puntos).

Si no se cumple, el plan sale vacío y la vista previa se pinta en rojo con el motivo («Hace falta
suelo», «Ocupado», «Tapa el acceso de la cama»...). `FurniturePlacement` (función pura en `sim/`)
devuelve el motivo para que la vista no repita las reglas.

### Quitar y lo que arrastra

- `plan_remove_furniture(id)` retira el mueble (se vende o se guarda como cualquier pieza).
- **Quitar suelo bajo un mueble quita el mueble**: los planes de quitar suelo (celda, rectángulo y
  `demolish_room`) añaden antes una operación de retirar cada mueble afectado (una sola vez aunque
  ocupe varias celdas del rectángulo).
- **Poner una pared o puerta entre dos celdas de un mueble** no se puede: esa operación se omite
  (como hoy se omiten las aristas no construibles).
- Poner un mueble o pared que deje sin acceso a otro mueble **no se impide** más allá de la regla 4
  (las paredes pueden tapar un punto de uso; la habitación deja entonces de cumplir y el panel lo
  dice, ver «Requisitos»).

### Piezas: tipos de pieza variables

- `BuildItem.Kind` sigue teniendo `FLOOR`, `WALL`, `DOOR` (0, 1, 2). Un mueble es la pieza
  `3 + índice del tipo en el catálogo`. Las APIs que hoy reciben `BuildItem.Kind` pasan a recibir el
  tipo de pieza como entero.
- Un objeto nuevo en `sim/` (`PieceKinds`, nombre a decidir) es el único que sabe cuántos tipos de
  pieza hay, su nombre en singular y plural y su precio (suelo, pared y puerta de `EconomyRules`;
  muebles del catálogo). Con `EconomyRules.without_costs()` los muebles también salen gratis.
- `Inventory`, `PiecePiles`, el recuento de lo que lleva el operario y `BuildQuote` dimensionan sus
  recuentos con ese número en vez de con `BuildItem.KIND_COUNT`. Un mueble ocupa **1** sitio en el
  almacén, como cualquier pieza, y el operario lo lleva igual (cuenta 1 en su capacidad de 10).
- `BuildOp` gana la variante mueble (colocar con tipo, origen y giro, o retirar un id).
- `PlacedPieces` anota también los muebles (por id), así que un mueble recién colocado es nuevo
  durante la ventana de minutos y luego usado.
- El montón de un mueble retirado queda en la celda origen de su huella.

### Requisitos y confort (`data/room_types.json`)

Campos nuevos por tipo:

- `required_furniture`: `{ "bed": 1 }` (dormitorio), `{ "desk": 1 }` (recepción),
  `{ "toilet": 1, "sink": 1 }` (baño). El almacén no exige nada.
- `comfort_levels`: lista de `{ "name", "min_comfort", "stay_bonus" }` ordenada. Dormitorio:
  `Cómoda` (>= 4, +10 €) y `Lujosa` (>= 9, +25 €). Sin alcanzar ninguna, la categoría es
  «Básica» (texto fijo). Los demás tipos no definen niveles: suman confort y lo muestran sin
  categoría.

Un mueble está **en** una habitación si toda su huella está dentro (por la regla 2 siempre lo está o
no lo está). `RoomValidator.evaluate` recibe además los muebles de la habitación y añade, tras las
comprobaciones de hoy, una por cada mueble exigido (`RoomCheck.Kind.REQUIRED_FURNITURE`, con el id
del mueble): cumple si hay al menos tantos muebles **utilizables** de ese tipo. Utilizable = al
menos un punto de uso (y el del empleado, si tiene) es pisable y **se llega a él desde una puerta
de la habitación andando por dentro de ella** (una búsqueda en anchura sobre las celdas de la
habitación, que tiene como mucho unas decenas de celdas; se calcula al pedir el estado; la implementación
lo guarda mientras no cambien el mapa ni el tipo, sin cambiar el resultado). Así un mostrador que parte en dos una recepción de 2x3, o una cama encerrada entre muebles,
no cuenta, y el panel lo explica: «Cama: 0/1», «Cama: no se llega a ella», «Mostrador: no se llega
detrás». *Decisión del constructor*, por el anti-objetivo de habitaciones que parecen bien
amuebladas y no funcionan. La colocación no lo impide (sería difícil de explicar); lo dice el panel.

`RoomRegistry` escucha `furniture_changed`: emite `room_changed` para la habitación afectada (así
`GuestRegistry`, `JobSources`, `StorageCapacity` y la vista reaccionan igual que cuando cambia la
forma). El confort de una habitación es la suma de `comfort` de sus muebles (utilizables o no).
`Economy.stay_price_of` suma el `stay_bonus` del nivel más alto alcanzado. El precio se fija al
asignar la habitación (como hoy): quitar un mueble durante la estancia no cambia lo pactado.

### Huéspedes y personal

`GuestRegistry.far_cell` desaparece; se sustituye por funciones que miran el mueble:

- **Recepción**: el mostrador es el primer mostrador utilizable de la habitación (por id). La tarea
  `DESK` está en su `staff_spot`. La cola empieza en su punto de uso (el primero de la cola hace el
  check-in ahí) y sigue por las demás celdas pisables de la habitación, de la más cercana al
  mostrador a la más lejana (no en el punto del empleado).
- **Dormitorio**: el huésped va al punto de uso libre de la primera cama utilizable; al llegar
  (estado STAYING) su agente se coloca **sobre la cama** (en la celda de la huella más cercana a ese
  punto) y la vista lo dibuja tumbado. Al irse sale desde ahí (el pathfinder ya admite un origen no
  pisable). La tarea `CLEAN` está en ese mismo punto de uso.
- Una recepción sin mostrador utilizable no es operativa. Los huéspedes que ya estaban en su cola
  **se quedan donde están** (la cola no se recoloca: `_refresh_line` se salta una recepción sin
  mostrador utilizable) y su paciencia sigue corriendo, como hoy cuando una recepción deja de
  funcionar; con personal exigido el check-in en curso se para porque la tarea `DESK` desaparece, y
  sin personal exigido termina. Si vuelve a haber mostrador, la cola se recoloca. Es lo que verá
  una partida vieja con huéspedes en recepción: esperan y acaban marchándose. *Decisión del
  constructor*.
- **El huésped está ligado a la habitación, no a una cama concreta** (no hay campo nuevo en
  `Guest`). La cama se calcula cada vez: la primera utilizable de la habitación. Si la cama en la
  que está tumbado desaparece o deja de ser utilizable y queda otra, se levanta y va a la otra; si
  no queda ninguna, el dormitorio deja de ser operativo y pierde la habitación como hoy. *Decisión
  del constructor*.

### Vista y UI

- `FurnitureLayer` (vista): un nodo por **celda de la huella** de cada mueble, colgado de
  `LevelView.get_entities_root()` para ordenarse por Y con paredes y agentes. Cada trozo dibuja su
  parte del mueble (arte provisional por código: una caja del color y la altura del catálogo con
  algún detalle por id: almohada en la cama, hojas en la planta, la alfombra plana). Se rehace con
  `furniture_changed`. Los muebles se dibujan siempre enteros (el modo corte solo afecta a paredes).
- `AgentView`: el huésped en STAYING se dibuja tumbado sobre la cama.
- `BuildToolbar`: botón «Muebles» que muestra una segunda fila con un botón por mueble del catálogo
  (nombre y precio). Herramienta `FURNITURE` en `BuildController` con el tipo elegido y el giro
  actual: clic izquierdo coloca, clic derecho quita el mueble bajo el cursor (de cualquier tipo),
  `R` gira. `Esc` sigue la cascada de hoy.
- Vista previa: huella y puntos de uso dibujados (verde / rojo) con el coste o el motivo.
- `RoomInfoPanel` / `RoomTexts`: líneas de requisitos de muebles, confort y categoría («Confort 5 ·
  Cómoda (+10 €) · Lujosa con 9»). Esto **no** toca los archivos del personal.
- `InventoryPanel`: los muebles aparecen como un tipo de pieza más (filas nuevas y usadas con su
  botón de vender).

### Guardado (versión 4)

- `grid` añade, por nivel, la lista de muebles `[id, tipo (texto), x, y, giro]` y el siguiente id.
- Los recuentos por tipo de pieza (inventario, montones, lo que lleva el operario) van con una
  **paleta de piezas** (`piece_palette`: `floor`, `wall`, `door` y los ids de mueble) para que
  reordenar el catálogo no rompa el archivo, como el terreno.
- Un tipo de mueble que ya no existe: los colocados desaparecen y sus piezas guardadas se pierden,
  con un aviso (no es un error).
- `migrate` desde la 3: sin muebles, paleta con solo suelo, pared y puerta. Al cargar una partida de
  versión < 4 con habitaciones de tipo que ahora exige muebles, `LoadResult.warnings` lleva el aviso
  «Partida de una versión anterior: los dormitorios, recepciones y baños necesitan muebles».
- Orden de restauración: el mapa (con muebles) antes que piezas colocadas, habitaciones e
  inventario.

### Pruebas

- Suites nuevas en `tests/` para catálogo, huella y giro, reglas de colocación, mapa (pisable,
  revisión, señales), plan/presupuesto/ejecución de muebles, requisitos y confort, precio por
  categoría, huéspedes en la cama, mostrador, guardado v4 y migración, `FurnitureLayer`.
- **Decisión del constructor**: los requisitos de muebles se aplican siempre (son datos del JSON,
  no se hacen opcionales como el personal). `HotelFixture.build` amuebla su recepción y sus
  dormitorios, y una ayuda `HotelFixture.furnish(state, room)` coloca los muebles exigidos para los
  tests que construyen habitaciones a mano. Los tests que comprueban celdas concretas (la cola, la
  cama) se ajustan a las nuevas posiciones.
- `interaction_check.gd`: colocar una cama con clics reales, girarla con `R`, coste y fondos,
  quitarla, dormitorio no operativo sin cama, huésped tumbado, recepcionista detrás del mostrador
  (por color de píxeles). `menu_check.gd` debe seguir pasando.

## Lo que queda al constructor

- Nombres exactos de clases y funciones, y el formato interno de las claves.
- Los puntos de uso exactos de cada mueble en el JSON (respetando la tabla) y el arte provisional.
- Textos exactos en español de avisos y paneles.
- Cómo se reparte el trabajo en commits.
