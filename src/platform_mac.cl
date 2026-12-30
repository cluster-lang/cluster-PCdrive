// platform_mac.cl — macOS AXUIElement, Quartz/JXA Window Manager, Clipboard & Apps
import std.sysutil
import core

fn mac_list_windows_tsv() -> string:
    jxa := "osascript -l JavaScript -e 'var se=Application(\"System Events\"); se.processes.whose({backgroundOnly:false})().map(function(p){try{return p.name()+\"|\"+p.windows[0].name()}catch(e){return \"\"}}).filter(Boolean).join(\"\\n\")'"
    return sys_str_trim(pc_exec_capture(jxa))

fn mac_ax_observe_tsv(max_nodes: int) -> string:
    jxa := "osascript -l JavaScript -e 'var se=Application(\"System Events\"); var p=se.processes.whose({frontmost:true})[0]; var w=p.windows[0]; var els=w.entireContents().slice(0," + str(max_nodes) + "); els.map(function(e){try{var r=e.role();var n=e.name()||\"\";var pos=e.position();var sz=e.size();return r+\"\\t\"+n+\"\\t\\t\"+pos[0]+\"\\t\"+pos[1]+\"\\t\"+sz[0]+\"\\t\"+sz[1]+\"\\t1\\t1\\t0\"}catch(x){return \"\"}}).filter(Boolean).join(\"\\n\")'"
    return sys_str_trim(pc_exec_capture(jxa))

fn mac_input_dispatch(action: string, x: int, y: int, text_arg: string, key_arg: string) -> int:
    if action == "click" or action == "double_click" or action == "right_click" or action == "move":
        if pc_exec_rc("command -v cliclick >/dev/null 2>&1") == 0:
            if action == "move": return pc_exec_rc("cliclick m:" + str(x) + "," + str(y))
            if action == "click": return pc_exec_rc("cliclick c:" + str(x) + "," + str(y))
            if action == "double_click": return pc_exec_rc("cliclick dc:" + str(x) + "," + str(y))
            if action == "right_click": return pc_exec_rc("cliclick rc:" + str(x) + "," + str(y))
        jxa := "osascript -l JavaScript -e 'ObjC.import(\"CoreGraphics\"); var pt={x:" + str(x) + ",y:" + str(y) + "}; var mv=$.CGEventCreateMouseEvent(null,$.kCGEventMouseMoved,pt,0); $.CGEventPost($.kCGHIDEventTap,mv);'"
        return pc_exec_rc(jxa)
    if action == "type":
        return pc_exec_rc("osascript -e 'tell application \"System Events\" to keystroke " + pc_shell_quote(text_arg) + "'")
    if action == "press" or action == "hotkey":
        return pc_exec_rc("osascript -e 'tell application \"System Events\" to keystroke " + pc_shell_quote(key_arg) + "'")
    return 0

fn mac_read_clipboard() -> string:
    return sys_str_trim(pc_exec_capture("pbpaste 2>/dev/null || true"))

fn mac_launch_app(query: string) -> string:
    if pc_exec_rc("open -a " + pc_shell_quote(query)) == 0:
        return query
    return ""

fn mac_grab_screen_png(out_png: string) -> int:
    return 1 if pc_exec_rc("screencapture -x " + pc_shell_quote(out_png)) == 0 else 0
