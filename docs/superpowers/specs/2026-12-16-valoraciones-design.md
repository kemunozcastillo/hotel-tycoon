# Fase de necesidades y valoraciones — diseño

Fecha: 2026-12-16. Estado: borrador para revisión.

## Intención

Hoy un huésped alojado pasa toda la estancia tumbado en la cama, el tipo Baño existe (inodoro y
lavabo) pero no lo usa nadie, el confort solo sube el precio y marcharse enfadado no tiene más
consecuencia que no pagar. Llegan huéspedes al mismo ritmo haga lo que haga el jugador.

El usuario quiere que **las malas decisiones se noten y que haya que mejorar el hotel**. Esta fase
añade:

- una **necesidad** durante la estancia, ir al baño, que obliga a construir baños suficientes y
  bien colocados (y premia el baño propio);
- una **nota** de 0 a 10 que deja cada huésped al irse, con sus **motivos** a la vista;
- una **reputación** (media de las últimas notas) que cambia **cuántos huéspedes llegan**;
- una **queja con descuento**: quien se va muy descontento paga menos.

El castigo de una mala estancia es inmediato (descuento) y el de una mala fama, acumulado (menos
llegadas).

## Objetivos

- Ganas de ir al baño cada 2-3 h de juego de estancia; el huésped se levanta, usa inodoro y lavabo
  y vuelve a la cama.
- **Baño privado** (solo se entra desde un dormitorio) que solo usa el huésped de ese dormitorio,
  suma nota y un plus al precio. **Baño compartido** para el resto, uno a la vez.
- Sin baño al que llegar, las ganas se vuelven urgentes: nota muy baja y, al rato, se va antes de
  tiempo sin pagar el resto.
- Nota de 0 a 10 con motivos (confort, baño propio, espera hasta tener habitación, baño ocupado,
  baño lejos, sin poder ir, habitación perdida, se fue sin habitación, se fue sin baño).
- Reputación = media de las últimas 20 notas (partida nueva: 5 «inicial»), que multiplica el
  intervalo entre llegadas.
- Nota de 4 o menos: paga la mitad de lo que le quedaba por pagar.
- UI: reputación junto al saldo, panel de opiniones (tecla `O`), nota prevista y ganas de baño en el
  panel del huésped, baño propio/compartido en el panel de la habitación, aviso de falta de baños.

## Fuera de alcance

- Baños sucios y su limpieza; desgaste de muebles.
- Otras necesidades (comer, beber, ocio) y tipos de habitación nuevos.
- Que el jugador fije precios; «calidad-precio» como motivo (el precio sale de la propia
  habitación y nunca es caro para lo que ofrece).
- La limpieza como motivo directo (un dormitorio sucio nunca se asigna; se nota en la espera).
- Impedir que un huésped cruce el dormitorio de otro para llegar a un baño compartido público
  (el pathfinder no sabe de habitaciones; se acepta).
- Varios huéspedes a la vez en un baño grande con varios inodoros.

## Lo que haría que fallara aunque funcione

- Que el jugador no entienda por qué baja la reputación: cada punto de nota tiene que tener un motivo
  con texto.
- Que el castigo sea invisible o arbitrario (azar que el jugador no controla).
- Que un hotel bien hecho no pueda llegar a buena nota, o que uno sin baños apenas lo note.
- Que cambie el comportamiento de los tests de otras fases (`GameState.new(...)` debe seguir neutro).
- Que una partida cargada no continúe exactamente igual.

## Enfoques considerados

1. **Todo dentro de `GuestRegistry`**: nuevos estados y la nota ahí mismo. Directo, pero el archivo
   ya tiene ~860 líneas y se mezclaría todo; probar la nota o el baño privado aislados sería
   difícil.
