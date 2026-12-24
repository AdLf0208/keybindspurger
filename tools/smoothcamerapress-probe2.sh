#!/usr/bin/env bash
# Instrument positive-control probe for smoothcamerapress — evidence only.
# Pre-stated in gate-smoothcamerapress.log ADDENDUM: pre-seed
# horizon-controller.txt (bind_key.smoothCamera:south), then ctl pad south tap
# should toggle cinematic camera ON (pad route pad/mod.rs:758-761), making the
# mouse-move timing SMOOTH (reply yaw << settled, creep >5deg); a second tap
# toggles off (unsmoothed). This validates the timing instrument only; the pad
# route is not a purge leg (pad binds are not written by the mod's set_keybind).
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-scmprobe2.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$SCRATCH/game"
printf 'bindLayout:2\nbind_key.smoothCamera:south\n' > "$SCRATCH/game/horizon-controller.txt"
echo "seeded horizon-controller.txt:"; cat "$SCRATCH/game/horizon-controller.txt"
rm -f "$SOCK"; cd "$SCRATCH"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $* =="; }
screen_now() { ctl state | jq -r '.screen // ""'; }
yaw_state() { ctl state 2>/dev/null | jq -r '.player.yaw // "null"'; }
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
    echo "SCM2COUNT timing-$label: reply_yaw=$ryaw imm_yaw=$imm mid_yaw=$mid settled_yaw=$settled screen=$(screen_now)"
    eval "scm2_${label}_reply=$ryaw"; eval "scm2_${label}_settled=$settled"
    eval "scm2_${label}_creep=$(python3 -c "
ry='$ryaw'; se='$settled'
try: print(abs(float(se)-float(ry)))
except Exception: print('nan')")"
}
smoothed() {
    local c; c=$(eval echo "\$scm2_$1_creep")
    python3 -c "import sys; sys.exit(0 if float('$c') > 5 else 1)" 2>/dev/null && echo 1 || echo 0
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/smoothcamerapress-probe2-game.log" 2>/dev/null || true
    cp "$SCRATCH/game/horizon-controller.txt" "$EV/raw/scm2-horizon-controller.txt" 2>/dev/null || true
    echo "horizon-controller.txt after: $(cat "$SCRATCH/game/horizon-controller.txt" 2>/dev/null | tr '\n' ';')"
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch smoothcam probe2 world (pad bind seeded)"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) pad status: $(ctl pad status 2>/dev/null | jq -c '{enabled, in_use, held}')"
echo "controller file at launch: $(cat "$SCRATCH/game/horizon-controller.txt" 2>/dev/null | tr '\n' ';')"

say "baseline timing (pad toggle never pressed)"
timing_phase baseline

say "pad south tap (Route::SmoothCamera) then timing"
echo "pad south tap reply: $(ctl pad south tap 2>/dev/null)"
ctl wait 5 >/dev/null
timing_phase padon
ctl screenshot "$EV/raw/scm2-padon.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/scm2-padon.png"

if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: asserting the impossible (pad toggle did NOT smooth)"
    [ "$(smoothed padon)" = 0 ] || fail "SELFTEST: pad toggle wrongly smoothed the timing (creep ${scm2_padon_creep:-?})"
    fail "SELFTEST: pad toggle correctly did not smooth (creep ${scm2_padon_creep:-?})"
fi

say "pad south tap again (toggle off) then timing"
echo "pad south tap reply: $(ctl pad south tap 2>/dev/null)"
ctl wait 5 >/dev/null
timing_phase padoff

echo "PROBE2 VERDICT baseline_creep=${scm2_baseline_creep:-?} padon_creep=${scm2_padon_creep:-?} padon_reply=${scm2_padon_reply:-?} padon_settled=${scm2_padon_settled:-?} padoff_creep=${scm2_padoff_creep:-?} baseline_smoothed=$(smoothed baseline) padon_smoothed=$(smoothed padon) padoff_smoothed=$(smoothed padoff)"
if [ "$(smoothed baseline)" = 0 ] && [ "$(smoothed padon)" = 1 ] && [ "$(smoothed padoff)" = 0 ]; then
    echo "PROBE2 DONE instrument discriminates: pad toggle ON smooths (reply<<settled), OFF restores instant 90deg — probe1's all-unsmoothed keyboard phases mean the toggle never fired there"
else
    echo "PROBE2 DONE pad pattern other than predicted — read SCM2COUNT lines; probe1 verdict stands or falls on its own citations"
fi
