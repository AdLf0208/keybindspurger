#!/usr/bin/env bash
# Gate probe for the advancementspress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in advancementspress-slice/gate-advancementspress.log:
#   bound: screenshotkey=key.keyboard.f2, ctl key l tap -> screen exactly "advancements"
#   purged (widget misc): screenshotkey=key.keyboard.unknown, l tap -> screen "playing"
#   reset: screenshotkey=key.keyboard.f2, l tap -> "advancements" again
#   dispatch verdict printed per phase (§17 method).
# Prints APCOUNT lines + PROBE VERDICT. A measured pattern other than the
# expectations above is a result (blocked gap), not a probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger-e2e
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-lprobe.XXXXXX")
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
l_phase() { # $1 label (bound|purged|reset)
    snap=$(seen_last "l-$1 before"); read -r seen_b last_b <<< "$snap"
    echo "state before $1 l tap: $(ctl state | jq -c '{screen, gamemode, selected}')"
    ctl key l tap >/dev/null; ctl wait 5 >/dev/null
    scr=$(screen_now)
    echo "APCOUNT $1 screen after ctl key l tap = $scr"
    echo "state after $1 l tap: $(ctl state | jq -c '{screen, gamemode, selected}')"
    ctl screenshot "$EV/raw/ap-$1-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/ap-$1-after.png"
    if [ "$scr" = advancements ]; then
        ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
        echo "APCOUNT $1 screen after Esc = $(screen_now) (expect playing)"
    fi
    snap=$(seen_last "l-$1 after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "l-$1" key.advancements "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "ap_${1}_screen=$scr"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/advancementspress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch advancementspress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"

say "rig: reset misc"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset misc wrongly touched key.attack: $reply"
case "$reply" in *advancementskey=*) echo "NOTE: an advancements status token appeared: $reply";; *) echo "no advancements status token is exposed; screenshotkey carries the misc purge readback";; esac

say "bound phase: l tap"
l_phase bound

say "purged phase: widget purge misc, screenshotkey readback, l tap"
widget_purge misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "probe purge did not unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
l_phase purged

say "reset phase: reset misc, l tap"
reply=$(line reset-category misc); echo "misc reset after purge: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset after purge did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset after purge wrongly touched key.attack: $reply"
l_phase reset

bound_ok=0; [ "${ap_bound_screen:-}" = advancements ] && bound_ok=1
purged_ok=0; [ "${ap_purged_screen:-}" = playing ] && purged_ok=1
reset_ok=0; [ "${ap_reset_screen:-}" = advancements ] && reset_ok=1
echo "PROBE VERDICT bound_advancements=$bound_ok purged_playing=$purged_ok reset_advancements=$reset_ok bound_screen=${ap_bound_screen:-?} purged_screen=${ap_purged_screen:-?} reset_screen=${ap_reset_screen:-?}"
if [ "$bound_ok" = 1 ] && [ "$purged_ok" = 1 ] && [ "$reset_ok" = 1 ]; then
    echo "PROBE DONE L tap flips the parsed screen advancements/playing/advancements as stated"
else
    echo "PROBE DONE L tap does NOT measure as stated — blocked gap above; read APCOUNT lines"
fi
