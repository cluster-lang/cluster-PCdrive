// lens.cl — Native X11 Selection/Clipboard Reader (PRIMARY/CLIPBOARD) + Wayland Fallback
import std.sysutil
import core
import x11_ffi
import platform
import platform_win
import platform_mac

extern fn usleep(usec: int) -> int

fn _lens_x11_read_sel(sel_name: string) -> string:
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0: return ""
    cs_sel := x11_cstr(sel_name)
    atom_sel := XInternAtom(d, cs_sel, 0)
    mem_free(cs_sel)
    if atom_sel == 0 or XGetSelectionOwner(d, atom_sel) == 0:
        _ := XCloseDisplay(d)
        return ""

    scr := XDefaultScreen(d)
    root := XRootWindow(d, scr)
    win := XCreateSimpleWindow(d, root, 0, 0, 1, 1, 0, 0, 0)
    if win == 0:
        _ := XCloseDisplay(d)
        return ""
    cs_utf := x11_cstr("UTF8_STRING")
    atom_utf := XInternAtom(d, cs_utf, 0)
    mem_free(cs_utf)
    cs_prop := x11_cstr("PCDRIVE_SEL")
    atom_prop := XInternAtom(d, cs_prop, 0)
    mem_free(cs_prop)

    _ := XConvertSelection(d, atom_sel, atom_utf, atom_prop, win, 0)
    _ := XFlush(d)

    ev := mem_alloc(256)
    got := 0
    tries := 0
    while tries < 25:
        if XCheckTypedWindowEvent(d, win, 31, ev) != 0:
            got = 1
            break
        _ := usleep(5000)
        tries = tries + 1
    mem_free(ev)

    out := ""
    if got != 0:
        at := mem_alloc(8)
        af := mem_alloc(8)
        ni := mem_alloc(8)
        ba := mem_alloc(8)
        pr := mem_alloc(8)
        if XGetWindowProperty(d, win, atom_prop, 0, 4096, 1, 0, at, af, ni, ba, pr) == 0:
            p := int_to_ptr(x11_read_u64_le(pr))
            cnt := x11_read_u64_le(ni)
            if ptr_to_int(p) != 0 and cnt > 0:
                out = str_from_parts(p, cnt)
                _ := XFree(p)
        mem_free(at)
        mem_free(af)
        mem_free(ni)
        mem_free(ba)
        mem_free(pr)
    _ := XDestroyWindow(d, win)
    _ := XCloseDisplay(d)
    return sys_str_trim(out)

fn lens_read_selection() -> string:
    os_nm := pc_detect_os()
    if os_nm == "windows":
        ws := win_read_clipboard()
        if ws != "": return ws
    elif os_nm == "macos":
        ms := mac_read_clipboard()
        if ms != "": return ms
    if pc_getenv("WAYLAND_DISPLAY") != "":
        wp := sys_str_trim(pc_exec_capture("wl-paste --primary 2>/dev/null || wl-paste 2>/dev/null || true"))
        if wp != "": return wp
    if pc_getenv("DISPLAY") != "":
        p1 := _lens_x11_read_sel("PRIMARY")
        if p1 != "": return p1
        p2 := _lens_x11_read_sel("CLIPBOARD")
        if p2 != "": return p2
    mock_sel := pc_getenv("PCDRIVE_MOCK_LENS")
    if mock_sel != "": return mock_sel
    return ""
