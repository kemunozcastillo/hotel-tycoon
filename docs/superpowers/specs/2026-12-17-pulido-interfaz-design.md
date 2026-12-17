# Pulido de interfaz y comodidad — diseño

## Para qué

La interfaz ha crecido fase a fase y está cargada: a 1280x720 el saldo se sale de la pantalla con
importes grandes, la barra de herramientas pisa la fila del saldo, las estrellas van pegadas al
botón «Agente», abajo hay tres barras apiladas y casi nada explica qué hace cada botón ni qué
atajos hay. Tampoco se puede deshacer un error de construcción ni elegir pantalla completa. El
objetivo es que el juego sea **cómodo y ordenado** sin cambiar cómo se juega.

**Objetivos**
- Que nada se tape ni se salga a 1280x720 (también con saldos de 9 cifras y negativos), con la
  parte de arriba agrupada y un estilo coherente.
- Deshacer y rehacer la construcción (Ctrl+Z / Ctrl+Y) sin poder ganar dinero con ello.
- Ayudas al pasar el ratón en todos los botones (con su atajo) y una ventana de atajos (F1).
- Un menú de **Opciones** (inicio y pausa): sonido (lo que ya hay), pantalla completa, escala de la
  interfaz y velocidad de la cámara, guardado en `settings.cfg`.
- Que los paneles no se rehagan en cada fotograma.

**No son objetivos**
- Mapa más grande (toca el generador y el equilibrio de la otra sesión; se aplaza).
- Atajos de teclado para elegir herramientas, reasignar teclas, desplazar la cámara con el borde de
  la pantalla.
- Deshacer la asignación de tipos de habitación, contratar, horarios o ventas del inventario: solo
  se deshace lo que pasa por `BuildCommands`.
- Cambiar cifras de `data/` (las lleva la sesión de equilibrio) o el formato de guardado.

**Antiobjetivos** (fallaría aunque funcionara)
- Que deshacer/rehacer permita ganar dinero o duplicar piezas.
- Que deshacer deje el mapa en un estado que la construcción normal no permitiría (suelo sin apoyo,
  mueble sobre una pared...).
- Que el historial se guarde en la partida o cambie el formato de guardado.
- Que la escala de la interfaz cambie el tamaño del mapa o descoloque los clics del ratón.
- Que un panel deje de reflejar un cambio (el refresco más espaciado no puede mostrar datos viejos
  más de un instante).

## Decisiones del usuario

- **Alcance**: entran las cuatro partes (orden y rendimiento, ayudas y atajos, opciones,
  deshacer/rehacer); el mapa grande se aplaza.
- **Deshacer «vuelve a su origen»**: deshacer algo construido devuelve lo comprado al precio de
  venta (100 % mientras es nuevo, 85 % si ya es usado) y lo que salió del inventario vuelve directo
  al inventario (sin montones ni operario; si ya no cabe, se vende). Deshacer un derribo reconstruye
  pagando como siempre (primero con el inventario). Nunca se gana dinero.
- **El tipo vuelve**: deshacer un derribo (o una pared que partió una habitación) devuelve a la
  habitación su tipo, así que vuelve a ser operativa si cumple.
- **Disposición de arriba**: los tipos de habitación pasan a una fila «Tipos», como Muebles y
  Ascensores; la barra queda en ~700 px con Deshacer y Rehacer; a la derecha, tres filas (estrellas
  y reloj; saldo; Reputación, Personal, Inventario y Ayuda); abajo, las tres barras en una fila.

## Enfoques considerados

**Deshacer**
- **A. Historial de órdenes con la orden contraria (elegido).** `BuildCommands` anota lo que cambió
  cada orden ejecutada; deshacer planifica la orden contraria con las funciones de plan de siempre y
  la pasa por `quote` + `execute`. Respeta dinero, inventario, almacén y validaciones sin código
  aparte.
