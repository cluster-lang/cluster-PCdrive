// input_linux.cl — Native X11 XTest + Direct /dev/uinput (Wayland) Input & LensGesture
import std.sysutil
import core
import config
import safety_gate
import x11_ffi
import platform
import platform_win
import platform_mac

extern fn access(path: ptr, mode: int) -> int
extern fn open(path: ptr, flags: int, mode: int) -> int
extern fn close(fd: int) -> int
extern fn write(fd: int, buf: ptr, n: int) -> int
extern fn ioctl(fd: int, req: int, arg: int) -> int
extern fn usleep(usec: int) -> int

model InputResult:
    ok: int
    action: string
    elapsed_us: int
    note: string

model LensGesture:
    mode: string
    x0: int
    y0: int
    x1: int
    y1: int

fn input_parse_lens_gesture(pts_x: vector[int], pts_y: vector[int]) -> LensGesture:
    n := list_size(pts_x)
    if n <= 1 or list_size(pts_y) != n:
        return LensGesture("dwell", 0, 0, 0, 0)
    min_x := pts_x[(0)]
    max_x := pts_x[(0)]
    min_y := pts_y[(0)]
    max_y := pts_y[(0)]
    i := 1
    while i < n:
        if pts_x[(i)] < min_x: min_x = pts_x[(i)]
        if pts_x[(i)] > max_x: max_x = pts_x[(i)]
        if pts_y[(i)] < min_y: min_y = pts_y[(i)]
        if pts_y[(i)] > max_y: max_y = pts_y[(i)]
        i = i + 1
    dx_end := pc_abs(pts_x[(n - 1)] - pts_x[(0)])
    dy_end := pc_abs(pts_y[(n - 1)] - pts_y[(0)])
    span_w := max_x - min_x
    span_h := max_y - min_y
    mode := "highlight"
    if dx_end < 25 and dy_end < 25 and span_w > 30 and span_h > 30:
        mode = "circle"
    elif span_w > 40 and span_h < 20:
        mode = "underline"
    return LensGesture(mode, min_x, min_y, max_x, max_y)

fn input_backend_probe() -> string:
    if pc_getenv("PCDRIVE_DRY_RUN") == "1":
        return "dry-run"
    os_nm := pc_detect_os()
    if os_nm == "windows": return "win32-sendinput"
    if os_nm == "macos": return "macos-cgevent"
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) != 0:
        _ := XCloseDisplay(d)
        return "x11-xtest"
    if pc_getenv("WAYLAND_DISPLAY") != "":
        up := x11_cstr("/dev/uinput")
        ok_u := access(up, 2)
        mem_free(up)
        if ok_u == 0: return "uinput-native"
        if pc_exec_rc("command -v ydotool >/dev/null 2>&1") == 0: return "ydotool"
        if pc_exec_rc("command -v wtype >/dev/null 2>&1") == 0: return "wtype"
    return "dry-run"

fn input_pointer_pos() -> vector[int]:
    return x11_query_pointer()

fn _uinput_write_event(fd: int, ev_type: int, code: int, value: int):
    // struct input_event (Linux x86_64): 16-byte timeval + u16 type + u16 code + s32 value = 24 bytes
    ev := mem_alloc(24)
    i := 0
    while i < 24:
        ptr_write_u8(ptr_add(ev, i), 0)
        i = i + 1
    ptr_write_u8(ptr_add(ev, 16), ev_type & 255)
    ptr_write_u8(ptr_add(ev, 17), (ev_type >> 8) & 255)
    ptr_write_u8(ptr_add(ev, 18), code & 255)
    ptr_write_u8(ptr_add(ev, 19), (code >> 8) & 255)
    ptr_write_u8(ptr_add(ev, 20), value & 255)
    ptr_write_u8(ptr_add(ev, 21), (value >> 8) & 255)
    ptr_write_u8(ptr_add(ev, 22), (value >> 16) & 255)
    ptr_write_u8(ptr_add(ev, 23), (value >> 24) & 255)
    _ := write(fd, ev, 24)
    mem_free(ev)