2. **Piezas separadas a las que `GuestRegistry` delega** (elegido por el usuario):
   `BathroomFinder` (pura), `GuestNeeds` (ganas y viaje al baño), `GuestReview` (pura: nota y
   motivos), `Reputation` (ventana de notas), más `GuestRules` con las cifras en
   `data/guest_rules.json`. Cada pieza con su test; `GameState.new(...)` lo deja apagado.
3. **Sistema genérico de necesidades en JSON** (tipo de habitación + mueble + frecuencia). Prepara
   comer o beber, pero hoy hay una sola necesidad y adivinar la forma de la segunda suele salir mal.

Los baños: el usuario eligió **compartidos con premio al baño propio** (frente a solo compartidos o
a satisfacer la necesidad sin desplazarse). La reputación: el usuario eligió **llegadas y descuento
por queja** (frente a solo llegadas o solo precio).

## Diseño

### Datos: `data/guest_rules.json` y `GuestRules`

`GuestRules` (`sim/`) lo carga como los demás catálogos: valores mal formados caen al valor por
defecto con un aviso en `warnings`, nunca rompe el arranque. Valores iniciales (provisionales):

```json
{
  "needs_enabled": true,
  "urge_interval_min": 120, "urge_interval_max": 180,
  "toilet_minutes": 5, "sink_minutes": 2,
  "bath_far_minutes": 10,
  "desperate_minutes": 30, "give_up_minutes": 60,
  "base_score": 7,
  "wait_medium_minutes": 15, "wait_long_minutes": 30,
  "motives": {
    "comfort_level": 1, "private_bath": 1,
    "wait_medium": -1, "wait_long": -2,
    "bath_queue": -1, "bath_far": -1, "bath_desperate": -3,
    "room_lost": -2
  },
  "left_no_room_score": 1, "left_no_bath_max_score": 3,
  "reputation_window": 20, "initial_reputation": 5,
  "arrival_factor": {"0": 3.0, "5": 1.0, "10": 0.6},
  "complaint_max_score": 4, "complaint_discount_percent": 50
}
```

- `GuestRules.disabled()` (lo que usa `GameState.new(...)`): `needs_enabled = false`,
  `reputation_affects_arrivals = false`, `complaints_enabled = false`. Las notas y la reputación se
  calculan igual (son informativas y no cambian nada), pero no hay ganas de baño, el intervalo de
  llegadas no cambia y no hay descuento. Así los tests de otras fases no cambian.
- `GuestRules.load_default()` (lo que usa `new_hotel_game()`): lee el JSON con todo activo.
- `arrival_factor` se interpola linealmente entre los puntos dados (0→3,0; 5→1,0; 10→0,6). Con la
  reputación inicial (5) el factor es 1: una partida nueva se comporta como hoy hasta las primeras
  notas.
- `room_types.json`: el dormitorio gana `"private_bath_bonus": 15` (€ que suma al precio de la
  estancia si tiene baño privado operativo; 0 o ausente = nada). `RoomType` lo lee con los demás
  campos. Solo se aplica con `needs_enabled` (sin necesidades nadie usa los baños).

### Baños: `BathroomFinder` (funciones estáticas puras)

Constante `BATHROOM_TYPE = &"bathroom"` (en `BathroomFinder`; debe existir en `room_types.json`).

- **Puertas de un baño**: para cada `Edge` de `room.doors`, la celda del otro lado (la que no está
  en el baño) y su habitación (`RoomRegistry.get_room_at`; null = exterior o suelo abierto sin
  cerrar, cuenta como «pasillo»).
- **Baño privado de un dormitorio**: un baño **operativo** cuyas puertas dan todas a ese dormitorio
  (habitación con tipo `bedroom`). `private_bath_of(bedroom, rooms, grid) -> Room` (el de id más
  bajo si hay varios; null si ninguno).
- **Baño público**: un baño operativo con al menos una puerta a algo que no es un dormitorio
  (pasillo, vestíbulo, recepción, exterior...).
