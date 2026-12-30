// byos.cl — BYOS CLI, Local Reflex (llama-server) & Direct std.tls Cloud API Clients
import std.net
import std.tls
import std.sysutil
import core
import config

model ByosProvider:
    name: string
    transport: string
    available: int

fn byos_detect_providers() -> vector[ByosProvider]:
    out: vector[ByosProvider] = []
    cli_names := ["claude", "opencode", "codex", "gemini", "ollama", "llama-server"]
    i := 0
    while i < list_size(cli_names):
        nm := cli_names[(i)]
        avail := 1 if pc_exec_rc("command -v " + nm + " >/dev/null 2>&1") == 0 else 0
        list_push(out, ByosProvider(nm, "cli", avail))
        i = i + 1
    if pc_getenv("OPENAI_API_KEY") != "": list_push(out, ByosProvider("openai-api", "https-tls", 1))
    if pc_getenv("ANTHROPIC_API_KEY") != "": list_push(out, ByosProvider("anthropic-api", "https-tls", 1))
    if pc_getenv("GEMINI_API_KEY") != "": list_push(out, ByosProvider("gemini-api", "https-tls", 1))
    return out

fn _byos_https_post(host: string, path: string, extra_hdrs: string, body: string) -> string:
    tfd := tls_socket_connect(host, 443, 0)
    if tfd < 0: return ""
    req := "POST " + path + " HTTP/1.1\r\nHost: " + host + "\r\nContent-Type: application/json\r\n" + extra_hdrs + "Content-Length: " + str(string_length(body)) + "\r\nConnection: close\r\n\r\n" + body
    _ := tls_socket_write(tfd, req)
    resp := tls_socket_read(tfd, 65536)
    tls_socket_close(tfd)
    return resp

fn byos_local_reflex(prompt: string, max_tokens: int) -> string:
    fd := tcp_connect("127.0.0.1", 8080)
    if fd < 0: return ""
    body := "{\"prompt\":\"" + pc_json_escape(prompt) + "\",\"n_predict\":" + str(max_tokens) + ",\"temperature\":0.0}"
    req := "POST /completion HTTP/1.1\r\nHost: 127.0.0.1:8080\r\nContent-Type: application/json\r\nContent-Length: " + str(string_length(body)) + "\r\nConnection: close\r\n\r\n" + body
    _ := tcp_write(fd, req)
    resp := tcp_read(fd, 32768)
    tcp_close(fd)
    p := sys_str_find_from(resp, "\"content\"", 0)
    if p < 0: return ""
    q1 := sys_str_find_from(resp, "\"", p + 9)
    if q1 < 0: return ""
    q2 := sys_str_find_from(resp, "\"", q1 + 1)
    if q2 <= q1: return ""
    return substring(resp, q1 + 1, q2 - q1 - 1)

fn byos_invoke_prompt(&cfg: PcConfig, provider: string, prompt: string) -> string:
    prov := provider if provider != "" else cfg.default_provider
    if prov == "local_reflex":
        lr := byos_local_reflex(prompt, 64)
        if lr != "": return lr
    if prov == "openai-api":
        key := pc_getenv("OPENAI_API_KEY")
        if key != "":
            body := "{\"model\":\"gpt-4o-mini\",\"messages\":[{\"role\":\"user\",\"content\":\"" + pc_json_escape(prompt) + "\"}]}"
            return _byos_https_post("api.openai.com", "/v1/chat/completions", "Authorization: Bearer " + key + "\r\n", body)
    if prov == "anthropic-api":
        key := pc_getenv("ANTHROPIC_API_KEY")
        if key != "":
            body := "{\"model\":\"claude-3-5-haiku-latest\",\"max_tokens\":256,\"messages\":[{\"role\":\"user\",\"content\":\"" + pc_json_escape(prompt) + "\"}]}"
            return _byos_https_post("api.anthropic.com", "/v1/messages", "x-api-key: " + key + "\r\nanthropic-version: 2023-06-01\r\n", body)
    if prov == "gemini-api":
        key := pc_getenv("GEMINI_API_KEY")
        if key != "":
            body := "{\"contents\":[{\"parts\":[{\"text\":\"" + pc_json_escape(prompt) + "\"}]}]}"
            return _byos_https_post("generativelanguage.googleapis.com", "/v1beta/models/gemini-2.0-flash:generateContent?key=" + key, "", body)
    if prov == "claude" and pc_exec_rc("command -v claude >/dev/null 2>&1") == 0:
        return sys_str_trim(pc_exec_capture("claude -p " + pc_shell_quote(prompt) + " 2>/dev/null || true"))
    if prov == "opencode" and pc_exec_rc("command -v opencode >/dev/null 2>&1") == 0:
        return sys_str_trim(pc_exec_capture("opencode run " + pc_shell_quote(prompt) + " 2>/dev/null || true"))
    if prov == "codex" and pc_exec_rc("command -v codex >/dev/null 2>&1") == 0:
        return sys_str_trim(pc_exec_capture("codex exec " + pc_shell_quote(prompt) + " 2>/dev/null || true"))
    if prov == "ollama" and pc_exec_rc("command -v ollama >/dev/null 2>&1") == 0:
        return sys_str_trim(pc_exec_capture("ollama run llama3.2 " + pc_shell_quote(prompt) + " 2>/dev/null || true"))
    return "{\"ok\":false,\"error\":\"provider_unavailable:" + prov + "\"}"
