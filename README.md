# helium-worker

Opus (Claude Code) orquesta; Gemini Helium (Antigravity CLI, `agy`) ejecuta tareas de implementación acotadas.

## Por qué
- **Claude** mantiene el caché por mucho tiempo y lo aprovecha bien: conviene que Opus sea la sesión larga que diseña, revisa e integra. Leer un diff con el contexto ya en caché sale barato.
- **agy** retiene el caché solo 5 minutos: una sesión interactiva que queda ociosa sale cara. Pero arrancar una sesión nueva es barato.
- Entonces los workers son **efímeros**: una sesión `agy -p` por tarea, con un HOME minificado (sin MCP, plugins, skills de usuario ni el AGENTS.md global), y mueren al terminar. Un reintento es un contrato nuevo, nunca un `--continue`.

## Componentes
| Archivo | Rol |
|---|---|
| `SKILL.md` | Skill `/helium-worker`: contrato → worktree → worker en background → `git diff` → integrar |
| `bin/agy-worker` | Wrapper: semáforo global de 2 workers (`flock` en `/tmp/agy-worker-locks`), `HOME` aislado, modelo `gemini-helium-<effort>` |
| `worker/GEMINI.md` | Reglas del worker (ejecutar el contrato, tests acotados, salida en una sola línea `DONE:`) |
| `worker/worker-settings.json` | Settings de sesión vía `--settings` (sin telemetría, `accept-edits`) |
| `install.sh` | Arma `~/.gemini-worker/home` con symlinks de auth y toolchains, e instala el wrapper y la skill |

## Instalación
```bash
git clone <repo> ~/.agents/skills/helium-worker
~/.agents/skills/helium-worker/install.sh
HOME=~/.gemini-worker/home agy models | grep helium   # verifica la auth sin inferencia
```
`agy` no tiene un flag para el directorio de configuración (siempre usa `$HOME/.gemini`), por eso el aislamiento se hace con un HOME falso. Las credenciales son **symlinks** a `~/.gemini`, nunca copias: el token unified rota y una copia quedaría vencida. El repo no contiene ningún secreto.

## Uso
```bash
git worktree add -b wt/foo /tmp/wt-foo HEAD
# escribir /tmp/wt-foo/.tmp/worker-task.md (ver la plantilla en SKILL.md)
AGY_WORKER_EFFORT=high agy-worker /tmp/wt-foo/.tmp/worker-task.md /tmp/wt-foo
```
Variables: `AGY_WORKER_EFFORT` (low|medium|high|xhigh, default high), `AGY_WORKER_MAX` (default 2), `AGY_WORKER_TIMEOUT` (default 45m), `AGY_WORKER_SAFE=1` (`--mode auto` en vez de `--dangerously-skip-permissions`).

## Plan B
Cuota semanal de `agy` agotada → mismo contrato y mismo worktree con el worker Qwen en Colab (`qwen-colab` vía `hc`).
