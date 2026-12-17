# Partidas simuladas y equilibrio — plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use `- [ ]`.

**Goal:** una herramienta sin ventana que juega partidas deterministas y escribe un informe, y con
ella ajustar las cifras de `data/*.json`.

**Architecture:** scripts en `tests/tools/` (sin `class_name`, unidos con `preload`). La estrategia
solo usa los comandos del jugador; el informe solo lee el estado.

**Tech Stack:** Godot 4.7.2, GDScript tipado.

**Spec:** `docs/superpowers/specs/2026-12-17-equilibrio-design.md`

## Global Constraints
- Tipado estático, nombres en inglés, comentarios en español; no tocar `ui/`, `view/`, el formato de
  guardado ni main; sin push.
- Cambios en `sim/` solo para arreglar fallos, con un test que falle primero.
- Cambios de cifras solo tras acordarlos con el usuario.

## Review Focus
- Una orden de construcción que falla (sin dinero, sitio ocupado): la estrategia lo anota y reintenta
  más tarde; nunca deja una habitación a medias sin tipo para siempre.
- Paso de simulación de 1 min frente a 0,1 min: las cifras del informe no deben cambiar de forma
  apreciable (comprobado a mano una vez y anotado en el informe).
- Misma semilla y estrategia → mismo `days.csv` byte a byte.

---

### Task 1: Planos (`tests/tools/playthrough_layout.gd`)
- Recepción 6x5 en x 12..17, y 24..28 (puertas al sur, a la acera, y al norte, al pasillo); mostrador
  en (16,26) giro 0. Pasillo de suelo x 14..15, y 0..23. Ranuras de 3 filas (y = 21, 18, …, 0) a cada
  lado; ancho de la habitación según la estrategia (oeste: x 14−w..13, este: 16..15+w).
- `furniture_site(type, wanted_footprint, wanted_use) -> [origin, rotation]` busca el giro.
- Test `tests/test_playthrough_layout.gd`: construir recepción, 2 dormitorios (oeste/este) y un baño
  con `without_costs()` y comprobar que son operativos; muebles de confort colocables.

### Task 2: Estrategias y bucle (`playthrough_strategy.gd`, `sim_playthrough.gd`)
- Decide una vez por hora: construir lo siguiente de su lista si el saldo deja un colchón, contratar,
  horarios, muebles de confort desbloqueados.
- `basica`, `24h`, `confort`. Semilla en `guests`, `spawner`, `wander`, `needs`.

### Task 3: Informe (`playthrough_report.gd`)
- Muestra por hora; fila por día en `days.csv`; `report.md` con resumen, estrellas, quiebras, motivos,
  cuellos de botella; `docs/balance/README.md` comparativo.

### Task 4: Diagnóstico → propuesta al usuario (sin tocar cifras).

### Task 5: Ajuste, antes/después en `docs/balance/`, CLAUDE.md = AGENTS.md, suites y comprobaciones con
ventana, commits.
