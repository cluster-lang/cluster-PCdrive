// screen_cap.cl — Zero-CLI X11 XGetImage Capture, Fast PNG & Pure-Cluster Baseline JPEG/Base64
import std.fs
import std.sysutil
import core
import x11_ffi

extern fn fopen(path: ptr, mode: ptr) -> ptr
extern fn fclose(fp: ptr) -> int
extern fn fwrite(buf: ptr, sz: int, cnt: int, fp: ptr) -> int
extern fn memcpy(dst: ptr, src: ptr, n: int) -> ptr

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
        _ := memcpy(dst_row, src_row, stride)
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
    // 16-entry nibble lookup (4x faster than bit-by-bit, zero heap alloc)
    lut := [0, 498536548, 997073096, 651767980, 1994146192, 1802195444, 1303535960, 1342533948, 3988292384, 4027552580, 3604390888, 3412177804, 2607071920, 2262029012, 2685067896, 3183342108]
    crc := 4294967295
    i := 0
    while i < len:
        b := ptr_read_u8(ptr_add(buf, i)) & 255
        crc = ((crc >> 4) ^ lut[((crc ^ b) & 15)]) & 4294967295
        crc = ((crc >> 4) ^ lut[((crc ^ (b >> 4)) & 15)]) & 4294967295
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
        _ := memcpy(ptr_add(png, p), ptr_add(raw, roff), blen)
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
        s2 = s2 + s1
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
            s1 = s1 + r
            s2 = s2 + s1
            s1 = s1 + g
            s2 = s2 + s1
            s1 = s1 + b
            s2 = s2 + s1
            xx = xx + 1
        s1 = s1 % 65521
        s2 = s2 % 65521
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
        _ := memcpy(ptr_add(png, p), ptr_add(raw, roff), blen)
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

// ---- Pure-Cluster Baseline JPEG Encoder (YCbCr 4:4:4 + integer 2D-DCT + Annex K Huffman) ----

fn _jpg_put_byte(buf: ptr, &pos: vector[int], v: int):
    p := pos[(0)]
    ptr_write_u8(ptr_add(buf, p), v & 255)
    pos[(0)] = p + 1

fn _jpg_put_be16(buf: ptr, &pos: vector[int], v: int):
    _jpg_put_byte(buf, &pos, (v >> 8) & 255)
    _jpg_put_byte(buf, &pos, v & 255)

fn _jpg_put_bits(buf: ptr, &pos: vector[int], &bbuf: vector[int], &bcnt: vector[int], bits: int, nbits: int):
    if nbits <= 0: return
    bb := (bbuf[(0)] << nbits) | (bits & ((1 << nbits) - 1))
    bc := bcnt[(0)] + nbits
    while bc >= 8:
        bc = bc - 8
        by := (bb >> bc) & 255
        _jpg_put_byte(buf, &pos, by)
        if by == 255:
            _jpg_put_byte(buf, &pos, 0)
    bbuf[(0)] = bb & ((1 << bc) - 1) if bc > 0 else 0
    bcnt[(0)] = bc

fn _jpg_bit_len(v: int) -> int:
    av := v if v >= 0 else -v
    n := 0
    while av > 0:
        av = av >> 1
        n = n + 1
    return n

fn _jpg_build_huff(&bits_cnt: vector[int], &vals: vector[int], &codes: vector[int], &sizes: vector[int]):
    i := 0
    while i < 256:
        codes[(i)] = 0
        sizes[(i)] = 0
        i = i + 1
    code := 0
    vi := 0
    bl := 1
    while bl <= 16:
        cnt := bits_cnt[(bl - 1)]
        ci := 0
        while ci < cnt:
            sym := vals[(vi)]
            codes[(sym)] = code
            sizes[(sym)] = bl
            code = code + 1
            vi = vi + 1
            ci = ci + 1
        code = code << 1
        bl = bl + 1

fn _jpg_emit_dht(buf: ptr, &pos: vector[int], tc_th: int, &bits_cnt: vector[int], &vals: vector[int]):
    _jpg_put_byte(buf, &pos, 255)
    _jpg_put_byte(buf, &pos, 196)
    vn := list_size(vals)
    _jpg_put_be16(buf, &pos, 2 + 1 + 16 + vn)
    _jpg_put_byte(buf, &pos, tc_th)
    i := 0
    while i < 16:
        _jpg_put_byte(buf, &pos, bits_cnt[(i)])
        i = i + 1
    i = 0
    while i < vn:
        _jpg_put_byte(buf, &pos, vals[(i)])
        i = i + 1

