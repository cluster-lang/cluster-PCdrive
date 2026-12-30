// overlay.cl — Numbered Badges, Click-Through XShape X11 Badges & Notch HUD
import std.fs
import std.sysutil
import core
import config
import a11y_linux
import x11_ffi

extern fn fork() -> int
extern fn kill(pid: int, sig: int) -> int
extern fn usleep(usec: int) -> int
extern fn _exit(code: int)

model NumberBadge:
    badge_id: int
    node_id: int
    role: string
    name: string
    cx: int
    cy: int
    hash_id: string

model OverlayState:
    visible: int
    notch_visible: int
    notch_mode: string
    tray_active: int
    badges: vector[NumberBadge]

fn overlay_new() -> OverlayState:
    return OverlayState(0, 1, "idle", 1, [])

fn overlay_set_notch(&ov: OverlayState, visible: int, mode: string):
    ov.notch_visible = visible
    if mode != "": ov.notch_mode = mode

fn overlay_build_from_snapshot(&ov: OverlayState, &snap: UiSnapshot) -> int:
    ov.badges = []
    bid := 1
    i := 0
    while i < list_size(snap.nodes):
        nd := snap.nodes[(i)]
        if nd.visible != 0 and nd.showing != 0 and nd.w > 0 and nd.h > 0 and nd.interactive != 0:
            list_push(ov.badges, NumberBadge(bid, nd.id, _a11y_short_role(nd.role), nd.name, nd.x + (nd.w / 2), nd.y + (nd.h / 2), nd.hash_id))
            bid = bid + 1
        i = i + 1
    ov.visible = 1
    return list_size(ov.badges)

fn overlay_find_badge(&ov: OverlayState, badge_id: int) -> NumberBadge:
    i := 0
    while i < list_size(ov.badges):
        b := ov.badges[(i)]
        if b.badge_id == badge_id:
            return b
        i = i + 1
    return NumberBadge(-1, -1, "", "", -1, -1, "")

fn overlay_format_compact(&ov: OverlayState) -> string:
    out := ""
    i := 0
    while i < list_size(ov.badges):
        b := ov.badges[(i)]
        out = out + "[" + str(b.badge_id) + "] " + b.role + " \"" + b.name + "\" @" + str(b.cx) + "," + str(b.cy) + "\n"
        i = i + 1
    return out

fn overlay_stop_hud(&cfg: PcConfig):
    pid_f := cfg.state_dir + "/overlay.pid"
    if path_exists(pid_f) != 0:
        pid := to_int(sys_str_trim(read_text(pid_f)))
        if pid > 0: _ := kill(pid, 15)
        _ := pc_exec_rc("rm -f " + pc_shell_quote(pid_f))

fn overlay_spawn_notch_x11(&ov: OverlayState, &cfg: PcConfig, label: string, duration_ms: int) -> int:
    if ov.notch_visible == 0: return 0
    overlay_stop_hud(&cfg)
    pid := fork()
    if pid != 0:
        if pid > 0:
            pc_ensure_state_dir(&cfg)
            _ := write_text(cfg.state_dir + "/overlay.pid", str(pid))
        return 1
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0: _exit(0)
    scr := XDefaultScreen(d)
    root := XRootWindow(d, scr)
    sw := XDisplayWidth(d, scr)
    nw := 240
    nh := 28
    nx := (sw - nw) / 2
    w := XCreateSimpleWindow(d, root, nx, 6, nw, nh, 1, 16777215, 1118481)
    if w != 0:
        _ := XShapeCombineRectangles(d, w, 2, 0, 0, int_to_ptr(0), 0, 0, 0)
        _ := XMapRaised(d, w)
        gc := XCreateGC(d, w, 0, int_to_ptr(0))
        if ptr_to_int(gc) != 0:
            _ := XSetForeground(d, gc, 16777215)
            txt := "PCdrive: " + ov.notch_mode + (" " + label if label != "" else "")
            cs := x11_cstr(txt)
            _ := XDrawString(d, w, gc, 14, 18, cs, string_length(txt))
            mem_free(cs)
            _ := XFreeGC(d, gc)
        _ := XFlush(d)
        if duration_ms > 0: _ := usleep(duration_ms * 1000)
        _ := XDestroyWindow(d, w)
    _ := XCloseDisplay(d)
    _exit(0)
    return 0

// Paint live click-through numbered badge pills (#1..#N) directly on the X11 desktop
fn overlay_spawn_badges_x11(&ov: OverlayState, &cfg: PcConfig, duration_ms: int) -> int:
    if list_size(ov.badges) == 0: return 0
    overlay_stop_hud(&cfg)
    pid := fork()
    if pid != 0:
        if pid > 0:
            pc_ensure_state_dir(&cfg)
            _ := write_text(cfg.state_dir + "/overlay.pid", str(pid))
        return 1
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0: _exit(0)
    scr := XDefaultScreen(d)
    root := XRootWindow(d, scr)
    wins: vector[int] = []
    i := 0
    while i < list_size(ov.badges) and i < 32:
        bd := ov.badges[(i)]
        lbl := "#" + str(bd.badge_id)
        bw := string_length(lbl) * 8 + 10
        bh := 18
        wx := pc_max(0, bd.cx - (bw / 2))
        wy := pc_max(0, bd.cy - (bh / 2))
        w := XCreateSimpleWindow(d, root, wx, wy, bw, bh, 1, 16777215, 14427686)
        if w != 0:
            _ := XShapeCombineRectangles(d, w, 2, 0, 0, int_to_ptr(0), 0, 0, 0)
            _ := XMapRaised(d, w)
            gc := XCreateGC(d, w, 0, int_to_ptr(0))
            if ptr_to_int(gc) != 0:
                _ := XSetForeground(d, gc, 16777215)
                cs := x11_cstr(lbl)
                _ := XDrawString(d, w, gc, 5, 13, cs, string_length(lbl))
                mem_free(cs)
                _ := XFreeGC(d, gc)
            list_push(wins, w)
        i = i + 1
    _ := XFlush(d)
    if duration_ms > 0: _ := usleep(duration_ms * 1000)
    j := 0
    while j < list_size(wins):
        _ := XDestroyWindow(d, wins[(j)])
        j = j + 1
    _ := XCloseDisplay(d)
    _exit(0)
    return 0
