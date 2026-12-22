#!/usr/bin/env bash
# install.sh — instala helium-worker (idempotente). No copia credenciales: solo crea symlinks a ~/.gemini.
# Requisitos: agy logueado (correr `agy` una vez), jq, flock, git.
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
W="$HOME/.gemini-worker"; H="$W/home"; G="$H/.gemini"

for c in agy jq flock git; do command -v "$c" >/dev/null || { echo "falta: $c" >&2; exit 1; }; done
# según la versión de agy, la auth está en oauth_creds.json o solo en el token unificado
[ -e "$HOME/.gemini/oauth_creds.json" ] || [ -s "$HOME/.gemini/antigravity-cli/antigravity-oauth-token-unified" ] || echo "aviso: ~/.gemini sin login todavía; corré 'agy' una vez." >&2

link() { # link <destino> <enlace> : reemplaza archivos/enlaces, respalda archivos reales distintos
  local src=$1 dst=$2
  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    cmp -s "$src" "$dst" 2>/dev/null || mv "$dst" "$dst.bak.$(date +%s)"
    rm -rf "$dst"
  fi
  mkdir -p "$(dirname "$dst")"; ln -sfn "$src" "$dst"
}

# 1) reglas y settings del worker -> repo
link "$REPO/worker/GEMINI.md"            "$W/GEMINI.md"
link "$REPO/worker/worker-settings.json" "$W/worker-settings.json"

# 2) HOME aislado: auth enlazada (los tokens rotan; copias quedarían viejas)
mkdir -p "$G/antigravity-cli" "$G/config" "$H/.cache" "$H/.local"
for f in oauth_creds.json google_accounts.json installation_id state.json antigravity-unified-session; do
  [ -e "$HOME/.gemini/$f" ] && ln -sfn "$HOME/.gemini/$f" "$G/$f"
done
for f in antigravity-oauth-token-unified antigravity-oauth-token-unified-session installation_id; do
  [ -e "$HOME/.gemini/antigravity-cli/$f" ] && ln -sfn "$HOME/.gemini/antigravity-cli/$f" "$G/antigravity-cli/$f"
done
[ -f "$G/settings.json" ] || echo '{ "security": { "auth": { "selectedType": "oauth-personal" } } }' > "$G/settings.json"
[ -f "$G/antigravity-cli/settings.json" ] || echo '{ "model": "Gemini Helium (High)" }' > "$G/antigravity-cli/settings.json"
[ -f "$G/config/config.json" ] || echo '{ "plugins": { "swarm": { "enabled": false } } }' > "$G/config/config.json"
[ -f "$G/config/mcp_config.json" ] || : > "$G/config/mcp_config.json"
ln -sfn "$W/GEMINI.md" "$G/config/GEMINI.md"

# 3) toolchains del usuario (sin .ssh ni gh: el worker no pushea)
for d in .gitconfig .npm .nvm .profile .bashrc .dotnet .cargo .rustup .bun .deno .pyenv; do
  [ -e "$HOME/$d" ] && ln -sfn "$HOME/$d" "$H/$d"
done
for d in pip uv ms-playwright; do [ -e "$HOME/.cache/$d" ] && ln -sfn "$HOME/.cache/$d" "$H/.cache/$d"; done
[ -d "$HOME/.local/lib" ] && ln -sfn "$HOME/.local/lib" "$H/.local/lib"

# 4) wrapper y skill
link "$REPO/bin/agy-worker" "$HOME/.local/bin/agy-worker"
if [ "$REPO" != "$HOME/.claude/skills/helium-worker" ]; then
  if [ -d "$HOME/.claude/skills/helium-worker" ] && [ ! -L "$HOME/.claude/skills/helium-worker" ]; then
    if cmp -s "$HOME/.claude/skills/helium-worker/SKILL.md" "$REPO/SKILL.md" \
       && [ "$(ls -A "$HOME/.claude/skills/helium-worker")" = SKILL.md ]; then
      rm -rf "$HOME/.claude/skills/helium-worker"
    else  # backup fuera de skills/ para que no se descubra como skill duplicada
      mv "$HOME/.claude/skills/helium-worker" "$HOME/.gemini-worker/skill-backup.$(date +%s)"
    fi
  fi
  mkdir -p "$HOME/.claude/skills"; ln -sfn "$REPO" "$HOME/.claude/skills/helium-worker"
fi
mkdir -p /tmp/agy-worker-locks

echo "ok. Verificá sin gastar cuota: HOME=$H agy models | grep helium"