- B. Fotos del estado antes de cada orden. Descartado: restaurar el mapa a mano rompería el dinero,
  los ids estables de las habitaciones, las piezas nuevas/usadas y los agentes.

**Escala de la interfaz**
- **A. `Window.content_scale_factor` y compensar el zoom de la cámara (elegido).** Los anclajes de
  todos los paneles siguen funcionando solos.
- B. Escalar el `CanvasLayer` del HUD. Obliga a meter todo bajo un control raíz redimensionado a
  mano y a revisar cada panel que lee el tamaño de la pantalla.

**Rendimiento**
- **A. Marca de «sucio» por señal y como mucho 4 refrescos por segundo (elegido).**
- B. Solo por temporizador: más simple pero muestra datos viejos durante un cuarto de segundo tras
  cada clic.

**Disposición**: ver «Decisiones del usuario» (la alternativa era dejar los tipos en la barra con
letra más pequeña).

## Diseño

### 1. Deshacer y rehacer (`sim/`)

- **`BuildHistory`** (`sim/build_history.gd`, `RefCounted`): dos pilas de `BuildRecord`
  (deshacer y rehacer), como mucho `MAX_RECORDS` = 50 en la de deshacer (se tira la más antigua).
  Una orden nueva vacía la de rehacer. Señal `changed`. Vive en `BuildCommands` (`history`) y
  **no se guarda**: una partida cargada empieza sin historial.
- **`BuildRecord`**: la lista de cambios aplicados de una orden (`BuildChange`), en el orden en que
  se hicieron, y una descripción corta para la ayuda del botón y el aviso («12 suelos, 4 paredes»,
  con `PieceKinds.describe_count`).
- **`BuildChange`** (lo que hace falta para la orden contraria y para comprobar que el mapa sigue
  igual): la clase de cambio (suelo, arista, mueble, ascensor), nivel, celda o arista, el estado de
  antes y el de después (tipo de suelo; tipo de arista; para muebles tipo, origen y giro y si se puso
  o se quitó; para ascensores modelo, celda, giro y si se puso o se quitó), si la pieza nueva **salió
  del inventario** (`from_stock`) y el suplemento pagado (`extra_cost`, la excavación).
- **Anotar**: `execute` crea el `BuildChange` de cada operación que de verdad cambia el mapa, leyendo
  el estado de antes justo antes de aplicarla. Si la orden hizo algo, se apila (salvo cuando la
  ejecuta el propio deshacer/rehacer, que apila en la otra pila). Para una pieza retirada anota
  también si acabó en un **montón** y en qué celda (`piled`, `pile_cell`).
- **Un trazo, un paso** *(decisión del constructor)*: pintar suelo, paredes o puertas arrastrando
  hace un `execute` por celda. `BuildCommands.begin_group()` / `end_group()` (los llama
  `BuildController` al empezar y al acabar un arrastre de pincel) juntan todo lo ejecutado entre
  medias en un solo `BuildRecord`. Las formas con Mayús y las órdenes sueltas ya son un `execute`.
- **El tipo de las habitaciones**: el registro anota, antes de ejecutar, el tipo de cada habitación
  con tipo que toca la orden (por una de sus celdas y su nivel). Deshacer y rehacer los hace
  **`GameState.undo_build()` / `redo_build()`**: llaman a `build.undo()`/`redo()`, refrescan las
  habitaciones y devuelven a las celdas anotadas el tipo que tenían si su habitación quedó sin tipo
  (`RoomRegistry.set_room_type`). Al rehacer se anotan los tipos igual, así que es simétrico. La UI
  llama a esos dos métodos de `GameState`, nunca a los de `BuildCommands` directamente.
