// screen_cap.cl — Zero-CLI X11 XGetImage Capture, Dirty-Rect Crop & Pure-Cluster PNG/Base64
import std.fs
import std.sysutil
import core
import x11_ffi

extern fn fopen(path: ptr, mode: ptr) -> ptr
extern fn fclose(fp: ptr) -> int
extern fn fwrite(buf: ptr, sz: int, cnt: int, fp: ptr) -> int

model CaptureFrame:
    ok: int
    width: int
    height: int
    stride: int
    buf: ptr
    backend: string
    capture_us: int

fn cap_free_frame(&f: CaptureFrame):
    if ptr_to_int(f.buf) != 0:
        mem_free(f.buf)
        f.buf = int_to_ptr(0)
    f.ok = 0

fn cap_alloc_synthetic(w: int, h: int, fill_r: int, fill_g: int, fill_b: int) -> CaptureFrame:
    t0 := pc_now_us()
    stride := w * 4
    sz := stride * h
    buf := mem_alloc(sz)
    i := 0
    while i < sz:
        ptr_write_u8(ptr_add(buf, i), fill_b & 255)
        ptr_write_u8(ptr_add(buf, i + 1), fill_g & 255)
        ptr_write_u8(ptr_add(buf, i + 2), fill_r & 255)
        ptr_write_u8(ptr_add(buf, i + 3), 255)
        i = i + 4
    return CaptureFrame(1, w, h, stride, buf, "synthetic", pc_now_us() - t0)

fn cap_backend_probe() -> string:
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) != 0:
        _ := XCloseDisplay(d)
        return "x11-native:" + pc_getenv("DISPLAY")
    wdisp := pc_getenv("WAYLAND_DISPLAY")
    if wdisp != "": return "wayland:" + wdisp
    return "headless"

fn cap_grab_x11_frame() -> CaptureFrame:
    t0 := pc_now_us()
    d := XOpenDisplay(int_to_ptr(0))
    if ptr_to_int(d) == 0:
        return CaptureFrame(0, 0, 0, 0, int_to_ptr(0), "headless", pc_now_us() - t0)
    scr := XDefaultScreen(d)
    root := XRootWindow(d, scr)
    w := XDisplayWidth(d, scr)
    h := XDisplayHeight(d, scr)
    if w <= 0 or h <= 0:
        _ := XCloseDisplay(d)
        return CaptureFrame(0, 0, 0, 0, int_to_ptr(0), "x11-empty", pc_now_us() - t0)
    img := XGetImage(d, root, 0, 0, w, h, -1, 2)
    if ptr_to_int(img) == 0:
        _ := XCloseDisplay(d)
        return CaptureFrame(0, 0, 0, 0, int_to_ptr(0), "x11-getimage-fail", pc_now_us() - t0)

    data_ptr := int_to_ptr(x11_read_u64_le(ptr_add(img, 16)))
    bpl := x11_read_i32_le(ptr_add(img, 44))
    stride := w * 4
    if bpl <= 0: bpl = stride
    buf := mem_alloc(stride * h)
    yy := 0
    while yy < h:
        src_row := ptr_add(data_ptr, yy * bpl)
        dst_row := ptr_add(buf, yy * stride)
        xx := 0
        while xx < stride:
            ptr_write_u8(ptr_add(dst_row, xx), ptr_read_u8(ptr_add(src_row, xx)))
            xx = xx + 1
        yy = yy + 1
    _ := XDestroyImage(img)
    _ := XCloseDisplay(d)
    return CaptureFrame(1, w, h, stride, buf, "x11-native", pc_now_us() - t0)

fn cap_save_cropped_ppm(&f: CaptureFrame, cx: int, cy: int, cw: int, ch: int, out_ppm: string) -> int:
    if f.ok == 0 or ptr_to_int(f.buf) == 0: return 0
    x0 := pc_max(0, cx)
    y0 := pc_max(0, cy)
    x1 := pc_min(f.width, x0 + cw)
    y1 := pc_min(f.height, y0 + ch)
    rw := x1 - x0
    rh := y1 - y0
    if rw <= 0 or rh <= 0: return 0

    hdr := "P6\n" + str(rw) + " " + str(rh) + "\n255\n"
    pb := x11_cstr(out_ppm)
    mb := x11_cstr("wb")
    fp := fopen(pb, mb)
    mem_free(pb)
    mem_free(mb)
    if ptr_to_int(fp) == 0: return 0

    hb := mem_alloc(string_length(hdr))
    hi := 0
    while hi < string_length(hdr):
        ptr_write_u8(ptr_add(hb, hi), byte_at(hdr, hi))
        hi = hi + 1
    _ := fwrite(hb, 1, string_length(hdr), fp)
    mem_free(hb)

    row := mem_alloc(rw * 3)
    yy := y0
    while yy < y1:
        xx := x0
        oi := 0
        while xx < x1:
            off := yy * f.stride + xx * 4
            b := ptr_read_u8(ptr_add(f.buf, off))
            g := ptr_read_u8(ptr_add(f.buf, off + 1))
            r := ptr_read_u8(ptr_add(f.buf, off + 2))
            ptr_write_u8(ptr_add(row, oi), r)
            ptr_write_u8(ptr_add(row, oi + 1), g)
            ptr_write_u8(ptr_add(row, oi + 2), b)
            oi = oi + 3
            xx = xx + 1
        _ := fwrite(row, 1, rw * 3, fp)
        yy = yy + 1
    mem_free(row)
    _ := fclose(fp)
    return 1

