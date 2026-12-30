// platform.cl — Runtime Cross-OS Dispatcher (Linux / Windows / macOS)
import std.fs
import std.sysutil
import core

fn pc_detect_os() -> string:
    forced := pc_getenv("PCDRIVE_OS")
    if forced != "": return sys_str_lower(forced)
    if pc_getenv("OS") == "Windows_NT" or pc_getenv("WINDIR") != "":
        return "windows"
    if path_exists("/System/Library/CoreServices") != 0:
        return "macos"
    return "linux"
