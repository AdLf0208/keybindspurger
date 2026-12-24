#!/usr/bin/env bash
# Gate probe for the usepress slice (key.use via ctl use-item, snowball surface)
# — evidence only, not shipped.
# Expected values stated PRE-PLAY in usepress-slice/gate-usepress.log:
#   Binding never consulted by the agent routes (code citations there);
#   creative bound throw: swings +1, held x5 unchanged (creative infinite).
#   Survival rig (held count is the world surface):
#     bound use-item / mouse-right -> held x5->x4 exact, swings +1
#     widget-purged gameplay (attackkey=unknown) -> held x5 exact unchanged
#       iff the interaction guard carries it on this world; x5->x4 if not
#     reset -> x5->x4 again.
#   Snowball projectile entities expected ABSENT from ctl entities in every
#   phase (entities_value enumerates mobs/dropped/orbs only) — dumps printed.
#   Dispatch snapshots (seen/last/blocked) per phase distinguish the
#   interaction hook (expected to fire) from key_mapping_pre (expected not
#   dispatched on the agent route) — §17 method, counters never carry death.
# A measured pattern other than the expectations above is a result, not a
# probe failure (the gate verdict rule decides blocked vs leg).
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/usepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-upprobe.XXXXXX")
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
seen_last_blocked() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count "$st" seen) $(count "$st" last) $(count "$st" blocked)"
}
dispatch_verdict() { # $1 label $2 mapping $3 seen_b $4 last_b $5 blocked_b $6 seen_a $7 last_a $8 blocked_a
    if [ "$3" != "$6" ] && [ "$7" = "$2" ]; then
        echo "dispatch $1 ($2): seen $3->$6 last $4->$7 blocked $5->$8 verdict=interaction-dispatched (key_mapping_pre not-dispatched-agent-route by code citation)"
    else
        echo "dispatch $1 ($2): seen $3->$6 last $4->$7 blocked $5->$8 verdict=not-dispatched-agent-route"
    fi
}
held_str() { ctl state | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'; }
held_inv_str() { ctl inventory | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'; }
swings_now() { ctl state | jq -r '.swings // ""'; }
gamemode_now() { ctl state | jq -r '.gamemode // ""'; }
snowball_ent_count() { ctl entities 32 minecraft:snowball | jq '[.entities[]?] | length'; }
snowball_item_qty() { ctl entities 32 minecraft:item | jq '[.entities[]? | select(.item.item == "minecraft:snowball") | (.item.count // 1)] | add // 0'; }
entities_tracked() { ctl entities 32 | jq -c '.tracked // {}'; }
facts() { # $1 label
    echo "FACTS $1 state=$(ctl state | jq -c '{screen, gamemode, selected, held, swings}')"
    echo "FACTS $1 inventory=$(ctl inventory | jq -c '{counts, held, hot: [.hotbar[]? | select(.item) | {slot,item,count}]}')"
    echo "FACTS $1 snowball_entities=$(snowball_ent_count) snowball_item_qty=$(snowball_item_qty) tracked=$(entities_tracked)"
    echo "FACTS $1 entities_snowball_filtered=$(ctl entities 32 minecraft:snowball | head -c 600)"
}
rig_snowball5() { # $1 label: clear snowball (measured), give 5, select snowball, assert x5
    local lbl=$1 reply
    reply=$(ctl command "clear @s minecraft:snowball"); ctl wait 5 >/dev/null
    echo "RIG $lbl clear @s minecraft:snowball reply: $reply"
    ctl give minecraft:snowball 5 >/dev/null; ctl wait 5 >/dev/null
    ctl select minecraft:snowball >/dev/null; ctl wait 3 >/dev/null
    local h h2
    h=$(held_str); h2=$(held_inv_str)
    echo "RIG $lbl after give x5 + select snowball: held_state=$h held_inventory=$h2 selected=$(ctl state | jq -c '{selected}') gamemode=$(gamemode_now)"
    [ "$h" = "minecraft:snowballx5" ] || fail "rig $lbl did not leave held minecraft:snowballx5 (held=$h)"
    [ "$h2" = "minecraft:snowballx5" ] || fail "rig $lbl held mismatch state vs inventory (inventory=$h2)"
}
widget_purge_up() { # $1 category word; leaves screen=playing, status in $status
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
assert_no_use_token() { # $1 status $2 phase
    case "$1" in *usekey=*) echo "NOTE($2): a use status token appeared: $1";; *) echo "no use status token is exposed ($2); attackkey carries the gameplay purge readback";; esac
}
switch_gamemode() { # $1 target gamemode word as parsed in ctl state
    local rep; rep=$(ctl command "gamemode $1"); ctl wait 10 >/dev/null
    local gm; gm=$(gamemode_now)
    echo "gamemode switch to $1: reply=$rep parsed_gamemode=$gm screen=$(screen_now)"
    [ "$gm" = "$1" ] || fail "gamemode switch to $1 did not take (gamemode=$gm)"
}
use_phase() { # $1 key (bc|bs|bsm|ps|psm|rs) $2 route (use-item|mouse) $3 screenshot name; held x5 rigged by caller
    local key=$1 route=$2 shot=$3
    local hb ha sb sa eb ea
    hb=$(held_str); sb=$(swings_now); eb=$(snowball_ent_count)
    echo "UPCOUNT $key $route before: held=$hb swings=$sb snowball_entities=$eb held_inv=$(held_inv_str) screen=$(screen_now) gamemode=$(gamemode_now)"
    facts "$key before"
    snap=$(seen_last_blocked "use $key before"); read -r seen_b last_b blocked_b <<< "$snap"
    if [ "$route" = use-item ]; then ctl use-item >/dev/null; else ctl mouse right click >/dev/null; fi
    ctl wait 10 >/dev/null
    ha=$(held_str); sa=$(swings_now); ea=$(snowball_ent_count)
    echo "UPCOUNT $key $route after: held $hb -> $ha swings $sb -> $sa snowball_entities $eb -> $ea held_inv=$(held_inv_str) screen=$(screen_now)"
    facts "$key after"
    ctl screenshot "$EV/raw/$shot" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/$shot"
    snap=$(seen_last_blocked "use $key after"); read -r seen_a last_a blocked_a <<< "$snap"
    dispatch_verdict "use-$key-$route" key.use "$seen_b" "$last_b" "$blocked_b" "$seen_a" "$last_a" "$blocked_a"
    eval "up_${key}_held_before='$hb'"; eval "up_${key}_held_after='$ha'"
    eval "up_${key}_swings_before='$sb'"; eval "up_${key}_swings_after='$sa'"
    eval "up_${key}_ent_before='$eb'"; eval "up_${key}_ent_after='$ea'"
    eval "up_${key}_seen_before='$seen_b'"; eval "up_${key}_seen_after='$seen_a'"
    eval "up_${key}_blocked_before='$blocked_b'"; eval "up_${key}_blocked_after='$blocked_a'"
    eval "up_${key}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/usepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch usepress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "player subkeys: $(ctl state | jq -c '.player | keys')"
echo "player object (fresh): $(ctl state | jq -c '.player')"
echo "top-level swings/held/selected (fresh): swings=$(swings_now) held=$(held_str) selected=$(ctl state | jq -r '.selected // "")')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"
echo "entities raw unfiltered head: $(ctl entities 32 | head -c 800)"
echo "entities snowball-filtered head: $(ctl entities 32 minecraft:snowball | head -c 600)"
st0=$(line status); echo "fresh status: $st0"; assert_no_use_token "$st0" fresh
facts fresh

say "clear rig self-test: give snowball 1, clear @s minecraft:snowball, counts must drop it"
ctl give minecraft:snowball 1 >/dev/null; ctl wait 5 >/dev/null
echo "CLEARTEST after give snowball1: held=$(held_str) inventory=$(ctl inventory | jq -c '{counts, hot: [.hotbar[]? | select(.item) | {slot,item,count}]}')"
reply=$(ctl command "clear @s minecraft:snowball"); ctl wait 5 >/dev/null
echo "CLEARTEST clear @s reply: $reply"
echo "CLEARTEST after clear: held=$(held_str) inventory=$(ctl inventory | jq -c '{counts, hot: [.hotbar[]? | select(.item) | {slot,item,count}]}')"

say "creative bound sanity: reset gameplay, rig x5, use-item (expect swings +1, held x5 unchanged)"
reply=$(line reset-category gameplay); echo "gameplay reset: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset gameplay did not restore key.attack: $reply"
assert_no_use_token "$reply" bound-reset
rig_snowball5 bc
use_phase bc use-item up-bc-after.png
echo "PROBE NOTE bc (creative bound): held ${up_bc_held_before:-?}->${up_bc_held_after:-?} swings ${up_bc_swings_before:-?}->${up_bc_swings_after:-?} (expect x5->x5, +1)"

say "switch to survival for the held-count phases"
switch_gamemode survival

say "survival bound phases: reset gameplay, rig x5, use-item then mouse-right (expect each x5->x4)"
reply=$(line reset-category gameplay); echo "gameplay reset (survival): $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset gameplay did not restore key.attack in survival: $reply"
rig_snowball5 bs
use_phase bs use-item up-bs-after.png
rig_snowball5 bsm
use_phase bsm mouse up-bsm-after.png

say "survival purged phases: widget purge gameplay, rig x5, use-item then mouse-right"
widget_purge_up gameplay
has "$status" "attackkey=key.keyboard.unknown" || fail "probe purge did not unbind key.attack: $status"
assert_no_use_token "$status" purged
rig_snowball5 ps
use_phase ps use-item up-ps-after.png
rig_snowball5 psm
use_phase psm mouse up-psm-after.png

say "survival reset phase: reset gameplay, rig x5, use-item (expect x5->x4)"
reply=$(line reset-category gameplay); echo "gameplay reset after purge: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset gameplay did not restore key.attack after purge: $reply"
rig_snowball5 rs
use_phase rs use-item up-rs-after.png

say "restore creative"
switch_gamemode creative
facts end
echo "PROBE VERDICT (values from UPCOUNT lines; gate verdict rule in gate-usepress.log decides):"
echo "creative-bound held ${up_bc_held_before:-?}->${up_bc_held_after:-?} swings ${up_bc_swings_before:-?}->${up_bc_swings_after:-?} seen ${up_bc_seen_before:-?}->${up_bc_seen_after:-?} blocked ${up_bc_blocked_before:-?}->${up_bc_blocked_after:-?} last=${up_bc_last_after:-?} snowball_ent ${up_bc_ent_before:-?}->${up_bc_ent_after:-?}"
echo "survival-bound-useitem held ${up_bs_held_before:-?}->${up_bs_held_after:-?} swings ${up_bs_swings_before:-?}->${up_bs_swings_after:-?} seen ${up_bs_seen_before:-?}->${up_bs_seen_after:-?} blocked ${up_bs_blocked_before:-?}->${up_bs_blocked_after:-?} last=${up_bs_last_after:-?} snowball_ent ${up_bs_ent_before:-?}->${up_bs_ent_after:-?}"
echo "survival-bound-mouse held ${up_bsm_held_before:-?}->${up_bsm_held_after:-?} swings ${up_bsm_swings_before:-?}->${up_bsm_swings_after:-?} seen ${up_bsm_seen_before:-?}->${up_bsm_seen_after:-?}"
echo "survival-purged-useitem held ${up_ps_held_before:-?}->${up_ps_held_after:-?} swings ${up_ps_swings_before:-?}->${up_ps_swings_after:-?} seen ${up_ps_seen_before:-?}->${up_ps_seen_after:-?} blocked ${up_ps_blocked_before:-?}->${up_ps_blocked_after:-?} last=${up_ps_last_after:-?} snowball_ent ${up_ps_ent_before:-?}->${up_ps_ent_after:-?}"
echo "survival-purged-mouse held ${up_psm_held_before:-?}->${up_psm_held_after:-?} swings ${up_psm_swings_before:-?}->${up_psm_swings_after:-?} seen ${up_psm_seen_before:-?}->${up_psm_seen_after:-?} blocked ${up_psm_blocked_before:-?}->${up_psm_blocked_after:-?} last=${up_psm_last_after:-?}"
echo "survival-reset-useitem held ${up_rs_held_before:-?}->${up_rs_held_after:-?} swings ${up_rs_swings_before:-?}->${up_rs_swings_after:-?} seen ${up_rs_seen_before:-?}->${up_rs_seen_after:-?} blocked ${up_rs_blocked_before:-?}->${up_rs_blocked_after:-?} last=${up_rs_last_after:-?} snowball_ent ${up_rs_ent_before:-?}->${up_rs_ent_after:-?}"
echo "end state: screen=$(screen_now) gamemode=$(gamemode_now) held=$(held_str) swings=$(swings_now)"
