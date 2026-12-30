// Pure-Cluster MCP Installer for cluster-PCdrive (OpenCode, Antigravity/AGY, Claude Code)
import std.fs
import std.sysutil

extern fn getenv(name: ptr) -> ptr

fn _mi_getenv(name: string) -> string:
    nb := mem_alloc(string_length(name) + 1)
    i := 0
    while i < string_length(name):
        ptr_write_u8(ptr_add(nb, i), byte_at(name, i))
        i = i + 1
    ptr_write_u8(ptr_add(nb, string_length(name)), 0)
    vp := getenv(nb)
    mem_free(nb)
    if ptr_to_int(vp) == 0: return ""
    return cstr_to_str(vp)

fn _mi_upsert_json(path: string, root_key: string, entry_json: string):
    raw := ""
    if path_exists(path) != 0: raw = sys_str_trim(read_text(path))
    if raw == "" or sys_str_starts(raw, "{") == 0:
        _ := write_text(path, "{\n  \"" + root_key + "\": {\n    \"cluster-pcdrive\": " + entry_json + "\n  }\n}\n")
        return
    if sys_str_find_from(raw, "\"cluster-pcdrive\"", 0) >= 0:
        return
    rk := "\"" + root_key + "\""
    pos := sys_str_find_from(raw, rk, 0)
    if pos >= 0:
        ob := sys_str_find_from(raw, "{", pos)
        if ob >= 0:
            before := substring(raw, 0, ob + 1)
            after := substring(raw, ob + 1, string_length(raw) - ob - 1)
            comma := "," if sys_str_starts(sys_str_trim(after), "}") == 0 else ""
            _ := write_text(path, before + "\n    \"cluster-pcdrive\": " + entry_json + comma + after)
            return
    rb := string_length(raw) - 1
    while rb > 0 and byte_at(raw, rb) != 125: rb = rb - 1
    before := sys_str_trim(substring(raw, 0, rb))
    comma := "," if string_length(before) > 1 else ""
    _ := write_text(path, before + comma + "\n  \"" + root_key + "\": {\n    \"cluster-pcdrive\": " + entry_json + "\n  }\n}\n")

fn main() -> int:
    home := _mi_getenv("HOME")
    bin := home + "/.local/bin/cluster-pcdrive"
    if path_exists(bin) == 0: bin = "./bin/cluster-pcdrive"
    oc := "{\"type\":\"local\",\"command\":[\"" + bin + "\",\"mcp\"],\"enabled\":true}"
    std_entry := "{\"command\":\"" + bin + "\",\"args\":[\"mcp\"]}"
    _mi_upsert_json(home + "/.config/opencode/opencode.json", "mcp", oc)
    _mi_upsert_json(home + "/.gemini/antigravity/mcp_config.json", "mcpServers", std_entry)
    _mi_upsert_json(home + "/.claude.json", "mcpServers", std_entry)
    put "Registered cluster-pcdrive MCP for OpenCode, AGY, and Claude Code."
    return 0
