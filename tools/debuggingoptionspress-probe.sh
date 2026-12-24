#!/usr/bin/env bash
# Gate probe for the debuggingoptionspress slice (key.debug.debugOptions,
# F3+F6 chord) — evidence only, not shipped. Expected values stated PRE-PLAY
# in debuggingoptionspress-slice/gate-debuggingoptionspress.log:
#   primary counted surface: parsed screen spelling "debug-options"
#     (control.rs:1593 screen_name; agent/mod.rs:502 screen_label, same
#     string) while the debug options screen is open, "playing" otherwise;
#   secondary: .gamemode creative exact + .creative true throughout (open/
#     Esc-close/interrupt never changes the mode); exact spec/crea counts in
#     ctl messages 50 unchanged in every phase;
#   control F6-alone tap -> screen playing exact (no non-debug sibling
#     shares F6, 0 KeyF6 arms — measured);
#   interrupt: F3+F4 opens the switcher, an F6 press while it is open
#     closes it without apply and opens debug-options (wrapper
#     debug_keys.rs:105-109 — measured with F3 still held);
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier);
#   centre diff thr>16 x[20%,80%] y[20%,80%]: bound/reset/interrupt open
#     >5000, purged <5000 (thresholds stated pre-play, probe measures).
# A measured pattern other than the expectations is a result (blocked gap),
# not a probe failure. Prints DOCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/debuggingoptionspress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-doprobe.XXXXXX")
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
mode_counts() { echo "spec=$(spec_count) crea=$(crea_count)"; }
opt_get() { ctl options-get key_key.debug.debugOptions | jq -r '.options["key_key.debug.debugOptions"].value // ""'; }
opt_files() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_files)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.debugOptions:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.debugOptions" ]; then
        echo "dispatch $1 (key.debug.debugOptions): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.debugOptions): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
