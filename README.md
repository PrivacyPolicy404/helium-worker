# helium-worker

> **Opus orquesta, Helium ejecuta.** Una skill de Claude Code que delega tareas de implementación acotadas a workers efímeros de Gemini Helium (Antigravity CLI, `agy`) y deja a Opus el diseño, la revisión y la integración.

<p>
<img alt="Claude Code skill" src="https://img.shields.io/badge/Claude%20Code-skill-d97757">
<img alt="agy" src="https://img.shields.io/badge/agy-Gemini%20Helium-4285f4">
<img alt="bash" src="https://img.shields.io/badge/bash-flock%20%2B%20jq-555">
</p>

---

## La idea

Los dos proveedores cobran el caché de forma muy distinta, y esto aprovecha lo mejor de cada uno:

|  | Claude Code (Opus) | Antigravity (`agy`) |
|---|---|---|
| Retención de caché | Larga y con buenos hits | **5 minutos** |
| Sesión larga y ociosa | Barata: el contexto ya está pagado | Cara: cada pausa vuelve a pagar el prefijo |
| Sesión nueva | Cara de levantar | **Barata** |
| Rol ideal | Orquestador persistente | Worker descartable |

Por eso **Opus es la sesión larga**: escribe un contrato corto, espera sin gastar y revisa el `git diff` con el contexto en caché. **Helium es efímero**: una sesión `agy -p` por tarea, con un entorno mínimo para que arrancar cueste poco, y termina apenas pasa la verificación.

```mermaid
flowchart LR
    O["🧠 Opus<br/><sub>sesión larga</sub>"] -->|contrato .tmp/worker-task.md| WT["🌿 git worktree<br/><sub>/tmp/wt-nombre</sub>"]
    WT --> S{"🚦 semáforo<br/><sub>máx. 2 globales</sub>"}
    S --> H1["⚡ Helium #1<br/><sub>HOME efímero<br/>sin extras</sub>"]
    S --> H2["⚡ Helium #2<br/><sub>HOME efímero<br/>+ MCP playwright</sub>"]
    H1 -->|"DONE: ok"| D["📄 git diff"]
    H2 -->|"DONE: ok"| D
    D --> O
    O -->|suite completa + merge| R[("repo")]
```

## Qué incluye

- **`/helium-worker`**: skill con el flujo completo (contrato → worktree → worker en background → diff → integración) y reglas sobre cuándo **no** delegar.
- **`agy-worker`**: wrapper con un semáforo global de **2 workers** basado en `flock`. Un tercero espera en cola, y los locks se liberan solos si un proceso se cae.
- **Entorno minificado y efímero**: cada worker corre con su propio `HOME` temporal, sin MCP, plugins, skills de usuario ni tu `AGENTS.md` global. Solo carga 8 líneas de reglas más lo que el contrato pida, y el `HOME` se borra al terminar.
- **Capacidades por tarea**: el orquestador declara en el contrato qué MCP, skills o plugins necesita ese worker. Si un nombre no existe, el worker falla antes de arrancar.
- **Salida mínima**: el worker termina con una sola línea `DONE: ok|fail …`. Los logs quedan en `/tmp/agy-worker-locks/logs/` y solo se leen si algo falla.

## Instalación

```bash
git clone https://github.com/PrivacyPolicy404/helium-worker ~/.agents/skills/helium-worker
~/.agents/skills/helium-worker/install.sh

# verificar la auth sin gastar cuota (no hace inferencia)
HOME=~/.gemini-worker/home agy models | grep helium
```

**Requisitos:** `agy` logueado (corrélo una vez en modo interactivo), `jq`, `flock` y `git`.

`install.sh` es idempotente:
- arma `~/.gemini-worker/home` con la auth enlazada a `~/.gemini` y los toolchains que encuentre (`.nvm`, `.cargo`, `.pyenv`, …);
- crea los symlinks de `~/.local/bin/agy-worker` y `~/.claude/skills/helium-worker` hacia el repo.

Así, cualquier cambio en el repo se usa en vivo.

## Uso

En Claude Code alcanza con `/helium-worker` o con pedir una tarea que encaje. A mano:

```bash
git worktree add -b wt/parser /tmp/wt-parser HEAD
ln -s "$PWD/node_modules" /tmp/wt-parser/   # si la verificación lo necesita (ver nota abajo)
$EDITOR /tmp/wt-parser/.tmp/worker-task.md
agy-worker --dry-run /tmp/wt-parser/.tmp/worker-task.md /tmp/wt-parser   # opcional: ver qué cargaría
agy-worker /tmp/wt-parser/.tmp/worker-task.md /tmp/wt-parser
git -C /tmp/wt-parser diff
```

> **Dependencias:** el worktree no trae lo ignorado por git (`node_modules`, `.venv`, `.env`). Si la verificación los necesita, symlinkealos desde el repo principal y agregá `/node_modules` (sin barra final, para que cubra el symlink) a `.git/info/exclude`. El worker no instala dependencias; `.env` solo si el test lo exige.

<details>
<summary><b>Plantilla de contrato</b></summary>

```markdown
---
effort: medium
---
# Objetivo
Agregar soporte de comentarios `#` al parser de config.

