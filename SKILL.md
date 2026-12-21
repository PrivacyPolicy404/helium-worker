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
2. **Contrato** en `/tmp/wt-<nombre>/.tmp/worker-task.md` (agregá `.tmp/` a `.git/info/exclude` si no está). Contexto mínimo, sin prosa:
   ```markdown
   # Objetivo
   <1–3 líneas>
   # Archivos
   - modificar: path/a.ts (líneas 40–120: función foo)
   - crear: path/b.test.ts
   - NO tocar: todo lo demás
   # Especificación
   <firmas, comportamiento esperado, casos borde; pegá snippets clave en vez de pedir que explore>
   # Verificación
   `<comando ACOTADO: solo el test/módulo tocado, debe terminar en segundos>`
   ```
   Nunca le pidas la suite completa ni builds largos: sin llamadas al modelo el caché de Gemini (5 min) muere igual. La suite completa la corre Opus.
3. **Ejecutar siempre en background** (Bash `run_in_background: true`; esperar la notificación de fin, no hacer polling ni sleep). Hasta 2 a la vez, cada uno en su worktree:
   `AGY_WORKER_EFFORT=high ~/.local/bin/agy-worker /tmp/wt-<nombre>/.tmp/worker-task.md /tmp/wt-<nombre>`
   - `medium`: mecánico (renombres masivos, boilerplate, tests simples). `high` (default): coding normal. `xhigh`: solo si `high` falló.
   - `AGY_WORKER_SAFE=1` usa `--mode auto` en vez de saltear permisos (más lento, más tokens).
4. **Revisar sin leer logs verbosos**: solo la línea `DONE:` + `git -C /tmp/wt-<nombre> diff`. Leé `stderr` (`/tmp/agy-worker-locks/logs/*.err`) únicamente si exit ≠ 0 o falla la verificación.
5. **Integrar y limpiar**:
   - `git -C /tmp/wt-<nombre> add -A -- . ':!.tmp' && git -C /tmp/wt-<nombre> commit -qm "wip <nombre>"`
   - En el repo principal: `git cherry-pick --no-commit wt/<nombre>` (o `git merge --squash wt/<nombre>`), luego Opus corre la suite completa.
   - `git worktree remove --force /tmp/wt-<nombre> && git branch -D wt/<nombre>`
   - Diff malo: corregí vos lo puntual, o re-delegá con un contrato más preciso (máx. 1 reintento antes de hacerlo directo).

## Plan B: cuota de agy agotada
Si `agy usage` muestra la cuota semanal agotada (o el worker sale por quota/rate limit), usar el mismo contrato y el mismo worktree con el worker Qwen en Colab: activá las skills `colab-qwen4-strata` y `herdr-core` y lanzá el template `qwen-colab` (`qwen-colab-fast` para mecánico) apuntando a `/tmp/wt-<nombre>`. Revisión e integración idénticas (pasos 4–5). Apagá Colab al terminar el bloque.

## Notas
- Entorno del worker: `HOME=~/.gemini-worker/home` (auth enlazada a `~/.gemini`, sin MCP/plugins/skills de usuario, reglas en `~/.gemini-worker/GEMINI.md`). Settings de sesión: `~/.gemini-worker/worker-settings.json`.
- El worker no tiene `~/.ssh` ni `gh`: no puede pushear. Commit/push los hace Opus.
- Si `agy` responde "sign in": correr `agy` interactivo normal una vez (los tokens son symlinks a `~/.gemini`).
