// mcp.cl — MCP 2024-11-05 Server (stdio + Streamable HTTP) for cluster-PCdrive
import std.net
import std.sysutil
import core
import config
import cv_watch
import a11y_linux
import token_compact
import safety_gate
import screen_cap
import screen_parse
import som_render
import input_linux
import overlay
import agenda
import lens
import browser_bridge
import apps_linux
import byos
import ril
import guards
import memory
import trace_store
import executor
import controller
import voice

extern fn read(fd: int, buf: ptr, n: int) -> int
extern fn write(fd: int, buf: ptr, n: int) -> int
extern fn usleep(usec: int) -> int

fn _mcp_write_stdout(s: string):
    line := s + "\n"
    n := string_length(line)
    b := mem_alloc(n + 1)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(b, i), byte_at(line, i))
        i = i + 1
    _ := write(1, b, n)
    mem_free(b)

fn _mcp_read_line() -> string:
    buf := mem_alloc(262144)
    pos := 0
    ch := mem_alloc(2)
    while pos < 262143:
        nr := read(0, ch, 1)
        if nr <= 0:
            if pos == 0:
                mem_free(ch)
                mem_free(buf)
                return "__EOF__"
            break
        b := ptr_read_u8(ch)
        if b == 10: break
        if b != 13:
            ptr_write_u8(ptr_add(buf, pos), b)
            pos = pos + 1
    res := str_from_parts(buf, pos)
    mem_free(ch)
    mem_free(buf)
    return res

fn _mcp_args_slice(src: string) -> string:
    p := sys_str_find_from(src, "\"arguments\"", 0)
    if p < 0: return src
    return substring(src, p, string_length(src) - p)

fn _mcp_json_str(src: string, key: string) -> string:
    pat := "\"" + key + "\""
    p := sys_str_find_from(src, pat, 0)
    if p < 0: return ""
    c := sys_str_find_from(src, ":", p + string_length(pat))
    if c < 0: return ""
    i := c + 1
    n := string_length(src)
    while i < n and (byte_at(src, i) == 32 or byte_at(src, i) == 9): i = i + 1
    if i >= n or byte_at(src, i) != 34: return ""
    i = i + 1
    out := ""
    while i < n:
        b := byte_at(src, i)
        if b == 92 and i + 1 < n:
            nb := byte_at(src, i + 1)
            if nb == 110: out = out + "\n"
            elif nb == 116: out = out + "\t"
            else: out = out + substring(src, i + 1, 1)
            i = i + 2
            continue
        if b == 34: break
        out = out + substring(src, i, 1)
        i = i + 1
    return out

fn _mcp_json_int(src: string, key: string, defv: int) -> int:
    pat := "\"" + key + "\""
    p := sys_str_find_from(src, pat, 0)
    if p < 0: return defv
    c := sys_str_find_from(src, ":", p + string_length(pat))
    if c < 0: return defv
    i := c + 1
    n := string_length(src)
    while i < n and (byte_at(src, i) == 32 or byte_at(src, i) == 9): i = i + 1
    start := i
    if i < n and byte_at(src, i) == 45: i = i + 1
    while i < n and byte_at(src, i) >= 48 and byte_at(src, i) <= 57: i = i + 1
    if i == start: return defv
    return to_int(substring(src, start, i - start))

fn _mcp_json_bool(src: string, key: string) -> int:
    pat := "\"" + key + "\""
    p := sys_str_find_from(src, pat, 0)
    if p < 0: return 0
    c := sys_str_find_from(src, ":", p + string_length(pat))
    if c < 0: return 0
    tail := sys_str_trim(substring(src, c + 1, pc_min(16, string_length(src) - c - 1)))
    if sys_str_starts(tail, "true") != 0: return 1
    return 0

fn _mcp_extract_id_raw(src: string) -> string:
    p := sys_str_find_from(src, "\"id\"", 0)
    if p < 0: return "null"
    c := sys_str_find_from(src, ":", p + 4)
    if c < 0: return "null"
    i := c + 1
    n := string_length(src)
    while i < n and (byte_at(src, i) == 32 or byte_at(src, i) == 9): i = i + 1
    if i >= n: return "null"
    if byte_at(src, i) == 34:
        j := i + 1
        while j < n and byte_at(src, j) != 34: j = j + 1
        return substring(src, i, j - i + 1)
    j := i
    while j < n and byte_at(src, j) != 44 and byte_at(src, j) != 125 and byte_at(src, j) != 32: j = j + 1
    return substring(src, i, j - i)

fn _mcp_ok_text(id_raw: string, txt: string) -> string:
    return "{\"jsonrpc\":\"2.0\",\"id\":" + id_raw + ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"" + pc_json_escape(txt) + "\"}]}}"

fn _mcp_wait_for(cond: string, timeout_ms: int, &cfg: PcConfig) -> int:
    if cond == "": return 1
    tmax := timeout_ms if timeout_ms > 0 else 3000
    lo := sys_str_lower(cond)
    if lo == "stable" or lo == "quiescent":
        return controller_settle_wait(&cfg, tmax)
    if sys_str_starts(lo, "window:") != 0 or sys_str_starts(lo, "title:") != 0:
        needle := sys_str_trim(substring(lo, 7, string_length(lo) - 7))
        if sys_str_starts(lo, "title:") != 0:
            needle = sys_str_trim(substring(lo, 6, string_length(lo) - 6))
        el := 0
        while el < tmax:
            wins_w := a11y_list_windows()
            wi_w := 0
            while wi_w < list_size(wins_w):
                if sys_str_find_from(sys_str_lower(wins_w[(wi_w)].title + " " + wins_w[(wi_w)].app), needle, 0) >= 0:
                    return 1
                wi_w = wi_w + 1
            _ := usleep(25000)
            el = el + 25
        return 0
    _ := usleep(pc_min(tmax, 250) * 1000)
    return 1

