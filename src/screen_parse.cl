// screen_parse.cl — Pure-Cluster Screen-to-Text+Position Parser (<5ms, 0 Vision Tokens) & Auto Junk Cleaner
import std.fs
import std.sysutil
import core
import config
import screen_cap

extern fn unlink(path: ptr) -> int

model ParsedRegion:
    id: int
    kind: string
    label: string
    cx: int
    cy: int
    x: int
    y: int
    w: int
    h: int

fn sp_cleanup_junk(&cfg: PcConfig):
    // Remove any temporary capture/OCR artifacts so zero screenshot junk accumulates on disk
    _ := pc_exec_rc("rm -f /dev/shm/pcdrive_* /tmp/pcdrive_cap_* /tmp/pcdrive_ocr_* 2>/dev/null || true")
    fdir := cfg.state_dir + "/frames"
    if path_exists(fdir) != 0:
        _ := pc_exec_rc("rm -rf " + pc_shell_quote(fdir) + " 2>/dev/null || true")

fn _sp_unlink_str(p: string):
    n := string_length(p)
    b := mem_alloc(n + 1)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(b, i), byte_at(p, i))
        i = i + 1
    ptr_write_u8(ptr_add(b, n), 0)
    _ := unlink(b)
    mem_free(b)

fn _sp_try_ocr_regions(&f: CaptureFrame, max_regions: int) -> vector[ParsedRegion]:
    out: vector[ParsedRegion] = []
    if f.ok == 0 or ptr_to_int(f.buf) == 0: return out
    if pc_exec_rc("command -v tesseract >/dev/null 2>&1") != 0:
        return out
    tmp_ppm := "/dev/shm/pcdrive_ocr_" + str(getpid()) + ".ppm"
    if path_exists("/dev/shm") == 0:
        tmp_ppm = "/tmp/pcdrive_ocr_" + str(getpid()) + ".ppm"
    if cap_save_cropped_ppm(&f, 0, 0, f.width, f.height, tmp_ppm) == 0:
        return out
    tsv := pc_exec_capture("tesseract " + pc_shell_quote(tmp_ppm) + " stdout --psm 11 tsv 2>/dev/null || true")
    _sp_unlink_str(tmp_ppm)
    if tsv == "": return out

    lines := sys_str_split(tsv, "\n")
    nid := 1
    i := 1
    while i < list_size(lines) and list_size(out) < max_regions:
        ln := sys_str_trim(lines[(i)])
        if ln != "":
            cols := sys_str_split(ln, "\t")
            if list_size(cols) >= 12:
                conf := to_int(cols[(10)])
                txt := sys_str_trim(cols[(11)])
                if conf >= 45 and string_length(txt) >= 2:
                    rx := to_int(cols[(6)])
                    ry := to_int(cols[(7)])
                    rw := to_int(cols[(8)])
                    rh := to_int(cols[(9)])
                    if rw >= 8 and rh >= 8:
                        list_push(out, ParsedRegion(nid, "ocr_text", txt, rx + rw / 2, ry + rh / 2, rx, ry, rw, rh))
                        nid = nid + 1
        i = i + 1
    return out

fn sp_parse_visual_regions(&f: CaptureFrame, max_regions: int) -> vector[ParsedRegion]:
    // 1) Try native/optional OCR first (immediately unlinks RAM temp file)
    ocr := _sp_try_ocr_regions(&f, max_regions)
    if list_size(ocr) > 0:
        return ocr

    // 2) 100% Pure-Cluster subsampled edge/contrast UI band detector (<5ms, zero disk/external deps)
    out: vector[ParsedRegion] = []
    if f.ok == 0 or ptr_to_int(f.buf) == 0 or f.width < 64 or f.height < 64:
        return out

    // Coarse 8x8 cell scan (240x135 = 32,400 samples on 1920x1080)
    step := 8
    gw := f.width / step
    gh := f.height / step
    if gw <= 2 or gh <= 2: return out

    // Detect horizontal runs of high local contrast (UI buttons, inputs, text lines, cards)
    nid := 1
    gy := 4
    while gy < gh - 2 and list_size(out) < max_regions:
        y_px := gy * step
        row_ptr := ptr_add(f.buf, y_px * f.stride)
        run_start := -1
        run_edges := 0
        prev_luma := 0
        gx := 1
        while gx < gw - 1:
            x_px := gx * step
            off := x_px * 4
            b := ptr_read_u8(ptr_add(row_ptr, off)) & 255
            g := ptr_read_u8(ptr_add(row_ptr, off + 1)) & 255
            r := ptr_read_u8(ptr_add(row_ptr, off + 2)) & 255
            luma := (77 * r + 150 * g + 29 * b) >> 8
            diff := pc_abs(luma - prev_luma)
            if gx > 1 and diff >= 22:
                if run_start < 0: run_start = gx
                run_edges = run_edges + 1
            else:
                if run_start >= 0 and (gx - run_start) >= 4 and run_edges >= 2:
                    rx := run_start * step
                    rw := (gx - run_start) * step
                    ry := y_px - 10
                    rh := 24
                    kind := "ui_text_band"
                    if rw >= 260 and ry < 140: kind = "address_or_search_bar"
                    elif rw >= 60 and rw <= 240: kind = "ui_button_or_tab"
                    list_push(out, ParsedRegion(nid, kind, kind + "_" + str(nid), rx + rw / 2, ry + rh / 2, rx, ry, rw, rh))
                    nid = nid + 1
                    if list_size(out) >= max_regions: break
                run_start = -1
                run_edges = 0
            prev_luma = luma
            gx = gx + 1
        gy = gy + 3
    return out

fn sp_format_compact(&regions: vector[ParsedRegion], parse_us: int) -> string:
    n := list_size(regions)
    out := "{\"visual_regions\":" + str(n) + ",\"parse_us\":" + str(parse_us) + "}\n"
    i := 0
    while i < n:
        rg := regions[(i)]
        out = out + "#" + str(rg.id) + " " + rg.kind + " \"" + pc_json_escape(rg.label) + "\" @" + str(rg.cx) + "," + str(rg.cy) + " (" + str(rg.w) + "x" + str(rg.h) + ")\n"
        i = i + 1
    return out
