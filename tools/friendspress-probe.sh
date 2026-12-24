#!/usr/bin/env bash
# Gate probe for the friendspress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in friendspress-slice/gate-friendspress.log:
#   Route A (o tap while playing): screen stays exactly `playing` bound and
#     purged (play_keys.rs has no KeyO arm at this pin).
#   Route C (o tap while paused): screen stays exactly `paused`.
#   Route B (pause-menu Friends widget click): bound -> `friends`; widget-purged
#     multiplayer -> STILL `friends` (execute_pause_action(10) never consults
#     the key.friends binding) — the measured-gap signature.
#   Route E (`ctl friends status`): parsed reply recorded, screen unchanged.
#   Dispatch verdict per phase (§17 method, key.friends while bound).
#   Pivot countability: bound F/Q taps against a parsed rig (ctl state held/
#     offhand and ctl inventory slot 504 dumped raw), then purged-inventory and
#     reset phases. Prints FPCOUNT/FACTS lines + PROBE VERDICT.
# A measured pattern other than the expectations above is a result (a
# binding-mediated route exists), not a probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/friendspress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-fpprobe.XXXXXX")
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
widget_purge_fp() { # $1 category word; leaves screen=playing, status in $status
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
held_str() {
    ctl state | jq -r 'if has("held") then (.held | if . == null then "null" else "\(.item)x\(.count)" end) else "ABSENT" end'
}
off_str() { # state offhand if the field exists, else inventory slot 504 / .offhand
    local s
    s=$(ctl state | jq -r 'if has("offhand") then (.offhand | if . == null then "null" else "\(.item)x\(.count)" end) else "ABSENT" end')
    if [ "$s" = ABSENT ]; then
        ctl inventory | jq -r '([.slots[]? | select(.slot == 504)][0] // .offhand // null) | if . == null then "null" else "\(.item)x\(.count)" end' 2>/dev/null || echo "SHAPEFAIL"
    else
        echo "$s"
    fi
}
facts() { # $1 label: raw parsed surfaces for the pivot rig
    echo "FACTS $1 state=$(ctl state | jq -c '{screen,selected,held,offhand}' 2>/dev/null) held=$(held_str) off=$(off_str)"
    echo "FACTS $1 inventory-summary=$(ctl inventory | jq -c '{keys:keys, off504: ([.slots[]?|select(.slot==504)][0] // null), hot: [.hotbar[]? | select(.item) | {slot,item,count}]}' 2>/dev/null || echo SHAPEFAIL)"
}
route_a() { # $1 label: ctl key o tap while playing
    ctl key o tap >/dev/null; ctl wait 5 >/dev/null
    echo "FPCOUNT $1 routeA screen after o tap while playing = $(screen_now) (expect playing)"
}
route_c() { # $1 label: Esc -> paused, o tap while paused (leaves paused)
    ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
    local before; before=$(screen_now)
    ctl key o tap >/dev/null; ctl wait 5 >/dev/null
    echo "FPCOUNT $1 routeC screen after Esc=$before, after o tap while paused = $(screen_now) (expect paused/paused)"
}
ensure_playing() { # Esc up to 3 times until screen=playing (route C leaves paused)
    local i
    for i in 1 2 3; do
        [ "$(screen_now)" = playing ] && return 0
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
    done
    [ "$(screen_now)" = playing ] || fail "ensure_playing could not reach playing (screen=$(screen_now))"
}
route_b() { # $1 label, $2 screenshot name: ctl pause, dump ui+screen, click Friends (leaves playing)
    ensure_playing
    ctl pause >/dev/null; ctl wait 5 >/dev/null
    local before; before=$(screen_now)
    ui=$(ctl ui); echo "FPCOUNT $1 routeB ui raw while paused: $(echo "$ui" | head -c 2000)"
    echo "FPCOUNT $1 routeB screen raw while paused: $(ctl screen | head -c 3000)"
    fid=$(echo "$ui" | jq -r '.widgets[]? | select(.label == "Play with Friends") | .id' | head -1)
    echo "FPCOUNT $1 routeB friends widget id = $fid (screen before click=$before, expect paused)"
    # click-button by label first (attempt-2 correction); ui id as fallback.
    ctl click-button "Play with Friends" >/dev/null 2>&1 || true
    ctl wait 5 >/dev/null
    local scr; scr=$(screen_now)
    echo "FPCOUNT $1 routeB screen after click-button Play with Friends = $scr"
    if [ "$scr" != friends ] && [ -n "$fid" ]; then
        ctl click "$fid" >/dev/null; ctl wait 5 >/dev/null
        scr=$(screen_now)
        echo "FPCOUNT $1 routeB screen after ui-id click fallback = $scr"
    fi
    ctl screenshot "$EV/raw/$2" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/$2"
    if [ "$scr" = friends ]; then
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
        echo "FPCOUNT $1 routeB screen after Esc from friends = $(screen_now) (expect paused)"
    fi
    ensure_playing
    echo "FPCOUNT $1 routeB final screen = $(screen_now) (expect playing); clicked_screen=$scr"
    eval "fp_${1}_screen=$scr"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/friendspress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch friendspress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state held/offhand fields: $(ctl state | jq -c '{has_held: has("held"), has_offhand: has("offhand"), held, offhand}')"
echo "inventory raw (first dump): $(ctl inventory | head -c 1500)"

say "fresh route A: o tap while playing BEFORE any /keybindspurger chat command"
route_a fresh

say "rig: reset multiplayer (bound friends baseline)"
reply=$(line reset-category multiplayer); echo "multiplayer reset: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset multiplayer did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset multiplayer wrongly touched key.attack: $reply"
case "$reply" in *friendskey=*|*friends=*) echo "NOTE: a friends status token appeared: $reply";; *) echo "no friends status token is exposed; chatkey carries the multiplayer purge readback";; esac

