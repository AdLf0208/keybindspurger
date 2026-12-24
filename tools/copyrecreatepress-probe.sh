#!/usr/bin/env bash
# Gate probe for the copyrecreatepress slice (key.debug.copyRecreateCommand, F3+I chord) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# copyrecreatepress-slice/gate-copyrecreatepress.log:
#   primary counted surface: ctl status .debug.clipboard (control_status,
#     control.rs:1766 — clipboard.copied() Option<String>) — bound chord sets it to
#     "/setblock <target.pos> <target.state>" of the aimed-down block, widget-purged
#     chord leaves it exact, reset sets it again;
#   secondary: exact inspect chat counts ("Copied client-side|server-side block|entity
#     data to clipboard") in ctl messages 50 — exactly one new line per bound/reset chord,
#     none purged; which side fires is MEASURED (server-query vs client branch);
#   control I-alone tap -> clipboard + counts unchanged (screen recorded);
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier).
#   Rig: aim down at the ground (ctl look 0 90; probe verifies parsed target non-null,
#   records the alternative pitch if needed). Dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints CRCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/copyrecreatepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-crprobe.XXXXXX")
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
clip_now() { ctl status | jq -r '.debug.clipboard | if . == null then "NULL" else . end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
target_now() { ctl status | jq -c '.target'; }
looking_now() { ctl state | jq -c '.looking_at'; }
expected_cb() { # from current parsed target: "/setblock X Y Z STATE" (block_json shape)
    ctl status | jq -r 'if (.target == null) or (.target.pos == null) then "UNKNOWN" else "/setblock \(.target.pos[0]) \(.target.pos[1]) \(.target.pos[2]) \(.target.state)" end' 2>/dev/null || echo "UNKNOWN"
}
cblk_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Copied client-side block data to clipboard" || true; }
sblk_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Copied server-side block data to clipboard" || true; }
cent_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Copied client-side entity data to clipboard" || true; }
sent_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Copied server-side entity data to clipboard" || true; }
inspect_counts() { echo "cblk=$(cblk_count) sblk=$(sblk_count) cent=$(cent_count) sent=$(sent_count)"; }
opt_get() { ctl options-get key_key.debug.copyRecreateCommand | jq -r '.options["key_key.debug.copyRecreateCommand"].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.copyRecreateCommand:' "$f" || echo "ABSENT($f)"
}
poll_clip() { # $1 label: poll clipboard up to 12x wait 5 until non-NULL or stable-changed recorded
    local i v
    for i in $(seq 1 12); do
        ctl wait 5 >/dev/null
        v=$(clip_now)
        echo "poll_clip $1 try$i: clipboard=$v"
        [ "$v" != "NULL" ] && break
    done
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.copyRecreateCommand" ]; then
        echo "dispatch $1 (key.debug.copyRecreateCommand): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.copyRecreateCommand): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
overlay_diff() { # $1 $2 PNG paths; left overlay column x[0%,40%] y[0%,38%] thr>16 (debugpress shape)
    python3 - "$1" "$2" <<'PY'
import struct, sys, zlib
def decode(path):
    d = open(path, 'rb').read(); assert d[:8] == b'\x89PNG\r\n\x1a\n', path
    pos = 8; idat = b''; w = h = bd = ct = None
    while pos < len(d):
        ln, typ = struct.unpack(">I4s", d[pos:pos+8]); chunk = d[pos+8:pos+8+ln]; pos += 12 + ln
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
widget_purge_cr() { # debug; status in $status
    line open >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] || fail "open did not reopen mod screen for probe purge (screen=$(screen_now))"
    local ui leg_cat_id leg_purge_id
    ui=$(ctl ui)
    leg_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "debug") | .id' | head -1)
    leg_purge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
    [ -n "$leg_cat_id" ] && [ -n "$leg_purge_id" ] || fail "a debug probe widget id was missing"
    ctl click "$leg_cat_id" >/dev/null; ctl wait 3 >/dev/null
    ctl click "$leg_purge_id" >/dev/null; ctl wait 3 >/dev/null
    status=$(line status); echo "status after the probe widget purge: $status"
    ctl wait 3 >/dev/null; ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = playing ] || fail "Escape did not close mod screen after probe purge (screen=$(screen_now))"
}
chord_phase() { # $1 key-label $2 ordering (o1|o2|o3|o4)
    local key=$1 ord=$2 cb ov cb0 cb1 ph pa_snap ovd scr_after snap odiff expb expa
    snap=$(seen_last "copyrecreate $key before"); read -r seen_b last_b <<< "$snap"
    cb=$(clip_now); ov=$(ov_now); ph=$(pos_now); expb=$(expected_cb)
    echo "CRCOUNT $key $ord before: clipboard=$cb overlay=$ov $(inspect_counts) pos=$ph screen=$(screen_now) target=$(target_now) looking_at=$(looking_now) expected_cb=$expb options-get=$(opt_get) line=$(opt_line)"
    ctl screenshot "$EV/raw/cr-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/cr-$key-before.png"
    case "$ord" in
        o2) ctl key i tap >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key i tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key i down >/dev/null; ctl wait 5 >/dev/null; ctl key i up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.i tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    if [ "$ord" != "o2" ]; then poll_clip "$key-$ord"; else ctl wait 10 >/dev/null; fi
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/cr-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/cr-$key-after.png after-screen=$scr_after"
    cb1=$(clip_now); ovd=$(ov_now); pa_snap=$(pos_now); expa=$(expected_cb)
    odiff=$(overlay_diff "$EV/raw/cr-$key-before.png" "$EV/raw/cr-$key-after.png") || odiff="?"
    echo "CRCOUNT $key $ord after: clipboard $cb -> $cb1 overlay $ov -> $ovd $(inspect_counts) pos $ph -> $pa_snap overlay_diff=$odiff screen=$scr_after target=$(target_now) looking_at=$(looking_now) expected_cb=$expa options-get=$(opt_get) line=$(opt_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 8 | jq -r '.chat[]' | tail -8 | tr '\n' '|')"
    snap=$(seen_last "copyrecreate $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "copyrecreate-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "cr_${key//-/_}_cb='$cb'"; eval "cr_${key//-/_}_ca='$cb1'"
    eval "cr_${key//-/_}_ov='$ovd'"; eval "cr_${key//-/_}_ovdiff='$odiff'"
    eval "cr_${key//-/_}_pb='$ph'"; eval "cr_${key//-/_}_pa='$pa_snap'"
    eval "cr_${key//-/_}_scr='$scr_after'"
    eval "cr_${key//-/_}_expb='$expb'"; eval "cr_${key//-/_}_expa='$expa'"
    eval "cr_${key//-/_}_seen_before='$seen_b'"; eval "cr_${key//-/_}_seen_after='$seen_a'"
    eval "cr_${key//-/_}_last_after='$last_a'"
}
close_if_open() { # $1 label: if screen != playing, Esc once and record
    local scr; scr=$(screen_now)
    if [ "$scr" != "playing" ]; then
        echo "close_if_open $1: screen=$scr != playing; ctl key esc tap"
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
        echo "close_if_open $1: screen after esc = $(screen_now)"
    else
        echo "close_if_open $1: screen=playing, nothing to close"
    fi
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/copyrecreatepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch copyrecreatepress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state .debug (expected null — lean reply): $(ctl state | jq -c '.debug')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status .debug fresh: $(ctl status | jq -c '.debug')"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "fresh clipboard=$(clip_now) overlay=$(ov_now) $(inspect_counts) options-get-raw: $(ctl options-get key_key.debug.copyRecreateCommand) options-get: $(opt_get) line: $(opt_line)"
case "$st0" in *copyrecreatekey=*|*copyRecreate*) echo "NOTE: a copyRecreate status token exists: $st0";; *) echo "no copyRecreate token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
say "aim rig: look 0 90 (down at the ground block); verify parsed target"
ctl look 0 90 >/dev/null; ctl wait 10 >/dev/null
echo "after look 0 90: target=$(target_now) looking_at=$(looking_now) pos=$(pos_now) screen=$(screen_now) status-target-raw: $(ctl status | jq -c '{target, yaw, pitch}')"
if [ "$(target_now)" = "null" ]; then
    echo "AIMNOTE: target null after look 0 90; trying look 0 -90"
    ctl look 0 -90 >/dev/null; ctl wait 10 >/dev/null
    echo "after look 0 -90: target=$(target_now) looking_at=$(looking_now) pos=$(pos_now) screen=$(screen_now)"
    if [ "$(target_now)" = "null" ]; then
        echo "AIMNOTE: target still null; aiming level look 0 0 as last resort"
        ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
        echo "after look 0 0: target=$(target_now) looking_at=$(looking_now) pos=$(pos_now) screen=$(screen_now)"
    fi