fn _mcp_ok_text_and_mime(id_raw: string, txt: string, b64: string, mime: string) -> string:
    if b64 == "": return _mcp_ok_text(id_raw, txt)
    return "{\"jsonrpc\":\"2.0\",\"id\":" + id_raw + ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"" + pc_json_escape(txt) + "\"},{\"type\":\"image\",\"data\":\"" + b64 + "\",\"mimeType\":\"" + mime + "\"}]}}"

fn _mcp_ok_text_and_image(id_raw: string, txt: string, png_b64: string) -> string:
    return _mcp_ok_text_and_mime(id_raw, txt, png_b64, "image/png")

fn _mcp_tools_list_json(id_raw: string) -> string:
    tools := "["
    tools = tools + "{\"name\":\"desktop_observe\",\"description\":\"Pruned scoped AT-SPI2 Set-of-Mark observation with fast scaled JPEG (default) or PNG, dirty_only, cursor_crop (240x160), and 50ms cache\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"include_image\":{\"type\":\"boolean\"},\"format\":{\"type\":\"string\"},\"quality\":{\"type\":\"integer\"},\"dirty_only\":{\"type\":\"boolean\"},\"cursor_crop\":{\"type\":\"boolean\"},\"diff\":{\"type\":\"boolean\"},\"max_width\":{\"type\":\"integer\"},\"max_height\":{\"type\":\"integer\"}}}},"
    tools = tools + "{\"name\":\"desktop_recognize\",\"description\":\"Command-guided fast UI target recognition across focused AT-SPI2 nodes, windows, and browser tabs with optional auto_click or focused-window JPEG crop\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"query\":{\"type\":\"string\"},\"auto_click\":{\"type\":\"boolean\"},\"include_crop\":{\"type\":\"boolean\"},\"quality\":{\"type\":\"integer\"}},\"required\":[\"query\"]}},"
    tools = tools + "{\"name\":\"desktop_diff\",\"description\":\"Delta-only UI changes since last observation (+/~/-) for 80-95% token savings\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_act\",\"description\":\"Execute desktop action or semicolon batch actions (click, hover_click, double_click, right_click, drag, drag_smooth, move, scroll, type, type_text, press, hotkey, focus_window, manage_window, open_app, open_url, fetch_url, ril) with wait_for/return_after/until/wait_ms\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"action\":{\"type\":\"string\"},\"actions\":{\"type\":\"string\"},\"tool\":{\"type\":\"string\"},\"x\":{\"type\":\"integer\"},\"y\":{\"type\":\"integer\"},\"text\":{\"type\":\"string\"},\"key\":{\"type\":\"string\"},\"profile\":{\"type\":\"string\"},\"args\":{\"type\":\"string\"},\"target_id\":{\"type\":\"integer\"},\"wait_ms\":{\"type\":\"integer\"},\"wait_for\":{\"type\":\"string\"},\"timeout_ms\":{\"type\":\"integer\"},\"until\":{\"type\":\"string\"},\"max_iters\":{\"type\":\"integer\"},\"auto_click\":{\"type\":\"boolean\"},\"return_after\":{\"type\":\"boolean\"},\"wait_quiescent\":{\"type\":\"boolean\"}}}},"
    tools = tools + "{\"name\":\"desktop_macro\",\"description\":\"Save, list, or replay zero-LLM skill macros at 1-4ms per step\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"op\":{\"type\":\"string\"},\"name\":{\"type\":\"string\"},\"actions\":{\"type\":\"string\"}}}},"
    tools = tools + "{\"name\":\"desktop_run_plan\",\"description\":\"Execute a semicolon-separated multi-step plan with inline assertions\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"steps\":{\"type\":\"string\"}},\"required\":[\"steps\"]}},"
    tools = tools + "{\"name\":\"desktop_numbers\",\"description\":\"Build click-through numbered badges on screen for zero-LLM interaction\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_click_number\",\"description\":\"Click numbered badge #N in <15ms without LLM round-trip\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"badge_id\":{\"type\":\"integer\"}},\"required\":[\"badge_id\"]}},"
    tools = tools + "{\"name\":\"desktop_lens\",\"description\":\"Read highlighted selection or clipboard text and classify intent\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_windows\",\"description\":\"List open native X11/Win32/macOS desktop windows with UTF-8 titles\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_tabs\",\"description\":\"Discover open browser windows/tabs by WM_CLASS and title\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_apps\",\"description\":\"List or launch installed applications with optional args/profile\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"launch\":{\"type\":\"string\"},\"args\":{\"type\":\"string\"},\"profile\":{\"type\":\"string\"}}}},"
    tools = tools + "{\"name\":\"desktop_memory\",\"description\":\"Remember or recall persistent episodic memory notes\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"op\":{\"type\":\"string\"},\"key\":{\"type\":\"string\"},\"value\":{\"type\":\"string\"}}}},"
    tools = tools + "{\"name\":\"desktop_steer\",\"description\":\"Mid-task live SteeringHub command (steer, pause, resume, cancel) — resume clears takeover/abort latches\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"command\":{\"type\":\"string\"},\"instruction\":{\"type\":\"string\"}},\"required\":[\"command\"]}},"
    tools = tools + "{\"name\":\"desktop_reset\",\"description\":\"Reset human_takeover and aborted safety latches so automation can resume\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_voice_cmd\",\"description\":\"Route a spoken/STT transcript through zero-LLM command kernel or SteeringHub\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"transcript\":{\"type\":\"string\"}},\"required\":[\"transcript\"]}},"
    tools = tools + "{\"name\":\"desktop_trace\",\"description\":\"Export recent execution trace in JSON or Markdown\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"format\":{\"type\":\"string\"}}}},"
    tools = tools + "{\"name\":\"desktop_status\",\"description\":\"Inspect safety gate, notch HUD, human-takeover, and agenda state\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_stop\",\"description\":\"Stop active automation and release held inputs (resumable via desktop_reset or desktop_steer resume)\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}},"
    tools = tools + "{\"name\":\"desktop_doctor\",\"description\":\"Check native X11/XTest, AT-SPI2, audio/STT, and cluster-browser bridge health\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}}"
    tools = tools + "]"
    return "{\"jsonrpc\":\"2.0\",\"id\":" + id_raw + ",\"result\":{\"tools\":" + tools + "}}"