fn _cap_crc32(buf: ptr, len: int) -> int:
    crc := 4294967295
    i := 0
    while i < len:
        crc = crc ^ (ptr_read_u8(ptr_add(buf, i)) & 255)
        k := 0
        while k < 8:
            if (crc & 1) != 0:
                crc = (crc >> 1) ^ 3988292384
            else:
                crc = crc >> 1
            k = k + 1
        i = i + 1
    return (crc ^ 4294967295) & 4294967295

fn _cap_write_be32(p: ptr, v: int):
    ptr_write_u8(p, (v >> 24) & 255)
    ptr_write_u8(ptr_add(p, 1), (v >> 16) & 255)
    ptr_write_u8(ptr_add(p, 2), (v >> 8) & 255)
    ptr_write_u8(ptr_add(p, 3), v & 255)

fn _cap_base64_encode(buf: ptr, len: int) -> string:
    tbl := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    out_len := ((len + 2) / 3) * 4
    out := mem_alloc(out_len + 4)
    oi := 0
    i := 0
    while i < len:
        b0 := ptr_read_u8(ptr_add(buf, i)) & 255
        b1 := ptr_read_u8(ptr_add(buf, i + 1)) & 255 if i + 1 < len else 0
        b2 := ptr_read_u8(ptr_add(buf, i + 2)) & 255 if i + 2 < len else 0
        n := (b0 << 16) + (b1 << 8) + b2
        ptr_write_u8(ptr_add(out, oi), byte_at(tbl, (n >> 18) & 63))
        ptr_write_u8(ptr_add(out, oi + 1), byte_at(tbl, (n >> 12) & 63))
        ptr_write_u8(ptr_add(out, oi + 2), byte_at(tbl, (n >> 6) & 63) if i + 1 < len else 61)
        ptr_write_u8(ptr_add(out, oi + 3), byte_at(tbl, n & 63) if i + 2 < len else 61)
        oi = oi + 4
        i = i + 3
    res := str_from_parts(out, oi)
    mem_free(out)
    return res

