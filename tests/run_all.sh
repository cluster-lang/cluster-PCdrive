#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

detect_cl_root() {
  if [ -n "${CL_ROOT:-}" ] && [ -x "$CL_ROOT/bin/cl" ]; then echo "$CL_ROOT"; return; fi
  local bin_cl
  bin_cl="$(command -v cl 2>/dev/null || true)"
  if [ -n "$bin_cl" ]; then
    local real_cl cand
    real_cl="$(readlink -f "$bin_cl" 2>/dev/null || echo "$bin_cl")"
    cand="$(cd "$(dirname "$real_cl")/.." && pwd)"
    if [ -f "$cand/lib/runtime/libcluster_rt.a" ]; then echo "$cand"; return; fi
  fi
  for cand in \
    "/media/alamgir/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang" \
    "/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang"; do
    if [ -x "$cand/bin/cl" ] && [ -f "$cand/lib/runtime/libcluster_rt.a" ]; then echo "$cand"; return; fi
  done
  echo "Error: could not locate Cluster toolchain (set CL_ROOT)." >&2
  exit 1
}

CL_HOME="$(detect_cl_root)"
CL="$CL_HOME/bin/cl"
CLANG="$CL_HOME/cluster-compiler-binary/bin/clang"
if [ ! -x "$CLANG" ]; then CLANG="$(command -v clang)"; fi
RT="$CL_HOME/lib/runtime/libcluster_rt.a"

cd "$ROOT"
mkdir -p bin
"$CL" build src/main.cl -o /tmp/pcdrive_test.ll --emit-llvm
"$CLANG" -O2 /tmp/pcdrive_test.ll "$RT" \
  /usr/lib/x86_64-linux-gnu/libX11.so.6 \
  /usr/lib/x86_64-linux-gnu/libXext.so.6 \
  /usr/lib/x86_64-linux-gnu/libXtst.so.6 \
  /usr/lib/x86_64-linux-gnu/libdbus-1.so.3 \
  -lm -lpthread -o bin/cluster-pcdrive
rm -f /tmp/pcdrive_test.ll

echo "[1/8] doctor check (Linux + Windows + macOS dispatch)"
./bin/cluster-pcdrive doctor | grep -q '"ok":true'
PCDRIVE_OS=windows ./bin/cluster-pcdrive doctor | grep -q '"input":"win32-sendinput"'
PCDRIVE_OS=macos ./bin/cluster-pcdrive doctor | grep -q '"input":"macos-cgevent"'

echo "[2/8] microsecond cv_watch + bitmap SoM + PNG/Base64 + token_compact bench"
BENCH_OUT="$(./bin/cluster-pcdrive bench)"
echo "$BENCH_OUT"
echo "$BENCH_OUT" | grep -q 'BENCH_OK'

echo "[3/8] observe + redaction + pruning check"
OBS_OUT="$(PCDRIVE_MOCK_TREE=$'panel\t\t\t0\t0\t1920\t1080\t1\t1\t0\npassword text\tPassword\tmysecret\t10\t10\t100\t30\t1\t1\t0\npush button\tLogin\t\t10\t50\t80\t30\t1\t1\t1' ./bin/cluster-pcdrive observe)"
echo "$OBS_OUT" | grep -q '\[REDACTED\]'
echo "$OBS_OUT" | grep -q '#3 btn "Login"'

echo "[4/8] multi-step plan + RIL v2 + voice + memory check"
PLAN_OUT="$(PCDRIVE_DRY_RUN=1 PCDRIVE_MOCK_TREE=$'push button\tLogin\t\t10\t50\t80\t30\t1\t1\t1' ./bin/cluster-pcdrive plan "click:#1;type:hello;press:Return")"
echo "$PLAN_OUT" | grep -q '"ok":true'
./bin/cluster-pcdrive ril '«noop!»' | grep -q '"status":"noop"'
./bin/cluster-pcdrive voice "click number 7" | grep -q '"kind":"click_number"'
./bin/cluster-pcdrive remember test_key cluster_ok >/dev/null
./bin/cluster-pcdrive recall test_key | grep -q 'cluster_ok'