- **Baño entre dormitorios**: un baño operativo cuyas puertas dan solo a dormitorios, pero a más de
  uno. Lo comparten los huéspedes de esos dormitorios; no es privado de ninguno (no da bonus).
- `usable_baths_for(bedroom, rooms, grid) -> Array[Room]`: el privado si existe; si no, los
  públicos más los baños entre dormitorios que tengan una puerta a este dormitorio. Un baño privado
  de **otro** dormitorio nunca es utilizable.
- `toilet_use_cell(bath, grid)` y `sink_use_cell(bath, grid)`: el punto de uso libre del primer
  inodoro / lavabo utilizable (`RoomFurniture.first_open_spot`, como `bed_use_cell`). El baño ya es
  operativo, así que existen; `GuestNeeds` comprueba además que sean alcanzables.

Nota: un dormitorio con baño privado tiene dos puertas (pasillo y baño); `min_doors` = 1 ya lo
admite. `RoomRegistry` ya emite `room_changed` cuando cambian puertas o muebles, así que basta con
recalcular a demanda (sin caché propia; si hiciera falta, una caché por `grid.revision` como la de
`RoomFurniture`).

### Ganas de ir al baño: `GuestNeeds`

Vive en `GuestRegistry.needs` (como `cleanliness`), con su propio `rng` (guardado). Solo actúa si
`rules.needs_enabled`.

Campos nuevos en `Guest` (todos guardados):

- `urge_minutes_left: float`: minutos de estancia hasta tener ganas (se sortea entre
  `urge_interval_min` y `urge_interval_max` al tumbarse por primera vez y al volver de cada visita).
- `urge_minutes: float`: minutos que lleva con ganas (-1 = sin ganas).
- `bath_phase: Guest.BathPhase` = `NONE`, `WAITING` (tiene ganas y no hay baño libre o alcanzable),
  `GOING` (camina al inodoro), `TOILET`, `SINK` (camina al lavabo y lo usa: ver abajo).
- `bath_room_id: int` (baño reservado; 0 = ninguno) y `bath_timer: float` (minutos de uso que
  quedan).
- `bath_trip_minutes: float`: minutos desde que se levantó hasta llegar al inodoro (para «baño
  lejos»).

El huésped **sigue en `Guest.State.STAYING`** durante todo el viaje: limpieza, ocupación, economía y
la vista (tumbado = STAYING sobre celda no pisable) siguen funcionando sin cambios. `GuestRegistry`,
en la rama STAYING, llama primero a `needs.tick_guest(guest, agent, minutos)` y solo si
`guest.bath_phase == NONE` hace `_keep_in_bed` (así al terminar el lavabo vuelve solo a la cama por
la lógica existente). La estancia (`timer_minutes`) sigue contando durante el viaje.

Ciclo:

1. `NONE`: resta `urge_minutes_left`. Al llegar a 0 → `urge_minutes = 0` y pasa a buscar baño.
2. Buscar baño (cada tick mientras tiene ganas y está en `NONE`/`WAITING`): entre
   `usable_baths_for(su dormitorio)` los que no estén reservados, con inodoro y lavabo alcanzables
   (`Pathfinder.reachable_costs` desde su celda, una vez por búsqueda), el de menor coste al punto
   del inodoro. Si hay → lo reserva (`_bath_users[baño] = huésped`), `bath_phase = GOING`,
   `bath_trip_minutes = 0`, lo manda al inodoro. Si no → `WAITING` (se queda en la cama). Para no
   repetir el Dijkstra cada tick en `WAITING`, se reintenta solo cuando cambia `grid.revision`, las
   habitaciones o una reserva de baño (bandera sucia, como `_assign_dirty`), y además cuando pasa un
   umbral de urgencia (para anotar los motivos).
   - Si existe algún baño utilizable alcanzable pero todos están reservados → motivo **«Tuvo que
     esperar al baño»** (una vez por estancia).
