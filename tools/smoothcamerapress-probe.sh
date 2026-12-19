#!/usr/bin/env bash
# Gate probe for the smoothcamerapress slice (key.smoothCamera, misc) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# smoothcamerapress-slice/gate-smoothcamerapress.log:
#   rebind via `ctl options-set key_key.smoothCamera key.keyboard.z` measured
#   in options-get/options.txt/status BEFORE any press; counted surface =
#   mouse-move turn timing (reply yaw vs settled yaw creep) since no parsed
#   smooth/cinematic field exists in ctl state/status (enumerated in game).
#   Code read predicts the agent route never calls smooth_camera_action()
#   (window-only consumer game.rs:10675), so every phase times unsmoothed;
#   the probe decides. Dispatch verdict printed per phase (§17 method).
#   Siblings spectatorOutlines/fullbright: rebind measurement only, restored.
# Prints SCMCOUNT lines + PROBE VERDICT. A measured no-flip is a result
# (blocked verdict), not a probe failure.
# SELFTEST=1 asserts the impossible (the press toggled / survived purge) ->
# EXIT:1 by observing the measured timing.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/smoothcamerapress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
SELFTEST=${SELFTEST:-0}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-scmprobe.XXXXXX")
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
count() { echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2; }
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count "$st" seen) $(count "$st" last)"
}
dispatch_verdict() {
    if [ "$3" != "$5" ] && [ "$6" = "$2" ]; then
        echo "dispatch $1 ($2): seen $3->$5 last $4->$6 verdict=dispatched"
    else
        echo "dispatch $1 ($2): seen $3->$5 last $4->$6 verdict=not-dispatched-agent-route"
    fi
}
opt_val() { ctl options-get "$1" 2>/dev/null | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
yaw_state() { ctl state 2>/dev/null | jq -r '.player.yaw // "null"'; }
yaw_status() { ctl status 2>/dev/null | jq -r '.yaw // "null"'; }
widget_purge() {
    line open >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] || fail "open did not reopen mod screen for $1 probe purge (screen=$(screen_now))"
    ui=$(ctl ui)
    leg_cat_id=$(echo "$ui" | jq -r --arg t "$1" '.widgets[] | select(.label == $t) | .id' | head -1)
    leg_purge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
    [ -n "$leg_cat_id" ] && [ -n "$leg_purge_id" ] || fail "a $1 probe widget id was missing"
    ctl click "$leg_cat_id" >/dev/null; ctl wait 3 >/dev/null
    ctl click "$leg_purge_id" >/dev/null; ctl wait 3 >/dev/null
    status=$(line status); echo "status after the $1 probe widget purge: $status"
    ctl wait 3 >/dev/null; ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = playing ] || fail "Escape did not close mod screen after $1 probe purge (screen=$(screen_now))"
}
# timing_phase $1 label: look 0 0, mouse-move 600 0, sample reply/imm/mid/settled yaw.
# Sets scm_<label>_reply / _imm / _mid / _settled / _creep (settled-reply, deg).
timing_phase() {
    local label=$1 reply ryaw imm mid settled
    ctl look 0 0 >/dev/null; ctl wait 5 >/dev/null
    reply=$(ctl mouse-move 600 0 2>/dev/null)
    ryaw=$(echo "$reply" | jq -r '.yaw // "null"' 2>/dev/null || echo "parse-fail")
    imm=$(yaw_state)
    ctl wait 10 >/dev/null
    mid=$(yaw_state)
    ctl wait 40 >/dev/null; sleep 1
    settled=$(yaw_state)
    echo "SCMCOUNT timing-$label: reply=$reply reply_yaw=$ryaw imm_yaw=$imm mid_yaw=$mid settled_yaw=$settled status_yaw=$(yaw_status) screen=$(screen_now)"
    eval "scm_${label}_reply=$ryaw"; eval "scm_${label}_imm=$imm"
    eval "scm_${label}_mid=$mid"; eval "scm_${label}_settled=$settled"
    eval "scm_${label}_creep=$(python3 -c "
ry='$ryaw'; se='$settled'
try: print(abs(float(se)-float(ry)))
except Exception: print('nan')")"
}
press_and_time() { # $1 label: dispatch snapshot, z tap, snapshot, timing, screenshot
    local label=$1 snap
    snap=$(seen_last "z-$label before"); read -r seen_b last_b <<< "$snap"
    ctl key z tap >/dev/null; ctl wait 5 >/dev/null
    snap=$(seen_last "z-$label after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "z-$label" key.smoothCamera "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "scm_${label}_seen_b=$seen_b"; eval "scm_${label}_seen_a=$seen_a"
    eval "scm_${label}_last_b=$last_b"; eval "scm_${label}_last_a=$last_a"
    ctl screenshot "$EV/raw/scm-$label-after-press.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/scm-$label-after-press.png"
    timing_phase "$label"
}
smoothed() { # $1 label -> 1 iff creep > 5 deg
    local c; c=$(eval echo "\$scm_$1_creep")
    python3 -c "import sys; sys.exit(0 if float('$c') > 5 else 1)" 2>/dev/null && echo 1 || echo 0
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/smoothcamerapress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch smoothcamerapress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now)"
echo "state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status debug keys: $(ctl status | jq -c '.debug')"
echo "camera-ish fields state: $(ctl state | jq -c '{player_yaw: .player.yaw, player_pitch: .player.pitch, cam: (.camera // .smooth // .cinematic // "absent")}') status: $(ctl status | jq -c '{yaw, pitch, smooth: (.smoothCamera // .smooth_camera // .cinematic // "absent")}')"
echo "fresh options: smoothCamera=$(opt_val key_key.smoothCamera) line=$(opt_line 'key_key\.smoothCamera') spectatorOutlines=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines') fullbright=$(opt_val key_key.fullbright) line=$(opt_line 'key_key\.fullbright')"

say "rebind gate: options-set smoothCamera to key.keyboard.z, readbacks BEFORE any press"
set_reply=$(ctl options-set key_key.smoothCamera key.keyboard.z)
echo "options-set reply: $set_reply"
ctl wait 3 >/dev/null
echo "options-get after: $(ctl options-get key_key.smoothCamera)"
echo "options.txt line: $(opt_line 'key_key\.smoothCamera')"
status=$(line status); echo "status after options-set: $status"
case "$status" in *smoothkey=*|*smoothCamera=*) echo "NOTE: a smooth status token appeared: $status";; *) echo "no smoothCamera status token is exposed; screenshotkey carries the misc purge readback";; esac
echo "SCMCOUNT rebind: get=$(opt_val key_key.smoothCamera) line=$(opt_line 'key_key\.smoothCamera')"

