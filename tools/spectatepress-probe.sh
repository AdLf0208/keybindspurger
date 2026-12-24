#!/usr/bin/env bash
# Gate probe for the spectatepress slice (key.debug.spectate, F3+N chord) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# spectatepress-slice/gate-spectatepress.log:
#   primary counted surface: ctl state .gamemode (agent/mod.rs:590 —
#     format!("{:?}", self.mode).to_lowercase()) — bound chord flips
#     creative<->spectator via previous_mode, widget-purged chord leaves it
#     exact; polled after each chord (remote packet path is async);
#   secondary: ctl status .creative bool (:1769); exact success/error line
#     counts in ctl messages 50 (remote-path feedback MEASURED, not assumed);
#   control N-alone tap -> gamemode + counts unchanged (screen recorded);
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier).
#   Gamemaster gate measured by the flip itself: a permission error line
#   (+1/chord, no flip) would be blocked(gamemaster) evidence.
#   OPEN: widget purge + reset commands run while SPECTATOR (3 bound flips
#   end creative->spectator) — measured here before the final leg is written.
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints SPCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/spectatepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-spprobe.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
rm -f "$SOCK"; cd "$SCRATCH"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $* =="; }
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
chat() { ctl chat "/keybindspurger $*" >/dev/null; ctl wait 3 >/dev/null; ctl messages 12 | jq -r '.chat[]' | grep -m1 '^keybindspurger:' || true; }
line() { chat "$@" | sed 's/^keybindspurger: //'; }
screen_now() { ctl state | jq -r '.screen // ""'; }
count_tok() { echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2; }
pos_now() { ctl state | jq -r '.player.position | @csv'; }
mode_now() { ctl state | jq -r '.gamemode // "null"'; }
creative_now() { ctl status | jq -r '.creative | if . == null then "null" else . end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
spec_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Set own game mode to Spectator Mode" || true; }
crea_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Set own game mode to Creative Mode" || true; }
err_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Unable to switch game mode; no permission" || true; }
mode_counts() { echo "spec=$(spec_count) crea=$(crea_count) err=$(err_count)"; }
opt_get() { ctl options-get key_key.debug.spectate | jq -r '.options["key_key.debug.spectate"].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.spectate:' "$f" || echo "ABSENT($f)"
}
poll_mode() { # $1 label $2 expected gamemode: poll .gamemode up to 12x wait 5 (async packet path)
    local i v
    for i in $(seq 1 12); do
        ctl wait 5 >/dev/null
        v=$(mode_now)
        echo "poll_mode $1 try$i: gamemode=$v expected=$2 creative=$(creative_now)"
        [ "$v" = "$2" ] && break
    done
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.spectate" ]; then
        echo "dispatch $1 (key.debug.spectate): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.spectate): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
overlay_diff() { # $1 $2 PNG paths; left overlay column x[0%,40%] y[0%,38%] thr>16 (debugpress shape)
    python3 - "$1" "$2" <<'PY'
import struct, sys, time, zlib
def decode(path):
    # Attempt 1 died on a zlib header error reading a just-written screenshot
    # (write race on the remote Xvfb); retry the whole read a few times.
    for attempt in range(4):
        try:
            return _decode_once(path)
        except Exception:
            if attempt == 3:
                raise
            time.sleep(1)
def _decode_once(path):
    d = open(path, 'rb').read(); assert d[:8] == b'\x89PNG\r\n\x1a\n', path
    pos = 8; idat = b''; w = h = bd = ct = None
    while pos < len(d):
        ln, typ = struct.unpack(">I4s", d[pos:pos+8]); chunk = d[pos:pos+8+ln]; pos += 12 + ln
        if typ == b'IHDR': w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        elif typ == b'IDAT': idat += chunk
        elif typ == b'IEND': break
    raw = zlib.decompress(idat)
    ch = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ct]; bpp = ch * (bd // 8); stride = w * bpp
    out = bytearray(h * stride); prev = bytearray(stride); p = 0
    for y in range(h):
        f = raw[p]; p += 1; row = bytearray(raw[p:p+stride]); p += stride
        if f == 1:
            for i in range(bpp, stride): row[i] = (row[i] + row[i-bpp]) & 255
        elif f == 2:
            for i in range(stride): row[i] = (row[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0
                row[i] = (row[i] + ((a + prev[i]) // 2)) & 255
        elif f == 4:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0; b = prev[i]; c = prev[i-bpp] if i >= bpp else 0
                pp = a + b - c; pa, pb, pc = abs(pp-a), abs(pp-b), abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
        out[y*stride:(y+1)*stride] = row; prev = row
    return w, h, bpp, bytes(out)
A = decode(sys.argv[1]); B = decode(sys.argv[2]); w, h = A[0], A[1]
wa, ha, ba, pa = A; wb, hb, bb, pb = B; n = 0
for y in range(0, min(h*38//100, hb)):
    for x in range(0, min(w*40//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
widget_purge_sp() { # debug; status in $status — runs in whatever mode the player is in (measured: spectator)
    line open >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] || fail "open did not reopen mod screen for probe purge (screen=$(screen_now), gamemode=$(mode_now))"
    local ui leg_cat_id leg_purge_id
    ui=$(ctl ui)
    leg_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "debug") | .id' | head -1)
    leg_purge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
    [ -n "$leg_cat_id" ] && [ -n "$leg_purge_id" ] || fail "a debug probe widget id was missing"
    ctl click "$leg_cat_id" >/dev/null; ctl wait 3 >/dev/null
    ctl click "$leg_purge_id" >/dev/null; ctl wait 3 >/dev/null
    status=$(line status); echo "status after the probe widget purge: $status"
    ctl wait 3 >/dev/null; ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = playing ] || fail "Escape did not close mod screen after probe purge (screen=$(screen_now), gamemode=$(mode_now))"
}
chord_phase() { # $1 key-label $2 ordering (o1|o2|o3|o4) $3 expected gamemode after (poll; o2 = unchanged, plain wait)
    local key=$1 ord=$2 exp=$3 mb ov ph ma ova pa_snap ovd scr_after snap odiff creb crea
    snap=$(seen_last "spectate $key before"); read -r seen_b last_b <<< "$snap"
    mb=$(mode_now); ov=$(ov_now); ph=$(pos_now); creb=$(creative_now)
    echo "SPCOUNT $key $ord before: gamemode=$mb creative=$creb overlay=$ov $(mode_counts) pos=$ph screen=$(screen_now) options-get=$(opt_get) line=$(opt_line)"
    ctl screenshot "$EV/raw/sp-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sp-$key-before.png"
    case "$ord" in
        o2) ctl key n tap >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key n tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key n down >/dev/null; ctl wait 5 >/dev/null; ctl key n up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.n tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    if [ "$ord" != "o2" ]; then poll_mode "$key-$ord" "$exp"; else ctl wait 10 >/dev/null; fi
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/sp-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sp-$key-after.png after-screen=$scr_after"
    ma=$(mode_now); ova=$(ov_now); pa_snap=$(pos_now); crea=$(creative_now)
    odiff=$(overlay_diff "$EV/raw/sp-$key-before.png" "$EV/raw/sp-$key-after.png") || odiff="?"
    echo "SPCOUNT $key $ord after: gamemode $mb -> $ma creative $creb -> $crea overlay $ov -> $ova $(mode_counts) pos $ph -> $pa_snap overlay_diff=$odiff screen=$scr_after options-get=$(opt_get) line=$(opt_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 8 | jq -r '.chat[]' | tail -8 | tr '\n' '|')"
    snap=$(seen_last "spectate $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "spectate-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "sp_${key//-/_}_mb='$mb'"; eval "sp_${key//-/_}_ma='$ma'"
    eval "sp_${key//-/_}_creb='$creb'"; eval "sp_${key//-/_}_crea='$crea'"
    eval "sp_${key//-/_}_ova='$ova'"; eval "sp_${key//-/_}_ovdiff='$odiff'"
    eval "sp_${key//-/_}_pb='$ph'"; eval "sp_${key//-/_}_pa='$pa_snap'"
    eval "sp_${key//-/_}_scr='$scr_after'"
    eval "sp_${key//-/_}_seen_before='$seen_b'"; eval "sp_${key//-/_}_seen_after='$seen_a'"
    eval "sp_${key//-/_}_last_after='$last_a'"
}
close_if_open() { # $1 label: if screen != playing, Esc once and record
    local scr; scr=$(screen_now)
    if [ "$scr" != "playing" ]; then
        echo "close_if_open $1: screen=$scr != playing; ctl key esc tap"
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
        echo "close_if_open $1: screen after esc = $(screen_now) gamemode=$(mode_now)"
    else
        echo "close_if_open $1: screen=playing, nothing to close"
    fi
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/spectatepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch spectatepress probe world (creative)"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state .debug (expected null — lean reply): $(ctl state | jq -c '.debug')"
echo "state .gamemode fresh (expected creative): $(mode_now)"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status .debug fresh: $(ctl status | jq -c '.debug') status .creative fresh: $(creative_now)"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "fresh gamemode=$(mode_now) creative=$(creative_now) overlay=$(ov_now) $(mode_counts) options-get-raw: $(ctl options-get key_key.debug.spectate) options-get: $(opt_get) line: $(opt_line)"
case "$st0" in *spectatekey=*|*spectateKey=*) echo "NOTE: a spectate status token exists: $st0";; *) echo "no spectate token in fresh status (expected: eight tokens, debugkey=key.debug.overlay, spectatorkey=key.spectatorHotbar)";; esac
ctl screenshot "$EV/raw/sp-static-rig.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/sp-static-rig.png (fresh creative rig; gamemode surface is parsed, screenshot is vision pairing)"

say "O2 control: n tap alone (no F3), bound"
chord_phase control-n o2 creative
close_if_open control-n

say "bound O1 chord: reset debug first, then f3 down + n tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) line: $(opt_line)"
chord_phase bound o1 spectator

say "bound O3 chord: f3 down + n down/up + f3 up (spectator -> creative via previous_mode)"
chord_phase bound-down o3 creative

say "bound O4 chord: f3 down + dotted key.keyboard.n tap + f3 up (creative -> spectator)"
chord_phase bound-dotted o4 spectator

say "purged O1 chord: widget purge debug WHILE SPECTATOR, then same chord"
echo "gamemode before widget purge: $(mode_now)"
widget_purge_sp
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) line: $(opt_line)"
chord_phase purged o1 spectator
close_if_open purged

say "reset O1 chord: reset debug (while spectator), then same chord (spectator -> creative)"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) line: $(opt_line)"
chord_phase reset o1 creative

echo "PROBE VERDICT (values from SPCOUNT lines; gate verdict rule in gate-spectatepress.log decides):"
echo "control-n mode ${sp_control_n_mb:-?}->${sp_control_n_ma:-?} creative ${sp_control_n_creb:-?}->${sp_control_n_crea:-?} overlay-after=${sp_control_n_ova:-?} overlaydiff=${sp_control_n_ovdiff:-?} pos ${sp_control_n_pb:-?}->${sp_control_n_pa:-?} screen=${sp_control_n_scr:-?} seen ${sp_control_n_seen_before:-?}->${sp_control_n_seen_after:-?} last=${sp_control_n_last_after:-?}"
echo "bound-o1 mode ${sp_bound_mb:-?}->${sp_bound_ma:-?} creative ${sp_bound_creb:-?}->${sp_bound_crea:-?} overlaydiff=${sp_bound_ovdiff:-?} pos ${sp_bound_pb:-?}->${sp_bound_pa:-?} screen=${sp_bound_scr:-?} seen ${sp_bound_seen_before:-?}->${sp_bound_seen_after:-?} last=${sp_bound_last_after:-?}"
echo "bound-o3 mode ${sp_bound_down_mb:-?}->${sp_bound_down_ma:-?} overlaydiff=${sp_bound_down_ovdiff:-?} seen ${sp_bound_down_seen_before:-?}->${sp_bound_down_seen_after:-?} last=${sp_bound_down_last_after:-?}"
echo "bound-o4 mode ${sp_bound_dotted_mb:-?}->${sp_bound_dotted_ma:-?} overlaydiff=${sp_bound_dotted_ovdiff:-?} seen ${sp_bound_dotted_seen_before:-?}->${sp_bound_dotted_seen_after:-?} last=${sp_bound_dotted_last_after:-?}"
echo "purged-o1 mode ${sp_purged_mb:-?}->${sp_purged_ma:-?} creative ${sp_purged_creb:-?}->${sp_purged_crea:-?} overlaydiff=${sp_purged_ovdiff:-?} pos ${sp_purged_pb:-?}->${sp_purged_pa:-?} screen=${sp_purged_scr:-?} seen ${sp_purged_seen_before:-?}->${sp_purged_seen_after:-?} last=${sp_purged_last_after:-?}"
echo "reset-o1 mode ${sp_reset_mb:-?}->${sp_reset_ma:-?} overlaydiff=${sp_reset_ovdiff:-?} seen ${sp_reset_seen_before:-?}->${sp_reset_seen_after:-?} last=${sp_reset_last_after:-?}"
echo "end state: screen=$(screen_now) gamemode=$(mode_now) creative=$(creative_now) overlay=$(ov_now) $(mode_counts) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) line=$(opt_line)"