3. `GOING`: suma `bath_trip_minutes`. Al llegar al inodoro → `TOILET`, `bath_timer =
   toilet_minutes`; si `bath_trip_minutes > bath_far_minutes` → motivo **«Baño lejos»** (una vez
   por estancia). Si el baño deja de ser utilizable, el punto del inodoro cambia sin camino, o el
   agente queda `BLOCKED` `BLOCKED_PATIENCE_MINUTES` → suelta la reserva y vuelve a buscar
   (`WAITING`), sin perder las ganas.
4. `TOILET`: cuenta atrás; al acabar → `urge_minutes = -1` (las ganas se cubren con el inodoro),
   lo manda al lavabo y `bath_phase = SINK`.
5. `SINK`: al llegar al lavabo, `bath_timer = sink_minutes`; al acabar suelta la reserva, sortea el
   próximo `urge_minutes_left` y `bath_phase = NONE` (vuelve a la cama). Si el lavabo deja de poder
   usarse, termina sin él.
6. Urgencia: mientras `urge_minutes >= 0` suma minutos (en cualquier fase hasta acabar el inodoro).
   - `urge_minutes >= desperate_minutes` → motivo **«No pudo ir al baño»** (una vez por estancia).
   - `urge_minutes >= give_up_minutes` → **se va antes de tiempo** (ver Salida).

Casos:

- Si se acaba la estancia durante un viaje, suelta la reserva y se va desde donde está (camino a la
  salida como siempre).
- Si pierde la habitación (`_revoke_room`) durante un viaje, suelta la reserva, `bath_phase = NONE`,
  `urge_minutes = -1`, `urge_minutes_left` sin sortear (se sortea al tumbarse en la nueva). Las
  ganas solo existen en STAYING.
- Al salir de STAYING por cualquier motivo, `GuestNeeds.release(guest)` suelta la reserva.
- `_dirty_if_stayed` ya mira `STAYING`, así que un huésped que se va desde el baño también ensucia
  su dormitorio (correcto: llegó a alojarse).
- Reservas: `_bath_users` no se guarda; se reconstruye al cargar desde `guest.bath_room_id` de los
  huéspedes en `GOING`/`TOILET`/`SINK`.
- `GuestNeeds.bath_user(bath_id) -> int` para la UI.

### Nota: `GuestReview` (funciones puras) y el registro de lo que le pasó

Campos nuevos en `Guest` (guardados) que `GuestRegistry`/`GuestNeeds` van rellenando:

- `wait_total_minutes: float`: minutos desde que llegó hasta tener su primer dormitorio asignado
  (cola, check-in y espera de dormitorio). Se deja de sumar al asignarle dormitorio por primera vez
  (`first_room_assigned: bool`).
- `rooms_lost: int`: cuántas veces perdió la habitación (`_revoke_room`).
- `noted_bath_queue`, `noted_bath_far`, `noted_bath_desperate: bool`.
- `left_early: bool`: se fue antes de tiempo por no poder ir al baño.
- `review: GuestReview.Result` (null hasta que se va): `score: int` (0..10) y `motives:
  Array[Motive]` (motivo + puntos).

`GuestReview.Motive` (enum, con un id de texto para guardar): `COMFORT` (lleva el nombre del nivel
de confort), `PRIVATE_BATH`, `WAIT_MEDIUM`, `WAIT_LONG`, `BATH_QUEUE`, `BATH_FAR`,
`BATH_DESPERATE`, `ROOM_LOST`, `LEFT_NO_ROOM`, `LEFT_NO_BATH`.

`GuestReview.evaluate(guest, context, rules) -> Result`, donde `context` lleva el nivel de confort
alcanzado (índice y nombre) y si el dormitorio tenía baño privado, **tomados en el momento de
evaluar** (de su dormitorio actual):

- Se fue enfadado sin habitación (`left_unhappy` y no `left_early`): nota = `left_no_room_score`
  (1), único motivo `LEFT_NO_ROOM` (aunque haya tenido una antes y la perdiera).
