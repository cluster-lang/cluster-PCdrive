// a11y_linux.cl — Cross-OS Window Manager (_NET_WM_NAME / WM_CLASS), Scoped AT-SPI2 & Target Verification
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
    _ := pc_exec_rc("dbus-send --session --dest=org.a11y.Bus /org/a11y/bus org.freedesktop.DBus.Properties.Set string:org.a11y.Status string:IsEnabled variant:boolean:true >/dev/null 2>&1 || true")
    _ := pc_exec_rc("dbus-send --session --dest=org.a11y.Bus /org/a11y/bus org.freedesktop.DBus.Properties.Set string:org.a11y.Status string:ScreenReaderEnabled variant:boolean:true >/dev/null 2>&1 || true")
    return 1

fn _x11_get_str_prop(d: ptr, wid: int, atom: int) -> string:
    if atom == 0: return ""
    at := mem_alloc(8)
    af := mem_alloc(8)
    ni := mem_alloc(8)
    ba := mem_alloc(8)
    pr := mem_alloc(8)
    res := ""
    if XGetWindowProperty(d, wid, atom, 0, 1024, 0, 0, at, af, ni, ba, pr) == 0:
        p := int_to_ptr(x11_read_u64_le(pr))
        cnt := x11_read_u64_le(ni)
        if ptr_to_int(p) != 0 and cnt > 0:
            // Replace embedded NULs (e.g. WM_CLASS) with space
            buf := mem_alloc(cnt + 1)
            i := 0
            while i < cnt:
                b := ptr_read_u8(ptr_add(p, i)) & 255
                ptr_write_u8(ptr_add(buf, i), 32 if b == 0 else b)
                i = i + 1
            ptr_write_u8(ptr_add(buf, cnt), 0)
            res = sys_str_trim(str_from_parts(buf, cnt))
            mem_free(buf)
            _ := XFree(p)
    mem_free(at)
    mem_free(af)
    mem_free(ni)
    mem_free(ba)
    mem_free(pr)
    return res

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
        cs_cl := x11_cstr("_NET_CLIENT_LIST")
        cs_act := x11_cstr("_NET_ACTIVE_WINDOW")
        cs_wm := x11_cstr("_NET_WM_NAME")
        cs_cls := x11_cstr("WM_CLASS")
        atom_cl := XInternAtom(d, cs_cl, 1)
        atom_act := XInternAtom(d, cs_act, 1)
        atom_wm := XInternAtom(d, cs_wm, 1)
        atom_cls := XInternAtom(d, cs_cls, 1)
        mem_free(cs_cl)
        mem_free(cs_act)
        mem_free(cs_wm)
        mem_free(cs_cls)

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
                        title := _x11_get_str_prop(d, wid, atom_wm)
                        if title == "":
                            if XFetchName(d, wid, nr) != 0:
                                np := int_to_ptr(x11_read_u64_le(nr))
                                if ptr_to_int(np) != 0:
                                    title = cstr_to_str(np)
                                    _ := XFree(np)
                        if title == "": title = "Window"
                        wapp := _x11_get_str_prop(d, wid, atom_cls)
                        if wapp == "": wapp = "x11"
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
                        list_push(wins, UiWindow(str(wid), title, wapp, wx, wy, ww, wh, is_foc))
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
        scr := XDefaultScreen(d)
        root := XRootWindow(d, scr)
        cs_act := x11_cstr("_NET_ACTIVE_WINDOW")
        atom_act := XInternAtom(d, cs_act, 0)
        mem_free(cs_act)
        if atom_act != 0:
            // XClientMessageEvent on x86_64: type@0, display@24, window@32, message_type@40, format@48, data.l[0]@56
            ev := mem_alloc(96)
            zi := 0
            while zi < 96:
                ptr_write_u8(ptr_add(ev, zi), 0)
                zi = zi + 1
            ptr_write_u8(ev, 33)
            ptr_write_u8(ptr_add(ev, 48), 32)
            ptr_write_u8(ptr_add(ev, 56), 2)
            d_int := ptr_to_int(d)
            bi := 0
            while bi < 8:
                ptr_write_u8(ptr_add(ev, 24 + bi), (d_int >> (bi * 8)) & 255)
                ptr_write_u8(ptr_add(ev, 32 + bi), (wid >> (bi * 8)) & 255)
                ptr_write_u8(ptr_add(ev, 40 + bi), (atom_act >> (bi * 8)) & 255)
                bi = bi + 1
            // SubstructureRedirectMask | SubstructureNotifyMask = 1572864
            _ := XSendEvent(d, root, 0, 1572864, ev)
            mem_free(ev)
        _ := XMapRaised(d, wid)
        _ := XSetInputFocus(d, wid, 1, 0)
    elif op == "move_resize":
        _ := XMoveResizeWindow(d, wid, x, y, w, h)
    _ := XFlush(d)
    _ := XCloseDisplay(d)
    return 1

