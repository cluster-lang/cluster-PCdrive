// trace_store.cl — Structured Execution Trace Store (JSON & Markdown Export)
import std.fs
import std.sysutil
import core
import config

model TraceEntry:
    ts_ms: int
    kind: string
    target: string
    detail: string
    ok: int
    elapsed_us: int

model TraceStore:
    goal: string
    entries: vector[TraceEntry]

fn trace_new(goal: string) -> TraceStore:
    return TraceStore(goal, [])

fn trace_add(&ts: TraceStore, kind: string, target: string, detail: string, ok: int, elapsed_us: int):
    list_push(ts.entries, TraceEntry(pc_now_ms(), kind, target, detail, ok, elapsed_us))

fn trace_export_json(&ts: TraceStore) -> string:
    out := "{\"goal\":\"" + pc_json_escape(ts.goal) + "\",\"entries\":["
    i := 0
    while i < list_size(ts.entries):
        e := ts.entries[(i)]
        if i > 0: out = out + ","
        out = out + "{\"ts_ms\":" + str(e.ts_ms) + ",\"kind\":\"" + pc_json_escape(e.kind) + "\",\"target\":\"" + pc_json_escape(e.target) + "\",\"detail\":\"" + pc_json_escape(e.detail) + "\",\"ok\":" + ("true" if e.ok != 0 else "false") + ",\"elapsed_us\":" + str(e.elapsed_us) + "}"
        i = i + 1
    out = out + "]}"
    return out

fn trace_export_md(&ts: TraceStore) -> string:
    out := "# Trace: " + ts.goal + "\n\n"
    i := 0
    while i < list_size(ts.entries):
        e := ts.entries[(i)]
        st := "OK" if e.ok != 0 else "FAIL"
        out = out + "- `[" + st + "]` **" + e.kind + "** `" + e.target + "` (" + str(e.elapsed_us) + " us) — " + e.detail + "\n"
        i = i + 1
    return out

fn trace_save(&ts: TraceStore, &cfg: PcConfig) -> string:
    pc_ensure_state_dir(&cfg)
    p := cfg.state_dir + "/last_trace.json"
    _ := write_text(p, trace_export_json(&ts))
    _ := write_text(cfg.state_dir + "/last_trace.md", trace_export_md(&ts))
    return p