- Si no: `base_score` (7)
  + confort: `(índice del nivel + 1) × comfort_level` (Cómoda +1, Lujosa +2; Básica nada);
  + baño privado `+1`;
  + espera: `> wait_long_minutes` → −2; si no, `> wait_medium_minutes` → −1;
  + `BATH_QUEUE` −1, `BATH_FAR` −1, `BATH_DESPERATE` −3 si están anotados;
  + `ROOM_LOST` −2 por cada vez;
  + recorta a 0..10;
  + si `left_early`: motivo `LEFT_NO_BATH` y nota = `min(nota, left_no_bath_max_score)` (3).
- Los motivos con 0 puntos no se apuntan. Orden: los de `evaluate` en el orden de arriba.

`GuestRegistry` evalúa la nota en `_start_leaving` **antes** de emitir `guest_stay_completed` (la
economía la necesita para el descuento), la guarda en `guest.review` y emite una señal nueva
`guest_reviewed(guest)`. Un huésped que desaparece porque se borró su agente (herramienta de
desarrollo) no deja nota. La nota prevista (`GuestRegistry.preview_review(guest)`) usa la misma
función con lo que lleva hasta ahora (para el panel del huésped).

### Salida antes de tiempo

`_start_leaving(guest, unhappy=true)` con `guest.left_early = true`: se va enfadado, deja nota, el
dormitorio queda sucio (estaba STAYING), **no paga el resto y no se le devuelve el anticipo**
(`Economy._refund_deposit` no devuelve si `left_early`). Cuenta en `total_left_unhappy`.

### Reputación: `Reputation`

Vive en `GameState.reputation`; escucha `guests.guest_reviewed`.

- Guarda las últimas `reputation_window` (20) notas como `GuestReview.Result` con el id del huésped
  y el día/hora del reloj; `total_reviews` cuenta todas.
- `get_value() -> float`: media de la ventana **rellenando los huecos con `initial_reputation`**
  (mientras haya menos de 20 notas): una sola nota no dispara la reputación. Sin notas = 5,0.
- `is_initial() -> bool` (sin notas todavía).
- `motive_summary() -> Array`: por motivo, cuántas veces aparece en la ventana y la suma de puntos;
  ordenado primero por suma más negativa.
- `arrival_factor() -> float`: interpolación de `arrival_factor` con `get_value()`; 1,0 si
  `reputation_affects_arrivals` es false.
- Señal `reputation_changed`.

`GuestSpawner` recibe un `Callable` opcional `interval_factor` (null = 1). En `_schedule_next`
multiplica el intervalo sorteado por el factor. (El sorteo usa el mismo `rng`, así que con factor 1
la secuencia de llegadas no cambia.)

### Economía: bonus y descuento

- `Economy.stay_price_of(room)` suma `private_bath_bonus` si `rules.needs_enabled` y
  `BathroomFinder.private_bath_of(room)` no es null. El precio sigue fijándose al asignar dormitorio.
- `_on_stay_completed`: si `complaints_enabled` y `guest.review.score <= complaint_max_score`, el
  resto (`stay_price − deposit_paid`) se reduce en `complaint_discount_percent` (redondeo hacia
  abajo de lo que paga) y el movimiento dice «Liquidación del huésped N (queja: −X €)». Sin
  categoría nueva en el `Ledger`.
- `Economy` recibe `GuestRules` (parámetro nuevo opcional al final; null = `disabled()`).

### `GameState`

- `GameState.new(tamaño, tipos, reglas_de_economía, terreno, reglas_de_personal, muebles,
  reglas_de_huéspedes)`: 7.º parámetro, null = `GuestRules.disabled()`.
- `new_hotel_game(economy_rules, staff_rules, guest_rules)` usa `GuestRules.load_default()`.
- `guests.needs` se configura con las reglas; `reputation` se crea y se conecta; el spawner recibe
  `reputation.arrival_factor`.
