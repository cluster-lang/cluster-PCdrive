// cv_watch.cl — Microsecond 96x54 luma + Sobel-edge temporal frame watcher
import core

model CvDiffResult:
    changed: int
    changed_cells: int
    total_cells: int
    dirty_x: int
    dirty_y: int
    dirty_w: int
    dirty_h: int
    edge_energy: int
    elapsed_us: int

model CvWatcher:
    grid_w: int
    grid_h: int
    prev_luma: ptr
    curr_luma: ptr
    has_prev: int

fn cv_watcher_new(gw: int, gh: int) -> CvWatcher:
    sz := gw * gh
    p1 := mem_alloc(sz)
    p2 := mem_alloc(sz)
    i := 0
    while i < sz:
        ptr_write_u8(ptr_add(p1, i), 0)
        ptr_write_u8(ptr_add(p2, i), 0)
        i = i + 1
    return CvWatcher(gw, gh, p1, p2, 0)

fn cv_watcher_free(&w: CvWatcher):
    if ptr_to_int(w.prev_luma) != 0: mem_free(w.prev_luma)
    if ptr_to_int(w.curr_luma) != 0: mem_free(w.curr_luma)
    w.prev_luma = int_to_ptr(0)
    w.curr_luma = int_to_ptr(0)

fn cv_watch_step(&w: CvWatcher, frame_bgra: ptr, src_w: int, src_h: int, stride_bytes: int, diff_thresh: int) -> CvDiffResult:
    t0 := pc_now_us()
    gw := w.grid_w
    gh := w.grid_h
    total := gw * gh
    if ptr_to_int(frame_bgra) == 0 or src_w <= 0 or src_h <= 0:
        return CvDiffResult(0, 0, total, 0, 0, 0, 0, 0, pc_now_us() - t0)

    changed_cells := 0
    min_gx := gw
    min_gy := gh
    max_gx := -1
    max_gy := -1

    gy := 0
    while gy < gh:
        sy := (gy * src_h) / gh
        row_off := sy * stride_bytes
        gx := 0
        while gx < gw:
            sx := (gx * src_w) / gw
            px_off := row_off + sx * 4
            b := ptr_read_u8(ptr_add(frame_bgra, px_off))
            g := ptr_read_u8(ptr_add(frame_bgra, px_off + 1))
            r := ptr_read_u8(ptr_add(frame_bgra, px_off + 2))
            luma := (77 * r + 150 * g + 29 * b) >> 8
            idx := gy * gw + gx
            ptr_write_u8(ptr_add(w.curr_luma, idx), luma)
            if w.has_prev != 0:
                prev := ptr_read_u8(ptr_add(w.prev_luma, idx))
                d := pc_abs(luma - prev)
                if d > diff_thresh:
                    changed_cells = changed_cells + 1
                    if gx < min_gx: min_gx = gx
                    if gy < min_gy: min_gy = gy
                    if gx > max_gx: max_gx = gx
                    if gy > max_gy: max_gy = gy
            gx = gx + 1
        gy = gy + 1

    edge_sum := 0
    ey := 1
    while ey < gh - 1:
        ex := 1
        while ex < gw - 1:
            tl := ptr_read_u8(ptr_add(w.curr_luma, (ey - 1) * gw + (ex - 1)))
            tc := ptr_read_u8(ptr_add(w.curr_luma, (ey - 1) * gw + ex))
            tr := ptr_read_u8(ptr_add(w.curr_luma, (ey - 1) * gw + (ex + 1)))
            ml := ptr_read_u8(ptr_add(w.curr_luma, ey * gw + (ex - 1)))
            mr := ptr_read_u8(ptr_add(w.curr_luma, ey * gw + (ex + 1)))
            bl := ptr_read_u8(ptr_add(w.curr_luma, (ey + 1) * gw + (ex - 1)))
            bc := ptr_read_u8(ptr_add(w.curr_luma, (ey + 1) * gw + ex))
            br := ptr_read_u8(ptr_add(w.curr_luma, (ey + 1) * gw + (ex + 1)))
            gx_s := (tr + 2 * mr + br) - (tl + 2 * ml + bl)
            gy_s := (bl + 2 * bc + br) - (tl + 2 * tc + tr)
            mag := pc_abs(gx_s) + pc_abs(gy_s)
            if mag > 96: edge_sum = edge_sum + 1
            ex = ex + 1
        ey = ey + 1

    tmp := w.prev_luma
    w.prev_luma = w.curr_luma
    w.curr_luma = tmp

    if w.has_prev == 0:
        w.has_prev = 1
        return CvDiffResult(1, total, total, 0, 0, src_w, src_h, edge_sum, pc_now_us() - t0)

    dx := 0
    dy := 0
    dw := 0
    dh := 0
    is_changed := 0
    if changed_cells > 0 and max_gx >= min_gx and max_gy >= min_gy:
        is_changed = 1
        dx = (min_gx * src_w) / gw
        dy = (min_gy * src_h) / gh
        dw = (((max_gx + 1) * src_w) / gw) - dx
        dh = (((max_gy + 1) * src_h) / gh) - dy
        if dw < 1: dw = 1
        if dh < 1: dh = 1

    return CvDiffResult(is_changed, changed_cells, total, dx, dy, dw, dh, edge_sum, pc_now_us() - t0)