fn cap_encode_png_base64(&f: CaptureFrame, cx: int, cy: int, cw: int, ch: int) -> string:
    if f.ok == 0 or ptr_to_int(f.buf) == 0: return ""
    x0 := pc_max(0, cx)
    y0 := pc_max(0, cy)
    x1 := pc_min(f.width, x0 + cw)
    y1 := pc_min(f.height, y0 + ch)
    rw := x1 - x0
    rh := y1 - y0
    if rw <= 0 or rh <= 0: return ""

    raw_row := 1 + rw * 3
    raw_sz := raw_row * rh
    raw := mem_alloc(raw_sz)
    s1 := 1
    s2 := 0
    yy := 0
    while yy < rh:
        row_off := yy * raw_row
        ptr_write_u8(ptr_add(raw, row_off), 0)
        s1 = (s1 + 0) % 65521
        s2 = (s2 + s1) % 65521
        xx := 0
        while xx < rw:
            soff := (y0 + yy) * f.stride + (x0 + xx) * 4
            b := ptr_read_u8(ptr_add(f.buf, soff)) & 255
            g := ptr_read_u8(ptr_add(f.buf, soff + 1)) & 255
            r := ptr_read_u8(ptr_add(f.buf, soff + 2)) & 255
            doff := row_off + 1 + xx * 3
            ptr_write_u8(ptr_add(raw, doff), r)
            ptr_write_u8(ptr_add(raw, doff + 1), g)
            ptr_write_u8(ptr_add(raw, doff + 2), b)
            s1 = (s1 + r) % 65521
            s2 = (s2 + s1) % 65521
            s1 = (s1 + g) % 65521
            s2 = (s2 + s1) % 65521
            s1 = (s1 + b) % 65521
            s2 = (s2 + s1) % 65521
            xx = xx + 1
        yy = yy + 1
    adler := ((s2 << 16) + s1) & 4294967295

    blocks := (raw_sz + 65534) / 65535
    if blocks < 1: blocks = 1
    idat_payload := 2 + raw_sz + blocks * 5 + 4
    png_sz := 8 + 25 + (12 + idat_payload) + 12
    png := mem_alloc(png_sz)
    p := 0
    sig := [137, 80, 78, 71, 13, 10, 26, 10]
    si := 0
    while si < 8:
        ptr_write_u8(ptr_add(png, p + si), sig[(si)])
        si = si + 1
    p = p + 8

    _cap_write_be32(ptr_add(png, p), 13)
    ptr_write_u8(ptr_add(png, p + 4), 73)
    ptr_write_u8(ptr_add(png, p + 5), 72)
    ptr_write_u8(ptr_add(png, p + 6), 68)
    ptr_write_u8(ptr_add(png, p + 7), 82)
    _cap_write_be32(ptr_add(png, p + 8), rw)
    _cap_write_be32(ptr_add(png, p + 12), rh)
    ptr_write_u8(ptr_add(png, p + 16), 8)
    ptr_write_u8(ptr_add(png, p + 17), 2)
    ptr_write_u8(ptr_add(png, p + 18), 0)
    ptr_write_u8(ptr_add(png, p + 19), 0)
    ptr_write_u8(ptr_add(png, p + 20), 0)
    _cap_write_be32(ptr_add(png, p + 21), _cap_crc32(ptr_add(png, p + 4), 17))
    p = p + 25

    idat_start := p
    _cap_write_be32(ptr_add(png, p), idat_payload)
    ptr_write_u8(ptr_add(png, p + 4), 73)
    ptr_write_u8(ptr_add(png, p + 5), 68)
    ptr_write_u8(ptr_add(png, p + 6), 65)
    ptr_write_u8(ptr_add(png, p + 7), 84)
    p = p + 8
    ptr_write_u8(ptr_add(png, p), 120)
    ptr_write_u8(ptr_add(png, p + 1), 1)
    p = p + 2
    roff := 0
    while roff < raw_sz:
        rem := raw_sz - roff
        blen := 65535 if rem > 65535 else rem
        bfinal := 1 if (roff + blen) >= raw_sz else 0
        ptr_write_u8(ptr_add(png, p), bfinal)
        ptr_write_u8(ptr_add(png, p + 1), blen & 255)
        ptr_write_u8(ptr_add(png, p + 2), (blen >> 8) & 255)
        nlen := blen ^ 65535
        ptr_write_u8(ptr_add(png, p + 3), nlen & 255)
        ptr_write_u8(ptr_add(png, p + 4), (nlen >> 8) & 255)
        p = p + 5
        bi := 0
        while bi < blen:
            ptr_write_u8(ptr_add(png, p + bi), ptr_read_u8(ptr_add(raw, roff + bi)))
            bi = bi + 1
        p = p + blen
        roff = roff + blen
    _cap_write_be32(ptr_add(png, p), adler)
    p = p + 4
    _cap_write_be32(ptr_add(png, p), _cap_crc32(ptr_add(png, idat_start + 4), 4 + idat_payload))
    p = p + 4

    _cap_write_be32(ptr_add(png, p), 0)
    ptr_write_u8(ptr_add(png, p + 4), 73)
    ptr_write_u8(ptr_add(png, p + 5), 69)
    ptr_write_u8(ptr_add(png, p + 6), 78)
    ptr_write_u8(ptr_add(png, p + 7), 68)
    _cap_write_be32(ptr_add(png, p + 8), _cap_crc32(ptr_add(png, p + 4), 4))
    p = p + 12

    b64 := _cap_base64_encode(png, p)
    mem_free(raw)
    mem_free(png)
    return b64

