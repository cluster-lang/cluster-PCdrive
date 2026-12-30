// token_compact.cl — Microsecond Pre-AI Tree Pruning, Secret Redaction & Delta Diff
import std.sysutil
import core
import config
import a11y_linux

model CompactResult:
    text: string
    kept_nodes: int
    pruned_nodes: int
    raw_chars: int
    compact_chars: int
    reduction_pct: int
    elapsed_us: int

fn tc_redact_secrets(s: string, role: string) -> string:
    r := sys_str_lower(role)
    if r == "password text" or r == "pwd" or r == "password":
        if s == "": return ""
        return "[REDACTED]"
    if sys_str_find_from(s, "sk-", 0) >= 0 or sys_str_find_from(s, "ghp_", 0) >= 0 or sys_str_find_from(s, "Bearer ", 0) >= 0:
        return "[REDACTED_SECRET]"
    return s

fn _tc_is_decorative(nd: UiNode) -> int:
    if nd.visible == 0 or nd.showing == 0: return 1
    if nd.w <= 0 or nd.h <= 0: return 1
    r := sys_str_lower(nd.role)
    if (r == "panel" or r == "filler" or r == "frame" or r == "scroll pane") and nd.name == "" and nd.val == "":
        return 1
    return 0

fn tc_compact_snapshot(&snap: UiSnapshot, &cfg: PcConfig) -> CompactResult:
    t0 := pc_now_us()
    out := "win: \"" + snap.window.title + "\" (" + str(snap.window.w) + "x" + str(snap.window.h) + ")"
    if snap.window.focused != 0: out = out + " [focused]"
    out = out + "\n"

    kept := 0
    pruned := 0
    raw_chars := string_length(out)
    i := 0
    while i < list_size(snap.nodes):
        nd := snap.nodes[(i)]
        raw_chars = raw_chars + string_length(nd.role) + string_length(nd.name) + string_length(nd.val) + 48
        if _tc_is_decorative(nd) != 0:
            pruned = pruned + 1
            i = i + 1
            continue
        sr := _a11y_short_role(nd.role)
        val_clean := nd.val
        if cfg.redact_secrets != 0:
            val_clean = tc_redact_secrets(val_clean, nd.role)
        line := "#" + str(nd.id) + " " + sr
        if nd.name != "":
            line = line + " \"" + nd.name + "\""
        line = line + " @" + str(nd.x) + "," + str(nd.y) + " " + str(nd.w) + "x" + str(nd.h)
        if val_clean != "":
            line = line + " val=\"" + val_clean + "\""
        if nd.focused != 0:
            line = line + " *"
        out = out + line + "\n"
        kept = kept + 1
        i = i + 1

    cc := string_length(out)
    red := 0
    if raw_chars > 0 and raw_chars > cc:
        red = ((raw_chars - cc) * 100) / raw_chars

    return CompactResult(out, kept, pruned, raw_chars, cc, red, pc_now_us() - t0)

fn tc_diff_snapshots(&prev: UiSnapshot, &curr: UiSnapshot, &cfg: PcConfig) -> CompactResult:
    t0 := pc_now_us()
    out := ""
    if prev.window.title != curr.window.title:
        out = out + "~ win: \"" + curr.window.title + "\"\n"

    kept := 0
    pruned := 0
    raw_chars := 0

    i := 0
    while i < list_size(curr.nodes):
        cn := curr.nodes[(i)]
        raw_chars = raw_chars + string_length(cn.role) + string_length(cn.name) + string_length(cn.val) + 48
        if _tc_is_decorative(cn) != 0:
            pruned = pruned + 1
            i = i + 1
            continue
        found := 0
        changed := 0
        j := 0
        while j < list_size(prev.nodes):
            pn := prev.nodes[(j)]
            if pn.hash_id == cn.hash_id:
                found = 1
                if pn.val != cn.val or pn.focused != cn.focused:
                    changed = 1
                break
            j = j + 1
        sr := _a11y_short_role(cn.role)
        val_clean := cn.val
        if cfg.redact_secrets != 0:
            val_clean = tc_redact_secrets(val_clean, cn.role)
        if found == 0:
            out = out + "+ #" + str(cn.id) + " " + sr + " \"" + cn.name + "\" @" + str(cn.x) + "," + str(cn.y) + "\n"
            kept = kept + 1
        elif changed != 0:
            out = out + "~ #" + str(cn.id) + " " + sr + " \"" + cn.name + "\" val=\"" + val_clean + "\"\n"
            kept = kept + 1
        i = i + 1

    k := 0
    while k < list_size(prev.nodes):
        pn := prev.nodes[(k)]
        if _tc_is_decorative(pn) == 0:
            still_there := 0
            m := 0
            while m < list_size(curr.nodes):
                if curr.nodes[(m)].hash_id == pn.hash_id:
                    still_there = 1
                    break
                m = m + 1
            if still_there == 0:
                out = out + "- #" + str(pn.id) + " " + _a11y_short_role(pn.role) + " \"" + pn.name + "\"\n"
                kept = kept + 1
        k = k + 1

    if out == "":
        out = "no_change\n"

    cc := string_length(out)
    red := 0
    if raw_chars > 0 and raw_chars > cc:
        red = ((raw_chars - cc) * 100) / raw_chars

    return CompactResult(out, kept, pruned, raw_chars, cc, red, pc_now_us() - t0)
