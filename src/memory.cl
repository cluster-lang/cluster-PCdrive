// memory.cl — Persistent Episodic Memory & Per-App Notes (memory.tsv)
import std.fs
import std.sysutil
import core
import config

fn _mem_path(&cfg: PcConfig) -> string:
    pc_ensure_state_dir(&cfg)
    return cfg.state_dir + "/memory.tsv"

fn mem_remember(&cfg: PcConfig, key: string, val: string):
    p := _mem_path(&cfg)
    kclean := sys_str_replace(sys_str_replace(key, "\t", " "), "\n", " ")
    vclean := sys_str_replace(sys_str_replace(val, "\t", " "), "\n", " ")
    existing := ""
    if path_exists(p) != 0: existing = read_text(p)
    lines := sys_str_split(existing, "\n")
    out := ""
    updated := 0
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln != "":
            cols := sys_str_split(ln, "\t")
            if list_size(cols) >= 2 and cols[(0)] == kclean:
                out = out + kclean + "\t" + vclean + "\n"
                updated = 1
            else:
                out = out + ln + "\n"
        i = i + 1
    if updated == 0:
        out = out + kclean + "\t" + vclean + "\n"
    _ := write_text(p, out)

fn mem_recall(&cfg: PcConfig, key: string) -> string:
    p := _mem_path(&cfg)
    if path_exists(p) == 0: return ""
    lines := sys_str_split(read_text(p), "\n")
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln != "":
            cols := sys_str_split(ln, "\t")
            if list_size(cols) >= 2 and cols[(0)] == key:
                return cols[(1)]
        i = i + 1
    return ""

fn mem_list(&cfg: PcConfig) -> string:
    p := _mem_path(&cfg)
    if path_exists(p) == 0: return ""
    return read_text(p)
