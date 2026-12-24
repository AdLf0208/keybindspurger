#!/usr/bin/env bash
# Gate probe for the fpschartspress slice
# (key.debug.fpsCharts, F3+2 chord) — evidence only, not shipped.
# Expected values stated PRE-PLAY in
# fpschartspress-slice/gate-fpschartspress.log:
#   the arm (game/interface/debug_keys.rs:770-775) calls
#     toggle_fps(&mut visible) with visible=self.debug, then
#     set_debug_overlay(visible); from entry overlay=false every
#     bound chord flips .debug.overlay false->true and turns the
#     fps chart on ("[F3+2] fps + tps visible" + bottom graphs);
#     a repeat fire while overlay=true turns the chart off
#     (overlay stays true);
#   predicted carriers measured here before asserting: ctl status
#     .debug.overlay (whole .debug object), parsed .selected
#     (preset 5; bound chord exact, Digit2-alone/purged fall-through
#     5->2), screen, pose, seen/last dispatch snapshots,
#     options-get for fpsCharts + hotbar.2 sibling, options.txt
#     lines, "[Debug]:" chat count (predicted exact — arm prints
#     nothing), and screenshot region diffs (thr>16): leftcol
#     x[0%,40%] y[0%,38%], chartlines x[0%,45%] y[40%,50%],
#     corners x[0%,20%]+x[80%,100%] y[85%,100%];
#   overlay normalised false before every bound chord (plain f3
#     tap while bound — fps bool untouched);
#   SELFTEST=1 asserts the overlay flipped under the purge and
#     must FAIL/EXIT:1 (fail-capable form of the polls).
# Prints CHARTCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/fpschartspress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-fcpprobe.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
rm -f "$SOCK"; cd "$SCRATCH"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $* =="; }
ts() { date +%s.%N; }
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
chat() { ctl chat "/keybindspurger $*" >/dev/null; ctl wait 3 >/dev/null; ctl messages 12 | jq -r '.chat[]' | grep -m1 '^keybindspurger:' || true; }
line() { chat "$@" | sed 's/^keybindspurger: //'; }
screen_now() { ctl state | jq -r '.screen // ""'; }
count_tok() { echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2; }
pos_now() { ctl state | jq -r '.player.position | @csv'; }
dbg_now() { ctl status | jq -c '.debug'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
pm_now() { ctl status | jq -r '.debug.pause_menu | if . == null then "null" else . end'; }
keys_now() { ctl status | jq -c '.keys'; }
phys_now() { ctl status | jq -c '.physical_keys'; }
sel_now() { ctl state | jq -r '.selected // ""'; }
dbgcounts() { # "chat styled": "[Debug]:" counts in messages 100
    ctl messages 100 | jq -r '
      ([.chat[] | select(contains("[Debug]:"))] | length) as $a
      | ([.styled[] | select(tostring | contains("[Debug]:"))] | length) as $b
      | "\($a) \($b)"'
}
opt_get() { ctl options-get "$1" | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
chart_diff() { # $1 $2 PNG paths; prints "leftcol chartlines corners" thr>16 counts
    # leftcol x[0%,40%] y[0%,38%]; chartlines x[0%,45%] y[40%,50%];
    # corners (x[0%,20%] + x[80%,100%]) y[85%,100%]. Decoder identical
    # to e2e.sh overlay_region_diff.
    python3 - "$1" "$2" <<'PYEOF'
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
                a = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + ((a + prev[i]) // 2)) & 255
        elif f == 4:
            for i in range(stride):
                a = row[i - bpp] if i >= bpp else 0; b = prev[i]; c = prev[i - bpp] if i >= bpp else 0
                pp = a + b - c; pa, pb, pc = abs(pp-a), abs(pp-b), abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
        out[y*stride:(y+1)*stride] = row; prev = row
    return w, h, bpp, bytes(out)
A = decode(sys.argv[1]); B = decode(sys.argv[2]); w, h = A[0], A[1]
wa, ha, ba, pa = A; wb, hb, bb, pb = B
def diff(x0, x1, y0, y1):
    n = 0
    for y in range(y0, min(y1, hb, h)):
        for x in range(x0, min(x1, wb, w)):
            i = (y*wa+x)*ba; j = (y*wb+x)*bb
            if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
    return n
left = diff(0, w*40//100, 0, h*38//100)
lines = diff(0, w*45//100, h*40//100, h*50//100)
corn = diff(0, w*20//100, h*85//100, h) + diff(w*80//100, w, h*85//100, h)
print(f"{left} {lines} {corn}")
PYEOF
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.fpsCharts" ]; then
        echo "dispatch $1 (key.debug.fpsCharts): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.fpsCharts): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
close_to_playing() { # $1 label; esc up + tap retry x3 (stuck-escape hardening §57 shape)
    local label=$1 i
    for i in 1 2 3; do
        if [ "$(screen_now)" = playing ]; then echo "close_to_playing $label: already playing (try $i) keys=$(keys_now)"; return 0; fi
        echo "close_to_playing $label try$i: screen=$(screen_now) held-keys=$(keys_now) phys=$(phys_now)"
        ctl key esc up >/dev/null 2>&1 || true
        ctl key esc tap >/dev/null
        ctl wait 5 >/dev/null
    done
    [ "$(screen_now)" = playing ] || fail "close_to_playing $label did not reach playing (screen=$(screen_now))"
    echo "close_to_playing $label: playing after retries keys=$(keys_now)"
}
normalize_off() { # bound only: plain f3 tap turns overlay off (fps bool untouched)
    local ov; ov=$(ov_now)
    if [ "$ov" = true ]; then
        echo "normalize_off $1: overlay=true -> f3 tap"
        ctl key f3 tap >/dev/null; ctl wait 5 >/dev/null
        echo "normalize_off $1: overlay now $(ov_now)"
    else
        echo "normalize_off $1: overlay already $ov"
    fi
}
preset5() { # $1 label
    ctl select 5 >/dev/null 2>&1 || ctl key 5 tap >/dev/null
    ctl wait 3 >/dev/null
    echo "preset5 $1: selected=$(sel_now) overlay=$(ov_now)"
}
widget_purge_fcp() { # debug; status in $status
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
    local key=$1 ord=$2
    local ovb pmb ppb scrb dbgb selb cab stb
    local ova pma ppa scr_after snap seen_b last_b seen_a last_a dbga sela caa sta
    local keys_pre phys_pre keys_mid phys_mid mid_scr mid_ov sel_mid
    snap=$(seen_last "fpscharts $key before"); read -r seen_b last_b <<< "$snap"
    read -r cab stb <<< "$(dbgcounts)"
    ovb=$(ov_now); pmb=$(pm_now); ppb=$(pos_now); scrb=$(screen_now); dbgb=$(dbg_now); selb=$(sel_now)
    echo "CHARTCOUNT $key $ord before: dbgchat=$cab dbgstyled=$stb overlay=$ovb pause_menu=$pmb pos=$ppb screen=$scrb selected=$selb keys=$(keys_now) phys=$(phys_now) debug=$dbgb options-get-fps=$(opt_get key_key.debug.fpsCharts) hotbar2=$(opt_get key_key.hotbar.2) line-fps=$(opt_line 'key_key\.debug\.fpsCharts') line-hb2=$(opt_line 'key_key\.hotbar\.2') ts=$(ts)"
    ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/fcp-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/fcp-$key-before.png"
    case "$ord" in
        o2) ctl key 2 tap >/dev/null; ctl wait 5 >/dev/null
            mid_scr=$(screen_now); mid_ov=$(ov_now); keys_mid=$(keys_now); phys_mid=$(phys_now); sel_mid=$(sel_now)
            echo "CHARTCOUNT $key $ord after-2-alone (before any close): screen=$mid_scr selected=$sel_mid overlay=$mid_ov keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/fcp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/fcp-$key-after.png (2 alone expected plain hotbar select — selected 5->2)"
            close_to_playing "$key-o2" ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "CHARTCOUNT $key $ord f3-held poll (before 2): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key 2 tap >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_ov=$(ov_now); sel_mid=$(sel_now)
            echo "CHARTCOUNT $key $ord after-2-press (before f3 up): screen=$mid_scr selected=$sel_mid overlay=$mid_ov keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/fcp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/fcp-$key-after.png (immediately after 2 press, before f3 up — chart visible expected)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "CHARTCOUNT $key $ord screen after f3 up: $(screen_now) (fall-through screen to close)"; close_to_playing "$key-o1"; fi ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "CHARTCOUNT $key $ord f3-held poll (before 2 down): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key 2 down >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_ov=$(ov_now); sel_mid=$(sel_now)
            echo "CHARTCOUNT $key $ord 2-held poll (after ONE 2 press): screen=$mid_scr selected=$sel_mid overlay=$mid_ov keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/fcp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/fcp-$key-after.png (2 held under held f3 — chart ON expected)"
            ctl key 2 tap >/dev/null; ctl wait 5 >/dev/null
            echo "CHARTCOUNT $key $ord after-held-2-repeat-tap: overlay=$(ov_now) selected=$(sel_now) keys=$(keys_now) phys=$(phys_now) (repeat re-fires the arm predicted — control.rs:858-860 every non-up is Press; no crash gate on Digit2; chart OFF expected)"
            ctl screenshot "$EV/raw/fcp-$key-repeat.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/fcp-$key-repeat.png (after held-2 repeat — chart hidden expected)"
            ctl key 2 up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "CHARTCOUNT $key $ord screen after ups: $(screen_now)"; close_to_playing "$key-o3"; fi ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "CHARTCOUNT $key $ord f3-held poll (before dotted 2): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key key.keyboard.2 tap >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_ov=$(ov_now); sel_mid=$(sel_now)
            echo "CHARTCOUNT $key $ord after-dotted-2 (before f3 up): screen=$mid_scr selected=$sel_mid overlay=$mid_ov keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/fcp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/fcp-$key-after.png (immediately after dotted 2 press — chart visible expected)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "CHARTCOUNT $key $ord screen after f3 up: $(screen_now) (fall-through screen to close)"; close_to_playing "$key-o1"; fi ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/fcp-$key-after.png ts=$(ts)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/fcp-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/fcp-$key-after2.png after-screen=$scr_after"
    read -r caa sta <<< "$(dbgcounts)"
    ova=$(ov_now); pma=$(pm_now); ppa=$(pos_now); dbga=$(dbg_now); sela=$(sel_now)
    echo "CHARTCOUNT $key $ord after: dbgchat $cab->$caa dbgstyled $stb->$sta overlay $ovb->$ova pause_menu $pmb->$pma pos $ppb->$ppa screen=$scr_after selected $selb->$sela (mid=$sel_mid) keys=$(keys_now) phys=$(phys_now) debug-before=$dbgb debug-after=$dbga options-get-fps=$(opt_get key_key.debug.fpsCharts) hotbar2=$(opt_get key_key.hotbar.2) line-fps=$(opt_line 'key_key\.debug\.fpsCharts') line-hb2=$(opt_line 'key_key\.hotbar\.2') ts=$(ts)"
    snap=$(seen_last "fpscharts $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "fpscharts-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "fcp_${key//-/_}_ovb='$ovb'"; eval "fcp_${key//-/_}_ova='$ova'"
    eval "fcp_${key//-/_}_cab='$cab'"; eval "fcp_${key//-/_}_caa='$caa'"
    eval "fcp_${key//-/_}_stb='$stb'"; eval "fcp_${key//-/_}_sta='$sta'"
    eval "fcp_${key//-/_}_midov='$mid_ov'"
    eval "fcp_${key//-/_}_pmb='$pmb'"; eval "fcp_${key//-/_}_pma='$pma'"
    eval "fcp_${key//-/_}_ppb='$ppb'"; eval "fcp_${key//-/_}_ppa='$ppa'"
    eval "fcp_${key//-/_}_scr='$scr_after'"
    eval "fcp_${key//-/_}_midscr='$mid_scr'"
    eval "fcp_${key//-/_}_selb='$selb'"; eval "fcp_${key//-/_}_sela='$sela'"; eval "fcp_${key//-/_}_selmid='$sel_mid'"
    eval "fcp_${key//-/_}_seen_before='$seen_b'"; eval "fcp_${key//-/_}_seen_after='$seen_a'"
    eval "fcp_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 2
    cp "$SCRATCH/game/logs/latest.log" "$EV/fpschartspress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch fpschartspress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state .debug (expected null — lean reply): $(ctl state | jq -c '.debug')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status .debug keys fresh: $(ctl status | jq -r '.debug | keys | join(",")')"
echo "status .debug fresh: $(ctl status | jq -c '.debug')"
echo "status .keys fresh: $(keys_now) .physical_keys fresh: $(phys_now)"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "selected fresh: $(sel_now)"
read -r dc0 ds0 <<< "$(dbgcounts)"
echo "fresh dbgchat=$dc0 dbgstyled=$ds0 overlay=$(ov_now) pause_menu=$(pm_now) options-get-fps: $(opt_get key_key.debug.fpsCharts) hotbar2: $(opt_get key_key.hotbar.2) line-fps: $(opt_line 'key_key\.debug\.fpsCharts') line-hb2: $(opt_line 'key_key\.hotbar\.2')"
case "$st0" in *fpskey=*|*chartkey=*|*fcpkey=*) echo "NOTE: a fpscharts status token exists: $st0";; *) echo "no fpscharts token in fresh status (expected: eight tokens, debugkey=key.debug.overlay, inventorykey=key.keyboard.e)";; esac
ctl screenshot "$EV/raw/fcp-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/fcp-static-rig-before.png (static rig; overlay off expected)"

say "preset selected 5, control tap: 2 tap alone (no F3), bound — plain hotbar fall-through expected"
preset5 entry
chord_phase control-tap o2

say "bound O1 chord: reset debug first, preset 5, overlay off, then f3 down + 2 tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
has "$reply" "inventorykey=key.keyboard.e" || fail "reset debug wrongly touched key.inventory: $reply"
normalize_off bound-o1
preset5 bound-o1
echo "after reset/preset: overlay=$(ov_now) options-get-fps: $(opt_get key_key.debug.fpsCharts) hotbar2: $(opt_get key_key.hotbar.2)"
chord_phase bound o1

say "bound O3 chord: overlay off, preset 5, f3 down + 2 down (fire, chart on) + 2 tap while held (repeat, chart off) + ups"
normalize_off bound-o3
preset5 bound-o3
chord_phase bound-down o3
normalize_off after-o3

say "bound O4 chord: preset 5 (overlay already off), f3 down + dotted key.keyboard.2 tap + f3 up"
preset5 bound-o4
chord_phase bound-dotted o4
normalize_off after-o4

say "purged O1 chord: widget purge debug (overlay normalised off first), preset 5, then same chord"
widget_purge_fcp
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "inventorykey=key.keyboard.e" || fail "probe purge wrongly touched key.inventory: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
[ "$(opt_get key_key.hotbar.2)" = "key.keyboard.2" ] || fail "probe purge wrongly touched key.hotbar.2: $(opt_get key_key.hotbar.2)"
[ "$(opt_get key_key.debug.fpsCharts)" = "key.keyboard.unknown" ] || fail "probe purge did not unbind key.debug.fpsCharts: $(opt_get key_key.debug.fpsCharts)"
echo "purged: overlay=$(ov_now) options-get-fps: $(opt_get key_key.debug.fpsCharts) hotbar2: $(opt_get key_key.hotbar.2) line-fps: $(opt_line 'key_key\.debug\.fpsCharts') line-hb2: $(opt_line 'key_key\.hotbar\.2')"
preset5 purged
chord_phase purged o1

if [ "${SELFTEST:-0}" = 1 ]; then
    say "SELFTEST: asserting the overlay flipped under the purge (must FAIL)"
    [ "${fcp_purged_ovb:-?}" = "${fcp_purged_ova:-?}" ] && [ "${fcp_purged_selb:-?}" != "${fcp_purged_sela:-?}" ] || fail "SELFTEST: overlay wrongly flipped under the debug purge or no fall-through (overlay ${fcp_purged_ovb:-?}->${fcp_purged_ova:-?} selected ${fcp_purged_selb:-?}->${fcp_purged_sela:-?})"
    fail "SELFTEST: overlay correctly stayed exact under its purge (overlay ${fcp_purged_ovb:-?}->${fcp_purged_ova:-?} selected ${fcp_purged_selb:-?}->${fcp_purged_sela:-?} dbgchat ${fcp_purged_cab:-?}->${fcp_purged_caa:-?})"
fi

say "reset O1 chord: reset debug, preset 5, overlay off, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
normalize_off reset-o1
preset5 reset-o1
echo "after reset: overlay=$(ov_now) options-get-fps: $(opt_get key_key.debug.fpsCharts) hotbar2: $(opt_get key_key.hotbar.2)"
chord_phase reset o1

echo "CHARTDIFF control-tap before->after: $(chart_diff "$EV/raw/fcp-control-tap-before.png" "$EV/raw/fcp-control-tap-after.png" 2>&1)"
echo "CHARTDIFF bound before->after: $(chart_diff "$EV/raw/fcp-bound-before.png" "$EV/raw/fcp-bound-after.png" 2>&1)"
echo "CHARTDIFF bound-down before->after(down): $(chart_diff "$EV/raw/fcp-bound-down-before.png" "$EV/raw/fcp-bound-down-after.png" 2>&1)"
echo "CHARTDIFF bound-down after(down)->repeat: $(chart_diff "$EV/raw/fcp-bound-down-after.png" "$EV/raw/fcp-bound-down-repeat.png" 2>&1)"
echo "CHARTDIFF bound-dotted before->after: $(chart_diff "$EV/raw/fcp-bound-dotted-before.png" "$EV/raw/fcp-bound-dotted-after.png" 2>&1)"
echo "CHARTDIFF purged before->after: $(chart_diff "$EV/raw/fcp-purged-before.png" "$EV/raw/fcp-purged-after.png" 2>&1)"
echo "CHARTDIFF reset before->after: $(chart_diff "$EV/raw/fcp-reset-before.png" "$EV/raw/fcp-reset-after.png" 2>&1)"
echo "PROBE VERDICT (values from CHARTCOUNT/CHARTDIFF lines; gate verdict rule in gate-fpschartspress.log decides):"
echo "control-tap overlay ${fcp_control_tap_ovb:-?}->${fcp_control_tap_ova:-?} dbgchat ${fcp_control_tap_cab:-?}->${fcp_control_tap_caa:-?} dbgstyled ${fcp_control_tap_stb:-?}->${fcp_control_tap_sta:-?} pos ${fcp_control_tap_ppb:-?}->${fcp_control_tap_ppa:-?} mid-screen=${fcp_control_tap_midscr:-?} screen=${fcp_control_tap_scr:-?} seen ${fcp_control_tap_seen_before:-?}->${fcp_control_tap_seen_after:-?} last=${fcp_control_tap_last_after:-?} selected ${fcp_control_tap_selb:-?}->${fcp_control_tap_sela:-?} (mid=${fcp_control_tap_selmid:-?})"
echo "bound-o1 overlay ${fcp_bound_ovb:-?}->${fcp_bound_ova:-?} (mid=${fcp_bound_midov:-?}) dbgchat ${fcp_bound_cab:-?}->${fcp_bound_caa:-?} mid-screen=${fcp_bound_midscr:-?} screen=${fcp_bound_scr:-?} seen ${fcp_bound_seen_before:-?}->${fcp_bound_seen_after:-?} last=${fcp_bound_last_after:-?} selected ${fcp_bound_selb:-?}->${fcp_bound_sela:-?} (mid=${fcp_bound_selmid:-?})"
echo "bound-o3 overlay ${fcp_bound_down_ovb:-?}->${fcp_bound_down_ova:-?} (mid=${fcp_bound_down_midov:-?}) mid-screen=${fcp_bound_down_midscr:-?} screen=${fcp_bound_down_scr:-?} seen ${fcp_bound_down_seen_before:-?}->${fcp_bound_down_seen_after:-?} last=${fcp_bound_down_last_after:-?} selected ${fcp_bound_down_selb:-?}->${fcp_bound_down_sela:-?} (mid=${fcp_bound_down_selmid:-?})"
echo "bound-o4 overlay ${fcp_bound_dotted_ovb:-?}->${fcp_bound_dotted_ova:-?} (mid=${fcp_bound_dotted_midov:-?}) mid-screen=${fcp_bound_dotted_midscr:-?} screen=${fcp_bound_dotted_scr:-?} seen ${fcp_bound_dotted_seen_before:-?}->${fcp_bound_dotted_seen_after:-?} last=${fcp_bound_dotted_last_after:-?}"
echo "purged-o1 overlay ${fcp_purged_ovb:-?}->${fcp_purged_ova:-?} (mid=${fcp_purged_midov:-?}) dbgchat ${fcp_purged_cab:-?}->${fcp_purged_caa:-?} dbgstyled ${fcp_purged_stb:-?}->${fcp_purged_sta:-?} mid-screen=${fcp_purged_midscr:-?} screen=${fcp_purged_scr:-?} seen ${fcp_purged_seen_before:-?}->${fcp_purged_seen_after:-?} last=${fcp_purged_last_after:-?} selected ${fcp_purged_selb:-?}->${fcp_purged_sela:-?} (mid=${fcp_purged_selmid:-?})"
echo "reset-o1 overlay ${fcp_reset_ovb:-?}->${fcp_reset_ova:-?} (mid=${fcp_reset_midov:-?}) mid-screen=${fcp_reset_midscr:-?} screen=${fcp_reset_scr:-?} seen ${fcp_reset_seen_before:-?}->${fcp_reset_seen_after:-?} last=${fcp_reset_last_after:-?} selected ${fcp_reset_selb:-?}->${fcp_reset_sela:-?} (mid=${fcp_reset_selmid:-?})"
echo "end state: screen=$(screen_now) overlay=$(ov_now) pause_menu=$(pm_now) options-get-fps=$(opt_get key_key.debug.fpsCharts) hotbar2=$(opt_get key_key.hotbar.2) keys=$(keys_now) phys=$(phys_now) selected=$(sel_now)"