- El orden del tick no cambia (las necesidades corren dentro de `guests.tick`).

### Vista y UI

- **`ReputationButton`** (`ui/`), junto al saldo (bajo el reloj, como `MoneyButton`): «Reputación
  7,4» (o «Reputación 5,0 (inicial)»). Color según el valor (rojo < 4, normal, verde ≥ 7). Clic o
  tecla `O` abre el panel.
- **`ReputationPanel`** (`ui/`): media, número de notas en la ventana y total; factor de llegadas en
  palabras («Llegan huéspedes más a menudo» / «como siempre» / «menos»); motivos más repetidos
  («Baño lejos ×5 (−5)»); últimas notas (hasta 10, la más reciente arriba: «Huésped 12 · 9 ·
  Lujosa +2, Baño propio +1»). Se cierra con `O`, `Esc` o el botón.
- **`ReviewTexts`** (`ui/`): textos de motivos, notas y ganas.
- **`AgentInfoPanel`** de un huésped: añade «Nota prevista: 6 (Esperó 25 min −1, ...)» y, alojado,
  la fase del baño («Va al baño», «En el baño», «Lavándose las manos», «Tiene ganas: no hay baño
  libre», «Tiene ganas: no hay ningún baño al que llegar»). Al irse, «Nota: 3».
- **`RoomInfoPanel`**: un dormitorio dice «Baño propio: sí (+15 €)» / «Baño propio: no»; un baño
  dice «Privado del dormitorio» / «Compartido» / «Entre dormitorios» y «En uso por el huésped N» o
  «Libre».
- **`HotelStatusLabel`**: si hay huéspedes con ganas esperando sin ningún baño alcanzable, «Faltan
  baños: N huésped(es) sin poder ir»; si los hay esperando porque están ocupados, «Baños ocupados: N
  esperando».
- `GuestRegistry.WaitReason` gana `NO_BATHROOM` y `BATHROOMS_BUSY` para un huésped alojado con ganas
  en `WAITING` (los textos los da `GuestTexts`).
- La vista del agente no cambia: un huésped STAYING que camina no está tumbado (celda pisable).
  Evitar cambios de estilo en `view/agent_view.gd` (otra sesión toca el arte).

### Guardar y cargar (versión 5)

- `SaveGame` versión 5. Por huésped, los campos nuevos (`urge_minutes_left`, `urge_minutes`,
  `bath_phase`, `bath_room_id`, `bath_timer`, `bath_trip_minutes`, `wait_total_minutes`,
  `first_room_assigned`, `rooms_lost`, los tres `noted_*`, `left_early`, y `review` si la tiene:
  `{"score", "motives": [[id_de_texto, puntos, nombre_de_confort]]}`). Decimales con
  `SaveReader.float_data`.
- `guests.needs`: `{"rng"}` (las reservas se reconstruyen).
- Sección `reputation`: `{"notes": [...], "total_reviews"}`; cada nota con `guest_id`, `day`,
  `minute` y el resultado.
- `SaveGame.migrate` desde la 4: cada huésped con `urge_minutes_left` = `urge_interval_min` por
  defecto (120; determinista), sin ganas, `bath_phase` NONE, `wait_total_minutes` = 0,
  `first_room_assigned` = true si tiene `room_id` o está en GOING_TO_ROOM/STAYING, contadores a 0,
  sin `review`; `needs.rng` con semilla fija; reputación vacía (inicial). Un huésped STAYING de una
  partida vieja tendrá ganas a las 2 h.
- Errores de lectura: `bath_phase` fuera de rango, `bath_room_id` en fase de viaje que no es un baño
  existente, dos huéspedes con el mismo baño reservado, motivo desconocido, nota fuera de 0..10 →
  error (se descarta la partida). Un huésped con `bath_phase != NONE` que no está STAYING → error.
