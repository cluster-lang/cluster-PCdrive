// config.cl — Persistent config.json, Single-Instance PID Lock & Policy
import std.fs
import std.sysutil
import core

extern fn kill(pid: int, sig: int) -> int

model PcConfig:
    grid_w: int
    grid_h: int
    diff_threshold: int
    quiescent_ms: int
    max_tree_nodes: int
    max_tree_depth: int
    human_takeover_px: int
    redact_secrets: int
    confirm_destructive: int
    close_to_tray: int
    notch_enabled: int
    default_provider: string
    browser_bin: string
    whisper_bin: string
    whisper_model: string
    state_dir: string
    config_path: string

fn pc_default_config() -> PcConfig:
    home := pc_getenv("HOME")
    sdir := "/tmp/cluster-pcdrive"
    cpath := "/tmp/cluster-pcdrive/config.json"
    if home != "":
        sdir = home + "/.local/share/cluster-pcdrive"
        cpath = home + "/.config/cluster-pcdrive/config.json"
    bbin := "cluster-browser"
    if home != "" and path_exists(home + "/.local/bin/cluster-browser") != 0:
        bbin = home + "/.local/bin/cluster-browser"
    wbin := "whisper-cli"
    if path_exists("/usr/local/bin/whisper-cli") != 0: wbin = "/usr/local/bin/whisper-cli"
    return PcConfig(96, 54, 8, 120, 256, 18, 25, 1, 1, 1, 1, "claude", bbin, wbin, "", sdir, cpath)

fn pc_ensure_state_dir(&cfg: PcConfig):
    if path_exists(cfg.state_dir) == 0:
        _ := pc_exec_rc("mkdir -p " + pc_shell_quote(cfg.state_dir))
    cdir := cfg.state_dir
    home := pc_getenv("HOME")
    if home != "": cdir = home + "/.config/cluster-pcdrive"
    if path_exists(cdir) == 0:
        _ := pc_exec_rc("mkdir -p " + pc_shell_quote(cdir))

fn pc_acquire_lock(&cfg: PcConfig) -> int:
    pc_ensure_state_dir(&cfg)
    lp := cfg.state_dir + "/pcdrive.pid"
    if path_exists(lp) != 0:
        old_pid := to_int(sys_str_trim(read_text(lp)))
        if old_pid > 0 and old_pid != getpid() and kill(old_pid, 0) == 0:
            return 0
    _ := write_text(lp, str(getpid()))
    return 1

fn pc_release_lock(&cfg: PcConfig):
    lp := cfg.state_dir + "/pcdrive.pid"
    if path_exists(lp) != 0:
        _ := pc_exec_rc("rm -f " + pc_shell_quote(lp))

fn pc_config_save(&cfg: PcConfig) -> int:
    pc_ensure_state_dir(&cfg)
    j := "{\n"
    j = j + "  \"grid_w\": " + str(cfg.grid_w) + ",\n"
    j = j + "  \"grid_h\": " + str(cfg.grid_h) + ",\n"
    j = j + "  \"diff_threshold\": " + str(cfg.diff_threshold) + ",\n"
    j = j + "  \"quiescent_ms\": " + str(cfg.quiescent_ms) + ",\n"
    j = j + "  \"human_takeover_px\": " + str(cfg.human_takeover_px) + ",\n"
    j = j + "  \"redact_secrets\": " + str(cfg.redact_secrets) + ",\n"
    j = j + "  \"confirm_destructive\": " + str(cfg.confirm_destructive) + ",\n"
    j = j + "  \"close_to_tray\": " + str(cfg.close_to_tray) + ",\n"
    j = j + "  \"notch_enabled\": " + str(cfg.notch_enabled) + ",\n"
    j = j + "  \"default_provider\": \"" + pc_json_escape(cfg.default_provider) + "\",\n"
    j = j + "  \"browser_bin\": \"" + pc_json_escape(cfg.browser_bin) + "\"\n"
    j = j + "}\n"
    _ := write_text(cfg.config_path, j)
    return 1

fn pc_config_load(&cfg: PcConfig):
    pc_ensure_state_dir(&cfg)
    if path_exists(cfg.config_path) == 0:
        _ := pc_config_save(&cfg)
        return
    raw := read_text(cfg.config_path)
    if raw == "": return
    p_prov := sys_str_find_from(raw, "\"default_provider\"", 0)
    if p_prov >= 0:
        q1 := sys_str_find_from(raw, "\"", p_prov + 18)
        if q1 >= 0:
            q2 := sys_str_find_from(raw, "\"", q1 + 1)
            if q2 > q1: cfg.default_provider = substring(raw, q1 + 1, q2 - q1 - 1)
