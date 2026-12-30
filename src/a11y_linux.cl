// a11y_linux.cl — Native X11 Window Manager, AT-SPI2 D-Bus Walker & Target Verification
import std.sysutil
import std.fs
import core
import config
import x11_ffi
import atspi_dbus
import safety_gate
import platform
import platform_win
import platform_mac

model UiNode:
    id: int
    role: string
    name: string
    val: string
    x: int
    y: int
    w: int
    h: int
    visible: int
    showing: int
    focused: int
    interactive: int
    hash_id: string

model UiWindow:
    id: string
    title: string
    app: string
    x: int
    y: int
    w: int
    h: int
    focused: int

model BrowserTab:
    window_id: string
    browser: string
    title: string
    active: int

model UiSnapshot:
    window: UiWindow
    nodes: vector[UiNode]
    raw_count: int
    parse_us: int

fn _a11y_is_interactive_role(role: string) -> int:
    r := sys_str_lower(role)
    if r == "push button" or r == "button" or r == "btn": return 1
    if r == "text" or r == "entry" or r == "input" or r == "password text": return 1
    if r == "link" or r == "menu item" or r == "check box" or r == "radio button": return 1
    if r == "combo box" or r == "tab" or r == "page tab" or r == "toggle button": return 1
    if r == "slider" or r == "spin button" or r == "list item": return 1
    return 0

fn _a11y_short_role(role: string) -> string:
    r := sys_str_lower(role)
    if r == "push button" or r == "button": return "btn"
    if r == "password text": return "pwd"
    if r == "text" or r == "entry": return "input"
    if r == "menu item": return "menu"
    if r == "check box": return "chk"
    if r == "radio button": return "radio"
    if r == "combo box": return "select"
    if r == "page tab": return "tab"
    if r == "link": return "link"
    return r

fn a11y_node_hash(role: string, name: string, x: int, y: int, w: int, h: int) -> string:
    return pc_fnv1a64_str(role + "|" + name + "|" + str(x) + "," + str(y) + "," + str(w) + "x" + str(h))

fn a11y_wake_accessibility() -> int:
    rc := pc_exec_rc("dbus-send --session --dest=org.a11y.Bus /org/a11y/bus org.freedesktop.DBus.Properties.Set string:org.a11y.Status string:IsEnabled variant:boolean:true >/dev/null 2>&1 || true")
    return 1 if rc == 0 else 0