echo "[5/8] .desktop app catalog check"
./bin/cluster-pcdrive apps | head -n 3

echo "[6/8] live X11 windows + XTest move + unknown_action check"
if [ -n "${DISPLAY:-}" ]; then
  WIN_OUT="$(./bin/cluster-pcdrive windows)"
  echo "$WIN_OUT" | head -n 3
  echo "$WIN_OUT" | grep -q '|'
  ./bin/cluster-pcdrive act move --x 120 --y 120 | grep -q '"note":"x11-xtest"'
fi

echo "[7/8] MCP stdio JSON-RPC handshake + 20 tools/list + JPEG cache + cursor_crop + desktop_recognize + desktop_macro"
printf '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}\n{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}\n{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"desktop_doctor","arguments":{}}}\n{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"desktop_observe","arguments":{"include_image":true}}}\n{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"desktop_observe","arguments":{"include_image":true}}}\n{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"desktop_act","arguments":{"action":"bogus_action"}}}\n{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"desktop_reset","arguments":{}}}\n{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"desktop_steer","arguments":{"command":"resume"}}}\n{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"desktop_windows","arguments":{}}}\n{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"desktop_recognize","arguments":{"query":"Terminal"}}}\n{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"desktop_macro","arguments":{"op":"save","name":"test_m","actions":"wait:5"}}}\n{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"desktop_observe","arguments":{"include_image":true,"cursor_crop":true}}}\n' | ./bin/cluster-pcdrive mcp > /tmp/pcdrive_mcp_out.txt
grep -q '"serverInfo":{"name":"cluster-pcdrive","version":"0.6.0"}' /tmp/pcdrive_mcp_out.txt
grep -q '"desktop_apps"' /tmp/pcdrive_mcp_out.txt
grep -q '"desktop_memory"' /tmp/pcdrive_mcp_out.txt
grep -q '"desktop_reset"' /tmp/pcdrive_mcp_out.txt
grep -q '"desktop_recognize"' /tmp/pcdrive_mcp_out.txt
grep -q '"desktop_macro"' /tmp/pcdrive_mcp_out.txt
grep -q '"id":6.*unknown_action:bogus_action' /tmp/pcdrive_mcp_out.txt
grep -q '"id":7.*\\"reset\\":true' /tmp/pcdrive_mcp_out.txt
grep -q '"id":8.*\\"command\\":\\"resume\\"' /tmp/pcdrive_mcp_out.txt
grep -q '"id":10.*\\"match_count\\":' /tmp/pcdrive_mcp_out.txt
grep -q '"id":11.*\\"saved_macro\\":\\"test_m\\"' /tmp/pcdrive_mcp_out.txt
if [ -n "${DISPLAY:-}" ]; then
  grep -q '"mimeType":"image/jpeg"' /tmp/pcdrive_mcp_out.txt
  grep -q '\\"image_w\\":960' /tmp/pcdrive_mcp_out.txt
  grep -q '"id":5.*\\"cache_hit\\":true' /tmp/pcdrive_mcp_out.txt
  grep -q '"id":9.*\[' /tmp/pcdrive_mcp_out.txt
  grep -q '"id":12.*mimeType.*image/jpeg' /tmp/pcdrive_mcp_out.txt
fi
rm -f /tmp/pcdrive_mcp_out.txt

echo "[8/8] install ~/.local/bin/cluster-pcdrive"
mkdir -p "$HOME/.local/bin"
cp bin/cluster-pcdrive "$HOME/.local/bin/cluster-pcdrive.tmp"
chmod +x "$HOME/.local/bin/cluster-pcdrive.tmp"
mv -f "$HOME/.local/bin/cluster-pcdrive.tmp" "$HOME/.local/bin/cluster-pcdrive"
echo "ALL_PCDRIVE_TESTS_PASS"
