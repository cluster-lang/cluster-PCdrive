// browser_bridge.cl — OS Browser URL Opener + Zero-Screenshot Handoff to cluster-browser
import std.sysutil
import core
import config
import platform

fn browser_bridge_available(&cfg: PcConfig) -> int:
    rc := pc_exec_rc("command -v " + pc_shell_quote(cfg.browser_bin) + " >/dev/null 2>&1")
    if rc == 0: return 1
    return 0

fn browser_open_url_in_os(url: string) -> int:
    if url == "": return 0
    os_nm := pc_detect_os()
    if os_nm == "windows":
        return 1 if pc_exec_rc("powershell -NoProfile -Command \"Start-Process " + pc_shell_quote(url) + "\"") == 0 else 0
    if os_nm == "macos":
        return 1 if pc_exec_rc("open " + pc_shell_quote(url) + " >/dev/null 2>&1 &") == 0 else 0
    return 1 if pc_exec_rc("xdg-open " + pc_shell_quote(url) + " >/dev/null 2>&1 &") == 0 else 0

fn browser_bridge_read_url(&cfg: PcConfig, url: string) -> string:
    if browser_bridge_available(&cfg) == 0:
        return "{\"ok\":false,\"error\":\"cluster-browser_not_found\"}"
    return pc_exec_capture(pc_shell_quote(cfg.browser_bin) + " markdown " + pc_shell_quote(url) + " 2>/dev/null || true")
