// apps_linux.cl — Cross-OS Application Catalog & Detached Launcher (with Profile/Args)
import std.fs
import std.sysutil
import core
import platform
import platform_win
import platform_mac

extern fn fork() -> int
extern fn setsid() -> int
extern fn _exit(code: int)

model DesktopApp:
    name: string
    exec_cmd: string
    desktop_file: string

fn _apps_clean_exec(raw_exec: string) -> string:
    s := sys_str_replace(raw_exec, " %u", "")
    s = sys_str_replace(s, " %U", "")
    s = sys_str_replace(s, " %f", "")
    s = sys_str_replace(s, " %F", "")
    s = sys_str_replace(s, " %i", "")
    s = sys_str_replace(s, " %c", "")
    s = sys_str_replace(s, " %k", "")
    return sys_str_trim(s)

fn apps_list_installed(max_apps: int) -> vector[DesktopApp]:
    out: vector[DesktopApp] = []
    home := pc_getenv("HOME")
    cmd := "grep -l '^Type=Application' /usr/share/applications/*.desktop "
    if home != "":
        cmd = cmd + home + "/.local/share/applications/*.desktop "
    cmd = cmd + "2>/dev/null | head -n " + str(max_apps)
    files_raw := sys_str_trim(pc_exec_capture(cmd))
    if files_raw == "": return out
    files := sys_str_split(files_raw, "\n")
    i := 0
    while i < list_size(files):
        fp := sys_str_trim(files[(i)])
        if fp != "" and path_exists(fp) != 0:
            txt := read_text(fp)
            lines := sys_str_split(txt, "\n")
            nm := ""
            ex := ""
            nodisp := 0
            j := 0
            while j < list_size(lines):
                ln := sys_str_trim(lines[(j)])
                if nm == "" and sys_str_starts(ln, "Name=") != 0:
                    nm = substring(ln, 5, string_length(ln) - 5)
                elif ex == "" and sys_str_starts(ln, "Exec=") != 0:
                    ex = _apps_clean_exec(substring(ln, 5, string_length(ln) - 5))
                elif ln == "NoDisplay=true" or ln == "Hidden=true":
                    nodisp = 1
                j = j + 1
            if nodisp == 0 and nm != "" and ex != "":
                list_push(out, DesktopApp(nm, ex, fp))
        i = i + 1
    return out

fn apps_launch_with_args(query: string, extra_args: string) -> string:
    os_nm := pc_detect_os()
    if os_nm == "windows": return win_launch_app(query)
    if os_nm == "macos": return mac_launch_app(query)
    qlo := sys_str_lower(sys_str_trim(query))
    if qlo == "": return ""
    apps := apps_list_installed(120)
    cmd := ""
    matched_name := ""
    i := 0
    while i < list_size(apps):
        a := apps[(i)]
        if sys_str_find_from(sys_str_lower(a.name), qlo, 0) >= 0:
            cmd = a.exec_cmd
            matched_name = a.name
            break
        i = i + 1
    if cmd == "":
        if pc_exec_rc("command -v " + pc_shell_quote(query) + " >/dev/null 2>&1") == 0:
            cmd = query
            matched_name = query
    if cmd == "": return ""
    full_cmd := cmd + (" " + extra_args if extra_args != "" else "")
    pid := fork()
    if pid == 0:
        _ := setsid()
        _ := pc_exec_rc(full_cmd + " >/dev/null 2>&1 &")
        _exit(0)
    return matched_name

fn apps_launch(query: string) -> string:
    return apps_launch_with_args(query, "")