fn a11y_list_windows() -> vector[UiWindow]:
    wins: vector[UiWindow] = []
    os_nm := pc_detect_os()
    if os_nm == "windows":
        wraw := win_list_windows_tsv()
        if wraw != "":
            wlines := sys_str_split(wraw, "\n")
            wi := 0
            while wi < list_size(wlines):
                cols := sys_str_split(sys_str_trim(wlines[(wi)]), "|")
                if list_size(cols) >= 3:
                    list_push(wins, UiWindow(cols[(0)], cols[(1)], cols[(2)], 0, 0, 1920, 1080, 1 if wi == 0 else 0))
                wi = wi + 1
        if list_size(wins) == 0: list_push(wins, UiWindow("0x0", "Windows Desktop", "explorer", 0, 0, 1920, 1080, 1))
        return wins
    if os_nm == "macos":
        mraw := mac_list_windows_tsv()
        if mraw != "":
            mlines := sys_str_split(mraw, "\n")
            mi := 0
            while mi < list_size(mlines):
                cols := sys_str_split(sys_str_trim(mlines[(mi)]), "|")
                if list_size(cols) >= 2:
                    list_push(wins, UiWindow(str(mi + 1), cols[(1)], cols[(0)], 0, 0, 1920, 1080, 1 if mi == 0 else 0))
                mi = mi + 1
        if list_size(wins) == 0: list_push(wins, UiWindow("0x0", "macOS Desktop", "Finder", 0, 0, 1920, 1080, 1))
        return wins
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) != 0:
        scr := XDefaultScreen(d)
        root := XRootWindow(d, scr)
        atom_cl := XInternAtom(d, x11_cstr("_NET_CLIENT_LIST"), 1)
        atom_act := XInternAtom(d, x11_cstr("_NET_ACTIVE_WINDOW"), 1)
        act_wid := 0
        at := mem_alloc(8)
        af := mem_alloc(8)
        ni := mem_alloc(8)
        ba := mem_alloc(8)
        pr := mem_alloc(8)
        if atom_act != 0:
            if XGetWindowProperty(d, root, atom_act, 0, 1, 0, 0, at, af, ni, ba, pr) == 0:
                p_act := int_to_ptr(x11_read_u64_le(pr))
                if ptr_to_int(p_act) != 0:
                    if x11_read_u64_le(ni) > 0:
                        act_wid = x11_read_u64_le(p_act)
                    _ := XFree(p_act)
        if atom_cl != 0:
            if XGetWindowProperty(d, root, atom_cl, 0, 1024, 0, 0, at, af, ni, ba, pr) == 0:
                p_list := int_to_ptr(x11_read_u64_le(pr))
                cnt := x11_read_u64_le(ni)
                if ptr_to_int(p_list) != 0 and cnt > 0:
                    rr := mem_alloc(8)
                    xr := mem_alloc(8)
                    yr := mem_alloc(8)
                    wr := mem_alloc(8)
                    hr := mem_alloc(8)
                    bwr := mem_alloc(8)
                    dr := mem_alloc(8)
                    nr := mem_alloc(8)
                    i := 0
                    while i < cnt and i < 64:
                        wid := x11_read_u64_le(ptr_add(p_list, i * 8))
                        title := "Window"
                        if XFetchName(d, wid, nr) != 0:
                            np := int_to_ptr(x11_read_u64_le(nr))
                            if ptr_to_int(np) != 0:
                                title = cstr_to_str(np)
                                _ := XFree(np)
                        wx := 0
                        wy := 0
                        ww := 1280
                        wh := 800
                        if XGetGeometry(d, wid, rr, xr, yr, wr, hr, bwr, dr) != 0:
                            wx = x11_read_i32_le(xr)
                            wy = x11_read_i32_le(yr)
                            ww = x11_read_u32_le(wr)
                            wh = x11_read_u32_le(hr)
                        is_foc := 1 if wid == act_wid else 0
                        list_push(wins, UiWindow(str(wid), title, "x11", wx, wy, ww, wh, is_foc))
                        i = i + 1
                    mem_free(rr)
                    mem_free(xr)
                    mem_free(yr)
                    mem_free(wr)
                    mem_free(hr)
                    mem_free(bwr)
                    mem_free(dr)
                    mem_free(nr)
                    _ := XFree(p_list)
        mem_free(at)
        mem_free(af)
        mem_free(ni)
        mem_free(ba)
        mem_free(pr)
        _ := XCloseDisplay(d)

    if list_size(wins) == 0:
        list_push(wins, UiWindow("0x0", "Desktop", "linux-desktop", 0, 0, 1920, 1080, 1))
    return wins

fn a11y_manage_window(wid_str: string, op: string, x: int, y: int, w: int, h: int) -> int:
    wid := to_int(wid_str)
    if wid <= 0: return 0
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0: return 0
    if op == "focus":
        _ := XMapRaised(d, wid)
        _ := XSetInputFocus(d, wid, 1, 0)
    elif op == "move_resize":
        _ := XMoveResizeWindow(d, wid, x, y, w, h)
    _ := XFlush(d)
    _ := XCloseDisplay(d)
    return 1

fn a11y_window_at(px: int, py: int) -> UiWindow:
    wins := a11y_list_windows()
    i := list_size(wins) - 1
    while i >= 0:
        w := wins[(i)]
        if px >= w.x and px <= w.x + w.w and py >= w.y and py <= w.y + w.h:
            return w
        i = i - 1
    return wins[(0)]

fn a11y_discover_browser_tabs() -> vector[BrowserTab]:
    tabs: vector[BrowserTab] = []
    wins := a11y_list_windows()
    i := 0
    while i < list_size(wins):
        w := wins[(i)]
        lo := sys_str_lower(w.title)
        bname := ""
        if sys_str_find_from(lo, "google chrome", 0) >= 0 or sys_str_find_from(lo, "chromium", 0) >= 0: bname = "chrome"
        elif sys_str_find_from(lo, "firefox", 0) >= 0: bname = "firefox"
        elif sys_str_find_from(lo, "brave", 0) >= 0: bname = "brave"
        elif sys_str_find_from(lo, "microsoft edge", 0) >= 0: bname = "edge"
        elif sys_str_find_from(lo, "cluster-browser", 0) >= 0: bname = "cluster-browser"
        if bname != "":
            list_push(tabs, BrowserTab(w.id, bname, w.title, w.focused))
        i = i + 1
    return tabs

