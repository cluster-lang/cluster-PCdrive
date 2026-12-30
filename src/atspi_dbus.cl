// atspi_dbus.cl — Direct libdbus-1.so.3 Scoped Recursive AT-SPI2 Descendant Tree Walker
import std.sysutil
import core
import config

extern fn dbus_bus_get(bus_type: int, err: ptr) -> ptr
extern fn dbus_connection_open(address: ptr, err: ptr) -> ptr
extern fn dbus_bus_register(conn: ptr, err: ptr) -> int
extern fn dbus_connection_unref(conn: ptr)
extern fn dbus_message_new_method_call(dest: ptr, path: ptr, iface: ptr, method: ptr) -> ptr
extern fn dbus_connection_send_with_reply_and_block(conn: ptr, msg: ptr, timeout_ms: int, err: ptr) -> ptr
extern fn dbus_message_unref(msg: ptr)
extern fn dbus_message_iter_init(msg: ptr, iter: ptr) -> int
extern fn dbus_message_iter_get_arg_type(iter: ptr) -> int
extern fn dbus_message_iter_get_basic(iter: ptr, val: ptr)
extern fn dbus_message_iter_recurse(iter: ptr, sub: ptr)
extern fn dbus_message_iter_next(iter: ptr) -> int
extern fn dbus_message_iter_init_append(msg: ptr, iter: ptr)
extern fn dbus_message_iter_append_basic(iter: ptr, arg_type: int, val: ptr) -> int
extern fn dbus_error_init(err: ptr)
extern fn dbus_error_free(err: ptr)

fn _dbus_cstr(s: string) -> ptr:
    n := string_length(s)
    b := mem_alloc(n + 1)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(b, i), byte_at(s, i))
        i = i + 1
    ptr_write_u8(ptr_add(b, n), 0)
    return b

fn _dbus_read_ptr(p: ptr) -> ptr:
    v := 0
    sh := 0
    i := 0
    while i < 8:
        v = v + ((ptr_read_u8(ptr_add(p, i)) & 255) << sh)
        sh = sh + 8
        i = i + 1
    return int_to_ptr(v)

fn _dbus_read_i32(p: ptr) -> int:
    b0 := ptr_read_u8(p) & 255
    b1 := ptr_read_u8(ptr_add(p, 1)) & 255
    b2 := ptr_read_u8(ptr_add(p, 2)) & 255
    b3 := ptr_read_u8(ptr_add(p, 3)) & 255
    v := b0 + (b1 << 8) + (b2 << 16) + (b3 << 24)
    if (v & 2147483648) != 0: return v - 4294967296
    return v

fn _dbus_write_ptr(p: ptr, val: ptr):
    v := ptr_to_int(val)
    i := 0
    while i < 8:
        ptr_write_u8(ptr_add(p, i), (v >> (i * 8)) & 255)
        i = i + 1

fn _dbus_write_u32(p: ptr, val: int):
    i := 0
    while i < 4:
        ptr_write_u8(ptr_add(p, i), (val >> (i * 8)) & 255)
        i = i + 1

fn atspi_get_bus_address() -> string:
    err := mem_alloc(64)
    dbus_error_init(err)
    conn := dbus_bus_get(0, err)
    if ptr_to_int(conn) == 0:
        dbus_error_free(err)
        mem_free(err)
        return ""
    d_dest := _dbus_cstr("org.a11y.Bus")
    d_path := _dbus_cstr("/org/a11y/bus")
    d_if := _dbus_cstr("org.a11y.Bus")
    d_meth := _dbus_cstr("GetAddress")
    msg := dbus_message_new_method_call(d_dest, d_path, d_if, d_meth)
    mem_free(d_dest)
    mem_free(d_path)
    mem_free(d_if)
    mem_free(d_meth)
    if ptr_to_int(msg) == 0:
        dbus_connection_unref(conn)
        dbus_error_free(err)
        mem_free(err)
        return ""
    rep := dbus_connection_send_with_reply_and_block(conn, msg, 400, int_to_ptr(0))
    dbus_message_unref(msg)
    addr := ""
    if ptr_to_int(rep) != 0:
        it := mem_alloc(128)
        if dbus_message_iter_init(rep, it) != 0:
            if dbus_message_iter_get_arg_type(it) == 115:
                sp := mem_alloc(8)
                dbus_message_iter_get_basic(it, sp)
                sptr := _dbus_read_ptr(sp)
                if ptr_to_int(sptr) != 0:
                    addr = cstr_to_str(sptr)
                mem_free(sp)
        mem_free(it)
        dbus_message_unref(rep)
    dbus_connection_unref(conn)
    dbus_error_free(err)
    mem_free(err)
    return addr

