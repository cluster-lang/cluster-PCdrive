// browser_bridge.cl — Zero-Screenshot Handoff to cluster-browser for Web URLs
import std.sysutil
import core
import config

fn browser_bridge_available(&cfg: PcConfig) -> int:
    rc := pc_exec_rc("command -v " + pc_shell_quote(cfg.browser_bin) + " >/dev/null 2>&1")
    if rc == 0: return 1
    return 0

fn browser_bridge_read_url(&cfg: PcConfig, url: string) -> string:
    if browser_bridge_available(&cfg) == 0:
        return "{\"ok\":false,\"error\":\"cluster-browser_not_found\"}"
    return pc_exec_capture(pc_shell_quote(cfg.browser_bin) + " markdown " + pc_shell_quote(url) + " 2>/dev/null || true")
