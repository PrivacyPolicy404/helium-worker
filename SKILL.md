---
name: helium-worker
description: Delegar implementación acotada a un worker Antigravity (agy) con Gemini Helium en entorno minificado, para ahorrar cuota de Opus. Usar con /helium-worker o cuando la tarea sea de implementación mediana/grande cuyo contrato sea claramente más corto que el código resultante (refactors mecánicos, escribir tests, boilerplate, o varios módulos independientes en paralelo). NO usar para cambios triviales de <20 líneas.
---

# helium-worker

Opus es la sesión larga (caché caliente, revisar/integrar es barato); Helium es efímero: una sesión `agy -p` por tarea, arranque mínimo, muere al terminar. Nunca retomar sesiones del worker: un reintento es un contrato nuevo.
Wrapper: `~/.local/bin/agy-worker <task.md> <worktree>`. Semáforo global de 2 workers (`/tmp/agy-worker-locks`); el resto espera en cola solo.

## Cuándo usarlo
- Regla: delegar cuando el contrato es bastante más corto que el diff esperado. Piso: >20 líneas de cambio.
- NO: fixes de una línea, renombres puntuales, cambios de <20 líneas (hacelos directo).
- NO: tareas que requieren criterio de diseño, debugging exploratorio o contexto que no cabe en un contrato.

## Flujo

1. **Worktree siempre** (aunque sea una sola tarea: el worker corre sin pedir permisos y así su diff queda aislado de cambios sin commitear):
   `git worktree add -b wt/<nombre> /tmp/wt-<nombre> HEAD`
   - El worktree no trae lo ignorado por git. Si la verificación necesita `node_modules`, `.venv` o `.env`, symlinkealos desde el repo: `ln -s "$PWD/node_modules" /tmp/wt-<nombre>/`. Agregá `/node_modules`, `/.venv`, `/.env` **sin barra final** a `.git/info/exclude` (una regla `node_modules/` no cubre symlinks y se colarían en el commit del paso 5). El worker no instala dependencias: escribiría en las del repo real. `.env` solo si el test lo exige (su contenido puede terminar en el prompt).
2. **Contrato** en `/tmp/wt-<nombre>/.tmp/worker-task.md` (agregá `.tmp/` a `.git/info/exclude` si no está). Contexto mínimo, sin prosa:
   ```markdown
   ---
   mcp: []       # opcional; ver "Capacidades por tarea". Preferí listas inline [a, b]
   skills: []
   effort: high
   ---
   # Objetivo
   <1–3 líneas>
   # Archivos
   - modificar: path/a.ts (líneas 40–120: función foo)
   - crear: path/b.test.ts
   - NO tocar: todo lo demás
   # Especificación
   <firmas, comportamiento esperado, casos borde; pegá snippets clave en vez de pedir que explore>
   # Verificación
   `<comando ACOTADO: solo el test/módulo tocado, debe terminar en segundos; el worker lo envuelve en timeout 180>`
   ```
   Nunca le pidas la suite completa ni builds largos: sin llamadas al modelo el caché de Gemini (5 min) muere igual. La suite completa la corre Opus.

   **Capacidades por tarea** (las decide Opus; default: ninguna). Cada worker corre en un HOME efímero propio con solo lo declarado. Todo MCP/skill/plugin agrega definiciones al prompt y se paga entero en cada worker (sesión nueva, sin caché): pedí solo lo que la tarea usa de verdad.
   - `mcp: [nombre]` → de `~/.gemini-worker/mcp_catalog.json` (catálogo solo para workers) o `~/.gemini/config/mcp_config.json`. Ej.: navegador/Playwright solo si tiene que verificar UI.
   - `skills: [nombre]` → de `~/.agents/skills` o `~/.claude/skills`. Solo si el worker necesita ese procedimiento.
   - `plugins: [nombre]` → de `~/.gemini/config/plugins`.
   - Formato: listas inline `[a, b]` (también acepta `- a` multilínea). Claves desconocidas, bloques `|`/`>` o mapas anidados fallan con exit 2.
   - Nombres inexistentes fallan antes de arrancar (exit 2, sin gastar cuota). Para ver qué cargaría: `agy-worker --dry-run <task.md> <worktree>`.
3. **Ejecutar siempre en background** (Bash `run_in_background: true`; esperar la notificación de fin, no hacer polling ni sleep). Hasta 2 a la vez, cada uno en su worktree:
   `~/.local/bin/agy-worker /tmp/wt-<nombre>/.tmp/worker-task.md /tmp/wt-<nombre>`
   - Esfuerzo en el frontmatter (`effort:`) o `AGY_WORKER_EFFORT` (que lo pisa). `medium`: mecánico (renombres masivos, boilerplate, tests simples). `high` (default): coding normal. `xhigh`: solo si `high` falló.
   - `AGY_WORKER_SAFE=1` usa `--mode auto` en vez de saltear permisos (más lento, más tokens).
4. **Revisar sin leer logs verbosos**: solo la línea `DONE:` + `git -C /tmp/wt-<nombre> diff`. Leé `stderr` (`/tmp/agy-worker-locks/logs/*.err`) únicamente si exit ≠ 0 o falla la verificación.
5. **Integrar y limpiar**:
   - `git -C /tmp/wt-<nombre> add -A -- . ':!.tmp' && git -C /tmp/wt-<nombre> commit -qm "wip <nombre>"`
   - En el repo principal: `git cherry-pick --no-commit wt/<nombre>` (o `git merge --squash wt/<nombre>`), luego Opus corre la suite completa.
   - `git worktree remove --force /tmp/wt-<nombre> && git branch -D wt/<nombre>`
   - Diff malo: corregí vos lo puntual, o re-delegá con un contrato más preciso (máx. 1 reintento antes de hacerlo directo).

## Plan B: cuota de agy agotada
Si `agy usage` muestra la cuota semanal agotada (o el worker sale por quota/rate limit), el mismo contrato y el mismo worktree sirven con cualquier otro worker de CLI (modelo local o remoto). Revisión e integración idénticas (pasos 4–5). El worker alternativo concreto de cada máquina se documenta en sus instrucciones globales (`AGENTS.md` / `CLAUDE.md`), no acá.

## Notas
- Entorno del worker: HOME efímero en `/tmp/agy-worker-locks/run-*` armado desde la base `~/.gemini-worker/home` (auth enlazada a `~/.gemini`, reglas en `~/.gemini-worker/GEMINI.md`) + las capacidades del frontmatter; se borra al terminar (`AGY_WORKER_KEEP=1` lo conserva). Si falla, el `cli.log` de agy queda en `/tmp/agy-worker-locks/logs/*.cli.log`.
- `agy` instala ~21 skills internas propias en cada HOME (no se encontró cómo desactivarlas); si sus descripciones entran al prompt, son piso fijo de tokens. Medir con `--output-format json` cuando haya cuota.
- El worker no tiene `~/.ssh` ni `gh`: no puede pushear. Commit/push los hace Opus.
- Si `agy` responde "sign in": correr `agy` interactivo normal una vez (los tokens son symlinks a `~/.gemini`).