fn _uinput_dispatch(action: string, x: int, y: int) -> int:
    up := x11_cstr("/dev/uinput")
    // O_WRONLY | O_NONBLOCK = 1 | 2048 = 2049
    fd := open(up, 2049, 0)
    mem_free(up)
    if fd < 0: return 1
    // UI_SET_EVBIT=0x40045564, UI_SET_KEYBIT=0x40045565, UI_SET_RELBIT=0x40045566, UI_DEV_CREATE=0x5501
    _ := ioctl(fd, 1074025828, 1) // EV_KEY
    _ := ioctl(fd, 1074025828, 2) // EV_REL
    _ := ioctl(fd, 1074025829, 272) // BTN_LEFT
    _ := ioctl(fd, 1074025829, 273) // BTN_RIGHT
    _ := ioctl(fd, 1074025830, 0) // REL_X
    _ := ioctl(fd, 1074025830, 1) // REL_Y
    _ := ioctl(fd, 1074025830, 8) // REL_WHEEL
    // Minimal uinput_user_dev (1116 bytes)
    udev := mem_alloc(1120)
    zi := 0
    while zi < 1120:
        ptr_write_u8(ptr_add(udev, zi), 0)
        zi = zi + 1
    ptr_write_u8(udev, 112) // 'p'
    ptr_write_u8(ptr_add(udev, 1), 99) // 'c'
    _ := write(fd, udev, 1116)
    mem_free(udev)
    _ := ioctl(fd, 21761, 0) // UI_DEV_CREATE
    if action == "click":
        _uinput_write_event(fd, 1, 272, 1)
        _uinput_write_event(fd, 0, 0, 0)
        _uinput_write_event(fd, 1, 272, 0)
        _uinput_write_event(fd, 0, 0, 0)
    elif action == "move":
        _uinput_write_event(fd, 2, 0, x)
        _uinput_write_event(fd, 2, 1, y)
        _uinput_write_event(fd, 0, 0, 0)
    elif action == "scroll":
        _uinput_write_event(fd, 2, 8, -1 if y >= 0 else 1)
        _uinput_write_event(fd, 0, 0, 0)
    _ := ioctl(fd, 21762, 0) // UI_DEV_DESTROY
    _ := close(fd)
    return 0

fn _xtest_key_name(d: ptr, kname: string, is_press: int):
    kn := kname
    if kn == "enter" or kn == "Enter": kn = "Return"
    elif kn == "esc" or kn == "Esc": kn = "Escape"
    elif kn == "ctrl" or kn == "Ctrl": kn = "Control_L"
    elif kn == "alt" or kn == "Alt": kn = "Alt_L"
    elif kn == "shift" or kn == "Shift": kn = "Shift_L"
    elif kn == "super" or kn == "Super": kn = "Super_L"
    elif kn == "tab": kn = "Tab"
    elif kn == "space": kn = "space"
    cs := x11_cstr(kn)
    ks := XStringToKeysym(cs)
    mem_free(cs)
    if ks != 0:
        kc := XKeysymToKeycode(d, ks)
        if kc != 0:
            _ := XTestFakeKeyEvent(d, kc, is_press, 0)

fn _xtest_press_combo(d: ptr, combo: string):
    parts := sys_str_split(combo, "+")
    n := list_size(parts)
    i := 0
    while i < n:
        _xtest_key_name(d, sys_str_trim(parts[(i)]), 1)
        i = i + 1
    i = n - 1
    while i >= 0:
        _xtest_key_name(d, sys_str_trim(parts[(i)]), 0)
        i = i - 1

