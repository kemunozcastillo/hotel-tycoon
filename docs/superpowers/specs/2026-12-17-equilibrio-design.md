# Partidas simuladas y equilibrio — diseño corto

## Por qué
Se han juntado muchas fases (economía, personal, necesidades, notas, muebles, plantas, estrellas) y
nadie ha jugado una partida entera. No sabemos si el dinero y la progresión están equilibrados.
Queremos una herramienta que juegue sola, rápido y de forma reproducible, y un informe que diga qué
falla, para ajustar las cifras de `data/*.json` con datos.

## Objetivos / no objetivos
- Sí: jugar sin ventana desde `GameState.new_hotel_game()` con estrategias deterministas que usan los
  mismos comandos que el jugador (`BuildCommands`, `RoomRegistry.set_room_type`, `StaffRegistry.hire`,
  `set_hours` / `copy_day_to_all`); informe Markdown + CSV; 30 días en pocos minutos.
- Sí: diagnóstico y propuesta de cifras, acordadas con el usuario antes de aplicarlas.
- No: cambiar la lógica de `sim/` (solo arreglos de fallos con test), tocar `ui/` o `view/`, cambiar el
  formato de guardado, una IA de jugador «óptima».
- Anti-objetivo: estrategias que hagan trampas sobre el estado (poner dinero, colocar muebles a pelo).

## Enfoques considerados
1. **Script `extends SceneTree` en `tests/tools/` con estrategias escritas a mano** (elegido): planos
   fijos y deterministas (recepción con puerta a la acera, pasillo central, ranuras de 3 filas a cada
   lado para dormitorios y baños), reglas sencillas de «qué construyo ahora» según el saldo y las
   estrellas. Predecible, fácil de leer y de cambiar.
2. Un planificador genérico que busque sitio para cada habitación: más flexible, mucho más código y
   resultados difíciles de explicar. Descartado.
3. Reutilizar `HotelFixture`: su mapa no tiene calle ni economía real y su `furnish` prueba muebles
   poniéndolos a pelo en el mapa (truco). Descartado.

## Diseño
- `tests/tools/sim_playthrough.gd` (entrada; `-- --days 30 --seed 1 --strategy x --out carpeta`),
  `tests/tools/playthrough_strategy.gd` (estrategias), `tests/tools/playthrough_layout.gd` (planos:
  rectángulos, puertas, muebles con su giro calculado buscando el que da la huella y los puntos de uso
  deseados), `tests/tools/playthrough_report.gd` (métricas y escritura). Sin `class_name` (preload).
- Avance: `state.tick(paso)` en bucle con el reloj a x1 (paso por defecto 1 min de juego, comprobado
  contra 0,1 min en una partida corta); la estrategia decide una vez por hora de juego.
- Estrategias (todas deterministas con semilla):
  - `basica`: el jugador que no toca los horarios (personal 8-16 de lunes a viernes).
  - `24h`: cubre el mostrador las 24 h y la limpieza de día todos los días.
  - `confort`: como `24h`, dormitorios más grandes y muebles de confort en cuanto se desbloquean.
- Informe por partida (`docs/balance/<etiqueta>/`): `days.csv` (saldo, ingresos y gastos por
  categoría, ocupación, huéspedes, notas, reputación, colas…), `report.md` (resumen: día de cada
  estrella, quiebras = días con saldo negativo seguidos, motivos de nota más frecuentes, cuellos de
  botella: esperas en recepción, sin baño, dormitorios sucios, llegadas perdidas).
- Un resumen comparativo de todas las estrategias y semillas en `docs/balance/README.md`.

## Lo que queda al constructor
Medidas exactas de los planos, umbrales de «tengo dinero para ampliar», el orden de construcción.
