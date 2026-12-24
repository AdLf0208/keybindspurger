#!/usr/bin/env bash
# Gate probe for the commandpress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in commandpress-slice/gate-commandpress.log:
#   fresh/bound: chatkey=key.keyboard.t, ctl key slash tap -> screen exactly "chat"
#   purged (widget multiplayer): chatkey=key.keyboard.unknown, slash tap -> "playing"
#   reset: chatkey=key.keyboard.t, slash tap -> "chat" again
#   dispatch verdict printed per phase (§17 method).
# Also measures the `/` prefill: ctl ui dump + screenshot per phase, plus a T contrast
# tap (expected screen "chat", prefill measured, not assumed).
# Prints CPCOUNT lines + PROBE VERDICT. A measured pattern other than the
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-slashprobe.XXXXXX")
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
press_phase() { # $1 label (fresh|bound|purged|reset|tcontrast) $2 ctl key name (slash|t)
    local label=$1 key=$2
    snap=$(seen_last "$key-$label before"); read -r seen_b last_b <<< "$snap"
    echo "state before $label $key tap: $(ctl state | jq -c '{screen, gamemode, selected}')"
    ctl key "$key" tap >/dev/null; ctl wait 5 >/dev/null
    scr=$(screen_now)
    echo "CPCOUNT $label screen after ctl key $key tap = $scr"
    echo "state after $label $key tap: $(ctl state | jq -c '{screen, gamemode, selected}')"
    echo "CPCOUNT $label ctl ui while open: $(ctl ui | jq -c '.widgets[]? | {id,kind,label,value}' | head -20)"
    ctl screenshot "$EV/raw/cp-$label-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/cp-$label-after.png"
    if [ "$scr" = chat ]; then
        ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
        echo "CPCOUNT $label screen after Esc = $(screen_now) (expect playing)"
    fi
    snap=$(seen_last "$key-$label after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "$key-$label" key.command "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "cp_${label}_screen=$scr"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/commandpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch commandpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"

say "fresh phase: slash tap BEFORE any /keybindspurger chat command (clean prefill measurement)"
# No seen/last snapshot here: it needs a chat command, which could pollute the draft.
ctl key slash tap >/dev/null; ctl wait 5 >/dev/null
scr=$(screen_now)
echo "CPCOUNT fresh screen after ctl key slash tap = $scr"
echo "CPCOUNT fresh state: $(ctl state | jq -c '{screen, gamemode, selected}')"
echo "CPCOUNT fresh ctl ui while open: $(ctl ui | jq -c '.widgets[]? | {id,kind,label,value}' | head -20)"
ctl screenshot "$EV/raw/cp-fresh-after.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/cp-fresh-after.png"
cp_fresh_screen=$scr
if [ "$scr" = chat ]; then ctl key esc tap >/dev/null; ctl wait 3 >/dev/null; echo "CPCOUNT fresh screen after Esc = $(screen_now) (expect playing)"; fi

say "rig: reset multiplayer"
reply=$(line reset-category multiplayer); echo "multiplayer reset: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset multiplayer did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset multiplayer wrongly touched key.attack: $reply"
case "$reply" in *commandkey=*) echo "NOTE: a command status token appeared: $reply";; *) echo "no command status token is exposed; chatkey carries the multiplayer purge readback";; esac

say "bound phase: slash tap"
press_phase bound slash

say "purged phase: widget purge multiplayer, chatkey readback, slash tap"
widget_purge multiplayer
has "$status" "chatkey=key.keyboard.unknown" || fail "probe purge did not unbind key.chat: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
press_phase purged slash

say "reset phase: reset multiplayer, slash tap"
reply=$(line reset-category multiplayer); echo "multiplayer reset after purge: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset after purge did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset after purge wrongly touched key.attack: $reply"
press_phase reset slash

say "T contrast phase: t tap (prefill measured, not assumed)"
press_phase tcontrast t

bound_ok=0; [ "${cp_bound_screen:-}" = chat ] && bound_ok=1
purged_ok=0; [ "${cp_purged_screen:-}" = playing ] && purged_ok=1
reset_ok=0; [ "${cp_reset_screen:-}" = chat ] && reset_ok=1
fresh_ok=0; [ "${cp_fresh_screen:-}" = chat ] && fresh_ok=1
echo "PROBE VERDICT fresh_chat=$fresh_ok bound_chat=$bound_ok purged_playing=$purged_ok reset_chat=$reset_ok fresh_screen=${cp_fresh_screen:-?} bound_screen=${cp_bound_screen:-?} purged_screen=${cp_purged_screen:-?} reset_screen=${cp_reset_screen:-?} tcontrast_screen=${cp_tcontrast_screen:-?}"
if [ "$bound_ok" = 1 ] && [ "$purged_ok" = 1 ] && [ "$reset_ok" = 1 ]; then
    echo "PROBE DONE Slash tap flips the parsed screen chat/playing/chat as stated"
else
    echo "PROBE DONE Slash tap does NOT measure as stated — blocked gap above; read CPCOUNT lines"
fi