centre_diff() { # $1 $2 PNG paths; centre region x[20%,80%] y[20%,80%] thr>16 (quickpress shape)
    python3 - "$1" "$2" <<'PY'
import struct, sys, time, zlib
def decode(path):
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
for y in range(min(h*80//100, hb)*1):
    if y < h*20//100: continue
    for x in range(w*20//100, min(w*80//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
widget_purge_do() { # debug; status in $status — runs while playing/creative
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
poll_screen() { # $1 label $2 expected screen
    local i v
    for i in $(seq 1 6); do
        v=$(screen_now)
        echo "poll_screen $1 try$i: screen=$v expected=$2"
        [ "$v" = "$2" ] && break
        ctl wait 5 >/dev/null
    done
}
chord_phase() { # $1 key-label $2 ordering (o1|o2|o3|o4) $3 expected screen while open (debug-options|playing)
    local key=$1 ord=$2 exp=$3 mb ov ph creb specb creab scrb snap seen_b last_b last_a seen_a
    local scr_open scr_closed mg creao ma ova pa cdiff
    snap=$(seen_last "options $key before"); read -r seen_b last_b <<< "$snap"
    mb=$(mode_now); ov=$(ov_now); ph=$(pos_now); creb=$(creative_now)
    specb=$(spec_count); creab=$(crea_count); scrb=$(screen_now)
    echo "DOCOUNT $key $ord before: screen=$scrb gamemode=$mb creative=$creb overlay=$ov spec=$specb crea=$creab pos=$ph options-get=$(opt_get) line=$(opt_line)"
    ctl screenshot "$EV/raw/dop-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/dop-$key-before.png"
    case "$ord" in
        o2) ctl key f6 tap >/dev/null; ctl wait 10 >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key f6 tap >/dev/null; ctl wait 10 >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key f6 down >/dev/null; ctl wait 5 >/dev/null; ctl key f6 up >/dev/null; ctl wait 10 >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.f6 tap >/dev/null; ctl wait 10 >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    if [ "$ord" != "o2" ] && [ "$exp" = "debug-options" ]; then
        poll_screen "$key-$ord" "$exp"
    fi
    scr_open=$(screen_now)
    ctl screenshot "$EV/raw/dop-$key-open.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/dop-$key-open.png open-screen=$scr_open ctl-ui=$(ctl ui | jq -c '.widgets // .') ctl-status-screen=$(ctl status | jq -c '.screen // "null"')"
    mg=$(mode_now); creao=$(creative_now)
    echo "DOCOUNT $key $ord open: screen $scrb -> $scr_open (expected $exp) gamemode=$mg creative=$creao spec=$(spec_count) crea=$(crea_count) overlay=$(ov_now)"
    if [ "$ord" != "o2" ]; then
        if [ "$scr_open" = "debug-options" ]; then
            ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
            echo "DOCOUNT $key $ord esc-close: screen=$(screen_now)"
        fi
        ctl key f3 up >/dev/null; ctl wait 5 >/dev/null
    fi
    scr_closed=$(screen_now)
    ctl screenshot "$EV/raw/dop-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/dop-$key-after.png after-screen=$scr_closed"
    ma=$(mode_now); ova=$(ov_now); pa=$(pos_now)
    cdiff=$(centre_diff "$EV/raw/dop-$key-before.png" "$EV/raw/dop-$key-open.png") || cdiff="?"
    echo "DOCOUNT $key $ord after: screen-open=$scr_open screen-closed=$scr_closed gamemode $mb -> $ma creative $creb -> $(creative_now) overlay $ov -> $ova $(mode_counts) pos $ph -> $pa centre_diff=$cdiff options-get=$(opt_get) line=$(opt_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 8 | jq -r '.chat[]' | tail -8 | tr '\n' '|')"
    snap=$(seen_last "options $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "options-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "do_${key//-/_}_mb='$mb'"; eval "do_${key//-/_}_ma='$ma'"
    eval "do_${key//-/_}_creb='$creb'"; eval "do_${key//-/_}_crea='$(creative_now)'"
    eval "do_${key//-/_}_ova='$ova'"; eval "do_${key//-/_}_cdiff='$cdiff'"
    eval "do_${key//-/_}_pb='$ph'"; eval "do_${key//-/_}_pa='$pa'"
    eval "do_${key//-/_}_open='$scr_open'"; eval "do_${key//-/_}_closed='$scr_closed'"
    eval "do_${key//-/_}_seen_before='$seen_b'"; eval "do_${key//-/_}_seen_after='$seen_a'"
    eval "do_${key//-/_}_last_after='$last_a'"
}
interrupt_phase() { # bound: f3 down + f4 tap (switcher), f6 tap under it, esc, f3 up
    local mb ov ph creb specb creab scrb snap seen_b last_b last_a seen_a scr_sw scr_open scr_closed ma ova pa cdiff
    snap=$(seen_last "options interrupt before"); read -r seen_b last_b <<< "$snap"
    mb=$(mode_now); ov=$(ov_now); ph=$(pos_now); creb=$(creative_now)
    specb=$(spec_count); creab=$(crea_count); scrb=$(screen_now)
    echo "DOCOUNT interrupt before: screen=$scrb gamemode=$mb creative=$creb overlay=$ov spec=$specb crea=$creab pos=$ph options-get=$(opt_get) line=$(opt_line)"
    ctl screenshot "$EV/raw/dop-interrupt-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/dop-interrupt-before.png"
    ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
    ctl key f4 tap >/dev/null; ctl wait 10 >/dev/null
    poll_screen interrupt-switcher gamemode-switcher
    scr_sw=$(screen_now)
    ctl screenshot "$EV/raw/dop-interrupt-switcher.png" >/dev/null 2>&1 || true
    echo "DOCOUNT interrupt switcher: screen=$scr_sw (expected gamemode-switcher) gamemode=$(mode_now) creative=$(creative_now) overlay=$(ov_now) $(mode_counts)"
    echo "screenshot: $EV/raw/dop-interrupt-switcher.png switcher-screen=$scr_sw"
    ctl key f6 tap >/dev/null; ctl wait 10 >/dev/null
    poll_screen interrupt-options debug-options
    scr_open=$(screen_now)
    ctl screenshot "$EV/raw/dop-interrupt-open.png" >/dev/null 2>&1 || true
    echo "DOCOUNT interrupt open: screen $scr_sw -> $scr_open (expected debug-options) gamemode=$(mode_now) creative=$(creative_now) spec=$(spec_count) crea=$(crea_count) overlay=$(ov_now)"
    echo "screenshot: $EV/raw/dop-interrupt-open.png open-screen=$scr_open ctl-ui=$(ctl ui | jq -c '.widgets // .') ctl-status-screen=$(ctl status | jq -c '.screen // "null"')"
    if [ "$scr_open" = "debug-options" ]; then
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
        echo "DOCOUNT interrupt esc-close: screen=$(screen_now)"
    fi
    ctl key f3 up >/dev/null; ctl wait 5 >/dev/null
    scr_closed=$(screen_now)
    ctl screenshot "$EV/raw/dop-interrupt-after.png" >/dev/null 2>&1 || true
    ma=$(mode_now); ova=$(ov_now); pa=$(pos_now)
    cdiff=$(centre_diff "$EV/raw/dop-interrupt-before.png" "$EV/raw/dop-interrupt-open.png") || cdiff="?"
    echo "DOCOUNT interrupt after: screen-switcher=$scr_sw screen-open=$scr_open screen-closed=$scr_closed gamemode $mb -> $ma creative $creb -> $(creative_now) overlay $ov -> $ova $(mode_counts) pos $ph -> $pa centre_diff=$cdiff options-get=$(opt_get) line=$(opt_line)"
    snap=$(seen_last "options interrupt after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "options-interrupt" "$seen_b" "$last_b" "$seen_a" "$last_a"
    do_interrupt_mb="$mb"; do_interrupt_ma="$ma"; do_interrupt_ova="$ova"
    do_interrupt_cdiff="$cdiff"; do_interrupt_pb="$ph"; do_interrupt_pa="$pa"
    do_interrupt_sw="$scr_sw"; do_interrupt_open="$scr_open"; do_interrupt_closed="$scr_closed"
    do_interrupt_seen_before="$seen_b"; do_interrupt_seen_after="$seen_a"; do_interrupt_last_after="$last_a"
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
    cp "$SCRATCH/game/logs/latest.log" "$EV/debuggingoptionspress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch debuggingoptionspress probe world (creative)"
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
echo "fresh gamemode=$(mode_now) creative=$(creative_now) overlay=$(ov_now) $(mode_counts) options-get=$(opt_get) line: $(opt_line)"
case "$st0" in *debugoptionskey=*|*optionkey=*|*debugoptionkey=*) echo "NOTE: a debugOptions status token exists: $st0";; *) echo "no debugOptions token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
ctl screenshot "$EV/raw/dop-static-rig.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/dop-static-rig.png (fresh creative rig; screen surface is parsed, screenshot is vision pairing)"

say "O2 control: f6 tap alone (no F3), bound"
chord_phase control o2 playing
close_if_open control

say "bound O1 chord: reset debug first, then f3 down + f6 tap (open capture), esc, f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: screen=$(screen_now) gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) line: $(opt_line)"
chord_phase bound o1 debug-options

say "bound O3 chord: f3 down + f6 down/up + esc + f3 up"
chord_phase bound-down o3 debug-options

say "bound O4 chord: f3 down + dotted key.keyboard.f6 tap + esc + f3 up"
chord_phase bound-dotted o4 debug-options

say "interrupt chord: f3 down + f4 tap (switcher open), f6 tap interrupts it into debug-options, esc, f3 up"
interrupt_phase

say "purged O1 chord: widget purge debug (while playing), then same chord"
echo "screen before widget purge: $(screen_now)"
widget_purge_do
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: screen=$(screen_now) gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) line: $(opt_line)"
chord_phase purged o1 playing
close_if_open purged

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: screen=$(screen_now) gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) line: $(opt_line)"
chord_phase reset o1 debug-options

echo "PROBE VERDICT (values from DOCOUNT lines; gate verdict rule in gate-debuggingoptionspress.log decides):"
echo "control open=${do_control_open:-?} closed=${do_control_closed:-?} mode ${do_control_mb:-?}->${do_control_ma:-?} overlay-after=${do_control_ova:-?} centre=${do_control_cdiff:-?} pos ${do_control_pb:-?}->${do_control_pa:-?} seen ${do_control_seen_before:-?}->${do_control_seen_after:-?} last=${do_control_last_after:-?}"
echo "bound-o1 open=${do_bound_open:-?} closed=${do_bound_closed:-?} mode ${do_bound_mb:-?}->${do_bound_ma:-?} creative ${do_bound_creb:-?}->${do_bound_crea:-?} overlay-after=${do_bound_ova:-?} centre=${do_bound_cdiff:-?} pos ${do_bound_pb:-?}->${do_bound_pa:-?} seen ${do_bound_seen_before:-?}->${do_bound_seen_after:-?} last=${do_bound_last_after:-?}"
echo "bound-o3 open=${do_bound_down_open:-?} closed=${do_bound_down_closed:-?} centre=${do_bound_down_cdiff:-?} seen ${do_bound_down_seen_before:-?}->${do_bound_down_seen_after:-?} last=${do_bound_down_last_after:-?}"
echo "bound-o4 open=${do_bound_dotted_open:-?} closed=${do_bound_dotted_closed:-?} centre=${do_bound_dotted_cdiff:-?} seen ${do_bound_dotted_seen_before:-?}->${do_bound_dotted_seen_after:-?} last=${do_bound_dotted_last_after:-?}"
echo "interrupt switcher=${do_interrupt_sw:-?} open=${do_interrupt_open:-?} closed=${do_interrupt_closed:-?} mode ${do_interrupt_mb:-?}->${do_interrupt_ma:-?} overlay-after=${do_interrupt_ova:-?} centre=${do_interrupt_cdiff:-?} pos ${do_interrupt_pb:-?}->${do_interrupt_pa:-?} seen ${do_interrupt_seen_before:-?}->${do_interrupt_seen_after:-?} last=${do_interrupt_last_after:-?}"
echo "purged-o1 open=${do_purged_open:-?} closed=${do_purged_closed:-?} mode ${do_purged_mb:-?}->${do_purged_ma:-?} creative ${do_purged_creb:-?}->${do_purged_crea:-?} overlay-after=${do_purged_ova:-?} centre=${do_purged_cdiff:-?} pos ${do_purged_pb:-?}->${do_purged_pa:-?} seen ${do_purged_seen_before:-?}->${do_purged_seen_after:-?} last=${do_purged_last_after:-?}"
echo "reset-o1 open=${do_reset_open:-?} closed=${do_reset_closed:-?} centre=${do_reset_cdiff:-?} seen ${do_reset_seen_before:-?}->${do_reset_seen_after:-?} last=${do_reset_last_after:-?}"
echo "end state: screen=$(screen_now) gamemode=$(mode_now) creative=$(creative_now) overlay=$(ov_now) $(mode_counts) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) line=$(opt_line)"