say "baseline timing (never pressed, cinematic off by default)"
timing_phase baseline

say "bound phase: z tap (dispatch measured while bound), then timing"
press_and_time bound

say "purged phase: widget purge misc, z tap, timing"
widget_purge misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "probe purge did not unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged readbacks: smoothCamera get=$(opt_val key_key.smoothCamera) line=$(opt_line 'key_key\.smoothCamera') screenshotkey in status above"
press_and_time purged

if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: asserting the impossible (bound press toggled / effect survived purge)"
    if [ "$(smoothed bound)" = 1 ] && [ "$(smoothed purged)" = 1 ]; then
        fail "SELFTEST: smooth timing wrongly survived the misc purge (bound creep ${scm_bound_creep:-?} purged creep ${scm_purged_creep:-?})"
    fi
    fail "SELFTEST: bound z press correctly never toggled the cinematic camera (bound creep ${scm_bound_creep:-?} purged creep ${scm_purged_creep:-?}; reply/settled bound ${scm_bound_reply:-?}/${scm_bound_settled:-?})"
fi

say "reset phase: reset misc restores pin default unknown (no keyboard device remains); timing control"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset misc wrongly touched key.attack: $reply"
echo "reset readbacks: smoothCamera get=$(opt_val key_key.smoothCamera) line=$(opt_line 'key_key\.smoothCamera')"
timing_phase reset
ctl screenshot "$EV/raw/scm-reset.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/scm-reset.png"

say "siblings: rebind measurement only (no press, no leg), each restored by its category reset"
echo "spectatorOutlines before: get=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines')"
set_reply=$(ctl options-set key_key.spectatorOutlines key.keyboard.j)
echo "spectatorOutlines options-set reply: $set_reply"
ctl wait 3 >/dev/null
echo "spectatorOutlines after: get=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines')"
reply=$(line reset-category spectator); echo "spectator reset: $reply"
echo "spectatorOutlines restored: get=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines')"
echo "fullbright before: get=$(opt_val key_key.fullbright) line=$(opt_line 'key_key\.fullbright')"
set_reply=$(ctl options-set key_key.fullbright key.keyboard.u)
echo "fullbright options-set reply: $set_reply"
ctl wait 3 >/dev/null
echo "fullbright after: get=$(opt_val key_key.fullbright) line=$(opt_line 'key_key\.fullbright')"
reply=$(line reset-category misc); echo "misc reset (fullbright restore): $reply"
echo "fullbright restored: get=$(opt_val key_key.fullbright) line=$(opt_line 'key_key\.fullbright') smoothCamera get=$(opt_val key_key.smoothCamera)"

echo "PROBE VERDICT rebind_get=$(opt_val key_key.smoothCamera) baseline_creep=${scm_baseline_creep:-?} bound_creep=${scm_bound_creep:-?} bound_reply=${scm_bound_reply:-?} bound_settled=${scm_bound_settled:-?} purged_creep=${scm_purged_creep:-?} reset_creep=${scm_reset_creep:-?} bound_smoothed=$(smoothed bound) purged_smoothed=$(smoothed purged) dispatch bound seen ${scm_bound_seen_b:-?}->${scm_bound_seen_a:-?} last ${scm_bound_last_b:-?}->${scm_bound_last_a:-?}"
if [ "$(opt_val key_key.smoothCamera)" = "key.keyboard.unknown" ] && [ "$(smoothed bound)" = 0 ] && [ "$(smoothed purged)" = 0 ]; then
    echo "PROBE DONE rebind measurable but bound press never toggles on the agent route (all phases unsmoothed) — nothing countable flips; audit-only blocked close, no vacuous leg"
elif [ "$(smoothed bound)" = 1 ] && [ "$(smoothed purged)" = 0 ]; then
    echo "PROBE DONE bound press toggles (smoothed) and purge kills it (unsmoothed) — countable, build the leg on mouse-move timing"
else
    echo "PROBE DONE timing pattern other than the two stated shapes — read SCMCOUNT lines before deciding"
fi