fn _mcp_handle_request(req: string, &cfg: PcConfig, &st: SafetyState, &ov: OverlayState, &ag: AgendaState, &rg: ReflexGuard, &ts: TraceStore, &prev_snap: UiSnapshot, &has_prev_box: vector[int], &img_cache: vector[string]) -> string:
    method := _mcp_json_str(req, "method")
    id_raw := _mcp_extract_id_raw(req)
    if method == "notifications/initialized" or method == "initialized":
        return ""
    if method == "initialize":
        return "{\"jsonrpc\":\"2.0\",\"id\":" + id_raw + ",\"result\":{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{\"tools\":{}},\"serverInfo\":{\"name\":\"cluster-pcdrive\",\"version\":\"0.6.0\"}}}"
    if method == "ping":
        return "{\"jsonrpc\":\"2.0\",\"id\":" + id_raw + ",\"result\":{}}"
    if method == "tools/list":
        return _mcp_tools_list_json(id_raw)
    if method == "tools/call":
        tname := _mcp_json_str(req, "name")
        if tname == "desktop_observe":
            overlay_set_notch(&ov, ov.notch_visible, "thinking")
            snap := a11y_observe_focused(&cfg)
            if _mcp_json_bool(req, "diff") != 0 and has_prev_box[(0)] != 0:
                diff := tc_diff_snapshots(&prev_snap, &snap, &cfg)
                prev_snap = snap
                return _mcp_ok_text(id_raw, diff.text)
            _ := overlay_build_from_snapshot(&ov, &snap)
            comp := tc_compact_snapshot(&snap, &cfg)
            trace_add(&ts, "observe", snap.window.title, "kept=" + str(comp.kept_nodes), 1, comp.elapsed_us)
            note_s := ""
            if comp.kept_nodes == 0: note_s = ",\"note\":\"no_accessible_tree_for_focused_window\""
            prev_snap = snap
            has_prev_box[(0)] = 1
            if _mcp_json_bool(req, "include_image") != 0:
                t_img0 := pc_now_us()
                mw := _mcp_json_int(req, "max_width", 960)
                if mw <= 0: mw = 960
                mh := _mcp_json_int(req, "max_height", (mw * 9) / 16)
                if mh <= 0: mh = (mw * 9) / 16
                fmt_img := sys_str_lower(_mcp_json_str(req, "format"))
                if fmt_img == "": fmt_img = "jpeg"
                qual := _mcp_json_int(req, "quality", 65)
                if qual < 10: qual = 10
                if qual > 95: qual = 95
                is_dirty := _mcp_json_bool(req, "dirty_only")
                is_cur := _mcp_json_bool(req, "cursor_crop")
                mime_out := "image/jpeg" if fmt_img != "png" else "image/png"
                ckey := fmt_img + ":" + str(mw) + "x" + str(mh) + ":q" + str(qual) + ":d" + str(is_dirty) + ":c" + str(is_cur)
                if is_cur == 0 and img_cache[(0)] != "" and img_cache[(1)] == ckey and (t_img0 - to_int(img_cache[(2)])) < 150000:
                    meta_hit := "{\"kept\":" + str(comp.kept_nodes) + ",\"pruned\":" + str(comp.pruned_nodes) + ",\"reduction_pct\":" + str(comp.reduction_pct) + ",\"compact_us\":" + str(comp.elapsed_us) + ",\"encode_us\":" + str(pc_now_us() - t_img0) + ",\"cache_hit\":true,\"format\":\"" + ("png" if fmt_img == "png" else "jpeg") + "\",\"b64_len\":" + str(string_length(img_cache[(0)])) + note_s + "}\n"
                    return _mcp_ok_text_and_mime(id_raw, meta_hit + comp.text, img_cache[(0)], mime_out)
                fr := cap_grab_x11_frame()
                b64 := ""
                iw := 0
                ih := 0
                sw := fr.width
                sh := fr.height
                if fr.ok != 0:
                    _ := som_annotate_frame(&fr, &ov)
                    cx := 0
                    cy := 0
                    cw := fr.width
                    ch := fr.height
                    if is_cur != 0:
                        cpos := input_pointer_pos()
                        if cpos[(0)] >= 0 and cpos[(1)] >= 0:
                            cx = pc_max(0, cpos[(0)] - 120)
                            cy = pc_max(0, cpos[(1)] - 80)
                            cw = pc_min(fr.width - cx, 240)
                            ch = pc_min(fr.height - cy, 160)
                    elif is_dirty != 0:
                        if prev_snap.window.w > 64 and prev_snap.window.h > 64:
                            cx = pc_max(0, prev_snap.window.x)
                            cy = pc_max(0, prev_snap.window.y)
                            cw = pc_min(fr.width - cx, prev_snap.window.w)
                            ch = pc_min(fr.height - cy, prev_snap.window.h)
                    iw = pc_min(cw, mw)
                    ih = (ch * iw) / cw if cw > mw else ch
                    if ih > mh:
                        ih = mh
                        iw = (cw * mh) / ch
                    if fmt_img == "png":
                        if cx == 0 and cy == 0 and cw == fr.width and ch == fr.height:
                            b64 = cap_encode_scaled_png_base64(&fr, mw, mh)
                        else:
                            b64 = cap_encode_png_base64(&fr, cx, cy, cw, ch)
                    else:
                        b64 = cap_encode_crop_scaled_jpeg_base64(&fr, cx, cy, cw, ch, mw, mh, qual)
                    cap_free_frame(&fr)
                if b64 != "" and is_cur == 0:
                    img_cache[(0)] = b64
                    img_cache[(1)] = ckey
                    img_cache[(2)] = str(pc_now_us())
                img_us := pc_now_us() - t_img0
                meta_img := "{\"kept\":" + str(comp.kept_nodes) + ",\"pruned\":" + str(comp.pruned_nodes) + ",\"reduction_pct\":" + str(comp.reduction_pct) + ",\"compact_us\":" + str(comp.elapsed_us) + ",\"encode_us\":" + str(img_us) + ",\"format\":\"" + ("png" if fmt_img == "png" else "jpeg") + "\",\"screen_w\":" + str(sw) + ",\"screen_h\":" + str(sh) + ",\"image_w\":" + str(iw) + ",\"image_h\":" + str(ih) + ",\"b64_len\":" + str(string_length(b64)) + note_s + "}\n"
                return _mcp_ok_text_and_mime(id_raw, meta_img + comp.text, b64, mime_out)
            // Zero-vision-token fallback: if AT-SPI2 tree is sparse/empty (e.g. Chrome/YouTube), parse screen into text+positions in RAM
            vmap_txt := ""
            if comp.kept_nodes <= 1 or _mcp_json_bool(req, "text_map") != 0:
                t_sp0 := pc_now_us()
                fr_sp := cap_grab_x11_frame()
                if fr_sp.ok != 0:
                    regs := sp_parse_visual_regions(&fr_sp, 24)
                    cap_free_frame(&fr_sp)
                    vmap_txt = sp_format_compact(&regs, pc_now_us() - t_sp0)
            meta := "{\"kept\":" + str(comp.kept_nodes) + ",\"pruned\":" + str(comp.pruned_nodes) + ",\"reduction_pct\":" + str(comp.reduction_pct) + ",\"compact_us\":" + str(comp.elapsed_us) + note_s + "}\n"
            return _mcp_ok_text(id_raw, meta + comp.text + vmap_txt)
        if tname == "desktop_recognize":
            rq := _mcp_json_str(req, "query")
            rjson := a11y_recognize_json(rq, &cfg)
            if _mcp_json_bool(req, "auto_click") != 0:
                m_x := _mcp_json_int(rjson, "x", -1)
                m_y := _mcp_json_int(rjson, "y", -1)
                if m_x >= 0 and m_y >= 0 and sys_str_find_from(rjson, "\"match_count\":0", 0) < 0:
                    cres := input_dispatch(&st, &cfg, "click", m_x, m_y, "", "")
                    rjson = substring(rjson, 0, string_length(rjson) - 1) + ",\"auto_clicked\":" + ("true" if cres.ok != 0 else "false") + ",\"click_x\":" + str(m_x) + ",\"click_y\":" + str(m_y) + "}"
            if _mcp_json_bool(req, "include_crop") != 0:
                fr_r := cap_grab_x11_frame()
                qb64 := ""
                if fr_r.ok != 0:
                    qual_r := _mcp_json_int(req, "quality", 60)
                    wins_r := a11y_list_windows()
                    fw := wins_r[(0)]
                    wi_r := 0
                    while wi_r < list_size(wins_r):
                        if wins_r[(wi_r)].focused != 0:
                            fw = wins_r[(wi_r)]
                            break
                        wi_r = wi_r + 1
                    rx := pc_max(0, fw.x)
                    ry := pc_max(0, fw.y)
                    rw := fw.w if fw.w > 64 else fr_r.width
                    rh := fw.h if fw.h > 64 else fr_r.height
                    qb64 = cap_encode_crop_scaled_jpeg_base64(&fr_r, rx, ry, rw, rh, 640, 400, qual_r)
                    cap_free_frame(&fr_r)
                return _mcp_ok_text_and_mime(id_raw, rjson, qb64, "image/jpeg")
            return _mcp_ok_text(id_raw, rjson)
        if tname == "desktop_diff":
            snap := a11y_observe_focused(&cfg)
            if has_prev_box[(0)] == 0:
                comp := tc_compact_snapshot(&snap, &cfg)
                prev_snap = snap
                has_prev_box[(0)] = 1
                return _mcp_ok_text(id_raw, comp.text)
            diff := tc_diff_snapshots(&prev_snap, &snap, &cfg)
            prev_snap = snap
            return _mcp_ok_text(id_raw, diff.text)
        if tname == "desktop_act":
            overlay_set_notch(&ov, ov.notch_visible, "acting")
            act := _mcp_json_str(req, "action")
            acts_batch := _mcp_json_str(req, "actions")
            if acts_batch != "":
                if plan_guard_validate(acts_batch) == 0:
                    overlay_set_notch(&ov, ov.notch_visible, "idle")
                    return _mcp_ok_text(id_raw, "{\"ok\":false,\"error\":\"plan_guard_rejected\"}")
                pr_b := exec_run_plan(acts_batch, &cfg, &st, &ov, &ag, &ts)
                wf_b := _mcp_json_str(req, "wait_for")
                tmo_b := _mcp_json_int(req, "timeout_ms", 3000)
                if wf_b != "" and pr_b.ok != 0:
                    _ := _mcp_wait_for(wf_b, tmo_b, &cfg)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
                return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if pr_b.ok != 0 else "false") + ",\"batch\":true,\"steps_executed\":" + str(pr_b.steps_executed) + ",\"steps_total\":" + str(pr_b.steps_total) + ",\"elapsed_us\":" + str(pr_b.elapsed_us) + "}")
            if act == "": act = _mcp_json_str(req, "tool")
            if act == "type_text": act = "type"
            ax := _mcp_json_int(req, "x", 0)
            ay := _mcp_json_int(req, "y", 0)
            atxt := _mcp_json_str(req, "text")
            akey := _mcp_json_str(req, "key")
            aprof := _mcp_json_str(req, "profile")
            aargs := _mcp_json_str(req, "args")
            wms := _mcp_json_int(req, "wait_ms", 0)
            wfor := _mcp_json_str(req, "wait_for")
            tmo_ms := _mcp_json_int(req, "timeout_ms", 3000)
            if act == "focus_window":
                ok_f := a11y_focus_by_query(atxt)
                if wms > 0: _ := usleep(wms * 1000)
                if wfor != "": _ := _mcp_wait_for(wfor, tmo_ms, &cfg)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
                return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if ok_f != 0 else "false") + ",\"action\":\"focus_window\",\"target\":\"" + pc_json_escape(atxt) + "\"}")
            if act == "manage_window":
                ok_m := a11y_manage_window(atxt, akey if akey != "" else "focus", ax, ay, 1280, 800)
                if wfor != "": _ := _mcp_wait_for(wfor, tmo_ms, &cfg)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
                return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if ok_m != 0 else "false") + ",\"action\":\"manage_window\"}")
            if act == "open_app":
                extra := aargs
                if aprof != "":
                    extra = "--profile-directory=" + pc_shell_quote(aprof) + (" " + extra if extra != "" else "")
                launched := apps_launch_with_args(atxt, extra)
                if wms > 0: _ := usleep(wms * 1000)
                wf_ok := 1
                if wfor != "" and launched != "": wf_ok = _mcp_wait_for(wfor, tmo_ms, &cfg)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
                return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if launched != "" else "false") + ",\"app\":\"" + pc_json_escape(launched) + "\",\"wait_for_ok\":" + str(wf_ok) + "}")
            if act == "open_url":
                ok_u := browser_open_url_in_os(atxt)
                if wms > 0: _ := usleep(wms * 1000)
                if wfor != "" and ok_u != 0: _ := _mcp_wait_for(wfor, tmo_ms, &cfg)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
                return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if ok_u != 0 else "false") + ",\"action\":\"open_url\",\"url\":\"" + pc_json_escape(atxt) + "\"}")
            if act == "fetch_url":
                md := browser_bridge_read_url(&cfg, atxt)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
                return _mcp_ok_text(id_raw, md)
            if act == "ril":
                rres := controller_exec_ril(atxt, &cfg, &st, &ov, &ag, &rg, &ts)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
                return _mcp_ok_text(id_raw, "{\"ok\":true,\"ril_status\":\"" + pc_json_escape(rres) + "\"}")
            tid := _mcp_json_int(req, "target_id", -1)
            if tid > 0 and has_prev_box[(0)] != 0:
                if a11y_verify_target(&prev_snap, tid, "") == 0:
                    return _mcp_ok_text(id_raw, "{\"ok\":false,\"error\":\"verify_target_failed\"}")
            res := input_dispatch(&st, &cfg, act, ax, ay, atxt, akey)
            until_q := _mcp_json_str(req, "until")
            iters_done := 1
            until_found := 0
            if until_q != "" and res.ok != 0:
                max_it := _mcp_json_int(req, "max_iters", 8)
                if max_it < 1: max_it = 1
                if max_it > 20: max_it = 20
                auto_c := _mcp_json_bool(req, "auto_click")
                while iters_done <= max_it:
                    rj_u := a11y_recognize_json(until_q, &cfg)
                    if sys_str_find_from(rj_u, "\"match_count\":0", 0) < 0:
                        until_found = 1
                        if auto_c != 0:
                            ux := _mcp_json_int(rj_u, "x", -1)
                            uy := _mcp_json_int(rj_u, "y", -1)
                            if ux >= 0 and uy >= 0:
                                _ := input_dispatch(&st, &cfg, "click", ux, uy, "", "")
                        break
                    if iters_done >= max_it: break
                    _ := usleep(25000)
                    res = input_dispatch(&st, &cfg, act, ax, ay, atxt, akey)
                    if res.ok == 0: break
                    iters_done = iters_done + 1
            img_cache[(0)] = ""
            if wms > 0 and res.ok != 0: _ := usleep(wms * 1000)
            if wfor != "" and res.ok != 0: _ := _mcp_wait_for(wfor, tmo_ms, &cfg)
            if _mcp_json_bool(req, "wait_quiescent") != 0 and res.ok != 0:
                _ := controller_settle_wait(&cfg, 1200)
            diff_after_s := ""
            if _mcp_json_bool(req, "return_after") != 0 and res.ok != 0:
                nsnap := a11y_observe_focused(&cfg)
                ndiff := tc_diff_snapshots(&prev_snap, &nsnap, &cfg)
                prev_snap = nsnap
                has_prev_box[(0)] = 1
                diff_after_s = ",\"diff_after\":\"" + pc_json_escape(ndiff.text) + "\""
            until_s := ",\"until_found\":" + ("true" if until_found != 0 else "false") + ",\"iters\":" + str(iters_done) if until_q != "" else ""
            trace_add(&ts, "act:" + act, str(ax) + "," + str(ay), res.note, res.ok, res.elapsed_us)
            overlay_set_notch(&ov, ov.notch_visible, "idle")
            return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if res.ok != 0 else "false") + ",\"action\":\"" + pc_json_escape(res.action) + "\",\"elapsed_us\":" + str(res.elapsed_us) + ",\"note\":\"" + pc_json_escape(res.note) + "\"" + until_s + diff_after_s + "}")
        if tname == "desktop_macro":
            args_m := _mcp_args_slice(req)
            mop := _mcp_json_str(args_m, "op")
            mname := _mcp_json_str(args_m, "name")
            macts := _mcp_json_str(args_m, "actions")
            if mop == "save" and mname != "" and macts != "":
                mem_remember(&cfg, "macro:" + mname, macts)
                return _mcp_ok_text(id_raw, "{\"ok\":true,\"saved_macro\":\"" + pc_json_escape(mname) + "\"}")
            if mop == "run" and mname != "":
                saved_m := mem_recall(&cfg, "macro:" + mname)
                if saved_m == "":
                    return _mcp_ok_text(id_raw, "{\"ok\":false,\"error\":\"macro_not_found\"}")
                if plan_guard_validate(saved_m) == 0:
                    return _mcp_ok_text(id_raw, "{\"ok\":false,\"error\":\"plan_guard_rejected\"}")
                pr_m := exec_run_plan(saved_m, &cfg, &st, &ov, &ag, &ts)
                img_cache[(0)] = ""
                return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if pr_m.ok != 0 else "false") + ",\"macro\":\"" + pc_json_escape(mname) + "\",\"steps_executed\":" + str(pr_m.steps_executed) + ",\"elapsed_us\":" + str(pr_m.elapsed_us) + "}")
            all_m := mem_list(&cfg)
            mlines := sys_str_split(all_m, "\n")
            mout := ""
            mi := 0
            while mi < list_size(mlines):
                mln := sys_str_trim(mlines[(mi)])
                if sys_str_starts(mln, "macro:") != 0:
                    mout = mout + mln + "\n"
                mi = mi + 1
            return _mcp_ok_text(id_raw, mout)
        if tname == "desktop_run_plan":
            overlay_set_notch(&ov, ov.notch_visible, "acting")
            steps_s := _mcp_json_str(req, "steps")
            if plan_guard_validate(steps_s) == 0:
                return _mcp_ok_text(id_raw, "{\"ok\":false,\"error\":\"plan_guard_rejected\"}")
            pr := exec_run_plan(steps_s, &cfg, &st, &ov, &ag, &ts)
            overlay_set_notch(&ov, ov.notch_visible, "idle")
            return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if pr.ok != 0 else "false") + ",\"steps_executed\":" + str(pr.steps_executed) + ",\"steps_total\":" + str(pr.steps_total) + ",\"failed_step\":" + str(pr.failed_step) + ",\"reason\":\"" + pc_json_escape(pr.reason) + "\",\"elapsed_us\":" + str(pr.elapsed_us) + "}")
        if tname == "desktop_numbers":
            snap := a11y_observe_focused(&cfg)
            cnt := overlay_build_from_snapshot(&ov, &snap)
            _ := overlay_spawn_badges_x11(&ov, &cfg, 2500)
            prev_snap = snap
            has_prev_box[(0)] = 1
            return _mcp_ok_text(id_raw, "{\"count\":" + str(cnt) + "}\n" + overlay_format_compact(&ov))
        if tname == "desktop_click_number":
            bid := _mcp_json_int(req, "badge_id", -1)
            b := overlay_find_badge(&ov, bid)
            if b.badge_id < 0:
                return _mcp_ok_text(id_raw, "{\"ok\":false,\"error\":\"badge_not_found\"}")
            res := input_dispatch(&st, &cfg, "click", b.cx, b.cy, "", "")
            trace_add(&ts, "click_number", "#" + str(bid), res.note, res.ok, res.elapsed_us)
            return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if res.ok != 0 else "false") + ",\"badge\":" + str(bid) + ",\"x\":" + str(b.cx) + ",\"y\":" + str(b.cy) + ",\"elapsed_us\":" + str(res.elapsed_us) + "}")
        if tname == "desktop_lens":
            sel := lens_read_selection()
            intent := lens_flow_classify(sel)
            return _mcp_ok_text(id_raw, "{\"intent\":\"" + intent + "\",\"selection\":\"" + pc_json_escape(sel) + "\"}")
        if tname == "desktop_windows":
            wins := a11y_list_windows()
            out := ""
            i := 0
            while i < list_size(wins):
                w := wins[(i)]
                out = out + w.id + " | [" + w.app + "] " + w.title + " (" + str(w.w) + "x" + str(w.h) + ")" + (" *\n" if w.focused != 0 else "\n")
                i = i + 1
            return _mcp_ok_text(id_raw, out)
        if tname == "desktop_tabs":
            tabs := a11y_discover_browser_tabs()
            out := ""
            i := 0
            while i < list_size(tabs):
                tb := tabs[(i)]
                out = out + tb.window_id + " | [" + tb.browser + "] " + tb.title + ("\n" if tb.active == 0 else " *\n")
                i = i + 1
            if out == "": out = "no_browser_tabs_detected\n"
            return _mcp_ok_text(id_raw, out)
        if tname == "desktop_apps":
            lname := _mcp_json_str(req, "launch")
            if lname != "":
                largs := _mcp_json_str(req, "args")
                lprof := _mcp_json_str(req, "profile")
                if lprof != "":
                    largs = "--profile-directory=" + pc_shell_quote(lprof) + (" " + largs if largs != "" else "")
                launched := apps_launch_with_args(lname, largs)
                return _mcp_ok_text(id_raw, "{\"ok\":" + ("true" if launched != "" else "false") + ",\"launched\":\"" + pc_json_escape(launched) + "\"}")
            apps := apps_list_installed(30)
            out := ""
            i := 0
            while i < list_size(apps):
                out = out + apps[(i)].name + " -> " + apps[(i)].exec_cmd + "\n"
                i = i + 1
            return _mcp_ok_text(id_raw, out)
        if tname == "desktop_memory":
            mop := _mcp_json_str(req, "op")
            mk := _mcp_json_str(req, "key")
            mv := _mcp_json_str(req, "value")
            if mop == "remember":
                mem_remember(&cfg, mk, mv)
                return _mcp_ok_text(id_raw, "{\"ok\":true,\"remembered\":\"" + pc_json_escape(mk) + "\"}")
            if mop == "recall":
                return _mcp_ok_text(id_raw, mem_recall(&cfg, mk))
            return _mcp_ok_text(id_raw, mem_list(&cfg))
        if tname == "desktop_reset":
            safety_reset_with_cfg(&st, &cfg)
            agenda_resume(&ag)
            overlay_set_notch(&ov, ov.notch_visible, "idle")
            return _mcp_ok_text(id_raw, "{\"ok\":true,\"reset\":true,\"human_takeover\":0,\"aborted\":0,\"last_ptr_x\":-1,\"last_ptr_y\":-1}")
        if tname == "desktop_steer":
            cmd := _mcp_json_str(req, "command")
            inst := _mcp_json_str(req, "instruction")
            if cmd == "pause":
                agenda_pause(&ag)
                overlay_set_notch(&ov, ov.notch_visible, "paused")
            elif cmd == "resume":
                safety_reset_with_cfg(&st, &cfg)
                agenda_resume(&ag)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
            elif cmd == "cancel":
                agenda_cancel(&ag)
                overlay_set_notch(&ov, ov.notch_visible, "idle")
            else:
                agenda_steer(&ag, inst)
            return _mcp_ok_text(id_raw, "{\"ok\":true,\"command\":\"" + pc_json_escape(cmd) + "\",\"paused\":" + str(ag.paused) + ",\"human_takeover\":" + str(st.human_takeover) + "}")
        if tname == "desktop_voice_cmd":
            tr := _mcp_json_str(req, "transcript")
            vc := voice_parse_transcript(tr)
            if vc.kind == "show_numbers":
                snap := a11y_observe_focused(&cfg)
                cnt := overlay_build_from_snapshot(&ov, &snap)
                _ := overlay_spawn_badges_x11(&ov, &cfg, 2500)
                prev_snap = snap
                has_prev_box[(0)] = 1
                return _mcp_ok_text(id_raw, "{\"voice\":\"show_numbers\",\"count\":" + str(cnt) + "}")
            elif vc.kind == "click_number" or vc.kind == "click_label":
                bid := to_int(vc.arg) if vc.kind == "click_number" else voice_match_badge_by_label(&ov, vc.arg)
                b := overlay_find_badge(&ov, bid)
                if b.badge_id < 0: return _mcp_ok_text(id_raw, "{\"ok\":false,\"error\":\"badge_not_found\"}")
                res := input_dispatch(&st, &cfg, "click", b.cx, b.cy, "", "")
                return _mcp_ok_text(id_raw, "{\"voice\":\"" + vc.kind + "\",\"badge\":" + str(bid) + ",\"ok\":" + ("true" if res.ok != 0 else "false") + "}")
            elif vc.kind == "hide_notch":
                overlay_set_notch(&ov, 0, ov.notch_mode)
                overlay_stop_hud(&cfg)
            elif vc.kind == "show_notch":
                overlay_set_notch(&ov, 1, ov.notch_mode)
            elif vc.kind == "emergency_stop":
                safety_abort(&st, "voice_stop")
                input_emergency_release_all()
                overlay_stop_hud(&cfg)
                agenda_cancel(&ag)
            elif vc.kind == "steer":
                agenda_steer(&ag, vc.arg)
            return _mcp_ok_text(id_raw, "{\"ok\":true,\"voice_kind\":\"" + pc_json_escape(vc.kind) + "\",\"arg\":\"" + pc_json_escape(vc.arg) + "\"}")
        if tname == "desktop_trace":
            fmt := _mcp_json_str(req, "format")
            if fmt == "markdown" or fmt == "md":
                return _mcp_ok_text(id_raw, trace_export_md(&ts))
            return _mcp_ok_text(id_raw, trace_export_json(&ts))
        if tname == "desktop_status":
            return _mcp_ok_text(id_raw, "{\"aborted\":" + str(st.aborted) + ",\"human_takeover\":" + str(st.human_takeover) + ",\"last_reason\":\"" + pc_json_escape(st.last_reason) + "\",\"last_ptr_x\":" + str(st.last_ptr_x) + ",\"last_ptr_y\":" + str(st.last_ptr_y) + ",\"human_takeover_px\":" + str(cfg.human_takeover_px) + ",\"paused\":" + str(ag.paused) + ",\"notch_visible\":" + str(ov.notch_visible) + ",\"notch_mode\":\"" + pc_json_escape(ov.notch_mode) + "\",\"goal\":\"" + pc_json_escape(ag.active_goal) + "\"}")
        if tname == "desktop_stop":
            safety_abort(&st, "mcp_stop")
            input_emergency_release_all()
            overlay_stop_hud(&cfg)
            agenda_cancel(&ag)
            sp_cleanup_junk(&cfg)
            img_cache[(0)] = ""
            overlay_set_notch(&ov, ov.notch_visible, "idle")
            return _mcp_ok_text(id_raw, "{\"ok\":true,\"stopped\":true,\"junk_cleaned\":true}")
        if tname == "desktop_doctor":
            return _mcp_ok_text(id_raw, "{\"ok\":true,\"display\":\"" + pc_json_escape(cap_backend_probe()) + "\",\"input\":\"" + pc_json_escape(input_backend_probe()) + "\",\"audio\":\"" + pc_json_escape(voice_audio_backend_probe()) + "\",\"voice_stt\":" + str(voice_stt_available(&cfg)) + ",\"browser_bridge\":" + str(browser_bridge_available(&cfg)) + "}")
        return "{\"jsonrpc\":\"2.0\",\"id\":" + id_raw + ",\"error\":{\"code\":-32601,\"message\":\"Unknown tool\"}}"
    return "{\"jsonrpc\":\"2.0\",\"id\":" + id_raw + ",\"error\":{\"code\":-32601,\"message\":\"Method not found\"}}"

