// platform_win.cl — Windows UIA Tree, Win32 Window Manager, SendInput, Clipboard & Apps
import std.sysutil
import core

fn win_list_windows_tsv() -> string:
    ps := "powershell -NoProfile -Command \"Get-Process | Where-Object MainWindowTitle | ForEach-Object { ($_.MainWindowHandle.ToString() + '|' + $_.MainWindowTitle + '|' + $_.ProcessName) }\""
    return sys_str_trim(pc_exec_capture(ps))

fn win_uia_observe_tsv(max_nodes: int) -> string:
    ps := "powershell -NoProfile -Command \"Add-Type -AssemblyName UIAutomationClient; $r=[System.Windows.Automation.AutomationElement]::FocusedElement; if($r){ $r.FindAll([System.Windows.Automation.TreeScope]::Subtree,[System.Windows.Automation.Condition]::TrueCondition) | Select-Object -First " + str(max_nodes) + " | ForEach-Object { $b=$_.Current.BoundingRectangle; $nm=($_.Current.Name -replace '[\\t\\r\\n]',' '); $rl=($_.Current.ControlType.ProgrammaticName -replace 'ControlType\\.',''); ($rl + \"`t\" + $nm + \"`t`t\" + [int]$b.X + \"`t\" + [int]$b.Y + \"`t\" + [int]$b.Width + \"`t\" + [int]$b.Height + \"`t1`t1`t0\") } }\""
    return sys_str_trim(pc_exec_capture(ps))

fn win_input_dispatch(action: string, x: int, y: int, text_arg: string, key_arg: string) -> int:
    if action == "move" or action == "click" or action == "double_click" or action == "right_click":
        clk := ""
        if action == "click": clk = "[W]::mouse_event(2,0,0,0,0);[W]::mouse_event(4,0,0,0,0);"
        elif action == "double_click": clk = "[W]::mouse_event(2,0,0,0,0);[W]::mouse_event(4,0,0,0,0);[W]::mouse_event(2,0,0,0,0);[W]::mouse_event(4,0,0,0,0);"
        elif action == "right_click": clk = "[W]::mouse_event(8,0,0,0,0);[W]::mouse_event(16,0,0,0,0);"
        ps := "powershell -NoProfile -Command \"Add-Type -MemberDefinition '[DllImport(\\\"user32.dll\\\")]public static extern bool SetCursorPos(int X,int Y);[DllImport(\\\"user32.dll\\\")]public static extern void mouse_event(int f,int dx,int dy,int d,int e);' -Name W -Namespace U; [U.W]::SetCursorPos(" + str(x) + "," + str(y) + ");" + clk + "\""
        return pc_exec_rc(ps)
    if action == "type":
        ps := "powershell -NoProfile -Command \"Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.SendKeys]::SendWait(" + pc_shell_quote(text_arg) + ")\""
        return pc_exec_rc(ps)
    if action == "press" or action == "hotkey":
        ps := "powershell -NoProfile -Command \"Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.SendKeys]::SendWait(" + pc_shell_quote(key_arg) + ")\""
        return pc_exec_rc(ps)
    return 0

fn win_read_clipboard() -> string:
    return sys_str_trim(pc_exec_capture("powershell -NoProfile -Command \"Get-Clipboard\" 2>NUL || true"))

fn win_launch_app(query: string) -> string:
    rc := pc_exec_rc("powershell -NoProfile -Command \"Start-Process " + pc_shell_quote(query) + "\"")
    if rc == 0: return query
    return ""

fn win_grab_screen_png(out_png: string) -> int:
    ps := "powershell -NoProfile -Command \"Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; $g=[System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size); $bmp.Save(" + pc_shell_quote(out_png) + ",[System.Drawing.Imaging.ImageFormat]::Png)\""
    return 1 if pc_exec_rc(ps) == 0 else 0
