# cluster-PCdrive

> [!IMPORTANT]
> **READY FOR USE & TESTING (Tested on Debian 13)** — `cluster-PCdrive` is ready for production testing, AI-agent desktop automation, and MCP computer-use workflows. All benchmarks and test gates are verified on **Debian 13 (x86_64)**; new features, platform optimizations, and protocol upgrades will continue to ship in future updates.

Zero-bloat, local-first **cross-platform (Linux / macOS / Windows)** desktop computer-use agent, CLI, and built-in **MCP AI agent server** (`v0.6.0`) written in **100% Pure Cluster (`.cl`)** (`868 KB` native binary, zero external CLI dependencies).

## Highlights & Measured Benchmarks

- **100% Pure Cluster Runtime (26 `.cl` modules):**
  - **Linux (`x11-native` / `wayland`):** Direct `libX11.so.6` (`_NET_WM_NAME` UTF-8 + `WM_CLASS` + `_NET_ACTIVE_WINDOW` ClientMessage focus), `libXext.so.6` (`XShape` click-through overlays), `libXtst.so.6` (with UTF-8 clipboard-paste fallback), `/dev/uinput`, and focused-window-scoped `libdbus-1.so.3` AT-SPI2 + optional Chrome/Chromium CDP tab enumeration (`src/x11_ffi.cl`, `src/atspi_dbus.cl`, `src/a11y_linux.cl`).
  - **Windows & macOS:** Cross-OS runtime dispatcher (`src/platform.cl`) with Windows UIA/`SendInput`/Win32 FFI (`src/platform_win.cl`, `src/win32_ffi.cl`) and macOS `AXUIElement`/`CGEvent`/CoreGraphics FFI (`src/platform_mac.cl`, `src/macos_ffi.cl`).
- **Real-Time Screen Capture & Microsecond Pre-AI Compaction:**
  - **Pure-Cluster Baseline JPEG (`src/screen_cap.cl`):** `44 ms` for full-screen `960x540` JPEG (`73 KB`, `21×` faster and `21×` smaller than v0.5.0 PNG), plus `30 ms` fast PNG (`memcpy` + nibble CRC32 LUT + batched Adler32) and `dirty_only` focused-window crop.
  - **`cv_watch` (`src/cv_watch.cl`):** `32 µs` on `1920x1080` BGRA (`96x54` integer Rec.601 luma + `3x3` Sobel edge + dirty bounding-box).
  - **Bitmap Set-of-Mark (`src/som_render.cl`):** `2 µs` in-process `#1..#N` badge rendering.
  - **Token Compaction & Delta Diff (`src/token_compact.cl`):** `14 µs` structural pruning + automatic password/secret redaction (`[REDACTED]`), plus `15 µs` delta-only `desktop_diff` (`+`/`~`/`-`).
- **20 AI-Agent MCP Tools (`stdio` + Streamable HTTP `--port`):** `desktop_observe` (with `cursor_crop` & 50 ms frame cache), `desktop_recognize` (`auto_click` + crop in `11 ms`), `desktop_diff`, `desktop_act` (`hover_click`, `drag_smooth`, batch `actions`, `wait_for`, `return_after`, `until` reflex), `desktop_macro` (save/replay zero-LLM skill macros), `desktop_run_plan`, `desktop_numbers`, `desktop_click_number`, `desktop_lens`, `desktop_windows`, `desktop_tabs`, `desktop_apps`, `desktop_memory`, `desktop_steer`, `desktop_reset`, `desktop_voice_cmd`, `desktop_trace`, `desktop_status`, `desktop_stop`, `desktop_doctor`.
- **Safety & Agent Architecture:** RIL v2 compact action DSL (`src/ril.cl`), `controller_run` + `settle_wait` (`src/controller.cl`), `ReflexGuard` loop-breaker + `PlanGuard` + `ConsentGate` (`src/guards.cl`), hardware `Esc` emergency kill-switch + human-takeover auto-pause (recoverable via `desktop_reset` or `desktop_steer("resume")`, `src/safety_gate.cl`), persistent episodic memory (`src/memory.cl`), and `cluster-browser` bridge (`src/browser_bridge.cl`).
- **Measured CLI Speed (Debian 13 x86_64, `8/8` tests green):**
  - **Binary size:** `868 KB` (`0.87 MB`)
  - **Cold CLI startup (`doctor`):** `2.19 ms`
  - **Live X11 windows (`windows`):** `2.44 ms`
  - **Desktop app catalog (`apps`):** `13.43 ms`

See [benchmark.md](benchmark.md) for the full benchmark report.

## Install & Setup (OpenCode / Claude Code / Antigravity AGY)

### Debian 13 / Linux (x86_64)

Build, verify (`8/8` gates), install `~/.local/bin/cluster-pcdrive`, and register MCP for **OpenCode**, **Claude Code**, and **AGY**:

```bash
git clone https://github.com/cluster-lang/cluster-PCdrive.git && cd cluster-PCdrive
bash tests/run_all.sh
./MCP-install.sh --all
```

Per-client flags:

```bash
./MCP-install.sh --opencode     # ~/.config/opencode/opencode.json
./MCP-install.sh --claude-code  # claude mcp add / ~/.claude.json
./MCP-install.sh --agy          # ~/.gemini/antigravity/mcp_config.json
```

### macOS (Apple Silicon / Intel)

```bash
git clone https://github.com/cluster-lang/cluster-PCdrive.git && cd cluster-PCdrive
bash build_all.sh
./MCP-install.sh --all
```

### Windows (PowerShell)

```powershell
git clone https://github.com/cluster-lang/cluster-PCdrive.git; cd cluster-PCdrive
bash build_all.sh
claude mcp add cluster-pcdrive -- "$PWD\bin\cluster-pcdrive.exe" mcp
```

For OpenCode (`%USERPROFILE%\.config\opencode\opencode.json`) or Antigravity (`%USERPROFILE%\.gemini\antigravity\mcp_config.json`), add `"cluster-pcdrive": {"command": "C:\\path\\to\\cluster-pcdrive.exe", "args": ["mcp"]}`.

> [!NOTE]
> After upgrading `cluster-pcdrive`, restart OpenCode / Claude Code / Antigravity so the client spawns the updated MCP binary.

## Quick CLI Examples

```bash
cluster-pcdrive doctor
cluster-pcdrive windows
cluster-pcdrive apps
cluster-pcdrive open "Google Chrome"
cluster-pcdrive observe
cluster-pcdrive numbers
cluster-pcdrive act click --x 500 --y 300
cluster-pcdrive ril '«click!500,300>type!"hello">key!Return»'
cluster-pcdrive bench
cluster-pcdrive mcp
cluster-pcdrive mcp --port 8787
```