say "bound routes: A, C, B, E"
snap=$(seen_last "o-bound before"); read -r seen_b last_b <<< "$snap"
route_a bound
snap=$(seen_last "o-bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict o-bound key.friends "$seen_b" "$last_b" "$seen_a" "$last_a"
route_c bound
route_b bound fp-bound-after-friends-click.png
echo "routeE bound: ctl friends status reply = $(ctl friends status 2>&1 | head -c 500) screen=$(screen_now) (expect playing)"

say "purged routes: widget purge multiplayer, chatkey readback"
widget_purge_fp multiplayer
has "$status" "chatkey=key.keyboard.unknown" || fail "probe purge did not unbind key.chat: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
route_a purged
route_c purged
route_b purged fp-purged-after-friends-click.png

say "reset routes: reset multiplayer"
reply=$(line reset-category multiplayer); echo "multiplayer reset after purge: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset after purge did not restore key.chat: $reply"
route_a reset

say "pivot countability rig: swapOffhand F and drop Q bound taps (inventory defaults bound in fresh world)"
facts rig0
ctl give minecraft:stone 1 >/dev/null; ctl wait 5 >/dev/null
ctl select minecraft:stone >/dev/null; ctl wait 3 >/dev/null
facts rig-stone-bound
ctl key f tap >/dev/null; ctl wait 5 >/dev/null
echo "FPCOUNT swap bound: after f tap held=$(held_str) off=$(off_str) screen=$(screen_now)"
ctl screenshot "$EV/raw/fp-swap-bound-after.png" >/dev/null 2>&1 || true
ctl key f tap >/dev/null; ctl wait 5 >/dev/null
echo "FPCOUNT swap bound again: after second f tap held=$(held_str) off=$(off_str)"
ctl give minecraft:dirt 5 >/dev/null; ctl wait 5 >/dev/null
ctl select minecraft:dirt >/dev/null; ctl wait 3 >/dev/null
facts rig-dirt-bound
ctl key q tap >/dev/null; ctl wait 5 >/dev/null
echo "FPCOUNT drop bound: after q tap held=$(held_str) off=$(off_str) screen=$(screen_now)"
echo "FPCOUNT drop bound entities (head): $(ctl entities 2>&1 | head -c 600)"

say "pivot purged phase: widget purge inventory, F and Q taps"
widget_purge_fp inventory
has "$status" "inventorykey=key.keyboard.unknown" || fail "probe purge did not unbind key.inventory: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
case "$status" in *swapkey=*|*offhandkey=*|*dropkey=*) echo "NOTE: a pivot status token appeared: $status";; *) echo "no drop/swap status token is exposed; inventorykey carries the inventory purge readback";; esac
facts rig-purged
ctl key f tap >/dev/null; ctl wait 5 >/dev/null
echo "FPCOUNT swap purged: after f tap held=$(held_str) off=$(off_str)"
ctl key q tap >/dev/null; ctl wait 5 >/dev/null
echo "FPCOUNT drop purged: after q tap held=$(held_str) off=$(off_str)"

say "pivot reset phase: reset inventory, F and Q taps"
reply=$(line reset-category inventory); echo "inventory reset: $reply"
has "$reply" "inventorykey=key.keyboard.e" || fail "reset inventory did not restore key.inventory: $reply"
ctl key f tap >/dev/null; ctl wait 5 >/dev/null
echo "FPCOUNT swap reset: after f tap held=$(held_str) off=$(off_str)"
ctl key q tap >/dev/null; ctl wait 5 >/dev/null
echo "FPCOUNT drop reset: after q tap held=$(held_str) off=$(off_str)"
facts rig-end

echo "PROBE VERDICT routeB bound_screen=${fp_bound_screen:-?} purged_screen=${fp_purged_screen:-?} (expect friends/friends = pause route never consults the binding; friends/playing would mean a binding-mediated route exists)"
