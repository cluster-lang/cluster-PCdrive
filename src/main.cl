// main.cl — cluster-PCdrive CLI, Microsecond Benchmark & MCP Server Entrypoint
import std.sysutil
import core
import platform
import platform_win
import platform_mac
import config
import x11_ffi
import cv_watch
import a11y_linux
import token_compact
import safety_gate
import screen_cap
import som_render
import input_linux
import overlay
import agenda
import lens
import browser_bridge
import apps_linux
import byos
import ril
import guards
import memory
import trace_store
import executor
import controller
import voice
import mcp

fn _pc_print_help():
    put "cluster-pcdrive v0.4.0 — 100% Pure-Cluster Desktop Computer-Use Agent"
    put "Usage:"
    put "  cluster-pcdrive doctor"
    put "  cluster-pcdrive observe"
    put "  cluster-pcdrive diff"
    put "  cluster-pcdrive windows"
    put "  cluster-pcdrive tabs"
    put "  cluster-pcdrive apps"
    put "  cluster-pcdrive open <app_name>"
    put "  cluster-pcdrive numbers"
    put "  cluster-pcdrive lens"
    put "  cluster-pcdrive act <click|double_click|right_click|drag|move|type|press|hotkey> [--x N --y N --text S --key K]"
    put "  cluster-pcdrive plan \"click:#1;type:hello;press:Return\""
    put "  cluster-pcdrive ril \"«click!500,500>key!Escape»\""
    put "  cluster-pcdrive run \"<goal>\""
    put "  cluster-pcdrive remember <key> <val>"
    put "  cluster-pcdrive recall <key>"
    put "  cluster-pcdrive voice \"click 7\""
    put "  cluster-pcdrive bench"
    put "  cluster-pcdrive mcp [--port <port>]"

fn _pc_run_bench(&cfg: PcConfig) -> int:
    f1 := cap_alloc_synthetic(1920, 1080, 20, 30, 40)
    f2 := cap_alloc_synthetic(1920, 1080, 20, 30, 40)
    ry := 400
    while ry < 440:
        rx := 500
        while rx < 620:
            off := ry * f2.stride + rx * 4
            ptr_write_u8(ptr_add(f2.buf, off), 240)
            ptr_write_u8(ptr_add(f2.buf, off + 1), 240)
            ptr_write_u8(ptr_add(f2.buf, off + 2), 240)
            rx = rx + 1
        ry = ry + 1

    cw := cv_watcher_new(cfg.grid_w, cfg.grid_h)
    _ := cv_watch_step(&cw, f1.buf, f1.width, f1.height, f1.stride, cfg.diff_threshold)
    d2 := cv_watch_step(&cw, f2.buf, f2.width, f2.height, f2.stride, cfg.diff_threshold)

    mock_tsv := "panel\t\t\t0\t0\t1920\t1080\t1\t1\t0\n"
    mock_tsv = mock_tsv + "filler\t\t\t0\t0\t800\t600\t1\t1\t0\n"
    mock_tsv = mock_tsv + "push button\tHiddenBtn\t\t0\t0\t80\t30\t0\t0\t0\n"
    mock_tsv = mock_tsv + "push button\tSubmit\t\t420\t610\t88\t32\t1\t1\t1\n"
    mock_tsv = mock_tsv + "password text\tPassword\tsupersecret123\t420\t540\t240\t32\t1\t1\t0\n"
    mock_tsv = mock_tsv + "text\tAPI Key\tsk-live-abcdef123456\t420\t480\t240\t32\t1\t1\t0\n"
    mock_tsv = mock_tsv + "link\tDocumentation\t\t100\t120\t110\t24\t1\t1\t0\n"

    win := UiWindow("0x1", "BenchApp", "bench", 0, 0, 1920, 1080, 1)
    snap := a11y_parse_tsv(win, mock_tsv, cfg.max_tree_nodes)
    comp := tc_compact_snapshot(&snap, &cfg)

    mock_tsv2 := mock_tsv + "push button\tConfirm\t\t520\t610\t96\t32\t1\t1\t0\n"
    snap2 := a11y_parse_tsv(win, mock_tsv2, cfg.max_tree_nodes)
    diff := tc_diff_snapshots(&snap, &snap2, &cfg)

    ov := overlay_new()
    _ := overlay_build_from_snapshot(&ov, &snap)
    som_us := som_annotate_frame(&f2, &ov)
    png_b64 := cap_encode_png_base64(&f2, 400, 500, 200, 150)

    cap_free_frame(&f1)
    cap_free_frame(&f2)
    cv_watcher_free(&cw)

    put "BENCH_OK cv_watch_us=" + str(d2.elapsed_us) + " som_us=" + str(som_us) + " png_b64_len=" + str(string_length(png_b64)) + " dirty=" + str(d2.dirty_w) + "x" + str(d2.dirty_h) + " compact_us=" + str(comp.elapsed_us) + " kept=" + str(comp.kept_nodes) + " pruned=" + str(comp.pruned_nodes) + " reduction_pct=" + str(comp.reduction_pct) + " diff_us=" + str(diff.elapsed_us) + " diff_chars=" + str(diff.compact_chars)
    return 0

