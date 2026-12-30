#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
OS_NAME="$(uname -s | tr '[:upper:]' '[:lower:]')"
CL="${CL_BIN:-cl}"
CLANG="${CLANG_BIN:-clang}"
RT="${CL_RT:-/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang/lib/runtime/libcluster_rt.a}"

cd "$ROOT"
mkdir -p bin
"$CL" build src/main.cl -o /tmp/pcdrive_cross.ll --emit-llvm

if [[ "$OS_NAME" == linux* ]]; then
  "$CLANG" -O2 /tmp/pcdrive_cross.ll "$RT" \
    /usr/lib/x86_64-linux-gnu/libX11.so.6 \
    /usr/lib/x86_64-linux-gnu/libXext.so.6 \
    /usr/lib/x86_64-linux-gnu/libXtst.so.6 \
    /usr/lib/x86_64-linux-gnu/libdbus-1.so.3 \
    -lm -lpthread -o bin/cluster-pcdrive
elif [[ "$OS_NAME" == darwin* ]]; then
  "$CLANG" -O2 /tmp/pcdrive_cross.ll "$RT" -framework CoreGraphics -framework ApplicationServices -lm -lpthread -o bin/cluster-pcdrive
else
  "$CLANG" -O2 /tmp/pcdrive_cross.ll "$RT" -luser32 -lgdi32 -lshell32 -o bin/cluster-pcdrive.exe
fi
rm -f /tmp/pcdrive_cross.ll
echo "Built cluster-pcdrive for $OS_NAME"
