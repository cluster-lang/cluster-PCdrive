// executor.cl — Real Plan Executor (desktop_run_plan), LensFlow & SteeringHub
import std.sysutil
import core
import config
import a11y_linux
import token_compact
import safety_gate
import input_linux
import overlay
import agenda
import lens
import trace_store

extern fn usleep(usec: int) -> int

model PlanRunResult:
    ok: int
    steps_executed: int
    steps_total: int
    failed_step: int
    reason: string
    elapsed_us: int

fn exec_run_plan(plan_str: string, &cfg: PcConfig, &st: SafetyState, &ov: OverlayState, &ag: AgendaState, &ts: TraceStore) -> PlanRunResult:
    t0 := pc_now_us()
    raw_steps := sys_str_split(plan_str, ";")
    steps: vector[string] = []
    i := 0
    while i < list_size(raw_steps):
        s := sys_str_trim(raw_steps[(i)])
        if s != "": list_push(steps, s)
        i = i + 1

    total := list_size(steps)
    done := 0
    agenda_start(&ag, "run_plan")

    j := 0
    while j < total:
        if ag.cancelled != 0 or st.aborted != 0 or safety_check_esc_flag(&st, &cfg) != 0:
            trace_add(&ts, "plan_abort", "step_" + str(j + 1), "cancelled_or_aborted", 0, pc_now_us() - t0)
            return PlanRunResult(0, done, total, j + 1, "aborted", pc_now_us() - t0)
        if ag.paused != 0:
            return PlanRunResult(0, done, total, j + 1, "paused_by_steering", pc_now_us() - t0)

        step := steps[(j)]
        col := sys_str_find_from(step, ":", 0)
        op := step
        arg := ""
        if col >= 0:
            op = sys_str_trim(substring(step, 0, col))
            arg = sys_str_trim(substring(step, col + 1, string_length(step) - col - 1))

        if op == "click_badge" or (op == "click" and sys_str_starts(arg, "#") != 0):
            bid := to_int(sys_str_replace(arg, "#", ""))
            bd := overlay_find_badge(&ov, bid)
            if bd.badge_id < 0:
                trace_add(&ts, op, arg, "badge_not_found", 0, 0)
                return PlanRunResult(0, done, total, j + 1, "badge_not_found:" + arg, pc_now_us() - t0)
            res := input_dispatch(&st, &cfg, "click", bd.cx, bd.cy, "", "")
            trace_add(&ts, "click_badge", arg, res.note, res.ok, res.elapsed_us)
            if res.ok == 0:
                return PlanRunResult(0, done, total, j + 1, res.note, pc_now_us() - t0)
        elif op == "click" or op == "hover_click" or op == "move" or op == "double_click" or op == "right_click":
            xy := sys_str_split(arg, ",")
            if list_size(xy) < 2:
                return PlanRunResult(0, done, total, j + 1, "invalid_xy:" + arg, pc_now_us() - t0)
            res := input_dispatch(&st, &cfg, op, to_int(xy[(0)]), to_int(xy[(1)]), "", "")
            trace_add(&ts, op, arg, res.note, res.ok, res.elapsed_us)
            if res.ok == 0:
                return PlanRunResult(0, done, total, j + 1, res.note, pc_now_us() - t0)
        elif op == "scroll":
            sdy := to_int(arg)
            if sdy == 0: sdy = 3
            res := input_dispatch(&st, &cfg, "scroll", 0, sdy, "", "")
            trace_add(&ts, op, arg, res.note, res.ok, res.elapsed_us)
            if res.ok == 0:
                return PlanRunResult(0, done, total, j + 1, res.note, pc_now_us() - t0)
        elif op == "wait":
            wms := to_int(arg)
            if wms > 0:
                if wms > 10000: wms = 10000
                _ := usleep(wms * 1000)
            trace_add(&ts, "wait", arg, "ok", 1, wms * 1000)
        elif op == "focus_window":
            ok_fw := a11y_focus_by_query(arg)
            trace_add(&ts, "focus_window", arg, "ok" if ok_fw != 0 else "not_found", ok_fw, 0)
            if ok_fw == 0:
                return PlanRunResult(0, done, total, j + 1, "focus_window_not_found:" + arg, pc_now_us() - t0)
        elif op == "type":
            res := input_dispatch(&st, &cfg, op, 0, 0, arg, "")
            trace_add(&ts, op, arg, res.note, res.ok, res.elapsed_us)
            if res.ok == 0:
                return PlanRunResult(0, done, total, j + 1, res.note, pc_now_us() - t0)
        elif op == "press" or op == "hotkey":
            res := input_dispatch(&st, &cfg, op, 0, 0, "", arg)
            trace_add(&ts, op, arg, res.note, res.ok, res.elapsed_us)
            if res.ok == 0:
                return PlanRunResult(0, done, total, j + 1, res.note, pc_now_us() - t0)
        elif op == "assert_window":
            snap := a11y_observe_focused(&cfg)
            if sys_str_find_from(sys_str_lower(snap.window.title), sys_str_lower(arg), 0) < 0:
                trace_add(&ts, "assert_window", arg, "mismatch:" + snap.window.title, 0, 0)
                return PlanRunResult(0, done, total, j + 1, "assert_window_failed:" + arg, pc_now_us() - t0)
            trace_add(&ts, "assert_window", arg, "matched", 1, snap.parse_us)
        else:
            return PlanRunResult(0, done, total, j + 1, "unknown_op:" + op, pc_now_us() - t0)
        done = done + 1
        j = j + 1

    _ := trace_save(&ts, &cfg)
    return PlanRunResult(1, done, total, 0, "ok", pc_now_us() - t0)

fn lens_flow_classify(sel_text: string) -> string:
    lo := sys_str_lower(sel_text)
    if sys_str_starts(lo, "http://") != 0 or sys_str_starts(lo, "https://") != 0:
        return "browse_url"
    if sys_str_find_from(lo, "error:", 0) >= 0 or sys_str_find_from(lo, "exception", 0) >= 0 or sys_str_find_from(lo, "panic", 0) >= 0:
        return "diagnose_error"
    if string_length(sel_text) > 240:
        return "summarize"
    return "explain"
