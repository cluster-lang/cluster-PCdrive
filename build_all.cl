// Pure-Cluster Cross-OS Build Script (Linux / macOS / Windows)
import std.sysutil

extern fn system(cmd: ptr) -> int

fn main() -> int:
    s := "bash build_all.sh"
    cb := mem_alloc(string_length(s) + 1)
    i := 0
    while i < string_length(s):
        ptr_write_u8(ptr_add(cb, i), byte_at(s, i))
        i = i + 1
    ptr_write_u8(ptr_add(cb, string_length(s)), 0)
    rc := system(cb)
    mem_free(cb)
    return rc