fn mcp_serve_stdio(&cfg: PcConfig):
    sp_cleanup_junk(&cfg)
    st := safety_new()
    ov := overlay_new()
    ag := agenda_new()
    rg := reflex_guard_new(3)
    ts := trace_new("mcp_stdio")
    prev_snap := UiSnapshot(UiWindow("0x0", "", "", 0, 0, 0, 0, 0), [], 0, 0)
    has_prev_box := [0]
    img_cache := ["", "", "0"]
    req_cnt := 0
    while true:
        line := _mcp_read_line()
        if line == "__EOF__": break
        tr := sys_str_trim(line)
        if tr == "": continue
        req_cnt = req_cnt + 1
        if (req_cnt % 25) == 0: sp_cleanup_junk(&cfg)
        resp := _mcp_handle_request(tr, &cfg, &st, &ov, &ag, &rg, &ts, &prev_snap, &has_prev_box, &img_cache)
        if resp != "":
            _mcp_write_stdout(resp)
    sp_cleanup_junk(&cfg)

fn mcp_serve_http(&cfg: PcConfig, host: string, port: int):
    sp_cleanup_junk(&cfg)
    lfd := tcp_listen(port)
    if lfd < 0:
        put "Failed to listen on " + host + ":" + str(port)
        return
    st := safety_new()
    ov := overlay_new()
    ag := agenda_new()
    rg := reflex_guard_new(3)
    ts := trace_new("mcp_http")
    prev_snap := UiSnapshot(UiWindow("0x0", "", "", 0, 0, 0, 0, 0), [], 0, 0)
    has_prev_box := [0]
    img_cache := ["", "", "0"]
    while true:
        cfd := tcp_accept(lfd)
        if cfd < 0: continue
        raw := tcp_read(cfd, 65536)
        bpos := sys_str_find_from(raw, "\r\n\r\n", 0)
        body := ""
        if bpos >= 0:
            body = sys_str_trim(substring(raw, bpos + 4, string_length(raw) - bpos - 4))
        resp_body := "{\"ok\":true,\"server\":\"cluster-pcdrive\",\"transport\":\"streamable-http\"}"
        if body != "":
            r := _mcp_handle_request(body, &cfg, &st, &ov, &ag, &rg, &ts, &prev_snap, &has_prev_box, &img_cache)
            if r != "": resp_body = r
        http_resp := "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: " + str(string_length(resp_body)) + "\r\nConnection: close\r\n\r\n" + resp_body
        _ := tcp_write(cfd, http_resp)
        tcp_close(cfd)