- `SaveGame.restore` y `load_slot` reciben también `GuestRules` (parámetro opcional al final; null
  = `disabled()`); **todas** las rutas de carga (`main.gd`, `start_menu.gd`) pasan
  `GuestRules.load_default()` (cuidado: ya hubo un fallo así con las reglas de personal).
- El test de «continúa exactamente igual tras cargar» debe seguir pasando y cubrir un huésped en
  pleno viaje al baño y una reputación con notas.

### Tests (headless, `tests/`)

- `test_guest_rules.gd`: carga, valores por defecto, avisos, `disabled()`, interpolación del factor.
- `test_bathroom_finder.gd`: privado / público / entre dormitorios / privado de otro; baño no
  operativo; varias puertas; puntos de uso.
- `test_guest_review.gd`: cada motivo, recorte, se fue sin habitación, se fue sin baño, orden.
- `test_reputation.gd`: ventana, relleno con inicial, resumen de motivos, señal, factor.
- `test_guest_needs.gd` (sobre `HotelFixture` con un baño): ganas → va al baño → inodoro → lavabo →
  vuelve a la cama; uno a la vez y motivo de cola; baño privado preferido y no usado por otros;
  baño lejos; sin baño → desesperado → se va antes sin pagar el resto ni devolución; baño derribado
  durante el viaje; fin de estancia durante el viaje; pérdida de habitación durante el viaje.
- Economía: bonus de baño privado; descuento por queja; `disabled()` no cambia nada.
- Spawner: con factor 1 la secuencia de llegadas es la de antes; con reputación baja hay menos.
- Guardado: v5 ida y vuelta, migración desde la 4, errores nuevos, continuidad exacta.
- `HotelFixture`: opción para añadir un baño público amueblado (y otra para uno privado) sin cambiar
  el hotel por defecto.

### Comprobación con ventana (`tests/interaction_check.gd`)

Nueva sección «Necesidades y valoraciones»: el botón de reputación muestra «5,0 (inicial)»; `O`
abre y cierra el panel; un huésped con ganas se levanta (la vista deja de dibujarlo tumbado) y llega
al baño; el panel del huésped muestra la nota prevista y la fase del baño; tras irse, el botón y el
panel muestran su nota y motivos; el panel de un dormitorio con baño privado dice «Baño propio: sí».
Una captura nueva opcional (la 31.ª) del panel de reputación.

## Decisiones menores tomadas por el diseñador (se pueden corregir)

- Escala 0..10 con enteros por huésped; la reputación con un decimal.
- Base 7 y los puntos de cada motivo (tabla de arriba), aprobados por el usuario como propuesta.
- Ventana de 20 notas rellenada con la inicial (5) mientras no haya 20.
- Tecla `O` para el panel (la `R` ya gira muebles).
- Un baño = una persona a la vez, aunque tenga varios inodoros.
- El huésped espera en la cama (no en la puerta del baño) si no hay baño libre.
- El bonus del baño privado (15 €) solo cuenta con necesidades activas.
- «Baño lejos» = más de 10 min de camino desde la cama al inodoro (20 celdas a 2 celdas/min).
- La salida antes de tiempo conserva el anticipo (pagó la parte de estancia que disfrutó).

## Lo que queda al constructor

- Nombres exactos de métodos privados, el reparto entre `GuestNeeds` y `GuestRegistry` de las
  llamadas a `_send` (puede recibir un `Callable` o usar `AgentRegistry.set_destination` y fijar
  `guest.target_cell`).
- Si `BathroomFinder` necesita caché (medir antes).
- Disposición exacta de `ReputationButton` y `ReputationPanel` siguiendo `MoneyButton` y
  `FinancePanel`.
- Actualizar CLAUDE.md y AGENTS.md (idénticos): párrafos nuevos de necesidades, nota y reputación;
  quitar «Sin valoraciones todavía»; controles (`O`); guardado v5; estructura de carpetas.
