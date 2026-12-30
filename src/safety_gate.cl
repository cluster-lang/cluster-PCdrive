// safety_gate.cl — Single Desktop Execution Gate, Esc Abort, Resumable Human-Takeover & Policy
import std.sysutil
import std.fs
import core
import config
import x11_ffi

model SafetyState:
    aborted: int
    human_takeover: int
    last_ptr_x: int
    last_ptr_y: int
    locked: int
    last_reason: string

fn safety_new() -> SafetyState:
    return SafetyState(0, 0, -1, -1, 0, "")

fn safety_is_destructive_text(txt: string) -> int:
    lo := sys_str_lower(txt)
    if sys_str_find_from(lo, "rm -rf", 0) >= 0: return 1
    if sys_str_find_from(lo, "mkfs", 0) >= 0: return 1
    if sys_str_find_from(lo, "dd if=", 0) >= 0: return 1
    if sys_str_find_from(lo, ":(){ :|:& };:", 0) >= 0: return 1
    if sys_str_find_from(lo, "shutdown", 0) >= 0 or sys_str_find_from(lo, "reboot", 0) >= 0: return 1
    return 0

fn safety_is_excluded_app(app_or_title: string) -> int:
    lo := sys_str_lower(app_or_title)
    if sys_str_find_from(lo, "keepass", 0) >= 0: return 1
    if sys_str_find_from(lo, "1password", 0) >= 0: return 1
    if sys_str_find_from(lo, "bitwarden", 0) >= 0: return 1
    if sys_str_find_from(lo, "seahorse", 0) >= 0: return 1
    return 0

fn safety_check_esc_flag(&st: SafetyState, &cfg: PcConfig) -> int:
    flag_p := cfg.state_dir + "/abort.flag"
    if path_exists(flag_p) != 0:
        st.aborted = 1
        st.last_reason = "esc_emergency_stop"
        return 1
    if x11_is_esc_pressed() != 0:
        st.aborted = 1
        st.last_reason = "hw_esc_emergency_stop"
        return 1
    return 0

fn safety_check_human_takeover(&st: SafetyState, cur_x: int, cur_y: int, thresh_px: int) -> int:
    if thresh_px <= 0: return 0
    if st.last_ptr_x >= 0 and st.last_ptr_y >= 0 and cur_x >= 0 and cur_y >= 0:
        dx := pc_abs(cur_x - st.last_ptr_x)
        dy := pc_abs(cur_y - st.last_ptr_y)
        if dx > thresh_px or dy > thresh_px:
            st.human_takeover = 1
            st.last_reason = "human_pointer_takeover"
            return 1
    return 0

fn safety_record_agent_ptr(&st: SafetyState, x: int, y: int):
    st.last_ptr_x = x
    st.last_ptr_y = y

fn safety_abort(&st: SafetyState, reason: string):
    st.aborted = 1
    st.last_reason = reason

fn safety_clear_abort_flag(&cfg: PcConfig):
    flag_p := cfg.state_dir + "/abort.flag"
    if path_exists(flag_p) != 0:
        _ := pc_exec_rc("rm -f " + pc_shell_quote(flag_p))

fn safety_reset(&st: SafetyState):
    st.aborted = 0
    st.human_takeover = 0
    st.last_ptr_x = -1
    st.last_ptr_y = -1
    st.locked = 0
    st.last_reason = ""

fn safety_reset_with_cfg(&st: SafetyState, &cfg: PcConfig):
    safety_clear_abort_flag(&cfg)
    safety_reset(&st)

fn safety_can_execute(&st: SafetyState, &cfg: PcConfig, action_kind: string, text_arg: string) -> int:
    if st.aborted != 0:
        st.last_reason = "aborted"
        return 0
    if st.human_takeover != 0:
        st.last_reason = "human_takeover_paused"
        return 0
    if st.locked != 0:
        st.last_reason = "execution_gate_busy"
        return 0
    if cfg.confirm_destructive != 0 and action_kind == "type" and safety_is_destructive_text(text_arg) != 0:
        st.last_reason = "destructive_text_blocked"
        return 0
    return 1