fn a11y_parse_tsv(win: UiWindow, tsv: string, max_nodes: int) -> UiSnapshot:
    t0 := pc_now_us()
    nodes: vector[UiNode] = []
    raw_cnt := 0
    lines := sys_str_split(tsv, "\n")
    nid := 1
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln != "":
            raw_cnt = raw_cnt + 1
            cols := sys_str_split(ln, "\t")
            if list_size(cols) >= 10:
                role := cols[(0)]
                name := cols[(1)]
                val := cols[(2)]
                nx := to_int(cols[(3)])
                ny := to_int(cols[(4)])
                nw := to_int(cols[(5)])
                nh := to_int(cols[(6)])
                vis := to_int(cols[(7)])
                shw := to_int(cols[(8)])
                foc := to_int(cols[(9)])
                inter := _a11y_is_interactive_role(role)
                if list_size(nodes) < max_nodes:
                    list_push(nodes, UiNode(nid, role, name, val, nx, ny, nw, nh, vis, shw, foc, inter, a11y_node_hash(role, name, nx, ny, nw, nh)))
                    nid = nid + 1
        i = i + 1
    return UiSnapshot(win, nodes, raw_cnt, pc_now_us() - t0)

fn a11y_observe_focused(&cfg: PcConfig) -> UiSnapshot:
    t0 := pc_now_us()
    wins := a11y_list_windows()
    win := wins[(0)]
    i := 0
    while i < list_size(wins):
        if wins[(i)].focused != 0:
            win = wins[(i)]
            break
        i = i + 1

    if safety_is_excluded_app(win.title) != 0:
        win.title = "[EXCLUDED_PRIVACY_APP]"
        return UiSnapshot(win, [], 0, pc_now_us() - t0)

    mock_tsv := pc_getenv("PCDRIVE_MOCK_TREE")
    if mock_tsv != "":
        return a11y_parse_tsv(win, mock_tsv, cfg.max_tree_nodes)

    os_nm := pc_detect_os()
    if os_nm == "windows":
        wtsv := win_uia_observe_tsv(cfg.max_tree_nodes)
        if wtsv != "": return a11y_parse_tsv(win, wtsv, cfg.max_tree_nodes)
        return UiSnapshot(win, [], 0, pc_now_us() - t0)
    if os_nm == "macos":
        mtsv := mac_ax_observe_tsv(cfg.max_tree_nodes)
        if mtsv != "": return a11y_parse_tsv(win, mtsv, cfg.max_tree_nodes)
        return UiSnapshot(win, [], 0, pc_now_us() - t0)

    disp := pc_getenv("DISPLAY")
    wdisp := pc_getenv("WAYLAND_DISPLAY")
    if disp == "" and wdisp == "":
        return UiSnapshot(win, [], 0, pc_now_us() - t0)

    _ := a11y_wake_accessibility()
    atspi_tsv := atspi_probe_live_tsv(cfg.max_tree_nodes)
    if atspi_tsv != "":
        return a11y_parse_tsv(win, atspi_tsv, cfg.max_tree_nodes)
    return UiSnapshot(win, [], 0, pc_now_us() - t0)

fn a11y_watch_focus_changed(prev_title: string) -> string:
    wins := a11y_list_windows()
    i := 0
    while i < list_size(wins):
        if wins[(i)].focused != 0:
            if wins[(i)].title != prev_title:
                return wins[(i)].title
            return ""
        i = i + 1
    return ""

fn a11y_verify_target(&snap: UiSnapshot, target_id: int, expected_hash: string) -> int:
    i := 0
    while i < list_size(snap.nodes):
        nd := snap.nodes[(i)]
        if nd.id == target_id:
            if nd.visible == 0 or nd.showing == 0 or nd.w <= 0 or nd.h <= 0:
                return 0
            if expected_hash != "" and nd.hash_id != expected_hash:
                return 0
            return 1
        i = i + 1
    return 0
