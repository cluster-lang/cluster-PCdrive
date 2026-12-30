// x11_ffi.cl — Direct C FFI to libX11.so.6, libXext.so.6 & libXtst.so.6
import core

extern fn XOpenDisplay(name: ptr) -> ptr
extern fn XCloseDisplay(d: ptr) -> int
extern fn XDefaultScreen(d: ptr) -> int
extern fn XRootWindow(d: ptr, scr: int) -> int
extern fn XDisplayWidth(d: ptr, scr: int) -> int
extern fn XDisplayHeight(d: ptr, scr: int) -> int
extern fn XFlush(d: ptr) -> int
extern fn XFree(p: ptr) -> int

extern fn XGetImage(d: ptr, drawable: int, x: int, y: int, w: int, h: int, plane_mask: int, fmt: int) -> ptr
extern fn XDestroyImage(img: ptr) -> int

extern fn XQueryPointer(d: ptr, w: int, root_ret: ptr, child_ret: ptr, rx: ptr, ry: ptr, wx: ptr, wy: ptr, mask: ptr) -> int
extern fn XQueryKeymap(d: ptr, keys_ret: ptr) -> int

extern fn XInternAtom(d: ptr, name: ptr, only_if_exists: int) -> int
extern fn XGetWindowProperty(d: ptr, w: int, prop: int, off: int, len: int, del: int, req_type: int, act_type: ptr, act_fmt: ptr, nitems: ptr, bytes_after: ptr, prop_ret: ptr) -> int
extern fn XGetInputFocus(d: ptr, focus_ret: ptr, revert_ret: ptr) -> int
extern fn XFetchName(d: ptr, w: int, name_ret: ptr) -> int
extern fn XGetGeometry(d: ptr, drawable: int, root_ret: ptr, x_ret: ptr, y_ret: ptr, w_ret: ptr, h_ret: ptr, bw_ret: ptr, depth_ret: ptr) -> int
extern fn XSetInputFocus(d: ptr, focus: int, revert_to: int, time: int) -> int
extern fn XMoveResizeWindow(d: ptr, w: int, x: int, y: int, width: int, height: int) -> int

extern fn XTestFakeMotionEvent(d: ptr, scr: int, x: int, y: int, delay: int) -> int
extern fn XTestFakeButtonEvent(d: ptr, btn: int, is_press: int, delay: int) -> int
extern fn XTestFakeKeyEvent(d: ptr, keycode: int, is_press: int, delay: int) -> int
extern fn XKeysymToKeycode(d: ptr, keysym: int) -> int
extern fn XStringToKeysym(s: ptr) -> int

extern fn XCreateSimpleWindow(d: ptr, parent: int, x: int, y: int, w: int, h: int, bw: int, border: int, bg: int) -> int
extern fn XMapRaised(d: ptr, w: int) -> int
extern fn XUnmapWindow(d: ptr, w: int) -> int
extern fn XDestroyWindow(d: ptr, w: int) -> int
extern fn XCreateGC(d: ptr, drawable: int, mask: int, vals: ptr) -> ptr
extern fn XFreeGC(d: ptr, gc: ptr) -> int
extern fn XSendEvent(d: ptr, w: int, propagate: int, event_mask: int, event_send: ptr) -> int
extern fn XSetForeground(d: ptr, gc: ptr, fg: int) -> int
extern fn XFillRectangle(d: ptr, drawable: int, gc: ptr, x: int, y: int, w: int, h: int) -> int
extern fn XDrawRectangle(d: ptr, drawable: int, gc: ptr, x: int, y: int, w: int, h: int) -> int
extern fn XDrawString(d: ptr, drawable: int, gc: ptr, x: int, y: int, s: ptr, len: int) -> int

extern fn XGetSelectionOwner(d: ptr, selection: int) -> int
extern fn XConvertSelection(d: ptr, selection: int, target: int, prop: int, requestor: int, time: int) -> int
extern fn XCheckTypedWindowEvent(d: ptr, w: int, event_type: int, ev_ret: ptr) -> int
extern fn XShapeCombineRectangles(d: ptr, dest: int, dest_kind: int, x_off: int, y_off: int, rects: ptr, n_rects: int, op: int, ordering: int) -> int

fn x11_cstr(s: string) -> ptr:
    n := string_length(s)
    b := mem_alloc(n + 1)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(b, i), byte_at(s, i))
        i = i + 1
    ptr_write_u8(ptr_add(b, n), 0)
    return b

fn x11_read_u32_le(p: ptr) -> int:
    b0 := ptr_read_u8(p) & 255
    b1 := ptr_read_u8(ptr_add(p, 1)) & 255
    b2 := ptr_read_u8(ptr_add(p, 2)) & 255
    b3 := ptr_read_u8(ptr_add(p, 3)) & 255
    return b0 + (b1 << 8) + (b2 << 16) + (b3 << 24)

fn x11_read_i32_le(p: ptr) -> int:
    v := x11_read_u32_le(p)
    if (v & 2147483648) != 0:
        return v - 4294967296
    return v

fn x11_read_u64_le(p: ptr) -> int:
    v := 0
    sh := 0
    i := 0
    while i < 8:
        v = v + ((ptr_read_u8(ptr_add(p, i)) & 255) << sh)
        sh = sh + 8
        i = i + 1
    return v

fn x11_is_esc_pressed() -> int:
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0: return 0
    km := mem_alloc(32)
    _ := XQueryKeymap(d, km)
    b1 := ptr_read_u8(ptr_add(km, 1)) & 255
    mem_free(km)
    _ := XCloseDisplay(d)
    if (b1 & 2) != 0: return 1
    return 0

fn x11_query_pointer() -> vector[int]:
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0: return [-1, -1]
    scr := XDefaultScreen(d)
    root := XRootWindow(d, scr)
    rr := mem_alloc(8)
    cr := mem_alloc(8)
    rx := mem_alloc(8)
    ry := mem_alloc(8)
    wx := mem_alloc(8)
    wy := mem_alloc(8)
    mk := mem_alloc(8)
    ok := XQueryPointer(d, root, rr, cr, rx, ry, wx, wy, mk)
    px := -1
    py := -1
    if ok != 0:
        px = x11_read_i32_le(rx)
        py = x11_read_i32_le(ry)
    mem_free(rr)
    mem_free(cr)
    mem_free(rx)
    mem_free(ry)
    mem_free(wx)
    mem_free(wy)
    mem_free(mk)
    _ := XCloseDisplay(d)
    return [px, py]
