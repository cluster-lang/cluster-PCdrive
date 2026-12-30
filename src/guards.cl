// guards.cl — ReflexGuard (Loop Breaker), PlanGuard & ConsentGate
import std.sysutil
import core
import config
import safety_gate

model ReflexGuard:
    last_action_hash: string
    repeat_count: int
    max_repeats: int

fn reflex_guard_new(max_rep: int) -> ReflexGuard:
    return ReflexGuard("", 0, max_rep)

fn reflex_guard_check(&rg: ReflexGuard, action_sig: string, screen_changed: int) -> int:
    if screen_changed == 0 and action_sig == rg.last_action_hash:
        rg.repeat_count = rg.repeat_count + 1
        if rg.repeat_count >= rg.max_repeats:
            return 0
    else:
        rg.last_action_hash = action_sig
        rg.repeat_count = 1
    return 1

fn plan_guard_validate(plan_str: string) -> int:
    s := sys_str_trim(plan_str)
    if s == "": return 0
    parts := sys_str_split(s, ";")
    if list_size(parts) > 32: return 0
    return 1

fn consent_requires_confirmation(&cfg: PcConfig, verb: string, target: string) -> int:
    if cfg.confirm_destructive == 0: return 0
    if verb == "confirm": return 1
    if verb == "type" and safety_is_destructive_text(target) != 0: return 1
    return 0
