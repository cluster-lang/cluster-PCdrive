#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="${HOME}/.local/bin/cluster-pcdrive"
if [ ! -x "$BIN" ] && [ -x "$ROOT/bin/cluster-pcdrive" ]; then
  BIN="$ROOT/bin/cluster-pcdrive"
fi
MODE="${1:---all}"

update_json_config() {
  local cfg="$1"
  local section="$2"
  local mode="$3"
  python3 - "$cfg" "$section" "$mode" "$BIN" << 'PY'
import json, os, shutil, sys

cfg, section, mode, binp = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
data = {}
if os.path.exists(cfg):
    try:
        with open(cfg, "r", encoding="utf-8") as f:
            raw = f.read().strip()
            if raw:
                data = json.loads(raw)
    except json.JSONDecodeError as e:
        print(f"Error: invalid JSON in {cfg}: {e}. Refusing to overwrite.", file=sys.stderr)
        sys.exit(1)
    if not isinstance(data, dict):
        print(f"Error: root JSON in {cfg} is not an object. Refusing to overwrite.", file=sys.stderr)
        sys.exit(1)
    shutil.copy2(cfg, cfg + ".bak")

if mode == "opencode":
    entry = {"type": "local", "command": [binp, "mcp"], "enabled": True}
else:
    entry = {"command": binp, "args": ["mcp"]}

sec = data.get(section)
if sec is None:
    sec = {}
    data[section] = sec
elif not isinstance(sec, dict):
    print(f"Error: '{section}' in {cfg} is not a JSON object. Refusing to overwrite.", file=sys.stderr)
    sys.exit(1)

sec["cluster-pcdrive"] = entry
tmp = cfg + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
os.replace(tmp, cfg)
print("Registered cluster-pcdrive in", cfg)
PY
}

install_opencode() {
  mkdir -p "${HOME}/.config/opencode"
  update_json_config "${HOME}/.config/opencode/opencode.json" "mcp" "opencode"
}

install_agy() {
  mkdir -p "${HOME}/.gemini/antigravity"
  update_json_config "${HOME}/.gemini/antigravity/mcp_config.json" "mcpServers" "mcpServers"
}

install_claude() {
  if command -v claude >/dev/null 2>&1; then
    claude mcp add cluster-pcdrive -- "$BIN" mcp || true
  fi
  update_json_config "${HOME}/.claude.json" "mcpServers" "mcpServers"
}

case "$MODE" in
  --opencode) install_opencode ;;
  --agy) install_agy ;;
  --claude-code) install_claude ;;
  --all|*) install_opencode; install_agy; install_claude ;;
esac