- **Montones** *(decisión del constructor, en la línea de «vuelve a su origen»)*: con personal
  exigido, quitar con «Guardar» deja montones, y un montón en la huella impide colocar un mueble o un
  ascensor (`FurniturePlacement.Problem.PILE`). Deshacer una retirada que dejó un montón **recoge de
  ese montón la misma pieza** (gratis, con su estado) si sigue allí; si el operario ya la llevó al
  almacén, sale del inventario como siempre; si no está en ningún sitio, se paga. La comprobación de
  colocación del deshacer no cuenta como estorbo los montones que la propia orden va a recoger
  (otros montones sí estorban y entonces no se deshace, con el motivo «Hay un montón en medio»).
  `BuildOp` lleva la celda del montón del que tomar la pieza; el presupuesto y la ejecución lo
  simulan igual.
- **`undo()` / `redo()`** en `BuildCommands` (devuelven un resultado: hecho o no, el motivo y el
  dinero neto; la UI lo convierte en aviso). Toman el último registro de su pila y planifican, del
  último cambio al primero, la operación contraria **con las funciones de plan de siempre**
  (`_floor_op`, `_edge_op`, `_furniture_removal_op`, el plan de colocar mueble con
  `placement_problem`, los planes de ascensor). Los muebles se buscan por tipo, origen, giro y nivel
  (no por id: al rehacer cambian de id). Si alguna operación contraria no se puede planificar o el
  estado actual no es el «después» anotado, **no se hace nada** y se devuelve el motivo («El mapa ha
  cambiado»); el registro se queda en su pila. Por el orden de las pilas (lo último primero) esto
  solo debería pasar en casos raros (un ascensor unido a otro, etc.).
- **El dinero al deshacer** («vuelve a su origen»): cada operación contraria que **retira** una pieza
  lleva un destino forzado (`BuildOp.disposal`): `RESTOCK` si la pieza había salido del inventario
  (entra directa al inventario si cabe, si no se vende; nunca a un montón) o `SELL` si se compró (se
  vende a su valor actual: 100 % si sigue siendo nueva). El suplemento de excavación se devuelve
  (`extra_income`). Las operaciones contrarias que **ponen** algo pagan como siempre (inventario
  primero). Los ascensores ya se venden siempre al quitarlos. Rehacer usa el destino normal
  (`BY_MODE`, el de «Al quitar»). `BuildQuote.evaluate` y `execute` respetan `disposal`, así que la
  vista previa del botón (su ayuda) y lo que pasa coinciden. La ejecución es atómica: sin saldo,
  `funds_insufficient` y nada cambia.
- Por qué no se gana dinero: lo retirado nunca vale más que su precio y la marca de usada persiste;
  lo devuelto al inventario ya era del jugador. Un test lo comprueba con ciclos de deshacer y
  rehacer (saldo + valor del inventario nunca sube).

### 2. Disposición (`ui/`, `view/main.gd`)

```
[Suelo Pared Puerta Habitación|Tipos Muebles Ascensores|Agente|Deshacer Rehacer]  ★★☆☆☆ [G]  Lun · Día 1 08:00 [x1]
 Izq.: construir  Der.: quitar  Mayús+arrastrar: rectángulo  Esc: salir             Dinero 2.000 € · hoy 0 € [F]
                                                  Reputación 5,0 [O]  Personal [P]  Inventario [I]  Ayuda [F1]
                                                              Falta una recepción operativa (tipo Recepción...)
 (panel de metas)
                                   (mapa)
 (panel de habitación)                                                                (panel del agente)
                          [ aviso: Deshecho: 12 suelos (+120 €) ]
  Planta: Sótano Baja 1 2 3 4 | Al quitar: Vender Guardar | Paredes: Arriba Corte Bajas Ocultas
```

- **Barra de herramientas**: los botones de tipo de habitación pasan a una fila «Tipos» que se abre
  y cierra como la de Muebles (al abrirla no hay ninguno elegido; los tipos se siguen generando del
  catálogo). Al final, «Deshacer» y «Rehacer» (desactivados con su pila vacía; no son herramientas,
  no entran en el `ButtonGroup`). Las filas extra siguen saltando de línea a `ROW_MAX_WIDTH`.
