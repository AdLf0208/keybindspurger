#!/usr/bin/env bash
# Gate probe for the advancedtooltipspress slice (key.debug.showAdvancedTooltips, F3+H chord) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# advancedtooltipspress-slice/gate-advancedtooltipspress.log:
#   primary counted surface: ctl status .debug.advanced_tooltips (control_status,
#     control.rs:1764 — settings.file.bool direct, NOT a debug_entry) — bound chord flips it exact each ordering,
#     widget-purged chord leaves it exact, reset flips again;
#   secondary: exact "Advanced tooltips: shown"/"Advanced tooltips: hidden" counts in ctl messages 50
#     + options.txt advancedItemTooltips line;
#   control H-alone tap -> at + counts unchanged (screen recorded, Esc-closed if needed);
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier),
#   overlay-region diff <5000. Dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints ATCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/advancedtooltipspress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-atprobe.XXXXXX")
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
at_now() { ctl status | jq -r '.debug.advanced_tooltips | if . == null then "null" else . end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
shown_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Advanced tooltips: shown" || true; }
hidden_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Advanced tooltips: hidden" || true; }
opt_get() { ctl options-get key_key.debug.showAdvancedTooltips | jq -r '.options["key_key.debug.showAdvancedTooltips"].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.showAdvancedTooltips:' "$f" || echo "ABSENT($f)"
}
adv_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^advancedItemTooltips:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.showAdvancedTooltips" ]; then
        echo "dispatch $1 (key.debug.showAdvancedTooltips): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.showAdvancedTooltips): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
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
widget_purge_at() { # debug; status in $status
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
    local key=$1 ord=$2 hb ov sb sa shb sha ph pa_snap ovd scr_after snap odiff sa_n
    snap=$(seen_last "advanced_tooltips $key before"); read -r seen_b last_b <<< "$snap"
    hb=$(at_now); ov=$(ov_now); sb=$(shown_count); shb=$(hidden_count); ph=$(pos_now)
    echo "ATCOUNT $key $ord before: advanced_tooltips=$hb overlay=$ov shown=$sb hidden=$shb pos=$ph screen=$(screen_now) options-get=$(opt_get) line=$(opt_line) adv=$(adv_line)"
    ctl screenshot "$EV/raw/at-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/at-$key-before.png"
    case "$ord" in
        o2) ctl key h tap >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key h tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key h down >/dev/null; ctl wait 5 >/dev/null; ctl key h up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.h tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/at-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/at-$key-after.png after-screen=$scr_after"
    sa=$(at_now); ovd=$(ov_now); pa_snap=$(pos_now); sha=$(shown_count); sa_n=$(hidden_count)
    odiff=$(overlay_diff "$EV/raw/at-$key-before.png" "$EV/raw/at-$key-after.png") || odiff="?"
    echo "ATCOUNT $key $ord after: advanced_tooltips $hb -> $sa overlay $ov -> $ovd shown $sb -> $sha hidden $shb -> $sa_n pos $ph -> $pa_snap overlay_diff=$odiff screen=$scr_after options-get=$(opt_get) line=$(opt_line) adv=$(adv_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 6 | jq -r '.chat[]' | tail -6 | tr '\n' '|')"
    snap=$(seen_last "advanced_tooltips $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "advanced_tooltips-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "at_${key//-/_}_hb='$hb'"; eval "at_${key//-/_}_ha='$sa'"
    eval "at_${key//-/_}_sb='$sb'"; eval "at_${key//-/_}_sa='$sha'"
    eval "at_${key//-/_}_shb='$shb'"; eval "at_${key//-/_}_sha='$sa_n'"
    eval "at_${key//-/_}_ov='$ovd'"; eval "at_${key//-/_}_ovdiff='$odiff'"
    eval "at_${key//-/_}_pb='$ph'"; eval "at_${key//-/_}_pa='$pa_snap'"
    eval "at_${key//-/_}_scr='$scr_after'"
    eval "at_${key//-/_}_seen_before='$seen_b'"; eval "at_${key//-/_}_seen_after='$seen_a'"
    eval "at_${key//-/_}_last_after='$last_a'"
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
    cp "$SCRATCH/game/logs/latest.log" "$EV/advancedtooltipspress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch advancedtooltipspress probe world"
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
echo "fresh advanced_tooltips=$(at_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get-raw: $(ctl options-get key_key.debug.showAdvancedTooltips) options-get: $(opt_get) line: $(opt_line)"
case "$st0" in *showadvancedtooltipskey=*|*"showAdvancedTooltips"*) echo "NOTE: a showAdvancedTooltips status token exists: $st0";; *) echo "no showAdvancedTooltips token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
ctl look 0 0 >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/at-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/at-static-rig-before.png (static rig: advanced-tooltips has no world gizmo; chat line + static view are the vision surface; no entity rig)"