// Downscale full frame to fit within max_w x max_h (preserving aspect ratio, no cropping)
fn cap_encode_scaled_png_base64(&f: CaptureFrame, max_w: int, max_h: int) -> string:
    if f.ok == 0 or ptr_to_int(f.buf) == 0 or f.width <= 0 or f.height <= 0: return ""
    if f.width <= max_w and f.height <= max_h:
        return cap_encode_png_base64(&f, 0, 0, f.width, f.height)
    dw := max_w
    dh := (f.height * max_w) / f.width
    if dh > max_h:
        dh = max_h
        dw = (f.width * max_h) / f.height
    if dw < 1: dw = 1
    if dh < 1: dh = 1

    raw_row := 1 + dw * 3
    raw_sz := raw_row * dh
    raw := mem_alloc(raw_sz)
    s1 := 1
    s2 := 0
    yy := 0
    while yy < dh:
        sy := (yy * f.height) / dh
        row_off := yy * raw_row
        ptr_write_u8(ptr_add(raw, row_off), 0)
        s2 = (s2 + s1) % 65521
        xx := 0
        while xx < dw:
            sx := (xx * f.width) / dw
            soff := sy * f.stride + sx * 4
            b := ptr_read_u8(ptr_add(f.buf, soff)) & 255
            g := ptr_read_u8(ptr_add(f.buf, soff + 1)) & 255
            r := ptr_read_u8(ptr_add(f.buf, soff + 2)) & 255
            doff := row_off + 1 + xx * 3
            ptr_write_u8(ptr_add(raw, doff), r)
            ptr_write_u8(ptr_add(raw, doff + 1), g)
            ptr_write_u8(ptr_add(raw, doff + 2), b)
            s1 = (s1 + r) % 65521
            s2 = (s2 + s1) % 65521
            s1 = (s1 + g) % 65521
            s2 = (s2 + s1) % 65521
            s1 = (s1 + b) % 65521
            s2 = (s2 + s1) % 65521
            xx = xx + 1
        yy = yy + 1
    adler := ((s2 << 16) + s1) & 4294967295

    blocks := (raw_sz + 65534) / 65535
    if blocks < 1: blocks = 1
    idat_payload := 2 + raw_sz + blocks * 5 + 4
    png_sz := 8 + 25 + (12 + idat_payload) + 12
    png := mem_alloc(png_sz)
    p := 0
    sig := [137, 80, 78, 71, 13, 10, 26, 10]
    si := 0
    while si < 8:
        ptr_write_u8(ptr_add(png, p + si), sig[(si)])
        si = si + 1
    p = p + 8

    _cap_write_be32(ptr_add(png, p), 13)
    ptr_write_u8(ptr_add(png, p + 4), 73)
    ptr_write_u8(ptr_add(png, p + 5), 72)
    ptr_write_u8(ptr_add(png, p + 6), 68)
    ptr_write_u8(ptr_add(png, p + 7), 82)
    _cap_write_be32(ptr_add(png, p + 8), dw)
    _cap_write_be32(ptr_add(png, p + 12), dh)
    ptr_write_u8(ptr_add(png, p + 16), 8)
    ptr_write_u8(ptr_add(png, p + 17), 2)
    ptr_write_u8(ptr_add(png, p + 18), 0)
    ptr_write_u8(ptr_add(png, p + 19), 0)
    ptr_write_u8(ptr_add(png, p + 20), 0)
    _cap_write_be32(ptr_add(png, p + 21), _cap_crc32(ptr_add(png, p + 4), 17))
    p = p + 25

    idat_start := p
    _cap_write_be32(ptr_add(png, p), idat_payload)
    ptr_write_u8(ptr_add(png, p + 4), 73)
    ptr_write_u8(ptr_add(png, p + 5), 68)
    ptr_write_u8(ptr_add(png, p + 6), 65)
    ptr_write_u8(ptr_add(png, p + 7), 84)
    p = p + 8
    ptr_write_u8(ptr_add(png, p), 120)
    ptr_write_u8(ptr_add(png, p + 1), 1)
    p = p + 2
    roff := 0
    while roff < raw_sz:
        rem := raw_sz - roff
        blen := 65535 if rem > 65535 else rem
        bfinal := 1 if (roff + blen) >= raw_sz else 0
        ptr_write_u8(ptr_add(png, p), bfinal)
        ptr_write_u8(ptr_add(png, p + 1), blen & 255)
        ptr_write_u8(ptr_add(png, p + 2), (blen >> 8) & 255)
        nlen := blen ^ 65535
        ptr_write_u8(ptr_add(png, p + 3), nlen & 255)
        ptr_write_u8(ptr_add(png, p + 4), (nlen >> 8) & 255)
        p = p + 5
        bi := 0
        while bi < blen:
            ptr_write_u8(ptr_add(png, p + bi), ptr_read_u8(ptr_add(raw, roff + bi)))
            bi = bi + 1
        p = p + blen
        roff = roff + blen
    _cap_write_be32(ptr_add(png, p), adler)
    p = p + 4
    _cap_write_be32(ptr_add(png, p), _cap_crc32(ptr_add(png, idat_start + 4), 4 + idat_payload))
    p = p + 4

    _cap_write_be32(ptr_add(png, p), 0)
    ptr_write_u8(ptr_add(png, p + 4), 73)
    ptr_write_u8(ptr_add(png, p + 5), 69)
    ptr_write_u8(ptr_add(png, p + 6), 78)
    ptr_write_u8(ptr_add(png, p + 7), 68)
    _cap_write_be32(ptr_add(png, p + 8), _cap_crc32(ptr_add(png, p + 4), 4))
    p = p + 12

    b64 := _cap_base64_encode(png, p)
    mem_free(raw)
    mem_free(png)
    return b64