- **Bloque de la derecha** (un `VBoxContainer` anclado arriba a la derecha que crece hacia la
  izquierda, filas alineadas a la derecha): estrellas y reloj; saldo; Reputación, Personal,
  Inventario (nuevo botón, igual que `I`) y Ayuda (nuevo, igual que F1); debajo, el resumen del
  hotel. El texto de reputación pierde «(inicial)» en el botón (sigue en su ayuda y en el panel).
- **Abajo**: Planta, Al quitar y Paredes en una sola fila centrada (los atajos pasan a la ayuda al
  pasar el ratón; las etiquetas quedan «Planta:», «Al quitar:», «Paredes:»). Los paneles de
  habitación y de agente suben para quedar por encima de esa fila. Los avisos (`NoticeLabel`) pasan
  a encima de la fila de abajo, para no tapar las filas de la barra ni los paneles.
- **Regla de comprobación** *(alcance: decisión del constructor)*: a 1280x720 y escala 100 %, con
  cada fila extra (Tipos, Muebles, Ascensores) abierta por turno, saldo de −99.999.999 €, resumen de
  varias líneas y los paneles de habitación y de agente visibles, ningún control fijo del HUD (barra,
  bloque de la derecha, resumen, fila de abajo, paneles de habitación y de agente) se solapa con otro
  (rectángulos globales). Además, cada panel que se abre (metas, personal con su horario, finanzas,
  inventario, opiniones, atajos), abierto **uno a uno**, no tapa la barra ni el bloque de la derecha
  ni la fila de abajo. Los paneles del centro (finanzas, inventario, opiniones, atajos) pasan a ser
  excluyentes: abrir uno cierra los otros. A 120 % se comprueba lo fijo con las filas cerradas. Lo
  mira `interaction_check`.
- **Estilo**: los paneles del HUD usan un mismo fondo (`MenuStyle.hud_panel()`, el gris oscuro
  semitransparente de hoy) y los menús el de `MenuStyle.centered_panel()`. La casilla «Silencio» se
  ve sobre el fondo oscuro.

### 3. Ayudas y atajos (`ui/`)

- **Ayudas al pasar el ratón** (`tooltip_text`) en todos los botones del HUD, con el atajo entre
  corchetes: herramientas (qué hacen y cómo se usa el ratón), tipos (requisitos: área, lado, puertas,
  muebles), muebles (tamaño, precio, confort; los bloqueados, las estrellas que piden), ascensores
  (capacidad, velocidad, precio), Deshacer/Rehacer (qué deshace y su dinero: «Deshacer [Ctrl+Z]: 12
  suelos (+120 €)»), Planta/Al quitar/Paredes, estrellas, saldo, reputación («inicial» si no hay
  notas), Personal, Inventario y Ayuda. Los textos salen de funciones estáticas en los `*Texts` de
  siempre (testeables sin ventana).
- **Ventana de atajos** (`ShortcutsPanel`, F1 o `?`, y el botón Ayuda): panel centrado con los atajos
  agrupados (Cámara, Construcción, Paneles, Reloj, Partida). Los datos vienen de
  `ShortcutTexts.groups()` (lista de grupos con pares tecla → descripción), una sola fuente que
  también comprueba un test (que cada atajo de `main.gd` esté). Esc o F1 la cierran.

### 4. Opciones (`view/`, `ui/`)

- **`DisplaySettings`** (`view/display_settings.gd`, como `AudioSettings`): `fullscreen` (bool),
  `ui_scale` (uno de 0,8 / 0,9 / 1,0 / 1,1 / 1,2; otro valor cae al más cercano) y `camera_speed`
  (0,5 / 1 / 1,5 / 2: Lenta, Normal, Rápida, Muy rápida). Sección `display` de `user://settings.cfg`.
  `current()`, `load_from(dir)`, `save()`, `apply(window)`. Lo que no vale vuelve al valor por
  defecto.
