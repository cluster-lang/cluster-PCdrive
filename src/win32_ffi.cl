// win32_ffi.cl — Native Win32 C FFI Declarations (for Windows x86_64 Target Builds)
import core

extern fn GetForegroundWindow() -> ptr
extern fn SetForegroundWindow(hwnd: ptr) -> int
extern fn GetWindowTextA(hwnd: ptr, buf: ptr, max_cnt: int) -> int
extern fn GetWindowRect(hwnd: ptr, rect: ptr) -> int
extern fn MoveWindow(hwnd: ptr, x: int, y: int, w: int, h: int, repaint: int) -> int
extern fn SetCursorPos(x: int, y: int) -> int
extern fn GetCursorPos(pt: ptr) -> int
extern fn GetAsyncKeyState(vkey: int) -> int
extern fn mouse_event(flags: int, dx: int, dy: int, data: int, extra: int)
extern fn keybd_event(vk: int, scan: int, flags: int, extra: int)
extern fn OpenClipboard(hwnd: ptr) -> int
extern fn GetClipboardData(fmt: int) -> ptr
extern fn CloseClipboard() -> int

fn win32_is_esc_pressed() -> int:
    // VK_ESCAPE = 0x1B = 27
    if (GetAsyncKeyState(27) & 32768) != 0: return 1
    return 0