fn _atspi_call_str0(aconn: ptr, dest: string, path: string, iface: string, method: string) -> string:
    d1 := _dbus_cstr(dest)
    d2 := _dbus_cstr(path)
    d3 := _dbus_cstr(iface)
    d4 := _dbus_cstr(method)
    msg := dbus_message_new_method_call(d1, d2, d3, d4)
    mem_free(d1)
    mem_free(d2)
    mem_free(d3)
    mem_free(d4)
    if ptr_to_int(msg) == 0: return ""
    rep := dbus_connection_send_with_reply_and_block(aconn, msg, 120, int_to_ptr(0))
    dbus_message_unref(msg)
    out := ""
    if ptr_to_int(rep) != 0:
        it := mem_alloc(128)
        if dbus_message_iter_init(rep, it) != 0 and dbus_message_iter_get_arg_type(it) == 115:
            sp := mem_alloc(8)
            dbus_message_iter_get_basic(it, sp)
            sptr := _dbus_read_ptr(sp)
            if ptr_to_int(sptr) != 0: out = cstr_to_str(sptr)
            mem_free(sp)
        mem_free(it)
        dbus_message_unref(rep)
    return out

fn _atspi_get_name(aconn: ptr, dest: string, path: string) -> string:
    d1 := _dbus_cstr(dest)
    d2 := _dbus_cstr(path)
    d3 := _dbus_cstr("org.freedesktop.DBus.Properties")
    d4 := _dbus_cstr("Get")
    msg := dbus_message_new_method_call(d1, d2, d3, d4)
    mem_free(d1)
    mem_free(d2)
    mem_free(d3)
    mem_free(d4)
    if ptr_to_int(msg) == 0: return ""
    ait := mem_alloc(128)
    dbus_message_iter_init_append(msg, ait)
    s_if := _dbus_cstr("org.a11y.atspi.Accessible")
    s_pr := _dbus_cstr("Name")
    p1 := mem_alloc(8)
    p2 := mem_alloc(8)
    _dbus_write_ptr(p1, s_if)
    _dbus_write_ptr(p2, s_pr)
    _ := dbus_message_iter_append_basic(ait, 115, p1)
    _ := dbus_message_iter_append_basic(ait, 115, p2)
    mem_free(p1)
    mem_free(p2)
    mem_free(s_if)
    mem_free(s_pr)
    mem_free(ait)
    rep := dbus_connection_send_with_reply_and_block(aconn, msg, 120, int_to_ptr(0))
    dbus_message_unref(msg)
    out := ""
    if ptr_to_int(rep) != 0:
        it := mem_alloc(128)
        sub := mem_alloc(128)
        if dbus_message_iter_init(rep, it) != 0 and dbus_message_iter_get_arg_type(it) == 118:
            dbus_message_iter_recurse(it, sub)
            if dbus_message_iter_get_arg_type(sub) == 115:
                sp := mem_alloc(8)
                dbus_message_iter_get_basic(sub, sp)
                sptr := _dbus_read_ptr(sp)
                if ptr_to_int(sptr) != 0: out = cstr_to_str(sptr)
                mem_free(sp)
        mem_free(sub)
        mem_free(it)
        dbus_message_unref(rep)
    return out