- **Un solo archivo**: `AudioSettings.save` y `DisplaySettings.save` leen el archivo y solo cambian
  su sección (hoy `AudioSettings` lo reescribe entero y borraría la otra). Test de que no se pisan.
- **Aplicar**: pantalla completa con `Window.mode`; la escala con `content_scale_factor` y la
  cámara multiplica su zoom por `1 / escala` para que el mapa se vea igual (y la conversión de
  pantalla a mundo sigue la cámara real); la velocidad multiplica `IsoCamera.MOVE_SPEED`. Se
  aplican al arrancar (menú de inicio) y al cambiarlas.
- **`OptionsBox`** (`ui/options_box.gd`): «Sonido» (la `SoundSettingsBox` de hoy), «Pantalla»
  (casilla Pantalla completa, botones de escala) y «Cámara» (botones de velocidad). Guarda en cada
  cambio. En el inicio y en la pausa, un botón **Opciones** muestra la caja en el mismo panel (como
  el selector de ranuras) con «Volver»; Esc vuelve atrás. La caja de sonido deja de estar suelta en
  los menús.

### 5. Rendimiento (`ui/`)

- **`RefreshThrottle`** (`ui/refresh_throttle.gd`, lógica pura con el tiempo pasado de fuera):
  `mark_dirty()`, `should_refresh(delta) -> bool`: sí en el primer fotograma tras marcarlo sucio (como
  mucho una vez por fotograma) y, aunque nada lo marque, cada `INTERVAL` = 0,25 s (lo que cambia con
  el tiempo: reloj, esperas, estados de los agentes). Lo usan `HotelStatusLabel`, `AgentInfoPanel`, `StaffPanel`, `FinancePanel`,
  `MoneyButton`, `ClockLabel`, `StarsPanel` y `ScheduleEditor` en vez de rehacerse en cada fotograma.
  Se marcan sucios con las señales que ya existen (mapa, habitaciones, huéspedes, personal, libro).
  Un `refresh_now()` público para las comprobaciones que leen el texto al instante.

## Tests y comprobaciones

- **Headless**: `test_build_history.gd` (deshacer y rehacer de cada clase de pieza, formas, derribo
  con muebles y paredes de arriba, escalera, ascensor, «vuelve a su origen» con dinero e inventario
  exactos, sin saldo, mapa cambiado, pila de rehacer que se vacía, máximo de registros, ciclos sin
  ganar dinero, con y sin personal exigido; un trazo de pincel es un paso; los montones que dejó la
  orden se recogen; el tipo de una habitación derribada vuelve), `test_display_settings.gd`, `test_audio_settings.gd`
  (no pisa otra sección), `test_refresh_throttle.gd`, `test_shortcut_texts.gd` y textos de ayuda.
- **`interaction_check`**: Ctrl+Z / Ctrl+Y reales y los botones Deshacer/Rehacer con su ayuda, la
  fila Tipos con clics reales (las comprobaciones que asignan tipos la abren antes), F1 y el botón
  Ayuda, el botón Inventario, la regla de no solapamiento a 1280x720 (y a 120 %), y que la escala no
  descoloca un clic sobre el mapa. `menu_check`: Opciones en el inicio y la pausa (volumen como hoy,
  pantalla completa, escala, velocidad, Volver/Esc).
- **Capturas antes/después** con `tests/ui_showcase.gd` (nuevo, con ventana).

## Lo que queda al constructor

- Textos exactos de las ayudas y de la ventana de atajos (en español, cortos, con el atajo entre
  corchetes).
- Cómo se dibuja el estado «sucio» de cada panel y qué señales marca cada uno.
- Detalles del orden interno de `BuildChange` y del resultado de `undo()`/`redo()`.
- Ajustes de medidas (márgenes, separaciones) siempre que se cumpla la regla de no solapamiento.
