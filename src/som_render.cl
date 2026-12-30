// som_render.cl — In-Process Set-of-Mark (#1..#N) Bitmap-Font Visual Grounding Renderer
import core
import screen_cap
import overlay

fn _som_set_px(&f: CaptureFrame, x: int, y: int, r: int, g: int, b: int):
    if x < 0 or y < 0 or x >= f.width or y >= f.height: return
    off := y * f.stride + x * 4
    ptr_write_u8(ptr_add(f.buf, off), b & 255)
    ptr_write_u8(ptr_add(f.buf, off + 1), g & 255)
    ptr_write_u8(ptr_add(f.buf, off + 2), r & 255)
    ptr_write_u8(ptr_add(f.buf, off + 3), 255)

fn _som_draw_rect(&f: CaptureFrame, rx: int, ry: int, rw: int, rh: int, r: int, g: int, b: int):
    x := rx
    while x < rx + rw:
        _som_set_px(&f, x, ry, r, g, b)
        _som_set_px(&f, x, ry + rh - 1, r, g, b)
        x = x + 1
    y := ry
    while y < ry + rh:
        _som_set_px(&f, rx, y, r, g, b)
        _som_set_px(&f, rx + rw - 1, y, r, g, b)
        y = y + 1

fn _som_fill_rect(&f: CaptureFrame, rx: int, ry: int, rw: int, rh: int, r: int, g: int, b: int):
    y := ry
    while y < ry + rh:
        x := rx
        while x < rx + rw:
            _som_set_px(&f, x, y, r, g, b)
            x = x + 1
        y = y + 1

fn _som_glyph_rows(ch: int) -> vector[int]:
    if ch == 35: return [5, 7, 5, 7, 5]
    if ch == 48: return [7, 5, 5, 5, 7]
    if ch == 49: return [2, 6, 2, 2, 7]
    if ch == 50: return [7, 1, 7, 4, 7]
    if ch == 51: return [7, 1, 7, 1, 7]
    if ch == 52: return [5, 5, 7, 1, 1]
    if ch == 53: return [7, 4, 7, 1, 7]
    if ch == 54: return [7, 4, 7, 5, 7]
    if ch == 55: return [7, 1, 1, 2, 2]
    if ch == 56: return [7, 5, 7, 5, 7]
    if ch == 57: return [7, 5, 7, 1, 7]
    return [0, 0, 0, 0, 0]

fn _som_draw_label(&f: CaptureFrame, x: int, y: int, label: string, r: int, g: int, b: int):
    n := string_length(label)
    cx := x
    i := 0
    while i < n:
        rows := _som_glyph_rows(byte_at(label, i) & 255)
        ry := 0
        while ry < 5:
            bits := rows[(ry)]
            rx := 0
            while rx < 3:
                if (bits & (4 >> rx)) != 0:
                    _som_fill_rect(&f, cx + rx * 2, y + ry * 2, 2, 2, r, g, b)
                rx = rx + 1
            ry = ry + 1
        cx = cx + 8
        i = i + 1

fn som_annotate_frame(&f: CaptureFrame, &ov: OverlayState) -> int:
    t0 := pc_now_us()
    i := 0
    while i < list_size(ov.badges):
        bd := ov.badges[(i)]
        lbl := "#" + str(bd.badge_id)
        pw := string_length(lbl) * 8 + 6
        ph := 16
        bx := pc_max(0, bd.cx - (pw / 2))
        by := pc_max(0, bd.cy - (ph / 2))
        _som_fill_rect(&f, bx, by, pw, ph, 220, 38, 38)
        _som_draw_rect(&f, bx - 1, by - 1, pw + 2, ph + 2, 255, 255, 255)
        _som_draw_label(&f, bx + 3, by + 3, lbl, 255, 255, 255)
        i = i + 1
    return pc_now_us() - t0
