#!/usr/bin/env bash
# Gate probe for the hotbar8press slice (digit 8 -> .selected) — evidence only, not shipped.
# Expected values stated PRE-PLAY in hotbar8press-slice/gate-hotbar8press.log:
#   ctl state keys + player subkeys re-enumerated; .selected top-level (1..9).
#   Rig: nine distinct x1 stacks fill hotbar 0..8 (slot4 sand, slot7 bricks).
#   Preset is selected=5 (sand, index 4); slot 8 (bricks, index 7) is the target here.
#   BOUND (reset inventory, inventorykey=e): preset select 5 (held sandx1),
#     `ctl key 8 tap` -> selected 8 exact, held minecraft:bricksx1; dotted-name
#     tap from preset 5 -> 8 again.
#   WIDGET-PURGED inventory (inventorykey=unknown): preset 5, same tap ->
#     selected 5 exact, held minecraft:sandx1 unchanged.
#   RESET: preset 5, tap -> selected 8, held bricks.
#   Dispatch (§17 method, key.hotbar.8 while bound): verdict printed.
# A measured pattern other than the expectations above is a result, not a
# probe failure (the gate verdict rule decides blocked vs leg).
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/hotbar8press-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-hotbar8probe.XXXXXX")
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
selected_now() { ctl state | jq -r '.selected // ""'; }
held_str() { ctl state | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'; }
held_inv_str() { ctl inventory | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'; }
hotbar_items_now() { ctl inventory | jq -c '[.hotbar[] | select(.item) | {slot, item, count}]'; }
preset5() { # $1 label; preset selected=5 and read it back parsed
    local rep; rep=$(ctl select 5); ctl wait 3 >/dev/null
    echo "preset select 5 ($1): reply=$rep selected=$(selected_now) held=$(held_str) held_inv=$(held_inv_str)"
}
widget_purge_hotbar8() { # $1 category word; leaves screen=playing, status in $status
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
assert_no_hotbar_token() { # $1 status $2 phase
    case "$1" in *hotbarkey=*|*hotbar8key=*|*hotbar9key=*|*hotbar7key=*|*hotbar6key=*|*hotbar5key=*|*hotbar4key=*|*hotbar3key=*|*hotbar2key=*|*hotbar1key=*) echo "NOTE($2): a hotbar status token appeared: $1";; *) echo "no hotbar status token is exposed ($2); inventorykey carries the inventory purge readback";; esac
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/hotbar8press-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch hotbar8press probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "player subkeys: $(ctl state | jq -c '.player | keys')"
echo "player object (fresh): $(ctl state | jq -c '.player')"
echo "top-level selected/held (fresh): selected=$(selected_now) held=$(held_str)"
echo "selected-ish flattened paths (fresh): $(ctl state | jq -r '[paths(scalars) as $p | $p | join(".")] | map(select(test("selected"; "i"))) | join(",")')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"
st0=$(line status); echo "fresh status: $st0"; assert_no_hotbar_token "$st0" fresh
echo "fresh inventory: $(ctl inventory | jq -c '{counts, hotbar: [.hotbar[] | select(.item)]}')"

say "rig: clear filler items, give nine distinct x1 stacks in order, preset selected=5"
for it in dirt cobblestone stone oak_planks sand gravel glass bricks snowball; do
    rep=$(ctl command "clear @s minecraft:$it"); ctl wait 3 >/dev/null
    echo "rig clear minecraft:$it reply: $rep"
done
for it in dirt cobblestone stone oak_planks sand gravel glass bricks snowball; do
    ctl give "minecraft:$it" 1 >/dev/null; ctl wait 5 >/dev/null
    echo "rig after give minecraft:$it x1: hotbar=$(hotbar_items_now)"
done
echo "inventory after the fill rig: $(ctl inventory | jq -c '{counts, hotbar: [.hotbar[] | select(.item)]}')"
echo "hotbar items (expect slot4 sandx1, slot7 bricksx1): $(hotbar_items_now)"
preset5 rig

say "bound phase: reset inventory, preset 5, digit taps"
reply=$(line reset-category inventory); echo "inventory reset: $reply"
has "$reply" "inventorykey=key.keyboard.e" || fail "reset inventory did not restore key.inventory: $reply"
assert_no_hotbar_token "$reply" bound-reset
preset5 bound-start
snap=$(seen_last "hotbar8 bound before"); read -r seen_b last_b <<< "$snap"
ctl key 8 tap >/dev/null; ctl wait 10 >/dev/null
echo "bound TAP (8 tap): selected=$(selected_now) held=$(held_str) held_inv=$(held_inv_str) screen=$(screen_now) (expect selected 8, held minecraft:bricksx1)"
ctl screenshot "$EV/raw/h8p-bound-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/h8p-bound-after.png"
preset5 bound-dotted
ctl key key.keyboard.8 tap >/dev/null; ctl wait 10 >/dev/null
echo "bound DOTTED TAP (key.keyboard.8 tap): selected=$(selected_now) held=$(held_str) held_inv=$(held_inv_str) screen=$(screen_now) (expect selected 8, held minecraft:bricksx1)"
ctl screenshot "$EV/raw/h8p-bound-dotted-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/h8p-bound-dotted-after.png"
snap=$(seen_last "hotbar8 bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict hotbar8-bound key.hotbar.8 "$seen_b" "$last_b" "$seen_a" "$last_a"


say "purged phase: widget purge inventory, preset 5, digit tap"
widget_purge_hotbar8 inventory
has "$status" "inventorykey=key.keyboard.unknown" || fail "probe purge did not unbind key.inventory: $status"
assert_no_hotbar_token "$status" purged
preset5 purged-start
purged_held_before=$(held_str)
snap=$(seen_last "hotbar8 purged before"); read -r seen_b last_b <<< "$snap"
echo "purged baseline: selected=$(selected_now) held=$purged_held_before screen=$(screen_now)"
ctl key 8 tap >/dev/null; ctl wait 10 >/dev/null
echo "purged TAP (8 tap): selected=$(selected_now) held=$(held_str) held_inv=$(held_inv_str) screen=$(screen_now) base_held=$purged_held_before (expect selected 5 exact, held minecraft:sandx1 unchanged)"
ctl screenshot "$EV/raw/h8p-purged-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/h8p-purged-after.png"
snap=$(seen_last "hotbar8 purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict hotbar8-purged key.hotbar.8 "$seen_b" "$last_b" "$seen_a" "$last_a"


say "reset phase: reset inventory, preset 5, digit tap"
reply=$(line reset-category inventory); echo "inventory reset after purge: $reply"
has "$reply" "inventorykey=key.keyboard.e" || fail "reset inventory did not restore key.inventory after purge: $reply"
preset5 reset-start
snap=$(seen_last "hotbar8 reset before"); read -r seen_b last_b <<< "$snap"
ctl key 8 tap >/dev/null; ctl wait 10 >/dev/null
echo "reset TAP (8 tap): selected=$(selected_now) held=$(held_str) held_inv=$(held_inv_str) screen=$(screen_now) (expect selected 8, held minecraft:bricksx1)"
ctl screenshot "$EV/raw/h8p-reset-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/h8p-reset-after.png"
snap=$(seen_last "hotbar8 reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict hotbar8-reset key.hotbar.8 "$seen_b" "$last_b" "$seen_a" "$last_a"


echo "PROBE VERDICT printed above (expect per gate: bound/dotted/reset flip 5->8 with held bricks; purged stays 5 exact with held sand unchanged; dispatch not-dispatched-agent-route; binding consulted iff purged stays 5)"
echo "end state: screen=$(screen_now) selected=$(selected_now) held=$(held_str)"
