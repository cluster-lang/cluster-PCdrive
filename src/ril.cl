// ril.cl — RIL v2 (Real-time Interaction Language) Compact Action DSL & Streaming Parser
import std.sysutil
import core

model RilStep:
    verb: string
    target: string
    arg1: string
    arg2: string

fn ril_system_prompt() -> string:
    return "RIL desktop reflex. Emit ONLY one «...» command. Verbs: click!id|x,y | dbl!id | rclick!id | toggle!id | select!id | annotate!x,y | type!\"txt\" | key!combo | scroll!dir,n | open!\"url\" | app!\"name\" | switch!\"tab\" | focus!\"win\" | confirm!act | wait_speech! | noop! | stop! | escalate!vision|plan,\"why\" | done!\"msg\""

fn _ril_strip_quotes(s: string) -> string:
    t := sys_str_trim(s)
    n := string_length(t)
    if n >= 2 and byte_at(t, 0) == 34 and byte_at(t, n - 1) == 34:
        return substring(t, 1, n - 2)
    return t

fn ril_parse_stream(raw: string) -> vector[RilStep]:
    steps: vector[RilStep] = []
    s := sys_str_trim(raw)
    s = sys_str_replace(s, "«", "")
    s = sys_str_replace(s, "»", "")
    s = sys_str_trim(s)
    if s == "": return steps

    parts := sys_str_split(s, ">")
    i := 0
    while i < list_size(parts):
        tok := sys_str_trim(parts[(i)])
        if tok != "":
            bang := sys_str_find_from(tok, "!", 0)
            verb := tok
            rest := ""
            if bang >= 0:
                verb = sys_str_lower(sys_str_trim(substring(tok, 0, bang)))
                rest = sys_str_trim(substring(tok, bang + 1, string_length(tok) - bang - 1))
            if verb == "type" or verb == "open" or verb == "app" or verb == "switch" or verb == "focus" or verb == "done":
                list_push(steps, RilStep(verb, _ril_strip_quotes(rest), "", ""))
            elif verb == "scroll" or verb == "escalate" or verb == "confirm":
                args := sys_str_split(rest, ",")
                a1 := _ril_strip_quotes(args[(0)]) if list_size(args) >= 1 else ""
                a2 := _ril_strip_quotes(args[(1)]) if list_size(args) >= 2 else ""
                list_push(steps, RilStep(verb, a1, a2, ""))
            else:
                list_push(steps, RilStep(verb, _ril_strip_quotes(rest), "", ""))
        i = i + 1
    return steps
