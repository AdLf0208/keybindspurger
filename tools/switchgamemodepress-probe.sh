#!/usr/bin/env bash
# Gate probe for the switchgamemodepress slice (key.debug.switchGameMode,
# F3+F4 chord) — evidence only, not shipped. Expected values stated PRE-PLAY
# in switchgamemodepress-slice/gate-switchgamemodepress.log:
#   primary counted surface: parsed screen spelling "gamemode-switcher"
#     (control.rs:1575 screen_name; agent/mod.rs:482 screen_label, same
#     string) while the switcher is open, "playing" otherwise;
#   secondary: .gamemode creative exact + .creative true throughout (open/
#     Esc-close never changes the mode); exact err/spec/crea counts in
#     ctl messages 50 unchanged in every phase (gamemaster gate MEASURED
#     by the open + err exact 0);
#   control F4-alone tap -> screen playing exact (misc sibling
#     toggleSpectatorShaderEffects fall-through, 0 KeyF4 arms — measured);
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier);
#   centre diff thr>16 x[20%,80%] y[20%,80%]: bound/reset open >5000,
#     purged <1000 (thresholds stated pre-play, probe measures).
# A measured pattern other than the expectations is a result (blocked gap),
# not a probe failure. Prints SWCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/switchgamemodepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-sgmprobe.XXXXXX")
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
err_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Unable to open game mode switcher; no permission" || true; }
spec_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Set own game mode to Spectator Mode" || true; }
crea_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Set own game mode to Creative Mode" || true; }
mode_counts() { echo "err=$(err_count) spec=$(spec_count) crea=$(crea_count)"; }
opt_get() { ctl options-get key_key.debug.switchGameMode | jq -r '.options["key_key.debug.switchGameMode"].value // ""'; }
sib_get() { ctl options-get key_key.toggleSpectatorShaderEffects | jq -r '.options["key_key.toggleSpectatorShaderEffects"].value // ""'; }
opt_files() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_files)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.switchGameMode:' "$f" || echo "ABSENT($f)"
}
sib_line() {
    local f; f=$(opt_files)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.toggleSpectatorShaderEffects:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.switchGameMode" ]; then
        echo "dispatch $1 (key.debug.switchGameMode): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.switchGameMode): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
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
for y in range(min(h*80//100, hb)*1):
    if y < h*20//100: continue
    for x in range(w*20//100, min(w*80//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
widget_purge_sgm() { # debug; status in $status — runs while playing/creative (bound phases Esc-close)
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
chord_phase() { # $1 key-label $2 ordering (o1|o2|o3|o4) $3 expected screen while open (gamemode-switcher|playing)
    local key=$1 ord=$2 exp=$3 mb ov ph creb errb specb creab scrb snap seen_b last_b last_a seen_a
    local scr_open scr_closed mg creao erra ma ova pa cdiff
    snap=$(seen_last "switch $key before"); read -r seen_b last_b <<< "$snap"
    mb=$(mode_now); ov=$(ov_now); ph=$(pos_now); creb=$(creative_now)
    errb=$(err_count); specb=$(spec_count); creab=$(crea_count); scrb=$(screen_now)
    echo "SWCOUNT $key $ord before: screen=$scrb gamemode=$mb creative=$creb overlay=$ov err=$errb spec=$specb crea=$creab pos=$ph options-get=$(opt_get) sib=$(sib_get) line=$(opt_line) sibline=$(sib_line)"
    ctl screenshot "$EV/raw/sgm-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sgm-$key-before.png"
    case "$ord" in
        o2) ctl key f4 tap >/dev/null; ctl wait 10 >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key f4 tap >/dev/null; ctl wait 10 >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key f4 down >/dev/null; ctl wait 5 >/dev/null; ctl key f4 up >/dev/null; ctl wait 10 >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.f4 tap >/dev/null; ctl wait 10 >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    if [ "$ord" != "o2" ] && [ "$exp" = "gamemode-switcher" ]; then
        local i v
        for i in $(seq 1 6); do
            v=$(screen_now)
            echo "poll_screen $key-$ord try$i: screen=$v expected=$exp"
            [ "$v" = "$exp" ] && break
            ctl wait 5 >/dev/null
        done
    fi
    scr_open=$(screen_now)
    ctl screenshot "$EV/raw/sgm-$key-open.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sgm-$key-open.png open-screen=$scr_open ctl-ui=$(ctl ui | jq -c '.widgets // .') ctl-status-screen=$(ctl status | jq -c '.screen // "null"')"
    mg=$(mode_now); creao=$(creative_now); erra=$(err_count)
    echo "SWCOUNT $key $ord open: screen $scrb -> $scr_open (expected $exp) gamemode=$mg creative=$creao err=$erra spec=$(spec_count) crea=$(crea_count) overlay=$(ov_now)"
    if [ "$ord" != "o2" ]; then
        if [ "$scr_open" = "gamemode-switcher" ]; then
            ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
            echo "SWCOUNT $key $ord esc-close: screen=$(screen_now)"
        fi
        ctl key f3 up >/dev/null; ctl wait 5 >/dev/null
    fi
    scr_closed=$(screen_now)
    ctl screenshot "$EV/raw/sgm-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sgm-$key-after.png after-screen=$scr_closed"
    ma=$(mode_now); ova=$(ov_now); pa=$(pos_now)
    cdiff=$(centre_diff "$EV/raw/sgm-$key-before.png" "$EV/raw/sgm-$key-open.png") || cdiff="?"
    echo "SWCOUNT $key $ord after: screen-open=$scr_open screen-closed=$scr_closed gamemode $mb -> $ma creative $creb -> $(creative_now) overlay $ov -> $ova $(mode_counts) pos $ph -> $pa centre_diff=$cdiff options-get=$(opt_get) sib=$(sib_get) line=$(opt_line) sibline=$(sib_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 8 | jq -r '.chat[]' | tail -8 | tr '\n' '|')"
    snap=$(seen_last "switch $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "switch-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "sg_${key//-/_}_mb='$mb'"; eval "sg_${key//-/_}_ma='$ma'"
    eval "sg_${key//-/_}_creb='$creb'"; eval "sg_${key//-/_}_crea='$(creative_now)'"
    eval "sg_${key//-/_}_ova='$ova'"; eval "sg_${key//-/_}_cdiff='$cdiff'"
    eval "sg_${key//-/_}_pb='$ph'"; eval "sg_${key//-/_}_pa='$pa'"
    eval "sg_${key//-/_}_open='$scr_open'"; eval "sg_${key//-/_}_closed='$scr_closed'"
    eval "sg_${key//-/_}_seen_before='$seen_b'"; eval "sg_${key//-/_}_seen_after='$seen_a'"
    eval "sg_${key//-/_}_last_after='$last_a'"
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
    cp "$SCRATCH/game/logs/latest.log" "$EV/switchgamemodepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch switchgamemodepress probe world (creative)"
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
echo "fresh gamemode=$(mode_now) creative=$(creative_now) overlay=$(ov_now) $(mode_counts) options-get-switch=$(opt_get) sib=$(sib_get) line: $(opt_line) sibline: $(sib_line)"
case "$st0" in *switchgamemodekey=*|*gamemodekey=*|*switchkey=*) echo "NOTE: a switchGameMode status token exists: $st0";; *) echo "no switchGameMode token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
ctl screenshot "$EV/raw/sgm-static-rig.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/sgm-static-rig.png (fresh creative rig; screen surface is parsed, screenshot is vision pairing)"

say "O2 control: f4 tap alone (no F3), bound"
chord_phase control o2 playing
close_if_open control

say "bound O1 chord: reset debug first, then f3 down + f4 tap (open capture), esc, f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: screen=$(screen_now) gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) sib: $(sib_get) line: $(opt_line) sibline: $(sib_line)"
chord_phase bound o1 gamemode-switcher

say "bound O3 chord: f3 down + f4 down/up + esc + f3 up"
chord_phase bound-down o3 gamemode-switcher

say "bound O4 chord: f3 down + dotted key.keyboard.f4 tap + esc + f3 up"
chord_phase bound-dotted o4 gamemode-switcher

say "purged O1 chord: widget purge debug (while playing), then same chord"
echo "screen before widget purge: $(screen_now)"
widget_purge_sgm
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: screen=$(screen_now) gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) sib: $(sib_get) line: $(opt_line) sibline: $(sib_line)"
chord_phase purged o1 playing
close_if_open purged

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: screen=$(screen_now) gamemode=$(mode_now) overlay=$(ov_now) $(mode_counts) options-get: $(opt_get) sib: $(sib_get) line: $(opt_line) sibline: $(sib_line)"
chord_phase reset o1 gamemode-switcher

echo "PROBE VERDICT (values from SWCOUNT lines; gate verdict rule in gate-switchgamemodepress.log decides):"
echo "control open=${sg_control_open:-?} closed=${sg_control_closed:-?} mode ${sg_control_mb:-?}->${sg_control_ma:-?} overlay-after=${sg_control_ova:-?} centre=${sg_control_cdiff:-?} pos ${sg_control_pb:-?}->${sg_control_pa:-?} seen ${sg_control_seen_before:-?}->${sg_control_seen_after:-?} last=${sg_control_last_after:-?}"
echo "bound-o1 open=${sg_bound_open:-?} closed=${sg_bound_closed:-?} mode ${sg_bound_mb:-?}->${sg_bound_ma:-?} creative ${sg_bound_creb:-?}->${sg_bound_crea:-?} overlay-after=${sg_bound_ova:-?} centre=${sg_bound_cdiff:-?} pos ${sg_bound_pb:-?}->${sg_bound_pa:-?} seen ${sg_bound_seen_before:-?}->${sg_bound_seen_after:-?} last=${sg_bound_last_after:-?}"
echo "bound-o3 open=${sg_bound_down_open:-?} closed=${sg_bound_down_closed:-?} centre=${sg_bound_down_cdiff:-?} seen ${sg_bound_down_seen_before:-?}->${sg_bound_down_seen_after:-?} last=${sg_bound_down_last_after:-?}"
echo "bound-o4 open=${sg_bound_dotted_open:-?} closed=${sg_bound_dotted_closed:-?} centre=${sg_bound_dotted_cdiff:-?} seen ${sg_bound_dotted_seen_before:-?}->${sg_bound_dotted_seen_after:-?} last=${sg_bound_dotted_last_after:-?}"
echo "purged-o1 open=${sg_purged_open:-?} closed=${sg_purged_closed:-?} mode ${sg_purged_mb:-?}->${sg_purged_ma:-?} creative ${sg_purged_creb:-?}->${sg_purged_crea:-?} overlay-after=${sg_purged_ova:-?} centre=${sg_purged_cdiff:-?} pos ${sg_purged_pb:-?}->${sg_purged_pa:-?} seen ${sg_purged_seen_before:-?}->${sg_purged_seen_after:-?} last=${sg_purged_last_after:-?}"
echo "reset-o1 open=${sg_reset_open:-?} closed=${sg_reset_closed:-?} centre=${sg_reset_cdiff:-?} seen ${sg_reset_seen_before:-?}->${sg_reset_seen_after:-?} last=${sg_reset_last_after:-?}"
echo "end state: screen=$(screen_now) gamemode=$(mode_now) creative=$(creative_now) overlay=$(ov_now) $(mode_counts) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) sib=$(sib_get) line=$(opt_line) sibline=$(sib_line)"