say "O2 control: h tap alone (no F3), bound"
chord_phase control-h o2
close_if_open control-h

say "bound O1 chord: reset debug first, then f3 down + h tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: advanced_tooltips=$(at_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + h down/up + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.h tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_at
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: advanced_tooltips=$(at_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase purged o1
close_if_open purged

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: advanced_tooltips=$(at_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase reset o1

echo "PROBE VERDICT (values from ATCOUNT lines; gate verdict rule in gate-advancedtooltipspress.log decides):"
echo "control-h hb ${at_control_h_hb:-?}->${at_control_h_ha:-?} shown ${at_control_h_sb:-?}->${at_control_h_sa:-?} hidden ${at_control_h_shb:-?}->${at_control_h_sha:-?} overlay-after=${at_control_h_ov:-?} overlaydiff=${at_control_h_ovdiff:-?} pos ${at_control_h_pb:-?}->${at_control_h_pa:-?} screen=${at_control_h_scr:-?} seen ${at_control_h_seen_before:-?}->${at_control_h_seen_after:-?} last=${at_control_h_last_after:-?}"
echo "bound-o1 hb ${at_bound_hb:-?}->${at_bound_ha:-?} shown ${at_bound_sb:-?}->${at_bound_sa:-?} hidden ${at_bound_shb:-?}->${at_bound_sha:-?} overlay-after=${at_bound_ov:-?} overlaydiff=${at_bound_ovdiff:-?} pos ${at_bound_pb:-?}->${at_bound_pa:-?} screen=${at_bound_scr:-?} seen ${at_bound_seen_before:-?}->${at_bound_seen_after:-?} last=${at_bound_last_after:-?}"
echo "bound-o3 hb ${at_bound_down_hb:-?}->${at_bound_down_ha:-?} shown ${at_bound_down_sb:-?}->${at_bound_down_sa:-?} hidden ${at_bound_down_shb:-?}->${at_bound_down_sha:-?} overlaydiff=${at_bound_down_ovdiff:-?} seen ${at_bound_down_seen_before:-?}->${at_bound_down_seen_after:-?} last=${at_bound_down_last_after:-?}"
echo "bound-o4 hb ${at_bound_dotted_hb:-?}->${at_bound_dotted_ha:-?} shown ${at_bound_dotted_sb:-?}->${at_bound_dotted_sa:-?} hidden ${at_bound_dotted_shb:-?}->${at_bound_dotted_sha:-?} overlaydiff=${at_bound_dotted_ovdiff:-?} seen ${at_bound_dotted_seen_before:-?}->${at_bound_dotted_seen_after:-?} last=${at_bound_dotted_last_after:-?}"
echo "purged-o1 hb ${at_purged_hb:-?}->${at_purged_ha:-?} shown ${at_purged_sb:-?}->${at_purged_sa:-?} hidden ${at_purged_shb:-?}->${at_purged_sha:-?} overlaydiff=${at_purged_ovdiff:-?} pos ${at_purged_pb:-?}->${at_purged_pa:-?} screen=${at_purged_scr:-?} seen ${at_purged_seen_before:-?}->${at_purged_seen_after:-?} last=${at_purged_last_after:-?}"
echo "reset-o1 hb ${at_reset_hb:-?}->${at_reset_ha:-?} shown ${at_reset_sb:-?}->${at_reset_sa:-?} hidden ${at_reset_shb:-?}->${at_reset_sha:-?} overlaydiff=${at_reset_ovdiff:-?} seen ${at_reset_seen_before:-?}->${at_reset_seen_after:-?} last=${at_reset_last_after:-?}"
echo "end state: screen=$(screen_now) advanced_tooltips=$(at_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) line=$(opt_line) adv=$(adv_line)"