fi
ctl screenshot "$EV/raw/cr-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/cr-static-rig-before.png (aim rig: crosshair on the ground block the chord will copy; chat inspect line is the vision surface)"

say "O2 control: i tap alone (no F3), bound"
chord_phase control-i o2
close_if_open control-i

say "bound O1 chord: reset debug first, then f3 down + i tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: clipboard=$(clip_now) overlay=$(ov_now) $(inspect_counts) options-get: $(opt_get) line: $(opt_line) expected_cb=$(expected_cb)"
chord_phase bound o1

say "bound O3 chord: f3 down + i down/up + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.i tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_cr
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: clipboard=$(clip_now) overlay=$(ov_now) $(inspect_counts) options-get: $(opt_get) line: $(opt_line) expected_cb=$(expected_cb)"
chord_phase purged o1
close_if_open purged

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: clipboard=$(clip_now) overlay=$(ov_now) $(inspect_counts) options-get: $(opt_get) line: $(opt_line) expected_cb=$(expected_cb)"
chord_phase reset o1

echo "PROBE VERDICT (values from CRCOUNT lines; gate verdict rule in gate-copyrecreatepress.log decides):"
echo "control-i cb ${cr_control_i_cb:-?}->${cr_control_i_ca:-?} overlay-after=${cr_control_i_ov:-?} overlaydiff=${cr_control_i_ovdiff:-?} pos ${cr_control_i_pb:-?}->${cr_control_i_pa:-?} screen=${cr_control_i_scr:-?} seen ${cr_control_i_seen_before:-?}->${cr_control_i_seen_after:-?} last=${cr_control_i_last_after:-?} expb=${cr_control_i_expb:-?} expa=${cr_control_i_expa:-?}"
echo "bound-o1 cb ${cr_bound_cb:-?}->${cr_bound_ca:-?} overlay-after=${cr_bound_ov:-?} overlaydiff=${cr_bound_ovdiff:-?} pos ${cr_bound_pb:-?}->${cr_bound_pa:-?} screen=${cr_bound_scr:-?} seen ${cr_bound_seen_before:-?}->${cr_bound_seen_after:-?} last=${cr_bound_last_after:-?} expb=${cr_bound_expb:-?} expa=${cr_bound_expa:-?}"
echo "bound-o3 cb ${cr_bound_down_cb:-?}->${cr_bound_down_ca:-?} overlaydiff=${cr_bound_down_ovdiff:-?} seen ${cr_bound_down_seen_before:-?}->${cr_bound_down_seen_after:-?} last=${cr_bound_down_last_after:-?} expa=${cr_bound_down_expa:-?}"
echo "bound-o4 cb ${cr_bound_dotted_cb:-?}->${cr_bound_dotted_ca:-?} overlaydiff=${cr_bound_dotted_ovdiff:-?} seen ${cr_bound_dotted_seen_before:-?}->${cr_bound_dotted_seen_after:-?} last=${cr_bound_dotted_last_after:-?} expa=${cr_bound_dotted_expa:-?}"
echo "purged-o1 cb ${cr_purged_cb:-?}->${cr_purged_ca:-?} overlaydiff=${cr_purged_ovdiff:-?} pos ${cr_purged_pb:-?}->${cr_purged_pa:-?} screen=${cr_purged_scr:-?} seen ${cr_purged_seen_before:-?}->${cr_purged_seen_after:-?} last=${cr_purged_last_after:-?} expa=${cr_purged_expa:-?}"
echo "reset-o1 cb ${cr_reset_cb:-?}->${cr_reset_ca:-?} overlaydiff=${cr_reset_ovdiff:-?} seen ${cr_reset_seen_before:-?}->${cr_reset_seen_after:-?} last=${cr_reset_last_after:-?} expa=${cr_reset_expa:-?}"
echo "end state: screen=$(screen_now) clipboard=$(clip_now) overlay=$(ov_now) $(inspect_counts) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) line=$(opt_line) expected_cb=$(expected_cb)"
