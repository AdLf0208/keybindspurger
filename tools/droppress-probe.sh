#!/usr/bin/env bash
# Gate probe for the droppress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in droppress-slice/gate-droppress.log:
#   Bound (reset inventory): rig held dirt x5 -> `ctl key q tap` -> held
#     minecraft:dirtx4 EXACT and dirt item entities N+1 EXACT
#     (`ctl entities 32 minecraft:item`, .item.item == "minecraft:dirt").
#   Widget-purged inventory (inventorykey=key.keyboard.unknown): RE-RIG x5 ->
#     tap -> held STILL x5 EXACT and dirt entities STILL M EXACT.
#   Reset (inventorykey=key.keyboard.e): RE-RIG x5 fresh -> tap -> x4 / K+1.
#   Held dirt x5 is re-rigged BEFORE EACH phase tap (friendspress probe
#   sequencing lesson: its reset Q tap found the held hand empty after a swap).
#   Dispatch (§17 method, key.drop while bound): verdict recorded per phase.
#   Category: pin table keybinds.rs:19 says inventory; if the purged-inventory
#     tap still drops, the probe prints CATEGORY-MISMATCH (no leg is built on
#     a guessed category).
# A measured pattern other than the expectations above is a result, not a
# probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/droppress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-dpprobe.XXXXXX")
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
widget_purge_dp() { # $1 category word; leaves screen=playing, status in $status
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
    ctl state | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'
}
held_inv_str() {
    ctl inventory | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'
}
dirt_entities() { # type-filtered dirt item-entity count (parsed)
    ctl entities 32 minecraft:item | jq '[.entities[]? | select(.item.item == "minecraft:dirt")] | length'
}
dirt_entities_raw() { ctl entities 32 minecraft:item | jq -c '[.entities[]? | select(.item.item == "minecraft:dirt") | {id, kind, type, item, pos}]'; }
facts() { # $1 label: raw parsed surfaces for the drop rig
    echo "FACTS $1 state=$(ctl state | jq -c '{screen, selected, held}') held=$(held_str) held_inv=$(held_inv_str)"
    echo "FACTS $1 inventory=$(ctl inventory | jq -c '{counts, held, hot: [.hotbar[]? | select(.item) | {slot,item,count}]}')"
    echo "FACTS $1 dirt_entities=$(dirt_entities) raw=$(dirt_entities_raw)"
}
rig_dirt5() { # $1 label: clear dirt (measured), give 5, select dirt, assert x5
    local lbl=$1 reply
    reply=$(ctl command "clear @s minecraft:dirt"); ctl wait 5 >/dev/null
    echo "RIG $lbl clear @s minecraft:dirt reply: $reply"
    echo "RIG $lbl after clear: held=$(held_str) inventory=$(ctl inventory | jq -c '{counts, hot: [.hotbar[]? | select(.item) | {slot,item,count}]}')"
    ctl give minecraft:dirt 5 >/dev/null; ctl wait 5 >/dev/null
    ctl select minecraft:dirt >/dev/null; ctl wait 3 >/dev/null
    local h h2
    h=$(held_str); h2=$(held_inv_str)
    echo "RIG $lbl after give x5 + select dirt: held_state=$h held_inventory=$h2 selected=$(ctl state | jq -c '{selected}')"
    [ "$h" = "minecraft:dirtx5" ] || fail "rig $lbl did not leave held minecraft:dirtx5 (held=$h)"
    [ "$h2" = "minecraft:dirtx5" ] || fail "rig $lbl held mismatch state vs inventory (inventory=$h2)"
}
q_phase() { # $1 label (bound|purged|reset), $2 screenshot name; held x5 pre-tap asserted by caller rig
    local lbl=$1 shot=$2
    local ent_before held_before
    held_before=$(held_str); ent_before=$(dirt_entities)
    echo "DPCOUNT $lbl before tap: held=$held_before dirt_entities=$ent_before (expect dirt_entities is the pre-tap baseline)"
    facts "$lbl before"
    snap=$(seen_last "q $lbl before"); read -r seen_b last_b <<< "$snap"
    ctl key q tap >/dev/null; ctl wait 5 >/dev/null
    local held_after ent_after
    held_after=$(held_str); ent_after=$(dirt_entities)
    echo "DPCOUNT $lbl after q tap: held $held_before -> $held_after dirt_entities $ent_before -> $ent_after screen=$(screen_now)"
    facts "$lbl after"
    ctl screenshot "$EV/raw/$shot" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/$shot"
    snap=$(seen_last "q $lbl after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "q-$lbl" key.drop "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "dp_${lbl}_held_before='$held_before'"; eval "dp_${lbl}_held_after='$held_after'"
    eval "dp_${lbl}_ent_before='$ent_before'"; eval "dp_${lbl}_ent_after='$ent_after'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/droppress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch droppress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state held/offhand fields: $(ctl state | jq -c '{has_held: has("held"), has_offhand: has("offhand"), held}')"
echo "entities raw (first dump, type-filtered minecraft:item): $(ctl entities 32 minecraft:item | head -c 1200)"
echo "entities raw unfiltered head: $(ctl entities 32 | head -c 800)"
facts fresh

say "clear rig self-test: give dirt 1, clear @s minecraft:dirt, counts must drop the dirt"
ctl give minecraft:dirt 1 >/dev/null; ctl wait 5 >/dev/null
echo "CLEARTEST after give dirt1: held=$(held_str) inventory=$(ctl inventory | jq -c '{counts, hot: [.hotbar[]? | select(.item) | {slot,item,count}]}')"
reply=$(ctl command "clear @s minecraft:dirt"); ctl wait 5 >/dev/null
echo "CLEARTEST clear @s reply: $reply"
echo "CLEARTEST after clear: held=$(held_str) inventory=$(ctl inventory | jq -c '{counts, hot: [.hotbar[]? | select(.item) | {slot,item,count}]}')"

say "bound phase: reset inventory (inventorykey=e), RE-RIG x5, q tap"
reply=$(line reset-category inventory); echo "inventory reset: $reply"
has "$reply" "inventorykey=key.keyboard.e" || fail "reset inventory did not restore key.inventory: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset inventory wrongly touched key.attack: $reply"
case "$reply" in *dropkey=*) echo "NOTE: a drop status token appeared: $reply";; *) echo "no drop status token is exposed; inventorykey carries the inventory purge readback";; esac
rig_dirt5 bound
q_phase bound dp-bound-after.png
[ "${dp_bound_held_after:-}" = "minecraft:dirtx4" ] \
    || echo "PROBE NOTE bound: held after = ${dp_bound_held_after:-?} (expect minecraft:dirtx4)"
