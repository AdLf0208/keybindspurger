#!/usr/bin/env bash
# Gate probe for the copylocationpress slice (key.debug.copyLocation, F3+C chord)
# — evidence only, not shipped. Expected values stated PRE-PLAY in
# copylocationpress-slice/gate-copylocationpress.log:
#   candidates (both measured, only moving carriers asserted later):
#     .chat exact "[Debug]: Copied location to clipboard" count (+1 per fire;
#       .styled measured, not assumed);
#     ctl status .debug.clipboard exact "/execute in <dim> run tp @s <pose %.2f>"
#       built by a format_fixed2 clone from the pre-chord parsed status;
#   control C-alone tap: inert fall-through through key.saveToolbarActivator
#     (creative sibling, translate Ok(KeyC), no digit held) — both carriers
#     exact, screen playing;
#   bound O1/O4 chords set both carriers, O3 held-C repeat after a wait adds
#     nothing (crash gate, debug_keys.rs:238-241 — C is also key.debug.crash);
#   widget-purged chord: carriers exact, sibling still bound (creativekey=c);
#   dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the predictions is a result, not a probe
# failure. Prints CLCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/copylocationpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-clprobe.XXXXXX")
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
pose_now() { ctl status | jq -c '[.dimension, .player.position, .yaw, .pitch]'; }
clip_now() { ctl status | jq -r '.debug.clipboard | if . == null then "NULL" else . end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
pm_now() { ctl status | jq -r '.debug.pause_menu | if . == null then "null" else . end'; }
keys_now() { ctl status | jq -c '.keys'; }
phys_now() { ctl status | jq -c '.physical_keys'; }
sel_now() { ctl status | jq -r '.selected | if . == null then "null" else . end'; }
cl_counts() { # "chatcopied styledcopied chatdbg crashmsg lenchat lenstyled"
    ctl messages 100 | jq -r '
      ([.chat[] | select(contains("Copied location to clipboard"))] | length) as $a
      | ([.styled[] | select(tostring | contains("Copied location to clipboard"))] | length) as $b
      | ([.chat[] | select(contains("[Debug]:"))] | length) as $c
      | ([.chat[] | select(contains("is held down. This will crash"))] | length) as $d
      | (.chat | length) as $e
      | (.styled | length) as $f
      | "\($a) \($b) \($c) \($d) \($e) \($f)"'
}
expected_clip() { # clone of format_fixed2 (java_number.rs:179-246) from parsed status
    ctl status | python3 -c '
import json, math, sys
from decimal import Decimal
def f2(v):
    neg = math.copysign(1.0, v) < 0
    a = abs(v)
    if a == 0: digits, exp = "0", 0
    else:
        s = format(Decimal(repr(a)), "e"); mant, e = s.lower().split("e"); exp = int(e); digits = mant.replace(".", "").replace("-", "")
    point = exp + 1; int_part = []; frac = []
    if point <= 0:
        int_part = [0]; frac.extend([0]*(-point)); frac.extend(int(c) for c in digits)
    else:
        for i in range(point): int_part.append(int(digits[i]) if i < len(digits) else 0)
        frac.extend(int(c) for c in digits[point:])
    round_up = len(frac) > 2 and frac[2] >= 5
    frac = frac[:2] + [0]*max(0, 2-len(frac))
    if round_up:
        carry = True
        for arr in (frac, int_part):
            for i in range(len(arr)-1, -1, -1):
                if not carry: break
                if arr[i] == 9: arr[i] = 0
                else: arr[i] += 1; carry = False
            if not carry: break
        if carry: int_part.insert(0, 1)
    return ("-" if neg else "") + "".join(str(d) for d in int_part) + "." + "".join(str(d) for d in frac)
d = json.load(sys.stdin)
p = d["player"]["position"]
print("/execute in {} run tp @s {} {} {} {} {}".format(d["dimension"], f2(p[0]), f2(p[1]), f2(p[2]), f2(d["yaw"]), f2(d["pitch"])))
'
}
opt_get() { ctl options-get "$1" | jq -r '.options["'"$1"'"].value // ""'; }
opt_line() { # $1 options key
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.copyLocation" ]; then
        echo "dispatch $1 (key.debug.copyLocation): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.copyLocation): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
close_to_playing() { # $1 label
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
widget_purge_cl() { # debug; status in $status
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
    local cab stb cdbgbb crb lcb lsb ovb pmb poseb scrb dbgbb clbb expb selb
    local caa sta cdbga cra lca lsa ova pma posea scr_after clba expa sela snap seen_b last_b seen_a last_a
    local keys_pre="" phys_pre="" keys_mid="" phys_mid="" mid_scr="" mid_counts="" mid_clip="" rep_clip="" rep_counts=""
    snap=$(seen_last "copyLocation $key before"); read -r seen_b last_b <<< "$snap"
    read -r cab stb cdbgbb crb lcb lsb <<< "$(cl_counts)"
    ovb=$(ov_now); pmb=$(pm_now); poseb=$(pose_now); scrb=$(screen_now); dbgbb=$(ctl status | jq -c '.debug'); clbb=$(clip_now); expb=$(expected_clip); selb=$(sel_now)
    echo "CLCOUNT $key $ord before: chatcopied=$cab styledcopied=$stb chatdbg=$cdbgbb crashmsg=$crb lenchat=$lcb lenstyled=$lsb overlay=$ovb pause_menu=$pmb pose=$poseb screen=$scrb keys=$(keys_now) phys=$(phys_now) debug=$dbgbb clipboard=$clbb expected=$expb selected=$selb options-copy=$(opt_get key_key.debug.copyLocation) crash=$(opt_get key_key.debug.crash) save=$(opt_get key_key.saveToolbarActivator) line-copy=$(opt_line key_key.debug.copyLocation) line-crash=$(opt_line key_key.debug.crash) line-save=$(opt_line key_key.saveToolbarActivator) ts=$(ts)"
    ctl screenshot "$EV/raw/cl-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/cl-$key-before.png"
    case "$ord" in
        o2) ctl key c tap >/dev/null
            mid_scr=$(screen_now); mid_counts=$(cl_counts); keys_mid=$(keys_now); phys_mid=$(phys_now); mid_clip=$(clip_now)
            echo "CLCOUNT $key $ord after-c-press (before any close): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid clipboard=$mid_clip debug=$(ctl status | jq -c '.debug') ts=$(ts)"
            ctl screenshot "$EV/raw/cl-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/cl-$key-after.png (c tap alone — playing + no new copied-location line expected, the creative fall-through)"
            close_to_playing "$key-o2" ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "CLCOUNT $key $ord f3-held poll (before c): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key c tap >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(cl_counts); mid_clip=$(clip_now)
            echo "CLCOUNT $key $ord after-c-press (before f3 up): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid clipboard=$mid_clip debug=$(ctl status | jq -c '.debug') ts=$(ts)"
            ctl screenshot "$EV/raw/cl-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/cl-$key-after.png (immediately after the c press — bound: clipboard set + copied-location line expected)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "CLCOUNT $key $ord screen after f3 up: $(screen_now)"; close_to_playing "$key-o1"; fi ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "CLCOUNT $key $ord f3-held poll (before c down): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key c down >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(cl_counts); mid_clip=$(clip_now)
            echo "CLCOUNT $key $ord c-held poll (after ONE c press): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid clipboard=$mid_clip debug=$(ctl status | jq -c '.debug') ts=$(ts)"
            ctl wait 10 >/dev/null
            ctl key c repeat >/dev/null
            rep_clip=$(clip_now); rep_counts=$(cl_counts)
            echo "CLCOUNT $key $ord after held-c repeat (the crash-gate discriminator — NO second copy predicted after >100ms): counts=$rep_counts clipboard=$rep_clip keys=$(keys_now) phys=$(phys_now) ts=$(ts)"
            ctl screenshot "$EV/raw/cl-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/cl-$key-after.png (c held under held f3, after the down+repeat — exactly one copy predicted)"
            ctl key c up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "CLCOUNT $key $ord screen after ups: $(screen_now)"; close_to_playing "$key-o3"; fi ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "CLCOUNT $key $ord f3-held poll (before dotted c): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key key.keyboard.c tap >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(cl_counts); mid_clip=$(clip_now)
            echo "CLCOUNT $key $ord after-dotted-c (before f3 up): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid clipboard=$mid_clip debug=$(ctl status | jq -c '.debug') ts=$(ts)"
            ctl screenshot "$EV/raw/cl-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/cl-$key-after.png (immediately after dotted c press — bound: clipboard set + line expected)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "CLCOUNT $key $ord screen after f3 up: $(screen_now)"; close_to_playing "$key-o1"; fi ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/cl-$key-after.png ts=$(ts)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/cl-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/cl-$key-after2.png after-screen=$scr_after"
    read -r caa sta cdbga cra lca lsa <<< "$(cl_counts)"
    ova=$(ov_now); pma=$(pm_now); posea=$(pose_now); clba=$(clip_now); expa=$(expected_clip); sela=$(sel_now); dbga=$(ctl status | jq -c '.debug')
    echo "CLCOUNT $key $ord after: chatcopied $cab->$caa styledcopied $stb->$sta chatdbg $cdbgbb->$cdbga crashmsg $crb->$cra lenchat $lcb->$lca lenstyled $lsb->$lsa overlay $ovb->$ova pause_menu $pmb->$pma pose $poseb->$posea screen=$scr_after keys=$(keys_now) phys=$(phys_now) debug-before=$dbgbb debug-after=$dbga clipboard $clbb->$clba expected-before=$expb expected-after=$expa selected $selb->$sela options-copy=$(opt_get key_key.debug.copyLocation) crash=$(opt_get key_key.debug.crash) save=$(opt_get key_key.saveToolbarActivator) ts=$(ts)"
    snap=$(seen_last "copyLocation $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "copyLocation-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "cl_${key//-/_}_cab='$cab'"; eval "cl_${key//-/_}_caa='$caa'"
    eval "cl_${key//-/_}_stb='$stb'"; eval "cl_${key//-/_}_sta='$sta'"
    eval "cl_${key//-/_}_crb='$crb'"; eval "cl_${key//-/_}_cra='$cra'"
    eval "cl_${key//-/_}_ovb='$ovb'"; eval "cl_${key//-/_}_ova='$ova'"
    eval "cl_${key//-/_}_poseb='$poseb'"; eval "cl_${key//-/_}_posea='$posea'"
    eval "cl_${key//-/_}_scr='$scr_after'"; eval "cl_${key//-/_}_midscr='$mid_scr'"
    eval "cl_${key//-/_}_clb='$clbb'"; eval "cl_${key//-/_}_cla='$clba'"
    eval "cl_${key//-/_}_expb='$expb'"; eval "cl_${key//-/_}_expa='$expa'"
    eval "cl_${key//-/_}_keys_pre='$keys_pre'"; eval "cl_${key//-/_}_phys_pre='$phys_pre'"
    eval "cl_${key//-/_}_keys_mid='$keys_mid'"; eval "cl_${key//-/_}_phys_mid='$phys_mid'"
    eval "cl_${key//-/_}_seen_before='$seen_b'"; eval "cl_${key//-/_}_seen_after='$seen_a'"
    eval "cl_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 2
    cp "$SCRATCH/game/logs/latest.log" "$EV/copylocationpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch copylocationpress probe world"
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
echo "pose stability poll1: $(pose_now) expected=$(expected_clip)"
ctl wait 10 >/dev/null
echo "pose stability poll2: $(pose_now) expected=$(expected_clip)"
echo "selected fresh: $(sel_now)"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "fresh counts: $(cl_counts) overlay=$(ov_now) pause_menu=$(pm_now) clipboard=$(clip_now) options-copy: $(opt_get key_key.debug.copyLocation) crash: $(opt_get key_key.debug.crash) save: $(opt_get key_key.saveToolbarActivator) line-copy: $(opt_line key_key.debug.copyLocation) line-crash: $(opt_line key_key.debug.crash) line-save: $(opt_line key_key.saveToolbarActivator)"
case "$st0" in *copylocationkey=*|*copykey=*|*clkey=*) echo "NOTE: a copyLocation status token exists: $st0";; *) echo "no copyLocation token in fresh status (expected: eight tokens; debugkey=key.debug.overlay, creativekey=key.saveToolbarActivator=key.keyboard.c)";; esac
ctl screenshot "$EV/raw/cl-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/cl-static-rig-before.png (static rig; pose stability is the clipboard expectation source)"

say "O2 control tap: c tap alone (no F3), bound — creative fall-through inert expected"
chord_phase control-tap o2

say "bound O1 chord: reset debug first, then f3 down + c tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
has "$reply" "creativekey=key.keyboard.c" || fail "reset debug did not keep key.saveToolbarActivator at key.keyboard.c: $reply"
echo "after reset: counts $(cl_counts) overlay=$(ov_now) clipboard=$(clip_now) expected=$(expected_clip) options-copy: $(opt_get key_key.debug.copyLocation)"
chord_phase bound o1

say "bound O3 chord: f3 down + c down, held poll, c repeat after wait, c up + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.c tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_cl
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "creativekey=key.keyboard.c" || fail "probe purge wrongly unbound key.saveToolbarActivator (the creative sibling must stay bound): $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: counts $(cl_counts) overlay=$(ov_now) clipboard=$(clip_now) options-copy: $(opt_get key_key.debug.copyLocation) crash: $(opt_get key_key.debug.crash) save: $(opt_get key_key.saveToolbarActivator) line-copy: $(opt_line key_key.debug.copyLocation) line-save: $(opt_line key_key.saveToolbarActivator)"
chord_phase purged o1

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: counts $(cl_counts) overlay=$(ov_now) clipboard=$(clip_now) expected=$(expected_clip) options-copy: $(opt_get key_key.debug.copyLocation)"
chord_phase reset o1

echo "PROBE VERDICT (values from CLCOUNT lines; gate verdict rule in gate-copylocationpress.log decides):"
echo "control-tap chatcopied ${cl_control_tap_cab:-?}->${cl_control_tap_caa:-?} styled ${cl_control_tap_stb:-?}->${cl_control_tap_sta:-?} crashmsg ${cl_control_tap_crb:-?}->${cl_control_tap_cra:-?} clip ${cl_control_tap_clb:-?}->${cl_control_tap_cla:-?} expb=${cl_control_tap_expb:-?} overlay ${cl_control_tap_ovb:-?}->${cl_control_tap_ova:-?} pose ${cl_control_tap_poseb:-?}->${cl_control_tap_posea:-?} mid-screen=${cl_control_tap_midscr:-?} screen=${cl_control_tap_scr:-?} seen ${cl_control_tap_seen_before:-?}->${cl_control_tap_seen_after:-?} last=${cl_control_tap_last_after:-?}"
echo "bound-o1 chatcopied ${cl_bound_cab:-?}->${cl_bound_caa:-?} styled ${cl_bound_stb:-?}->${cl_bound_sta:-?} crashmsg ${cl_bound_crb:-?}->${cl_bound_cra:-?} clip ${cl_bound_clb:-?}->${cl_bound_cla:-?} expb=${cl_bound_expb:-?} overlay ${cl_bound_ovb:-?}->${cl_bound_ova:-?} pose ${cl_bound_poseb:-?}->${cl_bound_posea:-?} mid-screen=${cl_bound_midscr:-?} screen=${cl_bound_scr:-?} keys_pre=${cl_bound_keys_pre:-?} phys_pre=${cl_bound_phys_pre:-?} keys_mid=${cl_bound_keys_mid:-?} phys_mid=${cl_bound_phys_mid:-?} seen ${cl_bound_seen_before:-?}->${cl_bound_seen_after:-?} last=${cl_bound_last_after:-?}"
echo "bound-o3 chatcopied ${cl_bound_down_cab:-?}->${cl_bound_down_caa:-?} styled ${cl_bound_down_stb:-?}->${cl_bound_down_sta:-?} crashmsg ${cl_bound_down_crb:-?}->${cl_bound_down_cra:-?} clip ${cl_bound_down_clb:-?}->${cl_bound_down_cla:-?} expb=${cl_bound_down_expb:-?} mid-screen=${cl_bound_down_midscr:-?} screen=${cl_bound_down_scr:-?} keys_mid=${cl_bound_down_keys_mid:-?} phys_mid=${cl_bound_down_phys_mid:-?} seen ${cl_bound_down_seen_before:-?}->${cl_bound_down_seen_after:-?} last=${cl_bound_down_last_after:-?}"
echo "bound-o4 chatcopied ${cl_bound_dotted_cab:-?}->${cl_bound_dotted_caa:-?} clip ${cl_bound_dotted_clb:-?}->${cl_bound_dotted_cla:-?} expb=${cl_bound_dotted_expb:-?} seen ${cl_bound_dotted_seen_before:-?}->${cl_bound_dotted_seen_after:-?} last=${cl_bound_dotted_last_after:-?}"
echo "purged-o1 chatcopied ${cl_purged_cab:-?}->${cl_purged_caa:-?} styled ${cl_purged_stb:-?}->${cl_purged_sta:-?} crashmsg ${cl_purged_crb:-?}->${cl_purged_cra:-?} clip ${cl_purged_clb:-?}->${cl_purged_cla:-?} expb=${cl_purged_expb:-?} mid-screen=${cl_purged_midscr:-?} screen=${cl_purged_scr:-?} keys_pre=${cl_purged_keys_pre:-?} phys_pre=${cl_purged_phys_pre:-?} keys_mid=${cl_purged_keys_mid:-?} phys_mid=${cl_purged_phys_mid:-?} seen ${cl_purged_seen_before:-?}->${cl_purged_seen_after:-?} last=${cl_purged_last_after:-?}"
echo "reset-o1 chatcopied ${cl_reset_cab:-?}->${cl_reset_caa:-?} clip ${cl_reset_clb:-?}->${cl_reset_cla:-?} expb=${cl_reset_expb:-?} seen ${cl_reset_seen_before:-?}->${cl_reset_seen_after:-?} last=${cl_reset_last_after:-?}"
echo "end state: screen=$(screen_now) counts $(cl_counts) overlay=$(ov_now) pause_menu=$(pm_now) clipboard=$(clip_now) pose=$(pose_now) options-copy=$(opt_get key_key.debug.copyLocation) keys=$(keys_now) phys=$(phys_now)"
