#!/usr/bin/env bash
# Gate probe for the emotepress slice (key.emote, B, multiplayer) — evidence
# only, not shipped. Expected values stated PRE-PLAY in
# emotepress-slice/gate-emotepress.log:
#   fresh/bound: ctl key b tap -> screen exactly "emote-wheel" IF
#     cosmetics::enabled() in this rig (feature horizon-extras compiled in
#     AND HORIZON_COSMETICS not 0); a bound tap staying "playing" is the
#     measured inert verdict blocked(cosmetics-disabled-in-this-build).
#   B again closes (EmoteWheel arm, play_keys.rs:174); Esc measured too.
#   dispatch verdict printed per phase (§17 method).
#   B layers: plain B leaves .debug.hitboxes exact (showHitboxes is the
#     only other B default, debug-only under F3); the multiplayer purge
#     leaves showHitboxes bound while key.emote goes unknown.
# Prints EMPCOUNT lines + PROBE VERDICT. A measured inert bound tap is a
# result (blocked verdict), not a probe failure.
# SELFTEST=1 asserts the impossible under the purge (wheel opened) -> EXIT:1.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/emotepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
SELFTEST=${SELFTEST:-0}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-emprobe.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
rm -f "$SOCK"; cd "$SCRATCH"
echo "HORIZON_COSMETICS=${HORIZON_COSMETICS:-UNSET} (printed, never set by this probe — the rig is measured as-is)"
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
hb_now() { ctl status 2>/dev/null | jq -r '.debug.hitboxes | if . == null then "null" else . end'; }
opt_get() { ctl options-get "$1" 2>/dev/null | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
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
close_wheel() { # $1 label: B again first, then Esc if still open
    local label=$1 scr
    ctl key b tap >/dev/null; ctl wait 5 >/dev/null
    scr=$(screen_now)
    echo "EMPCOUNT $label screen after second B tap = $scr"
    ctl screenshot "$EV/raw/emp-$label-after-b2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/emp-$label-after-b2.png"
    if [ "$scr" = emote-wheel ]; then
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
        scr=$(screen_now)
        echo "EMPCOUNT $label screen after Esc = $scr"
        ctl screenshot "$EV/raw/emp-$label-after-esc.png" >/dev/null 2>&1 || true
        echo "screenshot: $EV/raw/emp-$label-after-esc.png"
    fi
    eval "emp_${label}_closed_screen=$scr"
}
press_phase() { # $1 label (bound|purged|reset)
    local label=$1
    snap=$(seen_last "b-$label before"); read -r seen_b last_b <<< "$snap"
    local hb_b; hb_b=$(hb_now)
    echo "state before $label b tap: $(ctl state | jq -c '{screen, gamemode, selected}') hitboxes=$hb_b options-get-emote=$(opt_get key_key.emote) options-get-showHitboxes=$(opt_get key_key.debug.showHitboxes)"
    ctl key b tap >/dev/null; ctl wait 5 >/dev/null
    scr=$(screen_now)
    echo "EMPCOUNT $label screen after ctl key b tap = $scr hitboxes $hb_b -> $(hb_now)"
    echo "state after $label b tap: $(ctl state | jq -c '{screen, gamemode, selected}')"
    echo "EMPCOUNT $label ctl ui while open: $(ctl ui | jq -c '.widgets[]? | {id,kind,label,value}' | head -20)"
    ctl screenshot "$EV/raw/emp-$label-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/emp-$label-after.png"
    if [ "$scr" = emote-wheel ]; then close_wheel "$label"; fi
    snap=$(seen_last "b-$label after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "b-$label" key.emote "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "emp_${label}_screen=$scr"
    eval "emp_${label}_seen_b=$seen_b"; eval "emp_${label}_seen_a=$seen_a"
    eval "emp_${label}_last_b=$last_b"; eval "emp_${label}_last_a=$last_a"
    eval "emp_${label}_hb_b=$hb_b"; eval "emp_${label}_hb_a=$(hb_now)"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/emotepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch emotepress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "HORIZON_COSMETICS=${HORIZON_COSMETICS:-UNSET} options-get-emote=$(opt_get key_key.emote) options-get-showHitboxes=$(opt_get key_key.debug.showHitboxes) hitboxes=$(hb_now)"
echo "options lines: emote=$(opt_line 'key_key\.emote') showHitboxes=$(opt_line 'key_key\.debug\.showHitboxes')"

say "fresh phase: b tap BEFORE any /keybindspurger chat command (clean bound measurement)"
hb_fresh=$(hb_now)
ctl key b tap >/dev/null; ctl wait 5 >/dev/null
scr=$(screen_now)
echo "EMPCOUNT fresh screen after ctl key b tap = $scr hitboxes $hb_fresh -> $(hb_now)"
echo "EMPCOUNT fresh ctl ui while open: $(ctl ui | jq -c '.widgets[]? | {id,kind,label,value}' | head -20)"
ctl screenshot "$EV/raw/emp-fresh-after.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/emp-fresh-after.png"
emp_fresh_screen=$scr; emp_fresh_hb_b=$hb_fresh; emp_fresh_hb_a=$(hb_now)
if [ "$scr" = emote-wheel ]; then close_wheel fresh; fi

say "rig: reset multiplayer"
reply=$(line reset-category multiplayer); echo "multiplayer reset: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset multiplayer did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset multiplayer wrongly touched key.attack: $reply"
case "$reply" in *emotekey=*) echo "NOTE: an emote status token appeared: $reply";; *) echo "no emote status token is exposed; chatkey carries the multiplayer purge readback";; esac

if [ "$emp_fresh_screen" != emote-wheel ]; then
    echo "PROBE VERDICT fresh_screen=$emp_fresh_screen bound_screen=NOT-MEASURED (fresh inert: cosmetics disabled in this rig — the bound phase is the same default state, but continue to the bound phase once for the record)"
fi

say "bound phase: b tap after reset multiplayer (dispatch measured while bound)"
press_phase bound

say "purged phase: widget purge multiplayer, chatkey readback, b tap"
widget_purge multiplayer
has "$status" "chatkey=key.keyboard.unknown" || fail "probe purge did not unbind key.chat: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged readbacks: options-get-emote=$(opt_get key_key.emote) options-get-showHitboxes=$(opt_get key_key.debug.showHitboxes) line-emote=$(opt_line 'key_key\.emote') line-showHitboxes=$(opt_line 'key_key\.debug\.showHitboxes')"
press_phase purged

if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: asserting the impossible (the emote wheel opened under the multiplayer purge)"
    [ "${emp_purged_screen:-}" = playing ] \
        || fail "SELFTEST: the wheel wrongly opened under the purge (screen=${emp_purged_screen:-?})"
    fail "SELFTEST: the wheel correctly stayed closed under the multiplayer purge (screen=${emp_purged_screen:-?} chatkey=key.keyboard.unknown)"
fi

say "reset phase: reset multiplayer, b tap"
reply=$(line reset-category multiplayer); echo "multiplayer reset after purge: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset after purge did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset after purge wrongly touched key.attack: $reply"
echo "reset readbacks: options-get-emote=$(opt_get key_key.emote) options-get-showHitboxes=$(opt_get key_key.debug.showHitboxes)"
press_phase reset

bound_ok=0; [ "${emp_bound_screen:-}" = emote-wheel ] && bound_ok=1
fresh_ok=0; [ "${emp_fresh_screen:-}" = emote-wheel ] && fresh_ok=1
purged_ok=0; [ "${emp_purged_screen:-}" = playing ] && purged_ok=1
reset_ok=0; [ "${emp_reset_screen:-}" = emote-wheel ] && reset_ok=1
echo "PROBE VERDICT fresh_wheel=$fresh_ok bound_wheel=$bound_ok purged_playing=$purged_ok reset_wheel=$reset_ok fresh_screen=${emp_fresh_screen:-?} bound_screen=${emp_bound_screen:-?} purged_screen=${emp_purged_screen:-?} reset_screen=${emp_reset_screen:-?} fresh_hb=${emp_fresh_hb_b:-?}->${emp_fresh_hb_a:-?} bound_hb=${emp_bound_hb_b:-?}->${emp_bound_hb_a:-?} purged_hb=${emp_purged_hb_b:-?}->${emp_purged_hb_a:-?} reset_hb=${emp_reset_hb_b:-?}->${emp_reset_hb_a:-?} dispatch bound seen ${emp_bound_seen_b:-?}->${emp_bound_seen_a:-?} last ${emp_bound_last_b:-?}->${emp_bound_last_a:-?}"
if [ "$bound_ok" = 1 ] && [ "$purged_ok" = 1 ] && [ "$reset_ok" = 1 ]; then
    echo "PROBE DONE B tap flips the parsed screen emote-wheel/playing/emote-wheel as stated (cosmetics enabled in this rig)"
else
    echo "PROBE DONE B tap does NOT measure as stated — read EMPCOUNT lines (inert bound = blocked(cosmetics-disabled-in-this-build))"
fi