fn _xtest_type_ascii(d: ptr, txt: string):
    n := string_length(txt)
    has_non_ascii := 0
    ci := 0
    while ci < n:
        if (byte_at(txt, ci) & 255) >= 128:
            has_non_ascii = 1
            break
        ci = ci + 1
    if has_non_ascii != 0:
        rc := pc_exec_rc("printf %s " + pc_shell_quote(txt) + " | (xclip -selection clipboard 2>/dev/null || xsel -ib 2>/dev/null || wl-copy 2>/dev/null)")
        if rc == 0:
            _xtest_press_combo(d, "Control_L+v")
            return
    shift_cs := x11_cstr("Shift_L")
    shift_kc := XKeysymToKeycode(d, XStringToKeysym(shift_cs))
    mem_free(shift_cs)
    i := 0
    while i < n:
        b := byte_at(txt, i) & 255
        if b >= 128:
            i = i + 1
            continue
        need_shift := 0
        ks := b
        if b == 10: ks = 65293
        elif b == 9: ks = 65289
        elif b >= 65 and b <= 90: need_shift = 1
        elif b == 33 or b == 64 or b == 35 or b == 36 or b == 37 or b == 94 or b == 38 or b == 42 or b == 40 or b == 41 or b == 95 or b == 43 or b == 123 or b == 125 or b == 124 or b == 58 or b == 34 or b == 60 or b == 62 or b == 63 or b == 126:
            need_shift = 1
        kc := XKeysymToKeycode(d, ks)
        if kc != 0:
            if need_shift != 0 and shift_kc != 0: _ := XTestFakeKeyEvent(d, shift_kc, 1, 0)
            _ := XTestFakeKeyEvent(d, kc, 1, 0)
            _ := XTestFakeKeyEvent(d, kc, 0, 0)
            if need_shift != 0 and shift_kc != 0: _ := XTestFakeKeyEvent(d, shift_kc, 0, 0)
        i = i + 1

fn input_emergency_release_all():
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0: return
    _ := XTestFakeButtonEvent(d, 1, 0, 0)
    _ := XTestFakeButtonEvent(d, 2, 0, 0)
    _ := XTestFakeButtonEvent(d, 3, 0, 0)
    _xtest_key_name(d, "Shift_L", 0)
    _xtest_key_name(d, "Control_L", 0)
    _xtest_key_name(d, "Alt_L", 0)
    _xtest_key_name(d, "Super_L", 0)
    _ := XFlush(d)
    _ := XCloseDisplay(d)

fn _input_is_pointer_action(action: string) -> int:
    if action == "move" or action == "click" or action == "hover_click" or action == "double_click" or action == "right_click" or action == "middle_click" or action == "drag" or action == "drag_smooth":
        return 1
    return 0

fn _input_is_valid_action(action: string) -> int:
    if _input_is_pointer_action(action) != 0: return 1
    if action == "scroll" or action == "type" or action == "press" or action == "hotkey": return 1
    return 0