[ "$((dp_bound_ent_after - dp_bound_ent_before))" = 1 ] 2>/dev/null \
    || echo "PROBE NOTE bound: dirt entity delta = $((dp_bound_ent_after - dp_bound_ent_before)) (expect +1)"

say "purged phase: widget purge inventory (inventorykey=unknown), RE-RIG x5, q tap"
widget_purge_dp inventory
has "$status" "inventorykey=key.keyboard.unknown" || fail "probe purge did not unbind key.inventory: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
case "$status" in *dropkey=*) echo "NOTE: a drop status token appeared: $status";; *) echo "no drop status token is exposed; inventorykey carries the inventory purge readback";; esac
rig_dirt5 purged
q_phase purged dp-purged-after.png
if [ "${dp_purged_held_after:-}" != "minecraft:dirtx5" ] || [ "$((dp_purged_ent_after - dp_purged_ent_before))" != 0 ] 2>/dev/null; then
    echo "CATEGORY-MISMATCH: purged-inventory Q tap still dropped (held ${dp_purged_held_before:-?} -> ${dp_purged_held_after:-?}, dirt entities ${dp_purged_ent_before:-?} -> ${dp_purged_ent_after:-?}) — inventory does NOT purge key.drop; probe the gameplay category before building any leg"
else
    echo "DPCOUNT purged verdict: held unchanged x5 and dirt entities unchanged under inventorykey=key.keyboard.unknown (expect exactly that)"
fi

say "reset phase: reset inventory (inventorykey=e), RE-RIG x5 fresh, q tap"
reply=$(line reset-category inventory); echo "inventory reset after purge: $reply"
has "$reply" "inventorykey=key.keyboard.e" || fail "reset inventory did not restore key.inventory: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset inventory wrongly touched key.attack: $reply"
rig_dirt5 reset
q_phase reset dp-reset-after.png
echo "PROBE VERDICT bound held ${dp_bound_held_before:-?}->${dp_bound_held_after:-?} ent ${dp_bound_ent_before:-?}->${dp_bound_ent_after:-?} (expect x5->x4, +1); purged held ${dp_purged_held_before:-?}->${dp_purged_held_after:-?} ent ${dp_purged_ent_before:-?}->${dp_purged_ent_after:-?} (expect x5->x5, +0); reset held ${dp_reset_held_before:-?}->${dp_reset_held_after:-?} ent ${dp_reset_ent_before:-?}->${dp_reset_ent_after:-?} (expect x5->x4, +1)"
facts end