fn _atspi_get_extents(aconn: ptr, dest: string, path: string) -> vector[int]:
    d1 := _dbus_cstr(dest)
    d2 := _dbus_cstr(path)
    d3 := _dbus_cstr("org.a11y.atspi.Component")
    d4 := _dbus_cstr("GetExtents")
    msg := dbus_message_new_method_call(d1, d2, d3, d4)
    mem_free(d1)
    mem_free(d2)
    mem_free(d3)
    mem_free(d4)
    if ptr_to_int(msg) == 0: return [0, 0, 0, 0]
    ait := mem_alloc(128)
    dbus_message_iter_init_append(msg, ait)
    cu := mem_alloc(4)
    _dbus_write_u32(cu, 0)
    _ := dbus_message_iter_append_basic(ait, 117, cu)
    mem_free(cu)
    mem_free(ait)
    rep := dbus_connection_send_with_reply_and_block(aconn, msg, 120, int_to_ptr(0))
    dbus_message_unref(msg)
    rx := 0
    ry := 0
    rw := 0
    rh := 0
    if ptr_to_int(rep) != 0:
        it := mem_alloc(128)
        sub := mem_alloc(128)
        if dbus_message_iter_init(rep, it) != 0 and dbus_message_iter_get_arg_type(it) == 114:
            dbus_message_iter_recurse(it, sub)
            ib := mem_alloc(4)
            if dbus_message_iter_get_arg_type(sub) == 105:
                dbus_message_iter_get_basic(sub, ib)
                rx = _dbus_read_i32(ib)
            if dbus_message_iter_next(sub) != 0 and dbus_message_iter_get_arg_type(sub) == 105:
                dbus_message_iter_get_basic(sub, ib)
                ry = _dbus_read_i32(ib)
            if dbus_message_iter_next(sub) != 0 and dbus_message_iter_get_arg_type(sub) == 105:
                dbus_message_iter_get_basic(sub, ib)
                rw = _dbus_read_i32(ib)
            if dbus_message_iter_next(sub) != 0 and dbus_message_iter_get_arg_type(sub) == 105:
                dbus_message_iter_get_basic(sub, ib)
                rh = _dbus_read_i32(ib)
            mem_free(ib)
        mem_free(sub)
        mem_free(it)
        dbus_message_unref(rep)
    return [rx, ry, rw, rh]

fn _atspi_get_children(aconn: ptr, dest: string, path: string, max_c: int) -> vector[string]:
    out: vector[string] = []
    d1 := _dbus_cstr(dest)
    d2 := _dbus_cstr(path)
    d3 := _dbus_cstr("org.a11y.atspi.Accessible")
    d4 := _dbus_cstr("GetChildren")
    msg := dbus_message_new_method_call(d1, d2, d3, d4)
    mem_free(d1)
    mem_free(d2)
    mem_free(d3)
    mem_free(d4)
    if ptr_to_int(msg) == 0: return out
    rep := dbus_connection_send_with_reply_and_block(aconn, msg, 180, int_to_ptr(0))
    dbus_message_unref(msg)
    if ptr_to_int(rep) != 0:
        it := mem_alloc(128)
        arr := mem_alloc(128)
        st_it := mem_alloc(128)
        if dbus_message_iter_init(rep, it) != 0 and dbus_message_iter_get_arg_type(it) == 97:
            dbus_message_iter_recurse(it, arr)
            cnt := 0
            while dbus_message_iter_get_arg_type(arr) == 114 and cnt < max_c:
                dbus_message_iter_recurse(arr, st_it)
                bn := ""
                op := ""
                if dbus_message_iter_get_arg_type(st_it) == 115:
                    sp1 := mem_alloc(8)
                    dbus_message_iter_get_basic(st_it, sp1)
                    p1 := _dbus_read_ptr(sp1)
                    if ptr_to_int(p1) != 0: bn = cstr_to_str(p1)
                    mem_free(sp1)
                if dbus_message_iter_next(st_it) != 0 and dbus_message_iter_get_arg_type(st_it) == 111:
                    sp2 := mem_alloc(8)
                    dbus_message_iter_get_basic(st_it, sp2)
                    p2 := _dbus_read_ptr(sp2)
                    if ptr_to_int(p2) != 0: op = cstr_to_str(p2)
                    mem_free(sp2)
                if bn != "" and op != "":
                    list_push(out, bn + "|" + op)
                    cnt = cnt + 1
                _ := dbus_message_iter_next(arr)
        mem_free(st_it)
        mem_free(arr)
        mem_free(it)
        dbus_message_unref(rep)
    return out