fn _jpg_encode_block(&blk: vector[int], &qtab: vector[int], &prev_dc: vector[int], &dc_c: vector[int], &dc_s: vector[int], &ac_c: vector[int], &ac_s: vector[int], buf: ptr, &pos: vector[int], &bbuf: vector[int], &bcnt: vector[int], &dct_w: vector[int], &tmp: vector[int], &zz: vector[int]):
    // 1D row pass
    y := 0
    while y < 8:
        yb := y * 8
        u := 0
        while u < 8:
            ub := u * 8
            sum := blk[(yb)] * dct_w[(ub)] + blk[(yb + 1)] * dct_w[(ub + 1)] + blk[(yb + 2)] * dct_w[(ub + 2)] + blk[(yb + 3)] * dct_w[(ub + 3)] + blk[(yb + 4)] * dct_w[(ub + 4)] + blk[(yb + 5)] * dct_w[(ub + 5)] + blk[(yb + 6)] * dct_w[(ub + 6)] + blk[(yb + 7)] * dct_w[(ub + 7)]
            tmp[(yb + u)] = sum >> 7
            u = u + 1
        y = y + 1
    // 1D col pass + quantize in zigzag order
    k := 0
    while k < 64:
        zi := zz[(k)]
        u := zi & 7
        v := zi >> 3
        vb := v * 8
        sum2 := tmp[(u)] * dct_w[(vb)] + tmp[(8 + u)] * dct_w[(vb + 1)] + tmp[(16 + u)] * dct_w[(vb + 2)] + tmp[(24 + u)] * dct_w[(vb + 3)] + tmp[(32 + u)] * dct_w[(vb + 4)] + tmp[(40 + u)] * dct_w[(vb + 5)] + tmp[(48 + u)] * dct_w[(vb + 6)] + tmp[(56 + u)] * dct_w[(vb + 7)]
        q := qtab[(k)]
        c := sum2 >> 13
        qv := (c + (q >> 1)) / q if c >= 0 else -((-c + (q >> 1)) / q)
        if k == 0:
            diff := qv - prev_dc[(0)]
            prev_dc[(0)] = qv
            nb := _jpg_bit_len(diff)
            _jpg_put_bits(buf, &pos, &bbuf, &bcnt, dc_c[(nb)], dc_s[(nb)])
            if nb > 0:
                eb := diff if diff > 0 else (diff + (1 << nb) - 1)
                _jpg_put_bits(buf, &pos, &bbuf, &bcnt, eb, nb)
        else:
            blk[(k)] = qv
        k = k + 1
    // AC run-length encode
    last_nz := 63
    while last_nz > 0 and blk[(last_nz)] == 0:
        last_nz = last_nz - 1
    if last_nz == 0:
        _jpg_put_bits(buf, &pos, &bbuf, &bcnt, ac_c[(0)], ac_s[(0)])
        return
    ri := 1
    zrun := 0
    while ri <= last_nz:
        val := blk[(ri)]
        if val == 0:
            zrun = zrun + 1
            if zrun == 16:
                _jpg_put_bits(buf, &pos, &bbuf, &bcnt, ac_c[(240)], ac_s[(240)])
                zrun = 0
        else:
            nb2 := _jpg_bit_len(val)
            sym := (zrun << 4) + nb2
            _jpg_put_bits(buf, &pos, &bbuf, &bcnt, ac_c[(sym)], ac_s[(sym)])
            eb2 := val if val > 0 else (val + (1 << nb2) - 1)
            _jpg_put_bits(buf, &pos, &bbuf, &bcnt, eb2, nb2)
            zrun = 0
        ri = ri + 1
    if last_nz < 63:
        _jpg_put_bits(buf, &pos, &bbuf, &bcnt, ac_c[(0)], ac_s[(0)])

