#!/usr/bin/env bash
# Gate probe for the crashpress slice (key.debug.crash, F3+C held,
# tick-armed) — evidence only, not shipped. SACRIFICIAL scratch world:
# bound/reset full holds END the game process by design (relaunch R1/R2
# on the same scratch game-dir). Expected values stated PRE-PLAY in
# crashpress-slice/gate-crashpress.log:
#   arm: f3 down (modifier_down), then c down separate ctl call ->
#     crash_key_time set (client debug_keys.rs:170-179); tick()
#     (:256-273) Message ~1s, Warning(8..0) ~1/s, Crash >10s;
#     game consumer tick_debug_keys (client_tick.rs:17,
#     game/interface/debug_keys.rs:204-231) prints [Debug]: lines via
#     system_message (ctl messages .chat) and on Crash emergency-saves
#     then Err(DebugCrash) -> crash-reports/crash-*-client.txt + exit 1.
#   plain-C control (no F3): selected preset unchanged, zero crash
#     notices, clipboard unchanged (saveToolbarActivator sibling is the
#     only non-debug C layer; play_keys has no KeyC arm).
#   dispatch (S17) measured while bound: seen/last across the arming press.
#   first arming press also copies location (copyLocation shares C, §63).
#   purged held F3+C >10s: EXACT zero new notices, game alive.
# SELFTEST=1 asserts the impossible under the purge (a crash notice fired)
# and must FAIL/EXIT:1 by observing survival — it never reaches reset.
# Prints CRCNT lines + PROBE VERDICT.
set -uo pipefail

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/crashpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-cpprobe.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
echo "HORIZON_DEBUG_CRASH=${HORIZON_DEBUG_CRASH:-UNSET} (must stay UNSET: the env dev-trigger is a different route, crash.rs:884-907)"
cd "$SCRATCH"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $* =="; }
ts() { date +%s.%N; }
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
chat() { ctl chat "/keybindspurger $*" >/dev/null; ctl wait 3 >/dev/null; ctl messages 12 | jq -r '.chat[]' | grep -m1 '^keybindspurger:' || true; }
line() { chat "$@" | sed 's/^keybindspurger: //'; }
screen_now() { ctl state 2>/dev/null | jq -r '.screen // ""'; }
count_tok() { echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2; }
sel_now() { ctl state 2>/dev/null | jq -r '.selected // ""'; }
clip_now() { ctl status 2>/dev/null | jq -c '.debug.clipboard'; }
ov_now() { ctl status 2>/dev/null | jq -r '.debug.overlay | if . == null then "null" else . end'; }
keys_now() { ctl status 2>/dev/null | jq -c '.keys'; }
phys_now() { ctl status 2>/dev/null | jq -c '.physical_keys'; }
crash_counts() { # "msg warn copy dbg" in messages 100 (.chat)
    ctl messages 100 2>/dev/null | jq -r '
      ([.chat[] | select(contains("held down"))] | length) as $m
      | ([.chat[] | select(contains("Crashing in"))] | length) as $w
      | ([.chat[] | select(contains("Copied location"))] | length) as $c
      | ([.chat[] | select(contains("[Debug]:"))] | length) as $d
      | "\($m) \($w) \($c) \($d)"' 2>/dev/null || echo "DEAD"
}
crash_lines() {
    ctl messages 100 2>/dev/null | jq -r '.chat[] | select(contains("[Debug]:"))' 2>/dev/null || true
}
opt_get() { ctl options-get "$1" 2>/dev/null | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
reports() { find "$SCRATCH" -path '*crash-reports*' -name 'crash-*.txt' -type f 2>/dev/null | sort; }
rep_count() { reports | grep -c . || true; }
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
launch_world() { # $1 label
    rm -f "$SOCK"
    "$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
        --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
        || fail "the game did not launch ($1)"
    ctl wait-ready 180 >/dev/null || fail "the world never became ready ($1)"
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
    echo "launched $1: screen=$(screen_now) reports=$(rep_count)"
}
preset5() {
    ctl select 5 >/dev/null 2>&1 || ctl key 5 tap >/dev/null
    ctl wait 3 >/dev/null
    echo "preset5 $1: selected=$(sel_now)"
}
widget_purge_debug() {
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
hold_poll() { # $1 label $2 arm_ts $3 max_seconds $4 mode (die|survive)
    local label=$1 arm_ts=$2 max=$3 mode=$4
    local t0 elapsed counts
    t0=$(date +%s.%N)
    while :; do
        elapsed=$(python3 -c 'import sys; print(f"{float(sys.argv[2])-float(sys.argv[1]):.2f}")' "$arm_ts" "$(ts)")
        counts=$(crash_counts)
        echo "CRCPOLL $label t=${elapsed}s counts(msg warn copy dbg)=${counts} alive_screen=$(screen_now) phys=$(phys_now) ts=$(ts)"
        if [ "$counts" = DEAD ]; then
            echo "CRCPOLL $label: socket DEAD at t=${elapsed}s after arm"
            return 42
        fi
        if python3 -c 'import sys; sys.exit(0 if float(sys.argv[1]) >= float(sys.argv[2]) else 1)' "$elapsed" "$max"; then
            return 0
        fi
        sleep 1
    done
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 2
    cp "$SCRATCH/game/logs/latest.log" "$EV/crashpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch sacrificial probe world P0"
launch_world P0
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "status keys debug: $(ctl status | jq -r '.debug | keys | join(",")')"
st0=$(line status); echo "fresh status: $st0"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
read -r m0 w0 c0 d0 <<< "$(crash_counts)"
echo "fresh counts msg=$m0 warn=$w0 copy=$c0 dbg=$d0 clipboard=$(clip_now) selected=$(sel_now) reports=$(rep_count)"
echo "options-get crash=$(opt_get key_key.debug.crash) copyLocation=$(opt_get key_key.debug.copyLocation) saveToolbar=$(opt_get key_key.saveToolbarActivator) overlay=$(opt_get key_key.debug.overlay)"
echo "options lines: crash=$(opt_line 'key_key\.debug\.crash') copy=$(opt_line 'key_key\.debug\.copyLocation') save=$(opt_line 'key_key\.saveToolbarActivator')"

say "plain-C control: preset 5, c down held 2s+ (no F3), then c up"
preset5 control
clip_b=$(clip_now); read -r mc_b wc_b cc_b dc_b <<< "$(crash_counts)"
echo "CRCNT control before: msg=$mc_b warn=$wc_b copy=$cc_b dbg=$dc_b clipboard=$clip_b selected=$(sel_now) phys=$(phys_now)"
ctl key c down >/dev/null
arm_c=$(ts); echo "control c-down ts=$arm_c phys=$(phys_now) keys=$(keys_now)"
sleep 3
read -r mc_m wc_m cc_m dc_m <<< "$(crash_counts)"
echo "CRCNT control held(+3s): msg=$mc_m warn=$wc_m copy=$cc_m dbg=$dc_m clipboard=$(clip_now) selected=$(sel_now) phys=$(phys_now) screen=$(screen_now) lines:"
crash_lines | tail -5 || true
ctl screenshot "$EV/raw/cp-control-held.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/cp-control-held.png (plain C held: no crash lines expected)"
ctl key c up >/dev/null; ctl wait 5 >/dev/null
read -r mc_a wc_a cc_a dc_a <<< "$(crash_counts)"
echo "CRCNT control after-up: msg=$mc_b->$mc_a warn=$wc_b->$wc_a copy=$cc_b->$cc_a dbg=$dc_b->$dc_a clipboard $(echo "$clip_b") -> $(clip_now) selected=$(sel_now) (preset 5 unchanged expected)"

say "dispatch + bound SHORT hold: snapshot, f3 down, c down, poll 3s, release F3 first (quirk), then C"
snap=$(seen_last "crash bound-short before"); read -r seen_b last_b <<< "$snap"
read -r ms_b ws_b cs_b ds_b <<< "$(crash_counts)"; clip_s=$(clip_now)
echo "CRCNT short before: msg=$ms_b warn=$ws_b copy=$cs_b dbg=$ds_b clipboard=$clip_s seen=$seen_b last=$last_b"
ctl key f3 down >/dev/null; ctl wait 3 >/dev/null
echo "f3-held poll: phys=$(phys_now) keys=$(keys_now)"
arm_s=$(ts); ctl key c down >/dev/null; echo "short arm ts=$arm_s phys=$(phys_now) keys=$(keys_now)"
snap=$(seen_last "crash bound-short armed"); read -r seen_a last_a <<< "$snap"
echo "dispatch crash-bound-short: seen $seen_b->$seen_a last $last_b->$last_a (unchanged expected: not-dispatched-agent-route)"
hold_poll short "$arm_s" 3 survive || true
ctl screenshot "$EV/raw/cp-short-held.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/cp-short-held.png (bound short hold: [Debug] held-down / Crashing lines expected)"
crash_lines | tail -6 || true
echo "releasing F3 first while C stays held (tick disarm quirk check):"
ctl key f3 up >/dev/null; sleep 2
read -r ms_f ws_f cs_f ds_f <<< "$(crash_counts)"
echo "CRCNT short after-f3-up(+2s): msg=$ms_f warn=$ws_f copy=$cs_f dbg=$ds_f (continued counting = tick ignores modifier_down, predicted)"
ctl key c up >/dev/null; sleep 2
read -r ms_a ws_a cs_a ds_a <<< "$(crash_counts)"
echo "CRCNT short after-c-up(+2s): msg=$ms_a warn=$ws_a copy=$cs_a dbg=$ds_a clipboard=$(clip_now) seen_a=$seen_a (counts must stop after C release)"

say "bound FULL hold: f3+c down, poll to socket death (~10s), capture report [RELAUNCH R1]"
read -r mf_b wf_b cf_b df_b <<< "$(crash_counts)"
snap=$(seen_last "crash bound-full before"); read -r seen_fb last_fb <<< "$snap"
echo "CRCNT full before: msg=$mf_b warn=$wf_b copy=$cf_b dbg=$df_b seen=$seen_fb last=$last_fb reports=$(rep_count)"
ctl key f3 down >/dev/null; ctl wait 3 >/dev/null
arm_f=$(ts); ctl key c down >/dev/null; echo "full arm ts=$arm_f phys=$(phys_now)"
hold_poll full "$arm_f" 18 die; poll_rc=$?
echo "full-hold poll rc=$poll_rc (42 = socket death expected)"
sleep 2
echo "reports after bound-full death:"; reports || true
for r in $(reports); do
    echo "report $r size=$(stat -c%s "$r") sha=$(sha256sum "$r" | cut -d' ' -f1)"
    grep -m3 "Manually triggered debug crash" "$r" || echo "NO manual-crash line in $r"
    head -12 "$r"
    cp "$r" "$EV/crashpress-bound-report.txt" 2>/dev/null || true
done
cp "$SCRATCH/game/logs/latest.log" "$EV/crashpress-bound-game.log" 2>/dev/null || true
echo "bound game log tail:"; tail -20 "$EV/crashpress-bound-game.log" 2>/dev/null || true
[ "$(rep_count)" = 1 ] || fail "bound full hold did not leave exactly 1 crash report (count=$(rep_count))"
[ "$poll_rc" = 42 ] || fail "bound full hold did not end the process (poll rc=$poll_rc)"

say "RELAUNCH R1 on same scratch game-dir"
launch_world R1
st_r1=$(line status); echo "status after R1: $st_r1"
echo "after R1: options-get crash=$(opt_get key_key.debug.crash) copy=$(opt_get key_key.debug.copyLocation) save=$(opt_get key_key.saveToolbarActivator) reports=$(rep_count) clipboard=$(clip_now)"
has "$st_r1" "seen=0" || echo "NOTE: seen not 0 after R1: $st_r1"
has "$st_r1" "debugkey=key.keyboard.f3" || fail "R1 did not restore bound debug overlay token: $st_r1"
[ "$(opt_get key_key.debug.crash)" = "key.keyboard.c" ] || fail "R1 crash binding not still C (options-get=$(opt_get key_key.debug.crash))"

say "widget-purge debug in R1, then PURGED held F3+C >10s survival"
preset5 purged-entry
widget_purge_debug
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind overlay: $status"
echo "purged options-get crash=$(opt_get key_key.debug.crash) copy=$(opt_get key_key.debug.copyLocation) save=$(opt_get key_key.saveToolbarActivator) line-crash=$(opt_line 'key_key\.debug\.crash') line-save=$(opt_line 'key_key\.saveToolbarActivator')"
[ "$(opt_get key_key.debug.crash)" = "key.keyboard.unknown" ] || fail "purge did not unbind crash: $(opt_get key_key.debug.crash)"
[ "$(opt_get key_key.debug.copyLocation)" = "key.keyboard.unknown" ] || fail "purge did not unbind copyLocation: $(opt_get key_key.debug.copyLocation)"
[ "$(opt_get key_key.saveToolbarActivator)" = "key.keyboard.c" ] || fail "purge wrongly unbound saveToolbar sibling: $(opt_get key_key.saveToolbarActivator)"
read -r mp_b wp_b cp_b dp_b <<< "$(crash_counts)"; clip_p=$(clip_now); rep_p=$(rep_count)
echo "CRCNT purged before: msg=$mp_b warn=$wp_b copy=$cp_b dbg=$dp_b clipboard=$clip_p reports=$rep_p"
ctl key f3 down >/dev/null; ctl wait 3 >/dev/null
echo "purged f3-held poll: phys=$(phys_now) keys=$(keys_now) (F3 unbound: keys=[F3] expected, §68 shape)"
arm_p=$(ts); ctl key c down >/dev/null; echo "purged arm-attempt ts=$arm_p phys=$(phys_now) keys=$(keys_now)"
hold_poll purged "$arm_p" 12 survive; poll_rc=$?
echo "purged-hold poll rc=$poll_rc (0 = survived the full window expected)"
ctl screenshot "$EV/raw/cp-purged-held.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/cp-purged-held.png (purged hold: NO [Debug] crash lines expected)"
ctl key c up >/dev/null; ctl key f3 up >/dev/null; ctl wait 5 >/dev/null
read -r mp_a wp_a cp_a dp_a <<< "$(crash_counts)"
echo "CRCNT purged after: msg=$mp_b->$mp_a warn=$wp_b->$wp_a copy=$cp_b->$cp_a dbg=$dp_b->$dp_a clipboard=$(clip_now) reports=$rep_p->$(rep_count) screen=$(screen_now) (all deltas EXACT 0 expected)"

if [ "${SELFTEST:-0}" = 1 ]; then
    say "SELFTEST: asserting the impossible (a crash notice fired under the purge)"
    [ "$mp_a" = "$mp_b" ] && [ "$wp_a" = "$wp_b" ] || fail "SELFTEST: crash notices wrongly fired under the purge (msg $mp_b->$mp_a warn $wp_b->$wp_a)"
    fail "SELFTEST: crash correctly did NOT fire under the purge (msg $mp_b->$mp_a warn $wp_b->$wp_a copy $cp_b->$cp_a reports $rep_p->$(rep_count) screen=$(screen_now))"
fi

say "reset debug, then RESET FULL hold: poll to socket death [RELAUNCH R2]"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore overlay: $reply"
[ "$(opt_get key_key.debug.crash)" = "key.keyboard.c" ] || fail "reset did not restore crash binding: $(opt_get key_key.debug.crash)"
read -r mr_b wr_b cr_b dr_b <<< "$(crash_counts)"
snap=$(seen_last "crash reset-full before"); read -r seen_rb last_rb <<< "$snap"
echo "CRCNT reset-full before: msg=$mr_b warn=$wr_b copy=$cr_b dbg=$dr_b seen=$seen_rb last=$last_rb reports=$(rep_count)"
ctl key f3 down >/dev/null; ctl wait 3 >/dev/null
arm_r=$(ts); ctl key c down >/dev/null; echo "reset-full arm ts=$arm_r phys=$(phys_now)"
hold_poll resetfull "$arm_r" 18 die; poll_rc=$?
echo "reset-full poll rc=$poll_rc (42 = socket death expected)"
sleep 2
echo "reports after reset-full death:"; reports || true
for r in $(reports); do echo "report $r size=$(stat -c%s "$r")"; grep -m2 "Manually triggered debug crash" "$r" || true; done
cp "$SCRATCH/game/logs/latest.log" "$EV/crashpress-reset-game.log" 2>/dev/null || true
latest_rep=$(reports | tail -1); [ -n "$latest_rep" ] && cp "$latest_rep" "$EV/crashpress-reset-report.txt" 2>/dev/null || true
[ "$(rep_count)" = 2 ] || fail "reset full hold did not leave exactly 2 crash reports (count=$(rep_count))"
[ "$poll_rc" = 42 ] || fail "reset full hold did not end the process (poll rc=$poll_rc)"

say "RELAUNCH R2 on same scratch game-dir"
launch_world R2
st_r2=$(line status); echo "status after R2: $st_r2"
echo "after R2: options-get crash=$(opt_get key_key.debug.crash) reports=$(rep_count) screen=$(screen_now)"
echo "PROBE VERDICT (values from CRCNT/CRCPOLL lines; gate rule in gate-crashpress.log decides):"
echo "control msg $mc_b->$mc_a warn $wc_b->$wc_a copy $cc_b->$cc_a selected=$(sel_now) (preset 5)"
echo "dispatch bound-short seen $seen_b->$seen_a last $last_b->$last_a"
echo "bound-full reports=$(rep_count) (bound=1 at R1 capture; reset=2 at R2 capture)"
echo "purged msg $mp_b->$mp_a warn $wp_b->$wp_a copy $cp_b->$cp_a dbg $dp_b->$dp_a reports-survived"
echo "end state: screen=$(screen_now) options-get-crash=$(opt_get key_key.debug.crash) reports=$(rep_count)"