fn a11y_focus_by_query(query: string) -> int:
    q := sys_str_lower(sys_str_trim(query))
    if q == "": return 0
    wins := a11y_list_windows()
    i := list_size(wins) - 1
    while i >= 0:
        w := wins[(i)]
        if sys_str_find_from(sys_str_lower(w.title), q, 0) >= 0 or sys_str_find_from(sys_str_lower(w.app), q, 0) >= 0:
            return a11y_manage_window(w.id, "focus", 0, 0, 0, 0)
        i = i - 1
    return 0

fn a11y_window_at(px: int, py: int) -> UiWindow:
    wins := a11y_list_windows()
    i := list_size(wins) - 1
    while i >= 0:
        w := wins[(i)]
        if px >= w.x and px <= w.x + w.w and py >= w.y and py <= w.y + w.h:
            return w
        i = i - 1
    return wins[(0)]

fn _cdp_json_field(obj: string, key: string) -> string:
    pat := "\"" + key + "\""
    p := sys_str_find_from(obj, pat, 0)
    if p < 0: return ""
    c := sys_str_find_from(obj, ":", p + string_length(pat))
    if c < 0: return ""
    q1 := sys_str_find_from(obj, "\"", c + 1)
    if q1 < 0: return ""
    q2 := sys_str_find_from(obj, "\"", q1 + 1)
    if q2 < 0: return ""
    return substring(obj, q1 + 1, q2 - q1 - 1)

fn a11y_discover_browser_tabs() -> vector[BrowserTab]:
    tabs: vector[BrowserTab] = []
    // Optional live CDP tab enumeration if Chrome/Edge remote-debugging port 9222 is open
    cdp_raw := pc_exec_capture("curl -fsS --max-time 0.12 http://127.0.0.1:9222/json/list 2>/dev/null || true")
    if sys_str_find_from(cdp_raw, "\"title\"", 0) >= 0:
        objs := sys_str_split(cdp_raw, "{")
        oi := 0
        while oi < list_size(objs):
            ob := objs[(oi)]
            tt := _cdp_json_field(ob, "type")
            if tt == "page":
                ttl := _cdp_json_field(ob, "title")
                url := _cdp_json_field(ob, "url")
                tid := _cdp_json_field(ob, "id")
                lbl := ttl + (" (" + url + ")" if url != "" else "")
                list_push(tabs, BrowserTab(tid if tid != "" else str(oi), "cdp", lbl, 1 if oi == 1 else 0))
            oi = oi + 1
    wins := a11y_list_windows()
    i := 0
    while i < list_size(wins):
        w := wins[(i)]
        lo := sys_str_lower(w.title + " " + w.app)
        bname := ""
        if sys_str_find_from(lo, "google-chrome", 0) >= 0 or sys_str_find_from(lo, "google chrome", 0) >= 0 or sys_str_find_from(lo, "chromium", 0) >= 0: bname = "chrome"
        elif sys_str_find_from(lo, "firefox", 0) >= 0: bname = "firefox"
        elif sys_str_find_from(lo, "brave", 0) >= 0: bname = "brave"
        elif sys_str_find_from(lo, "msedge", 0) >= 0 or sys_str_find_from(lo, "microsoft edge", 0) >= 0: bname = "edge"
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

    if safety_is_excluded_app(win.title + " " + win.app) != 0:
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
    atspi_tsv := atspi_probe_focused_tsv(win.title, win.app, cfg.max_tree_nodes)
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

