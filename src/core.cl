// core.cl — Arena helpers, FNV-1a 64-bit hashing, monotonic clock, O(N) JSON helpers
import std.sysutil
import std.fs

extern fn clock_gettime(clk_id: int, tp: ptr) -> int
extern fn getuid() -> int
extern fn getpid() -> int
extern fn getenv(name: ptr) -> ptr
extern fn system(cmd: ptr) -> int
extern fn popen(cmd: ptr, mode: ptr) -> ptr
extern fn pclose(fp: ptr) -> int
extern fn fgets(buf: ptr, n: int, fp: ptr) -> ptr

fn _pc_read_u64_le(p: ptr) -> int:
    v := 0
    sh := 0
    i := 0
    while i < 8:
        v = v + ((ptr_read_u8(ptr_add(p, i)) & 255) << sh)
        sh = sh + 8
        i = i + 1
    return v

fn pc_now_us() -> int:
    tp := mem_alloc(16)
    i := 0
    while i < 16:
        ptr_write_u8(ptr_add(tp, i), 0)
        i = i + 1
    rc := clock_gettime(1, tp)
    if rc != 0:
        mem_free(tp)
        return 0
    sec := _pc_read_u64_le(tp)
    nsec := _pc_read_u64_le(ptr_add(tp, 8))
    mem_free(tp)
    return sec * 1000000 + (nsec / 1000)

fn pc_now_ms() -> int:
    return pc_now_us() / 1000

fn pc_getenv(name: string) -> string:
    n := string_length(name)
    nb := mem_alloc(n + 1)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(nb, i), byte_at(name, i))
        i = i + 1
    ptr_write_u8(ptr_add(nb, n), 0)
    vp := getenv(nb)
    mem_free(nb)
    if ptr_to_int(vp) == 0: return ""
    return cstr_to_str(vp)

fn pc_fnv1a64(s: string) -> int:
    h := 1469598103934665603
    n := string_length(s)
    i := 0
    while i < n:
        h = (h ^ (byte_at(s, i) & 255)) * 1099511628211
        i = i + 1
    if h < 0: h = 0 - h
    return h

fn pc_fnv1a64_str(s: string) -> string:
    return str(pc_fnv1a64(s))

fn pc_json_escape(s: string) -> string:
    n := string_length(s)
    if n == 0: return ""
    buf := mem_alloc(n * 6 + 4)
    out_i := 0
    i := 0
    while i < n:
        b := byte_at(s, i) & 255
        if b == 34:
            ptr_write_u8(ptr_add(buf, out_i), 92)
            ptr_write_u8(ptr_add(buf, out_i + 1), 34)
            out_i = out_i + 2
        elif b == 92:
            ptr_write_u8(ptr_add(buf, out_i), 92)
            ptr_write_u8(ptr_add(buf, out_i + 1), 92)
            out_i = out_i + 2
        elif b == 10:
            ptr_write_u8(ptr_add(buf, out_i), 92)
            ptr_write_u8(ptr_add(buf, out_i + 1), 110)
            out_i = out_i + 2
        elif b == 13:
            ptr_write_u8(ptr_add(buf, out_i), 92)
            ptr_write_u8(ptr_add(buf, out_i + 1), 114)
            out_i = out_i + 2
        elif b == 9:
            ptr_write_u8(ptr_add(buf, out_i), 92)
            ptr_write_u8(ptr_add(buf, out_i + 1), 116)
            out_i = out_i + 2
        elif b < 32:
            out_i = out_i
        else:
            ptr_write_u8(ptr_add(buf, out_i), b)
            out_i = out_i + 1
        i = i + 1
    res := str_from_parts(buf, out_i)
    mem_free(buf)
    return res

fn pc_exec_capture(cmd: string) -> string:
    cb := mem_alloc(string_length(cmd) + 1)
    i := 0
    while i < string_length(cmd):
        ptr_write_u8(ptr_add(cb, i), byte_at(cmd, i))
        i = i + 1
    ptr_write_u8(ptr_add(cb, string_length(cmd)), 0)
    mb := mem_alloc(2)
    ptr_write_u8(mb, 114)
    ptr_write_u8(ptr_add(mb, 1), 0)
    fp := popen(cb, mb)
    mem_free(cb)
    mem_free(mb)
    if ptr_to_int(fp) == 0: return ""
    line_buf := mem_alloc(4096)
    out := ""
    while ptr_to_int(fgets(line_buf, 4096, fp)) != 0:
        out = out + cstr_to_str(line_buf)
    mem_free(line_buf)
    _ := pclose(fp)
    return out

fn pc_exec_rc(cmd: string) -> int:
    cb := mem_alloc(string_length(cmd) + 1)
    i := 0
    while i < string_length(cmd):
        ptr_write_u8(ptr_add(cb, i), byte_at(cmd, i))
        i = i + 1
    ptr_write_u8(ptr_add(cb, string_length(cmd)), 0)
    rc := system(cb)
    mem_free(cb)
    return rc

fn pc_shell_quote(s: string) -> string:
    return "'" + sys_str_replace(s, "'", "'\\''") + "'"

fn pc_max(a: int, b: int) -> int:
    if a > b: return a
    return b

fn pc_min(a: int, b: int) -> int:
    if a < b: return a
    return b

fn pc_abs(a: int) -> int:
    if a < 0: return 0 - a
    return a