fn main() -> int:
    cfg := pc_default_config()
    pc_config_load(&cfg)
    if sys_argc() < 1:
        _pc_print_help()
        return 0
    cmd := sys_arg(0)
    if cmd == "--help" or cmd == "-h" or cmd == "help":
        _pc_print_help()
        return 0
    if cmd == "doctor":
        put "{\"ok\":true,\"os\":\"" + pc_detect_os() + "\",\"display\":\"" + pc_json_escape(cap_backend_probe()) + "\",\"input\":\"" + pc_json_escape(input_backend_probe()) + "\",\"audio\":\"" + pc_json_escape(voice_audio_backend_probe()) + "\",\"voice_stt\":" + str(voice_stt_available(&cfg)) + ",\"browser_bridge\":" + str(browser_bridge_available(&cfg)) + "}"
        return 0
    if cmd == "bench":
        return _pc_run_bench(&cfg)
    if cmd == "windows":
        wins := a11y_list_windows()
        i := 0
        while i < list_size(wins):
            w := wins[(i)]
            put w.id + " | " + w.title + " (" + str(w.w) + "x" + str(w.h) + ")"
            i = i + 1
        return 0
    if cmd == "tabs":
        tabs := a11y_discover_browser_tabs()
        i := 0
        while i < list_size(tabs):
            tb := tabs[(i)]
            put tb.window_id + " | [" + tb.browser + "] " + tb.title
            i = i + 1
        return 0
    if cmd == "apps":
        apps := apps_list_installed(30)
        i := 0
        while i < list_size(apps):
            put apps[(i)].name + " -> " + apps[(i)].exec_cmd
            i = i + 1
        return 0
    if cmd == "open":
        q := sys_arg(1) if sys_argc() >= 2 else ""
        launched := apps_launch(q)
        put "{\"ok\":" + ("true" if launched != "" else "false") + ",\"launched\":\"" + pc_json_escape(launched) + "\"}"
        return 0 if launched != "" else 1
    if cmd == "observe":
        snap := a11y_observe_focused(&cfg)
        comp := tc_compact_snapshot(&snap, &cfg)
        put comp.text
        return 0
    if cmd == "numbers":
        snap := a11y_observe_focused(&cfg)
        ov := overlay_new()
        _ := overlay_build_from_snapshot(&ov, &snap)
        put overlay_format_compact(&ov)
        return 0
    if cmd == "lens":
        sel := lens_read_selection()
        put "{\"intent\":\"" + lens_flow_classify(sel) + "\",\"selection\":\"" + pc_json_escape(sel) + "\"}"
        return 0
    if cmd == "voice":
        tr := sys_arg(1) if sys_argc() >= 2 else ""
        vc := voice_parse_transcript(tr)
        put "{\"matched\":" + str(vc.matched) + ",\"kind\":\"" + pc_json_escape(vc.kind) + "\",\"arg\":\"" + pc_json_escape(vc.arg) + "\"}"
        return 0
    if cmd == "ril":
        rraw := sys_arg(1) if sys_argc() >= 2 else ""
        ril_st := safety_new()
        ril_ov := overlay_new()
        ril_ag := agenda_new()
        ril_rg := reflex_guard_new(3)
        ril_ts := trace_new("cli_ril")
        ril_snap := a11y_observe_focused(&cfg)
        _ := overlay_build_from_snapshot(&ril_ov, &ril_snap)
        ril_res := controller_exec_ril(rraw, &cfg, &ril_st, &ril_ov, &ril_ag, &ril_rg, &ril_ts)
        put "{\"ok\":true,\"status\":\"" + pc_json_escape(ril_res) + "\"}"
        return 0
    if cmd == "run":
        goal := sys_arg(1) if sys_argc() >= 2 else ""
        put controller_run(goal, 8, &cfg)
        return 0
    if cmd == "remember":
        rk := sys_arg(1) if sys_argc() >= 2 else ""
        rv := sys_arg(2) if sys_argc() >= 3 else ""
        mem_remember(&cfg, rk, rv)
        put "remembered"
        return 0
    if cmd == "recall":
        rk := sys_arg(1) if sys_argc() >= 2 else ""
        put mem_recall(&cfg, rk)
        return 0
    if cmd == "plan":
        pstr := sys_arg(1) if sys_argc() >= 2 else ""
        plan_st := safety_new()
        plan_ov := overlay_new()
        plan_ag := agenda_new()
        plan_ts := trace_new("cli_plan")
        plan_snap := a11y_observe_focused(&cfg)
        _ := overlay_build_from_snapshot(&plan_ov, &plan_snap)
        plan_pr := exec_run_plan(pstr, &cfg, &plan_st, &plan_ov, &plan_ag, &plan_ts)
        put "{\"ok\":" + ("true" if plan_pr.ok != 0 else "false") + ",\"steps_executed\":" + str(plan_pr.steps_executed) + ",\"reason\":\"" + pc_json_escape(plan_pr.reason) + "\"}"
        return 0 if plan_pr.ok != 0 else 1
    if cmd == "act":
        if sys_argc() < 2:
            put "Usage: cluster-pcdrive act <action> [--x N --y N --text S --key K]"
            return 1
        act_op := sys_arg(1)
        ax := to_int(sys_arg_get("--x", "0"))
        ay := to_int(sys_arg_get("--y", "0"))
        atxt := sys_arg_get("--text", "")
        akey := sys_arg_get("--key", "")
        act_st := safety_new()
        act_res := input_dispatch(&act_st, &cfg, act_op, ax, ay, atxt, akey)
        put "{\"ok\":" + ("true" if act_res.ok != 0 else "false") + ",\"action\":\"" + pc_json_escape(act_res.action) + "\",\"elapsed_us\":" + str(act_res.elapsed_us) + ",\"note\":\"" + pc_json_escape(act_res.note) + "\"}"
        return 0 if act_res.ok != 0 else 1
    if cmd == "mcp":
        hport := to_int(sys_arg_get("--port", "0"))
        if hport > 0:
            mcp_serve_http(&cfg, "127.0.0.1", hport)
        else:
            mcp_serve_stdio(&cfg)
        return 0
    _pc_print_help()
    return 1
