// voice.cl — Live Audio Capture (parec/arecord), VAD, Whisper STT, Piper TTS & Voice Router
import std.sysutil
import std.fs
import core
import config
import overlay

model VoiceCommand:
    matched: int
    kind: string
    arg: string

fn voice_parse_transcript(text: string) -> VoiceCommand:
    lo := sys_str_trim(sys_str_lower(text))
    if lo == "":
        return VoiceCommand(0, "", "")
    if lo == "show numbers" or lo == "numbers":
        return VoiceCommand(1, "show_numbers", "")
    if lo == "stop listening" or lo == "mute":
        return VoiceCommand(1, "stop_listening", "")
    if lo == "hide notch" or lo == "hide the notch":
        return VoiceCommand(1, "hide_notch", "")
    if lo == "show notch" or lo == "show the notch":
        return VoiceCommand(1, "show_notch", "")
    if lo == "stop" or lo == "abort" or lo == "cancel":
        return VoiceCommand(1, "emergency_stop", "")
    if sys_str_starts(lo, "click ") != 0:
        num_s := sys_str_trim(substring(lo, 6, string_length(lo) - 6))
        if sys_str_starts(num_s, "number ") != 0:
            num_s = sys_str_trim(substring(num_s, 7, string_length(num_s) - 7))
        n := to_int(num_s)
        if n > 0:
            return VoiceCommand(1, "click_number", str(n))
        if num_s != "":
            return VoiceCommand(1, "click_label", num_s)
    return VoiceCommand(1, "steer", text)

fn voice_match_badge_by_label(&ov: OverlayState, label: string) -> int:
    q := sys_str_lower(sys_str_trim(label))
    if q == "": return -1
    i := 0
    while i < list_size(ov.badges):
        b := ov.badges[(i)]
        if sys_str_find_from(sys_str_lower(b.name), q, 0) >= 0:
            return b.badge_id
        i = i + 1
    return -1

fn voice_vad_energy(pcm_s16: ptr, num_samples: int, thresh: int) -> int:
    if ptr_to_int(pcm_s16) == 0 or num_samples <= 0: return 0
    acc := 0
    i := 0
    while i < num_samples:
        lo := ptr_read_u8(ptr_add(pcm_s16, i * 2)) & 255
        hi := ptr_read_u8(ptr_add(pcm_s16, i * 2 + 1)) & 255
        v := lo + (hi << 8)
        if (v & 32768) != 0: v = v - 65536
        acc = acc + pc_abs(v)
        i = i + 1
    avg := acc / num_samples
    if avg >= thresh: return 1
    return 0

fn voice_audio_backend_probe() -> string:
    if pc_exec_rc("command -v parec >/dev/null 2>&1") == 0: return "pulse-parec"
    if pc_exec_rc("command -v arecord >/dev/null 2>&1") == 0: return "alsa-arecord"
    return "none"

fn voice_stt_available(&cfg: PcConfig) -> int:
    if pc_exec_rc("command -v " + pc_shell_quote(cfg.whisper_bin) + " >/dev/null 2>&1") == 0:
        return 1
    return 0

fn voice_listen_once(&cfg: PcConfig, secs: int) -> VoiceCommand:
    if voice_stt_available(&cfg) == 0 or cfg.whisper_model == "":
        return VoiceCommand(0, "", "")
    pc_ensure_state_dir(&cfg)
    wav_p := cfg.state_dir + "/voice_clip.wav"
    abk := voice_audio_backend_probe()
    rc := 1
    if abk == "alsa-arecord":
        rc = pc_exec_rc("arecord -f S16_LE -r 16000 -c 1 -d " + str(secs) + " -q " + pc_shell_quote(wav_p) + " 2>/dev/null")
    elif abk == "pulse-parec":
        rc = pc_exec_rc("timeout " + str(secs) + " parec --rate=16000 --channels=1 --format=s16le --file-format=wav " + pc_shell_quote(wav_p) + " 2>/dev/null || true")
    if rc != 0 and path_exists(wav_p) == 0:
        return VoiceCommand(0, "", "")
    txt := sys_str_trim(pc_exec_capture(pc_shell_quote(cfg.whisper_bin) + " -m " + pc_shell_quote(cfg.whisper_model) + " -f " + pc_shell_quote(wav_p) + " --no-timestamps -nt 2>/dev/null || true"))
    return voice_parse_transcript(txt)

fn voice_speak(text: string) -> int:
    if text == "": return 0
    if pc_exec_rc("command -v piper >/dev/null 2>&1") == 0:
        return 1 if pc_exec_rc("printf '%s\n' " + pc_shell_quote(text) + " | piper --output-raw 2>/dev/null | aplay -r 22050 -f S16_LE -q >/dev/null 2>&1") == 0 else 0
    if pc_exec_rc("command -v espeak-ng >/dev/null 2>&1") == 0:
        return 1 if pc_exec_rc("espeak-ng " + pc_shell_quote(text) + " >/dev/null 2>&1 &") == 0 else 0
    return 0