fn cap_encode_crop_scaled_jpeg_base64(&f: CaptureFrame, cx: int, cy: int, cw: int, ch: int, max_w: int, max_h: int, quality: int) -> string:
    if f.ok == 0 or ptr_to_int(f.buf) == 0 or f.width <= 0 or f.height <= 0: return ""
    x0 := pc_max(0, cx)
    y0 := pc_max(0, cy)
    x1 := pc_min(f.width, x0 + cw)
    y1 := pc_min(f.height, y0 + ch)
    rw := x1 - x0
    rh := y1 - y0
    if rw <= 0 or rh <= 0: return ""
    dw := rw
    dh := rh
    if dw > max_w or dh > max_h:
        dw = max_w
        dh = (rh * max_w) / rw
        if dh > max_h:
            dh = max_h
            dw = (rw * max_h) / rh
    if dw < 1: dw = 1
    if dh < 1: dh = 1

    q := quality
    if q < 10: q = 10
    if q > 95: q = 95
    scale := (5000 / q) if q < 50 else (200 - q * 2)

    base_lum := [16,11,10,16,24,40,51,61, 12,12,14,19,26,58,60,55, 14,13,16,24,40,57,69,56, 14,17,22,29,51,87,80,62, 18,22,37,56,68,109,103,77, 24,35,55,64,81,104,113,92, 49,64,78,87,103,121,120,101, 72,92,95,98,112,100,103,99]
    base_chr := [17,18,24,47,99,99,99,99, 18,21,26,66,99,99,99,99, 24,26,56,99,99,99,99,99, 47,66,99,99,99,99,99,99, 99,99,99,99,99,99,99,99, 99,99,99,99,99,99,99,99, 99,99,99,99,99,99,99,99, 99,99,99,99,99,99,99,99]
    zz := [0,1,8,16,9,2,3,10,17,24,32,25,18,11,4,5,12,19,26,33,40,48,41,34,27,20,13,6,7,14,21,28,35,42,49,56,57,50,43,36,29,22,15,23,30,37,44,51,58,59,52,45,38,31,39,46,53,60,61,54,47,55,62,63]
    dct_w := [362,362,362,362,362,362,362,362, 502,426,284,100,-100,-284,-426,-502, 473,196,-196,-473,-473,-196,196,473, 426,-100,-502,-284,284,502,100,-426, 362,-362,-362,362,362,-362,-362,362, 284,-502,100,426,-426,-100,502,-284, 196,-473,473,-196,-196,473,-473,196, 100,-284,426,-502,502,-426,284,-100]

    qlum: vector[int] = []
    qchr: vector[int] = []
    qi := 0
    while qi < 64:
        zi := zz[(qi)]
        lv := (base_lum[(zi)] * scale + 50) / 100
        if lv < 1: lv = 1
        if lv > 255: lv = 255
        cv := (base_chr[(zi)] * scale + 50) / 100
        if cv < 1: cv = 1
        if cv > 255: cv = 255
        list_push(qlum, lv)
        list_push(qchr, cv)
        qi = qi + 1

    dc_l_bits := [0,1,5,1,1,1,1,1,1,0,0,0,0,0,0,0]
    dc_l_vals := [0,1,2,3,4,5,6,7,8,9,10,11]
    dc_c_bits := [0,3,1,1,1,1,1,1,1,1,1,0,0,0,0,0]
    dc_c_vals := [0,1,2,3,4,5,6,7,8,9,10,11]
    ac_l_bits := [0,2,1,3,3,2,4,3,5,5,4,4,0,0,1,125]
    ac_l_vals := [1,2,3,0,4,17,5,18,33,49,65,6,19,81,97,7,34,113,20,50,129,145,161,8,35,66,177,193,21,82,209,240,36,51,98,114,130,9,10,22,23,24,25,26,37,38,39,40,41,42,52,53,54,55,56,57,58,67,68,69,70,71,72,73,74,83,84,85,86,87,88,89,90,99,100,101,102,103,104,105,106,115,116,117,118,119,120,121,122,131,132,133,134,135,136,137,138,146,147,148,149,150,151,152,153,154,162,163,164,165,166,167,168,169,170,178,179,180,181,182,183,184,185,186,194,195,196,197,198,199,200,201,202,210,211,212,213,214,215,216,217,218,225,226,227,228,229,230,231,232,233,234,241,242,243,244,245,246,247,248,249,250]
    ac_c_bits := [0,2,1,2,4,4,3,4,7,5,4,4,0,1,2,119]
    ac_c_vals := [0,1,2,3,17,4,5,33,49,6,18,65,81,7,97,113,19,34,50,129,8,20,66,145,161,177,193,9,35,51,82,240,21,98,114,209,10,22,36,52,225,37,241,23,24,25,26,38,39,40,41,42,53,54,55,56,57,58,67,68,69,70,71,72,73,74,83,84,85,86,87,88,89,90,99,100,101,102,103,104,105,106,115,116,117,118,119,120,121,122,130,131,132,133,134,135,136,137,138,146,147,148,149,150,151,152,153,154,162,163,164,165,166,167,168,169,170,178,179,180,181,182,183,184,185,186,194,195,196,197,198,199,200,201,202,210,211,212,213,214,215,216,217,218,226,227,228,229,230,231,232,233,234,242,243,244,245,246,247,248,249,250]

    dcl_c: vector[int] = []
    dcl_s: vector[int] = []
    dcc_c: vector[int] = []
    dcc_s: vector[int] = []
    acl_c: vector[int] = []
    acl_s: vector[int] = []
    acc_c: vector[int] = []
    acc_s: vector[int] = []
    hi := 0
    while hi < 256:
        list_push(dcl_c, 0); list_push(dcl_s, 0)
        list_push(dcc_c, 0); list_push(dcc_s, 0)
        list_push(acl_c, 0); list_push(acl_s, 0)
        list_push(acc_c, 0); list_push(acc_s, 0)
        hi = hi + 1
    _jpg_build_huff(&dc_l_bits, &dc_l_vals, &dcl_c, &dcl_s)
    _jpg_build_huff(&dc_c_bits, &dc_c_vals, &dcc_c, &dcc_s)
    _jpg_build_huff(&ac_l_bits, &ac_l_vals, &acl_c, &acl_s)
    _jpg_build_huff(&ac_c_bits, &ac_c_vals, &acc_c, &acc_s)

    max_out := 4096 + dw * dh * 3
    jbuf := mem_alloc(max_out)
    jpos := [0]
    // SOI + APP0 JFIF
    _jpg_put_byte(jbuf, &jpos, 255); _jpg_put_byte(jbuf, &jpos, 216)
    _jpg_put_byte(jbuf, &jpos, 255); _jpg_put_byte(jbuf, &jpos, 224)
    _jpg_put_be16(jbuf, &jpos, 16)
    _jpg_put_byte(jbuf, &jpos, 74); _jpg_put_byte(jbuf, &jpos, 70); _jpg_put_byte(jbuf, &jpos, 73); _jpg_put_byte(jbuf, &jpos, 70); _jpg_put_byte(jbuf, &jpos, 0)
    _jpg_put_byte(jbuf, &jpos, 1); _jpg_put_byte(jbuf, &jpos, 1); _jpg_put_byte(jbuf, &jpos, 0)
    _jpg_put_be16(jbuf, &jpos, 1); _jpg_put_be16(jbuf, &jpos, 1); _jpg_put_byte(jbuf, &jpos, 0); _jpg_put_byte(jbuf, &jpos, 0)

    // DQT 0 (Lum) & DQT 1 (Chr)
    _jpg_put_byte(jbuf, &jpos, 255); _jpg_put_byte(jbuf, &jpos, 219); _jpg_put_be16(jbuf, &jpos, 67); _jpg_put_byte(jbuf, &jpos, 0)
    qi = 0
    while qi < 64:
        _jpg_put_byte(jbuf, &jpos, qlum[(qi)])
        qi = qi + 1
    _jpg_put_byte(jbuf, &jpos, 255); _jpg_put_byte(jbuf, &jpos, 219); _jpg_put_be16(jbuf, &jpos, 67); _jpg_put_byte(jbuf, &jpos, 1)
    qi = 0
    while qi < 64:
        _jpg_put_byte(jbuf, &jpos, qchr[(qi)])
        qi = qi + 1

    // SOF0 (Baseline 4:4:4)
    _jpg_put_byte(jbuf, &jpos, 255); _jpg_put_byte(jbuf, &jpos, 192); _jpg_put_be16(jbuf, &jpos, 17)
    _jpg_put_byte(jbuf, &jpos, 8)
    _jpg_put_be16(jbuf, &jpos, dh)
    _jpg_put_be16(jbuf, &jpos, dw)
    _jpg_put_byte(jbuf, &jpos, 3)
    _jpg_put_byte(jbuf, &jpos, 1); _jpg_put_byte(jbuf, &jpos, 17); _jpg_put_byte(jbuf, &jpos, 0)
    _jpg_put_byte(jbuf, &jpos, 2); _jpg_put_byte(jbuf, &jpos, 17); _jpg_put_byte(jbuf, &jpos, 1)
    _jpg_put_byte(jbuf, &jpos, 3); _jpg_put_byte(jbuf, &jpos, 17); _jpg_put_byte(jbuf, &jpos, 1)

    // DHT
    _jpg_emit_dht(jbuf, &jpos, 0, &dc_l_bits, &dc_l_vals)
    _jpg_emit_dht(jbuf, &jpos, 16, &ac_l_bits, &ac_l_vals)
    _jpg_emit_dht(jbuf, &jpos, 1, &dc_c_bits, &dc_c_vals)
    _jpg_emit_dht(jbuf, &jpos, 17, &ac_c_bits, &ac_c_vals)

    // SOS
    _jpg_put_byte(jbuf, &jpos, 255); _jpg_put_byte(jbuf, &jpos, 218); _jpg_put_be16(jbuf, &jpos, 12)
    _jpg_put_byte(jbuf, &jpos, 3)
    _jpg_put_byte(jbuf, &jpos, 1); _jpg_put_byte(jbuf, &jpos, 0)
    _jpg_put_byte(jbuf, &jpos, 2); _jpg_put_byte(jbuf, &jpos, 17)
    _jpg_put_byte(jbuf, &jpos, 3); _jpg_put_byte(jbuf, &jpos, 17)
    _jpg_put_byte(jbuf, &jpos, 0); _jpg_put_byte(jbuf, &jpos, 63); _jpg_put_byte(jbuf, &jpos, 0)

    by_blk: vector[int] = []
    cb_blk: vector[int] = []
    cr_blk: vector[int] = []
    tmp_blk: vector[int] = []
    bi := 0
    while bi < 64:
        list_push(by_blk, 0); list_push(cb_blk, 0); list_push(cr_blk, 0); list_push(tmp_blk, 0)
        bi = bi + 1
    pdc_y := [0]
    pdc_cb := [0]
    pdc_cr := [0]
    bbuf := [0]
    bcnt := [0]

    by0 := 0
    while by0 < dh:
        bx0 := 0
        while bx0 < dw:
            ly := 0
            while ly < 8:
                py := by0 + ly
                if py >= dh: py = dh - 1
                sy := y0 + (py * rh) / dh
                row_ptr := ptr_add(f.buf, sy * f.stride)
                lx := 0
                while lx < 8:
                    px := bx0 + lx
                    if px >= dw: px = dw - 1
                    sx := x0 + (px * rw) / dw
                    soff := sx * 4
                    b := ptr_read_u8(ptr_add(row_ptr, soff)) & 255
                    g := ptr_read_u8(ptr_add(row_ptr, soff + 1)) & 255
                    r := ptr_read_u8(ptr_add(row_ptr, soff + 2)) & 255
                    idx := ly * 8 + lx
                    by_blk[(idx)] = ((77 * r + 150 * g + 29 * b) >> 8) - 128
                    cb_blk[(idx)] = (-43 * r - 85 * g + 128 * b) >> 8
                    cr_blk[(idx)] = (128 * r - 107 * g - 21 * b) >> 8
                    lx = lx + 1
                ly = ly + 1
            _jpg_encode_block(&by_blk, &qlum, &pdc_y, &dcl_c, &dcl_s, &acl_c, &acl_s, jbuf, &jpos, &bbuf, &bcnt, &dct_w, &tmp_blk, &zz)
            _jpg_encode_block(&cb_blk, &qchr, &pdc_cb, &dcc_c, &dcc_s, &acc_c, &acc_s, jbuf, &jpos, &bbuf, &bcnt, &dct_w, &tmp_blk, &zz)
            _jpg_encode_block(&cr_blk, &qchr, &pdc_cr, &dcc_c, &dcc_s, &acc_c, &acc_s, jbuf, &jpos, &bbuf, &bcnt, &dct_w, &tmp_blk, &zz)
            bx0 = bx0 + 8
        by0 = by0 + 8

    if bcnt[(0)] > 0:
        pad := 8 - bcnt[(0)]
        _jpg_put_bits(jbuf, &jpos, &bbuf, &bcnt, (1 << pad) - 1, pad)
    _jpg_put_byte(jbuf, &jpos, 255); _jpg_put_byte(jbuf, &jpos, 217)

    b64 := _cap_base64_encode(jbuf, jpos[(0)])
    mem_free(jbuf)
    return b64

fn cap_encode_scaled_jpeg_base64(&f: CaptureFrame, max_w: int, max_h: int, quality: int) -> string:
    return cap_encode_crop_scaled_jpeg_base64(&f, 0, 0, f.width, f.height, max_w, max_h, quality)
