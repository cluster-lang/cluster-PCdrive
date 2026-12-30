// controller.cl — Autonomous Observe->Decide->Act->Settle->Verify Loop & RIL Executor
import std.sysutil
import core
import config
import cv_watch
import screen_cap
import a11y_linux
import token_compact
import safety_gate
import input_linux
import overlay
import agenda
import apps_linux
import browser_bridge
import byos
import ril
import guards
import trace_store

extern fn usleep(usec: int) -> int

fn controller_settle_wait(&cfg: PcConfig, max_ms: int) -> int:
    t0 := pc_now_ms()
    cw := cv_watcher_new(cfg.grid_w, cfg.grid_h)
    settled := 0
    iters := 0
    while (pc_now_ms() - t0) < max_ms and iters < 10:
        fr := cap_grab_x11_frame()
        if fr.ok == 0:
            cap_free_frame(&fr)
            break
        diff := cv_watch_step(&cw, fr.buf, fr.width, fr.height, fr.stride, cfg.diff_threshold)
        cap_free_frame(&fr)
        if iters > 0 and diff.changed == 0:
            settled = 1
            break
        _ := usleep(30000)
        iters = iters + 1
    cv_watcher_free(&cw)
    return settled

fn controller_exec_ril(ril_raw: string, &cfg: PcConfig, &st: SafetyState, &ov: OverlayState, &ag: AgendaState, &rg: ReflexGuard, &ts: TraceStore) -> string:
    steps := ril_parse_stream(ril_raw)
    if list_size(steps) == 0: return "empty_ril"
    last_status := "ok"
    i := 0
    while i < list_size(steps):
        sp := steps[(i)]
        if ag.cancelled != 0 or st.aborted != 0 or safety_check_esc_flag(&st, &cfg) != 0:
            input_emergency_release_all()
            return "aborted"
        if consent_requires_confirmation(&cfg, sp.verb, sp.target) != 0:
            trace_add(&ts, "consent_blocked", sp.verb, sp.target, 0, 0)
            return "consent_required:" + sp.target
        if reflex_guard_check(&rg, sp.verb + ":" + sp.target, 1) == 0:
            trace_add(&ts, "reflex_guard", sp.verb, "loop_detected", 0, 0)
            return "reflex_loop_abort"

        if sp.verb == "done":
            trace_add(&ts, "done", sp.target, "goal_complete", 1, 0)
            return "done:" + sp.target
        elif sp.verb == "stop":
            safety_abort(&st, "ril_stop")
            input_emergency_release_all()
            return "stopped"
        elif sp.verb == "noop" or sp.verb == "wait_speech":
            last_status = sp.verb
        elif sp.verb == "escalate":
            return "escalate:" + sp.target + ":" + sp.arg1
        elif sp.verb == "app":
            launched := apps_launch(sp.target)
            trace_add(&ts, "open_app", sp.target, launched, 1 if launched != "" else 0, 0)
        elif sp.verb == "open":
            md := browser_bridge_read_url(&cfg, sp.target)
            trace_add(&ts, "open_url", sp.target, "len=" + str(string_length(md)), 1, 0)
        elif sp.verb == "focus":
            wins := a11y_list_windows()
            wi := 0
            while wi < list_size(wins):
                if sys_str_find_from(sys_str_lower(wins[(wi)].title), sys_str_lower(sp.target), 0) >= 0:
                    _ := a11y_manage_window(wins[(wi)].id, "focus", 0, 0, 0, 0)
                    break
                wi = wi + 1
        elif sp.verb == "type":
            res := input_dispatch(&st, &cfg, "type", 0, 0, sp.target, "")
            trace_add(&ts, "type", sp.target, res.note, res.ok, res.elapsed_us)
        elif sp.verb == "key":
            res := input_dispatch(&st, &cfg, "press", 0, 0, "", sp.target)
            trace_add(&ts, "key", sp.target, res.note, res.ok, res.elapsed_us)
        elif sp.verb == "scroll":
            amt := to_int(sp.arg1) if sp.arg1 != "" else 3
            if sys_str_lower(sp.target) == "up": amt = 0 - amt
            res := input_dispatch(&st, &cfg, "scroll", 0, amt, "", "")
            trace_add(&ts, "scroll", sp.target, res.note, res.ok, res.elapsed_us)
        elif sp.verb == "click" or sp.verb == "dbl" or sp.verb == "rclick":
            act := "click"
            if sp.verb == "dbl": act = "double_click"
            elif sp.verb == "rclick": act = "right_click"
            tx := 0
            ty := 0
            if sys_str_starts(sp.target, "e") != 0 or sys_str_starts(sp.target, "#") != 0:
                bid := to_int(sys_str_replace(sys_str_replace(sp.target, "e", ""), "#", ""))
                bd := overlay_find_badge(&ov, bid)
                if bd.badge_id < 0: return "badge_not_found:" + sp.target
                tx = bd.cx
                ty = bd.cy
            else:
                xy := sys_str_split(sp.target, ",")
                if list_size(xy) >= 2:
                    tx = to_int(xy[(0)])
                    ty = to_int(xy[(1)])
            res := input_dispatch(&st, &cfg, act, tx, ty, "", "")
            trace_add(&ts, act, sp.target, res.note, res.ok, res.elapsed_us)
        i = i + 1
    _ := trace_save(&ts, &cfg)
    return last_status

fn controller_run(goal: string, max_turns: int, &cfg: PcConfig) -> string:
    st := safety_new()
    ov := overlay_new()
    ag := agenda_new()
    rg := reflex_guard_new(3)
    ts := trace_new(goal)
    agenda_start(&ag, goal)

    turn := 0
    while turn < max_turns:
        if ag.cancelled != 0 or st.aborted != 0: break
        snap := a11y_observe_focused(&cfg)
        _ := overlay_build_from_snapshot(&ov, &snap)
        comp := tc_compact_snapshot(&snap, &cfg)
        prompt := ril_system_prompt() + "\nGoal: " + goal + "\nScreen:\n" + comp.text
        reply := byos_invoke_prompt(&cfg, cfg.default_provider, prompt)
        if reply == "" or sys_str_find_from(reply, "provider_unavailable", 0) >= 0:
            _ := trace_save(&ts, &cfg)
            return reply
        status := controller_exec_ril(reply, &cfg, &st, &ov, &ag, &rg, &ts)
        if sys_str_starts(status, "done:") != 0 or status == "stopped" or status == "aborted":
            return status
        _ := controller_settle_wait(&cfg, cfg.quiescent_ms)
        turn = turn + 1
    _ := trace_save(&ts, &cfg)
    return "max_turns_reached"