fn input_dispatch(&st: SafetyState, &cfg: PcConfig, action: string, x: int, y: int, text_arg: string, key_arg: string) -> InputResult:
    t0 := pc_now_us()
    if _input_is_valid_action(action) == 0:
        return InputResult(0, action, pc_now_us() - t0, "unknown_action:" + action)
    if safety_check_esc_flag(&st, &cfg) != 0:
        input_emergency_release_all()
        return InputResult(0, action, pc_now_us() - t0, "blocked:esc_emergency_stop")
    if safety_can_execute(&st, &cfg, action, text_arg) == 0:
        return InputResult(0, action, pc_now_us() - t0, "blocked:" + st.last_reason)

    bk := input_backend_probe()
    takeover_px := cfg.human_takeover_px
    if pc_getenv("PCDRIVE_HUMAN_TAKEOVER") == "0": takeover_px = 0
    if bk != "dry-run" and _input_is_pointer_action(action) != 0 and takeover_px > 0:
        pos := input_pointer_pos()
        if safety_check_human_takeover(&st, pos[(0)], pos[(1)], takeover_px) != 0:
            return InputResult(0, action, pc_now_us() - t0, "blocked:" + st.last_reason)

    st.locked = 1
    rc := 0
    ptr_target_x := x
    ptr_target_y := y
    if bk == "x11-xtest":
        d := XOpenDisplay(int_to_ptr(0))
        if ptr_to_int(d) == 0:
            st.locked = 0
            return InputResult(0, action, pc_now_us() - t0, "x11_open_failed")
        scr := XDefaultScreen(d)
        if action == "move":
            _ := XTestFakeMotionEvent(d, scr, x, y, 0)
        elif action == "click":
            _ := XTestFakeMotionEvent(d, scr, x, y, 0)
            _ := XTestFakeButtonEvent(d, 1, 1, 0)
            _ := XTestFakeButtonEvent(d, 1, 0, 0)
        elif action == "hover_click":
            _ := XTestFakeMotionEvent(d, scr, x, y, 0)
            _ := XFlush(d)
            _ := usleep(35000)
            _ := XTestFakeButtonEvent(d, 1, 1, 0)
            _ := XTestFakeButtonEvent(d, 1, 0, 0)
        elif action == "double_click":
            _ := XTestFakeMotionEvent(d, scr, x, y, 0)
            _ := XTestFakeButtonEvent(d, 1, 1, 0)
            _ := XTestFakeButtonEvent(d, 1, 0, 0)
            _ := XTestFakeButtonEvent(d, 1, 1, 0)
            _ := XTestFakeButtonEvent(d, 1, 0, 0)
        elif action == "right_click":
            _ := XTestFakeMotionEvent(d, scr, x, y, 0)
            _ := XTestFakeButtonEvent(d, 3, 1, 0)
            _ := XTestFakeButtonEvent(d, 3, 0, 0)
        elif action == "middle_click":
            _ := XTestFakeMotionEvent(d, scr, x, y, 0)
            _ := XTestFakeButtonEvent(d, 2, 1, 0)
            _ := XTestFakeButtonEvent(d, 2, 0, 0)
        elif action == "drag" or action == "drag_smooth":
            pts := sys_str_split(text_arg, ",")
            x2 := x + 100
            y2 := y
            if list_size(pts) >= 2:
                x2 = to_int(pts[(0)])
                y2 = to_int(pts[(1)])
            ptr_target_x = x2
            ptr_target_y = y2
            _ := XTestFakeMotionEvent(d, scr, x, y, 0)
            _ := XTestFakeButtonEvent(d, 1, 1, 0)
            if action == "drag_smooth":
                _ := XFlush(d)
                steps := 12
                si_d := 1
                while si_d <= steps:
                    ix := x + ((x2 - x) * si_d) / steps
                    iy := y + ((y2 - y) * si_d) / steps
                    _ := XTestFakeMotionEvent(d, scr, ix, iy, 0)
                    _ := XFlush(d)
                    _ := usleep(3000)
                    si_d = si_d + 1
            else:
                _ := XTestFakeMotionEvent(d, scr, x2, y2, 0)
            _ := XTestFakeButtonEvent(d, 1, 0, 0)
        elif action == "scroll":
            btn := 5 if y >= 0 else 4
            cnt := pc_abs(y)
            if cnt < 1: cnt = 3
            si := 0
            while si < cnt:
                _ := XTestFakeButtonEvent(d, btn, 1, 0)
                _ := XTestFakeButtonEvent(d, btn, 0, 0)
                si = si + 1
        elif action == "type":
            _xtest_type_ascii(d, text_arg)
        elif action == "press" or action == "hotkey":
            _xtest_press_combo(d, key_arg)
        _ := XFlush(d)
        _ := XCloseDisplay(d)
        if _input_is_pointer_action(action) != 0:
            pos_after := input_pointer_pos()
            if pos_after[(0)] >= 0 and pos_after[(1)] >= 0:
                safety_record_agent_ptr(&st, pos_after[(0)], pos_after[(1)])
            else:
                safety_record_agent_ptr(&st, ptr_target_x, ptr_target_y)
    elif bk == "win32-sendinput":
        rc = win_input_dispatch(action, x, y, text_arg, key_arg)
        if _input_is_pointer_action(action) != 0: safety_record_agent_ptr(&st, ptr_target_x, ptr_target_y)
    elif bk == "macos-cgevent":
        rc = mac_input_dispatch(action, x, y, text_arg, key_arg)
        if _input_is_pointer_action(action) != 0: safety_record_agent_ptr(&st, ptr_target_x, ptr_target_y)
    elif bk == "uinput-native":
        rc = _uinput_dispatch(action, x, y)
        if _input_is_pointer_action(action) != 0: safety_record_agent_ptr(&st, ptr_target_x, ptr_target_y)
    elif bk == "ydotool":
        if action == "click":
            rc = pc_exec_rc("ydotool mousemove --absolute -x " + str(x) + " -y " + str(y) + " && ydotool click 0xC0")
            safety_record_agent_ptr(&st, x, y)
        elif action == "type":
            rc = pc_exec_rc("ydotool type -- " + pc_shell_quote(text_arg))
    else:
        if _input_is_pointer_action(action) != 0:
            safety_record_agent_ptr(&st, ptr_target_x, ptr_target_y)

    st.locked = 0
    return InputResult(1 if rc == 0 else 0, action, pc_now_us() - t0, bk)