fn _atspi_walk_recursive(aconn: ptr, dest: string, path: string, depth: int, max_depth: int, max_nodes: int, &cnt_box: vector[int]) -> string:
    if depth > max_depth or cnt_box[(0)] >= max_nodes: return ""
    role := _atspi_call_str0(aconn, dest, path, "org.a11y.atspi.Accessible", "GetRoleName")
    name := _atspi_get_name(aconn, dest, path)
    ext := _atspi_get_extents(aconn, dest, path)
    out := ""
    if role != "" and (ext[(2)] > 0 or name != ""):
        clean_nm := sys_str_replace(sys_str_replace(name, "\t", " "), "\n", " ")
        out = out + role + "\t" + clean_nm + "\t\t" + str(ext[(0)]) + "\t" + str(ext[(1)]) + "\t" + str(ext[(2)]) + "\t" + str(ext[(3)]) + "\t1\t1\t0\n"
        cnt_box[(0)] = cnt_box[(0)] + 1
    if depth < max_depth and cnt_box[(0)] < max_nodes:
        kids := _atspi_get_children(aconn, dest, path, 32)
        ki := 0
        while ki < list_size(kids) and cnt_box[(0)] < max_nodes:
            k := kids[(ki)]
            bar := sys_str_find_from(k, "|", 0)
            if bar > 0:
                kd := substring(k, 0, bar)
                kp := substring(k, bar + 1, string_length(k) - bar - 1)
                out = out + _atspi_walk_recursive(aconn, kd, kp, depth + 1, max_depth, max_nodes, &cnt_box)
            ki = ki + 1
    return out

fn _atspi_app_matches(app_name: string, win_title: string, win_app: string) -> int:
    an := sys_str_lower(sys_str_trim(app_name))
    wt := sys_str_lower(sys_str_trim(win_title))
    wa := sys_str_lower(sys_str_trim(win_app))
    if an == "": return 0
    if wa != "" and (sys_str_find_from(wa, an, 0) >= 0 or sys_str_find_from(an, wa, 0) >= 0): return 1
    if wt != "" and (sys_str_find_from(wt, an, 0) >= 0 or sys_str_find_from(an, wt, 0) >= 0): return 1
    return 0

// Scoped AT-SPI2 probe: matches the focused window's app first, never returns an unrelated app's tree
fn atspi_probe_focused_tsv(win_title: string, win_app: string, max_nodes: int) -> string:
    addr := atspi_get_bus_address()
    if addr == "": return ""
    err := mem_alloc(64)
    dbus_error_init(err)
    ac := _dbus_cstr(addr)
    aconn := dbus_connection_open(ac, err)
    mem_free(ac)
    if ptr_to_int(aconn) == 0:
        dbus_error_free(err)
        mem_free(err)
        return ""
    _ := dbus_bus_register(aconn, err)

    apps := _atspi_get_children(aconn, "org.a11y.atspi.Registry", "/org/a11y/atspi/accessible/root", 32)
    out := ""
    cnt_box := [0]
    i := 0
    while i < list_size(apps) and cnt_box[(0)] < max_nodes:
        ap := apps[(i)]
        bar := sys_str_find_from(ap, "|", 0)
        if bar > 0:
            ad := substring(ap, 0, bar)
            ap_p := substring(ap, bar + 1, string_length(ap) - bar - 1)
            aname := _atspi_get_name(aconn, ad, ap_p)
            if _atspi_app_matches(aname, win_title, win_app) != 0:
                out = out + _atspi_walk_recursive(aconn, ad, ap_p, 0, 4, max_nodes, &cnt_box)
                if cnt_box[(0)] > 0: break
        i = i + 1
    dbus_connection_unref(aconn)
    dbus_error_free(err)
    mem_free(err)
    return out