fn a11y_recognize_json(query: string, &cfg: PcConfig) -> string:
    t0 := pc_now_us()
    ql := sys_str_lower(sys_str_trim(query))
    snap := a11y_observe_focused(&cfg)
    wins := a11y_list_windows()
    tabs := a11y_discover_browser_tabs()
    matches := "["
    cnt := 0

    ni := 0
    while ni < list_size(snap.nodes) and cnt < 12:
        nd := snap.nodes[(ni)]
        if nd.visible != 0 and nd.w > 0 and nd.h > 0:
            comb := sys_str_lower(nd.name + " " + nd.role + " " + nd.val)
            score := 0
            if ql == "" and nd.interactive != 0: score = 40
            elif ql != "" and sys_str_lower(nd.name) == ql: score = 100
            elif ql != "" and sys_str_find_from(comb, ql, 0) >= 0: score = 75 if nd.interactive != 0 else 50
            if score > 0:
                if cnt > 0: matches = matches + ","
                cx := nd.x + nd.w / 2
                cy := nd.y + nd.h / 2
                matches = matches + "{\"kind\":\"node\",\"score\":" + str(score) + ",\"target_id\":" + str(nd.id) + ",\"role\":\"" + pc_json_escape(_a11y_short_role(nd.role)) + "\",\"name\":\"" + pc_json_escape(nd.name) + "\",\"x\":" + str(cx) + ",\"y\":" + str(cy) + ",\"w\":" + str(nd.w) + ",\"h\":" + str(nd.h) + "}"
                cnt = cnt + 1
        ni = ni + 1

    wi := 0
    while wi < list_size(wins) and cnt < 16:
        w := wins[(wi)]
        wcomb := sys_str_lower(w.title + " " + w.app)
        if ql == "" or sys_str_find_from(wcomb, ql, 0) >= 0:
            if cnt > 0: matches = matches + ","
            matches = matches + "{\"kind\":\"window\",\"score\":70,\"id\":\"" + pc_json_escape(w.id) + "\",\"app\":\"" + pc_json_escape(w.app) + "\",\"title\":\"" + pc_json_escape(w.title) + "\",\"focused\":" + str(w.focused) + ",\"x\":" + str(w.x + w.w / 2) + ",\"y\":" + str(w.y + w.h / 2) + "}"
            cnt = cnt + 1
        wi = wi + 1

    ti := 0
    while ti < list_size(tabs) and cnt < 20:
        tb := tabs[(ti)]
        tcomb := sys_str_lower(tb.title + " " + tb.browser)
        if ql != "" and sys_str_find_from(tcomb, ql, 0) >= 0:
            if cnt > 0: matches = matches + ","
            matches = matches + "{\"kind\":\"tab\",\"score\":65,\"browser\":\"" + pc_json_escape(tb.browser) + "\",\"title\":\"" + pc_json_escape(tb.title) + "\",\"id\":\"" + pc_json_escape(tb.window_id) + "\"}"
            cnt = cnt + 1
        ti = ti + 1

    matches = matches + "]"
    el := pc_now_us() - t0
    return "{\"ok\":true,\"query\":\"" + pc_json_escape(query) + "\",\"elapsed_us\":" + str(el) + ",\"focused_window\":{\"title\":\"" + pc_json_escape(snap.window.title) + "\",\"app\":\"" + pc_json_escape(snap.window.app) + "\",\"x\":" + str(snap.window.x) + ",\"y\":" + str(snap.window.y) + ",\"w\":" + str(snap.window.w) + ",\"h\":" + str(snap.window.h) + "},\"match_count\":" + str(cnt) + ",\"matches\":" + matches + "}"
