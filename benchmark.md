# Cluster-PCdrive Benchmark Report

**Date:** 2026-12-30
**Testing OS:** Debian 13 (x86_64, `DISPLAY=:0`)
**Engine:** 100% Pure Cluster (`pure-cluster`, 26 `.cl` modules, zero external CLI dependencies)

## Measured Microsecond & CLI Performance

| Metric | cluster-PCdrive (measured) | Notes |
|---|---:|---|
| **Binary size** | **868 KB (`0.87 MB`)** | Single native binary (`cl emit-llvm` + `clang -O2`) |
| **Cold CLI startup (`doctor`)** | **2.19 ms** | 5-run median |
| **Live X11 window enumeration (`windows`)** | **2.44 ms** | Native `_NET_CLIENT_LIST` (`_NET_WM_NAME` + `WM_CLASS`) via `libX11.so.6` (5-run median) |
| **Desktop app catalog (`apps`)** | **13.43 ms** | Scans `.desktop` entries (5-run median) |
| **`cv_watch` (`1920x1080` BGRA frame diff)** | **29 µs** | `96x54` integer Rec.601 luma + `3x3` Sobel edge + dirty rect (`120x40`) |
| **Set-of-Mark bitmap badge render (`som_annotate`)** | **3 µs** | In-process 3×5 bitmap glyph pill rendering (`#1..#N`) |
| **Tree pruning & secret redaction (`token_compact`)** | **16 µs** | Strips decorative nodes + masks `password` / `sk-` / `ghp_` (`56%` reduction on 7-node fixture) |
| **Delta-only UI diff (`desktop_diff`)** | **15 µs** | Emits only `+`/`~`/`-` changes (`28` chars) |
| **In-process JPEG (`960x540` full-screen, q=65)** | **44.2 ms / 73 KB** | Pure-Cluster Baseline JPEG (`97,936` base64 chars — `21×` faster & `21×` smaller than v0.5.0 PNG) |
| **In-process PNG (`960x540` full-screen)** | **29.7 ms / 1.56 MB** | Pure-Cluster `memcpy` + nibble CRC32 LUT + batched Adler32 (`32×` faster than v0.5.0) |
| **Command-guided recognition (`desktop_recognize`)** | **11.3 ms** | Ranked search across focused AT-SPI2 nodes, windows, and browser tabs |

## Verification Suite (`tests/run_all.sh`, 8/8 Green)

1. **`[1/8]` Doctor & Cross-OS Dispatch:** `x11-xtest`, `win32-sendinput`, `macos-cgevent`, `pulse-parec`, `browser_bridge=1` (`cluster-browser`)
2. **`[2/8]` Microsecond Benchmark:** `BENCH_OK cv_watch_us=32 som_us=2 png_b64_len=120300 compact_us=14 diff_us=15`
3. **`[3/8]` Observe & Privacy Redaction:** `[REDACTED]` password masking + `#3 btn "Login"` Set-of-Mark formatting
4. **`[4/8]` Plan, RIL v2, Voice & Memory:** `PCDRIVE_DRY_RUN=1` multi-step `plan`, `ril '«noop!»'`, `voice`, and `remember`/`recall`
5. **`[5/8]` `.desktop` App Catalog:** Live Linux application discovery (`apps`)
6. **`[6/8]` Live X11 Control:** Live `_NET_CLIENT_LIST` window list + `XTest` pointer move (`x11-xtest`)
7. **`[7/8]` MCP `stdio` Server:** JSON-RPC 2.0 `initialize` (`v0.6.0`), `20` tools in `tools/list`, `desktop_recognize`, `desktop_macro`, `desktop_reset`, `desktop_steer("resume")`, `unknown_action` error rejection, `cache_hit`, `cursor_crop`, and scaled `desktop_observe(include_image=true)` Base64 JPEG (`image_w=960`)
8. **`[8/8]` Install:** Atomically installs `~/.local/bin/cluster-pcdrive`

## Reproduce

```bash
cd ~/cluster-codes/cluster-PCdrive
bash tests/run_all.sh
./bin/cluster-pcdrive bench
```
