# Pantalla de inicio, menú de pausa, varias partidas y exportación (diseño corto)

## Para qué
El juego arrancaba directamente en la partida. Se quiere una pantalla de inicio (Nueva partida,
Continuar, Cargar, Salir), varias partidas guardadas a la vez y dejar lista la exportación a
Windows. Otra sesión trabaja en paralelo en `main` (personal) y toca `view/main.gd`,
`tests/interaction_check.gd`, `tests/run_tests.gd` y `CLAUDE.md`: los cambios ahí deben ser mínimos.

## Decisiones del usuario
- **5 ranuras fijas + el autoguardado** (la 6.ª, compartida por todas las partidas).
- «Continuar» carga la partida **más reciente** (de las 6); «Cargar partida» deja elegir cualquiera.
- `Esc` **en cascada**: cancela el arrastre; si no hay, deselecciona la herramienta; si tampoco hay
  herramienta, abre el menú de pausa. En el menú, `Esc` vuelve atrás / al juego.

## Enfoques considerados
1. **Ranuras fijas sobre `SaveGame` sin cambiar el formato** (elegido): cada ranura es un archivo
   `<id>.json`; `SaveSlots` las lista y resume. Sencillo y compatible con las partidas existentes.
2. Partidas con nombre ilimitadas: más interfaz (campo de texto, borrar); descartado por el usuario.
3. Una partida nueva por cada «Nueva partida»: sin control del jugador; descartado.

## Diseño
- `sim/save_slots.gd` (`SaveSlots`): ids de ranura (la 1 es `SaveGame.MANUAL_SLOT` = `manual`, para
  no perder las partidas de antes ni cambiar F5 cuando se arranca `main.tscn` directamente; las
  demás `slot_2`..`slot_5`), resumen de cada ranura leyendo el JSON (existe, válida, minutos de
  juego, saldo, fecha del archivo) y `most_recent` (empate: la manual de número más bajo antes que
  el autoguardado).
- `ui/save_slot_texts.gd`: textos de las ranuras (probados headless).
- `ui/start_menu.tscn` + `ui/start_menu.gd` (`StartMenu`): escena principal. Valida la carga
  (`SaveGame.load_slot`) antes de cambiar de escena; si falla, aviso en el menú.
- `ui/slot_picker.gd` (`SlotPicker`): lista de ranuras reutilizada por el menú de inicio (nueva,
  cargar) y la pausa (guardar), con confirmación al sustituir una ranura ocupada.
- `ui/pause_menu.gd` (`PauseMenu`): `CanvasLayer` con `process_mode = ALWAYS`; pausa el árbol.
- `view/main.gd`: `class_name HotelGame`, `current_slot`, `initial_state`, crear `PauseMenu` en
  `_build()`, F5/F9 sobre `current_slot` (vacío tras cargar el autoguardado desde el menú: F5 abre
  el selector de ranura).
- `view/build_controller.gd`: marca `Esc` como usado cuando cancela algo y expone
  `has_cancelable_action()`.
- Exportación: `export_presets.cfg` (Windows Desktop, incluye `data/*.json`, salida `build/`
  ignorada por git). Sin plantillas instaladas no se exporta; se documenta cómo instalarlas.

## Fuera de alcance
Borrar partidas, nombres de partida, opciones (audio, vídeo), autoguardado por ranura.
