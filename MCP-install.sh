#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="${HOME}/.local/bin/cluster-pcdrive"
if [ ! -x "$BIN" ] && [ -x "$ROOT/bin/cluster-pcdrive" ]; then
  BIN="$ROOT/bin/cluster-pcdrive"
fi
MODE="${1:---all}"

install_opencode() {
  mkdir -p "${HOME}/.config/opencode"
  local cfg="${HOME}/.config/opencode/opencode.json"
  python3 - "$cfg" "$BIN" << 'PY'
import json, os, sys
cfg, binp = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(cfg):
    try: data = json.load(open(cfg))
    except Exception: data = {}
data.setdefault("mcp", {})["cluster-pcdrive"] = {"type": "local", "command": [binp, "mcp"], "enabled": True}
json.dump(data, open(cfg, "w"), indent=2)
print("Registered cluster-pcdrive in", cfg)
PY
}

install_agy() {
  mkdir -p "${HOME}/.gemini/antigravity"
  local cfg="${HOME}/.gemini/antigravity/mcp_config.json"
  python3 - "$cfg" "$BIN" << 'PY'
import json, os, sys
cfg, binp = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(cfg):
    try: data = json.load(open(cfg))
    except Exception: data = {}
data.setdefault("mcpServers", {})["cluster-pcdrive"] = {"command": binp, "args": ["mcp"]}
json.dump(data, open(cfg, "w"), indent=2)
print("Registered cluster-pcdrive in", cfg)
PY
}

install_claude() {
  if command -v claude >/dev/null 2>&1; then
    claude mcp add cluster-pcdrive -- "$BIN" mcp || true
  fi
  local cfg="${HOME}/.claude.json"
  python3 - "$cfg" "$BIN" << 'PY'
import json, os, sys
cfg, binp = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(cfg):
    try: data = json.load(open(cfg))
    except Exception: data = {}
data.setdefault("mcpServers", {})["cluster-pcdrive"] = {"command": binp, "args": ["mcp"]}
json.dump(data, open(cfg, "w"), indent=2)
print("Registered cluster-pcdrive in", cfg)
PY
}

case "$MODE" in
  --opencode) install_opencode ;;
  --agy) install_agy ;;
  --claude-code) install_claude ;;
  --all|*) install_opencode; install_agy; install_claude ;;
esac
