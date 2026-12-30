// macos_ffi.cl — Native macOS CoreGraphics & ApplicationServices FFI (for Darwin Target Builds)
import core

extern fn CGMainDisplayID() -> int
extern fn CGDisplayPixelsWide(display: int) -> int
extern fn CGDisplayPixelsHigh(display: int) -> int
extern fn CGEventCreateMouseEvent(src: ptr, ev_type: int, pt_x: float, pt_y: float, btn: int) -> ptr
extern fn CGEventPost(tap: int, ev: ptr)
extern fn CFRelease(cf: ptr)
extern fn AXUIElementCreateSystemWide() -> ptr
extern fn AXIsProcessTrusted() -> int