# Archivos
- modificar: src/config/parser.ts (líneas 40–120: función parseLine)
- crear: src/config/parser.test.ts
- NO tocar: todo lo demás

# Especificación
- Una línea que empieza con `#` (tras espacios) se ignora.
- `key = value # comentario` → value sin el comentario.
- `#` dentro de comillas no es comentario.

# Verificación
`npx vitest run src/config/parser.test.ts`
```

La verificación tiene que ser **acotada** (segundos, no la suite completa; el worker la corre con `timeout 180`). La suite completa la corre Opus al integrar.
</details>

### Capacidades por tarea

Por default el worker no carga nada extra. El orquestador las declara en el encabezado YAML (frontmatter) del contrato:

```yaml
---
mcp: [playwright]       # de ~/.gemini-worker/mcp_catalog.json o ~/.gemini/config/mcp_config.json
skills: [mi-skill]      # de ~/.agents/skills o ~/.claude/skills
plugins: [mi-plugin]    # de ~/.gemini/config/plugins
effort: high            # low · medium · high · xhigh
---
```

- **Por qué no dejarlas siempre cargadas:** cada MCP, skill o plugin suma definiciones al prompt. Como cada worker arranca sin caché, ese costo se paga entero en cada tarea. Por eso solo se carga lo que la tarea usa de verdad, por ejemplo un navegador cuando hay que verificar una interfaz.
- **Formato estricto:** listas inline `[a, b]` (también se acepta `- a` multilínea). Una clave desconocida, un bloque `|`/`>` o un mapa anidado cortan con exit 2 antes de gastar cuota, en vez de arrancar en silencio sin lo pedido.
- **Funciona como lista de permitidos:** solo se puede pedir lo que ya existe en tu configuración.
- **Catálogo para workers:** `~/.gemini-worker/mcp_catalog.json` define servidores MCP solo para los workers, sin activarlos en tu `agy` normal. Hay un ejemplo en `worker/mcp_catalog.example.json`. Este archivo **no va al repo**, porque puede contener API keys.
- **Paralelo:** cada worker arma su propio `HOME`, así que dos workers con capacidades distintas pueden correr a la vez.

### Variables

| Variable | Default | Qué hace |
|---|---|---|
| `AGY_WORKER_EFFORT` | `high` | `low` · `medium` · `high` · `xhigh` → `gemini-helium-<effort>`. Si se define, pisa el `effort:` del contrato |
| `AGY_WORKER_MAX` | `2` | Workers simultáneos en toda la máquina |
| `AGY_WORKER_TIMEOUT` | `45m` | Tiempo máximo de cada worker |
| `AGY_WORKER_SAFE` | `0` | `1` usa `--mode auto` en vez de `--dangerously-skip-permissions` |
| `AGY_WORKER_KEEP` | `0` | `1` conserva el `HOME` efímero en `/tmp/agy-worker-locks/run-*` para inspeccionarlo |

## Cuándo delegar (y cuándo no)

✅ El contrato es **bastante más corto que el diff** esperado: refactors mecánicos, tests, boilerplate, varios módulos independientes en paralelo.

❌ Cambios de menos de 20 líneas, debugging exploratorio, decisiones de diseño o tareas cuyo contexto no entra en un contrato.

## Decisiones de diseño

- **`HOME` falso en vez de un flag:** `agy` no tiene una opción para elegir el directorio de configuración y siempre lee `$HOME/.gemini`. Cambiar el `HOME` es la única forma de aislar el worker. `--settings` solo pisa claves de settings.
- **Credenciales por symlink, nunca copiadas:** el token unificado de `agy` rota, y una copia quedaría vencida. El repo no contiene ningún secreto.
- **Worktree siempre:** el worker corre sin pedir permisos, así que trabaja aislado en `/tmp/wt-*` y su diff no se mezcla con tus cambios sin commitear. No tiene `~/.ssh` ni `gh`, por lo que no puede hacer push.
- **Tests acotados en el worker:** el caché de Gemini se mantiene con llamadas al modelo, no con salida en la terminal. Una suite de 6 minutos vence el caché igual, así que esa espera queda del lado de Opus, donde no cuesta.
- **Un `HOME` por ejecución:** la base pesa ~1,4 MB y se arma con symlinks en milisegundos. El estado que genera `agy` (conversaciones, logs) no se acumula entre tareas ni se pisa entre workers paralelos.
- **Sin `--continue`:** un reintento es un contrato nuevo. Retomar una sesión ociosa es justamente lo caro.

## Plan B

Si la cuota semanal de `agy` se agota (`agy usage`), el mismo contrato y el mismo worktree sirven con cualquier otro worker de CLI: un modelo local, uno en un servidor remoto, etc. La revisión y la integración no cambian.

## Estructura

```
SKILL.md                     skill /helium-worker
bin/agy-worker               wrapper (frontmatter, HOME efímero, semáforo, salida mínima)
worker/GEMINI.md             reglas del worker
worker/worker-settings.json  settings de sesión (sin telemetría, accept-edits)
worker/mcp_catalog.example.json  ejemplo de catálogo MCP para workers
install.sh                   instalador idempotente
```
