#!/usr/bin/env bash
# Gate probe for the reboundusepress slice (key.use rebound to key.keyboard.z via
# ctl options-set, throw through the translate route) — evidence only, not shipped.
# Expected values stated PRE-PLAY in reboundusepress-slice/gate-reboundusepress.log:
#   options-set key_key.use key.keyboard.z -> reply ok value z, options-get z,
#     options.txt line key_key.use:key.keyboard.z, usekey= absent, attackkey untouched;
#   survival bound ctl key z tap (rig x5) -> held x5->x4 exact, swings +1, entities 0->0;
#   widget-purged (attackkey=unknown, options-get unknown) same tap -> held x5 exact,
#     swings +0, seen/blocked unchanged (translate stops upstream of click+guard);
#   reset -> options-get key.mouse.right, ctl use-item throws x5->x4 (§39 route).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints RBUCOUNT lines + PROBE VERDICT; counters name carriers only.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/reboundusepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-rbuprobe.XXXXXX")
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
gamemode_now() { ctl state | jq -r '.gamemode // ""'; }
count() { echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2; }
held_str() { ctl state | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'; }
held_inv_str() { ctl inventory | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'; }
swings_now() { ctl state | jq -r '.swings // ""'; }
snowball_ent_count() { ctl entities 32 minecraft:snowball | jq '[.entities[]?] | length'; }
seen_last_blocked() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count "$st" seen) $(count "$st" last) $(count "$st" blocked)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 blocked_b $5 seen_a $6 last_a $7 blocked_a
    if [ "$2" != "$5" ] && [ "$6" = "key.use" ]; then
        echo "dispatch $1 (key.use): seen $2->$5 last $3->$6 blocked $4->$7 verdict=interaction-dispatched (key_mapping_pre not-dispatched-agent-route by code citation)"
    else
        echo "dispatch $1 (key.use): seen $2->$5 last $3->$6 blocked $4->$7 verdict=not-dispatched-agent-route"
    fi
}
opt_get() { ctl options-get key_key.use | jq -r '.options["key_key.use"].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.use:' "$f" || echo "ABSENT($f)"
}
assert_no_use_token() { case "$1" in *usekey=*) echo "NOTE($2): a use token appeared: $1";; *) echo "no use status token is exposed ($2); attackkey carries the gameplay readback";; esac; }
rig_snowball5() { # $1 label
    local lbl=$1 reply h h2
    reply=$(ctl command "clear @s minecraft:snowball"); ctl wait 5 >/dev/null
    echo "RIG $lbl clear @s minecraft:snowball reply: $reply"
    ctl give minecraft:snowball 5 >/dev/null; ctl wait 5 >/dev/null
    ctl select minecraft:snowball >/dev/null; ctl wait 3 >/dev/null
    h=$(held_str); h2=$(held_inv_str)
    echo "RIG $lbl after give x5 + select snowball: held_state=$h held_inventory=$h2 selected=$(ctl state | jq -c '{selected}') gamemode=$(gamemode_now)"
    [ "$h" = "minecraft:snowballx5" ] || fail "rig $lbl did not leave held minecraft:snowballx5 (held=$h)"
    [ "$h2" = "minecraft:snowballx5" ] || fail "rig $lbl held mismatch state vs inventory (inventory=$h2)"
}
switch_gamemode() { # $1 target
    local rep gm; rep=$(ctl command "gamemode $1"); ctl wait 10 >/dev/null
    gm=$(gamemode_now)
    echo "gamemode switch to $1: reply=$rep parsed_gamemode=$gm screen=$(screen_now)"
    [ "$gm" = "$1" ] || fail "gamemode switch to $1 did not take (gamemode=$gm)"
    [ "$(screen_now)" = playing ] || fail "gamemode switch to $1 left screen != playing (screen=$(screen_now))"
}
widget_purge_rb() { # gameplay; status in $status
    line open >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] || fail "open did not reopen mod screen for probe purge (screen=$(screen_now))"
    local ui leg_cat_id leg_purge_id
    ui=$(ctl ui)
    leg_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "gameplay") | .id' | head -1)
    leg_purge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
    [ -n "$leg_cat_id" ] && [ -n "$leg_purge_id" ] || fail "a gameplay probe widget id was missing"
    ctl click "$leg_cat_id" >/dev/null; ctl wait 3 >/dev/null
    ctl click "$leg_purge_id" >/dev/null; ctl wait 3 >/dev/null
    status=$(line status); echo "status after the probe widget purge: $status"
    ctl wait 3 >/dev/null; ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = playing ] || fail "Escape did not close mod screen after probe purge (screen=$(screen_now))"
}
tap_phase() { # $1 key-label (bound|bound-dotted|purged) $2 ctl-key-arg $3 route (key|use-item) $4 shot
    local key=$1 karg=$2 route=$3 shot=$4 hb ha sb sa eb ea snap
    hb=$(held_str); sb=$(swings_now); eb=$(snowball_ent_count)
    echo "RBUCOUNT $key $route before: held=$hb swings=$sb snowball_entities=$eb held_inv=$(held_inv_str) screen=$(screen_now) gamemode=$(gamemode_now) options-get-key.use=$(opt_get) options-line=$(opt_line)"
    snap=$(seen_last_blocked "rebound-use $key before"); read -r seen_b last_b blocked_b <<< "$snap"
    if [ "$route" = use-item ]; then ctl use-item >/dev/null; else ctl key "$karg" tap >/dev/null; fi
    ctl wait 10 >/dev/null
    ctl screenshot "$EV/raw/$shot" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/$shot"
    ha=$(held_str); sa=$(swings_now); ea=$(snowball_ent_count)
    echo "RBUCOUNT $key $route after: held $hb -> $ha swings $sb -> $sa snowball_entities $eb -> $ea held_inv=$(held_inv_str) screen=$(screen_now) options-get-key.use=$(opt_get) options-line=$(opt_line)"
    snap=$(seen_last_blocked "rebound-use $key after"); read -r seen_a last_a blocked_a <<< "$snap"
    dispatch_verdict "rebound-use-$key-$route" "$seen_b" "$last_b" "$blocked_b" "$seen_a" "$last_a" "$blocked_a"
    eval "rbu_${key//-/_}_held_before='$hb'"; eval "rbu_${key//-/_}_held_after='$ha'"
    eval "rbu_${key//-/_}_heldinv_after='$(held_inv_str)'"
    eval "rbu_${key//-/_}_swings_before='$sb'"; eval "rbu_${key//-/_}_swings_after='$sa'"
    eval "rbu_${key//-/_}_ent_before='$eb'"; eval "rbu_${key//-/_}_ent_after='$ea'"
    eval "rbu_${key//-/_}_seen_before='$seen_b'"; eval "rbu_${key//-/_}_seen_after='$seen_a'"
    eval "rbu_${key//-/_}_blocked_before='$blocked_b'"; eval "rbu_${key//-/_}_blocked_after='$blocked_a'"
    eval "rbu_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/reboundusepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch reboundusepress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) gamemode=$(gamemode_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"; assert_no_use_token "$st0" fresh
echo "fresh options-get key_key.use: $(opt_get) line: $(opt_line)"

say "rebind gate: reset gameplay (pin defaults), then options-set key_key.use key.keyboard.z"
reply=$(line reset-category gameplay); echo "gameplay reset: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset gameplay did not restore key.attack: $reply"
assert_no_use_token "$reply" bound-reset
ctl wait 10 >/dev/null
echo "options-get before rebind: $(opt_get) line: $(opt_line)"
set_reply=$(ctl options-set key_key.use key.keyboard.z)
echo "options-set reply: $set_reply"
set_ok=$(echo "$set_reply" | jq -r '.ok // false')
set_val=$(echo "$set_reply" | jq -r '.option.value // ""')
get_val=$(opt_get)
echo "options-get after rebind: $get_val"
optline=$(opt_line)
status=$(line status); echo "status after options-set: $status"
has "$status" "attackkey=key.mouse.left" || fail "options-set wrongly touched key.attack: $status"
assert_no_use_token "$status" rebound
echo "RBUCOUNT rebind set_ok=$set_ok set_val=$set_val get_val=$get_val optline=$optline"

say "survival for the held-count phases"
switch_gamemode survival

say "bound phases: rig x5, ctl key z tap, then dotted key.keyboard.z tap"
rig_snowball5 bound
tap_phase bound z key rbu-bound-after.png
rig_snowball5 bound-dotted
tap_phase bound-dotted key.keyboard.z key rbu-bound-dotted-after.png

say "purged phases: widget purge gameplay, rig x5, ctl key z tap"
widget_purge_rb
has "$status" "attackkey=key.keyboard.unknown" || fail "probe purge did not unbind key.attack: $status"
assert_no_use_token "$status" purged
echo "purged options-get key_key.use: $(opt_get) line: $(opt_line)"
rig_snowball5 purged
tap_phase purged z key rbu-purged-after.png

say "reset phase: reset gameplay, rig x5, ctl use-item (§39 route)"
reply=$(line reset-category gameplay); echo "gameplay reset after purge: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset gameplay did not restore key.attack after purge: $reply"
echo "reset options-get key_key.use: $(opt_get) line: $(opt_line)"
rig_snowball5 reset
tap_phase reset unused use-item rbu-reset-after.png

say "restore creative"
switch_gamemode creative
echo "PROBE VERDICT (values from RBUCOUNT lines; gate verdict rule in gate-reboundusepress.log decides):"
echo "bound held ${rbu_bound_held_before:-?}->${rbu_bound_held_after:-?} swings ${rbu_bound_swings_before:-?}->${rbu_bound_swings_after:-?} seen ${rbu_bound_seen_before:-?}->${rbu_bound_seen_after:-?} blocked ${rbu_bound_blocked_before:-?}->${rbu_bound_blocked_after:-?} last=${rbu_bound_last_after:-?} ent ${rbu_bound_ent_before:-?}->${rbu_bound_ent_after:-?}"
echo "bound-dotted held ${rbu_bound_dotted_held_before:-?}->${rbu_bound_dotted_held_after:-?} swings ${rbu_bound_dotted_swings_before:-?}->${rbu_bound_dotted_swings_after:-?} seen ${rbu_bound_dotted_seen_before:-?}->${rbu_bound_dotted_seen_after:-?} blocked ${rbu_bound_dotted_blocked_before:-?}->${rbu_bound_dotted_blocked_after:-?} last=${rbu_bound_dotted_last_after:-?}"
echo "purged held ${rbu_purged_held_before:-?}->${rbu_purged_held_after:-?} swings ${rbu_purged_swings_before:-?}->${rbu_purged_swings_after:-?} seen ${rbu_purged_seen_before:-?}->${rbu_purged_seen_after:-?} blocked ${rbu_purged_blocked_before:-?}->${rbu_purged_blocked_after:-?} last=${rbu_purged_last_after:-?} ent ${rbu_purged_ent_before:-?}->${rbu_purged_ent_after:-?}"
echo "reset held ${rbu_reset_held_before:-?}->${rbu_reset_held_after:-?} swings ${rbu_reset_swings_before:-?}->${rbu_reset_swings_after:-?} seen ${rbu_reset_seen_before:-?}->${rbu_reset_seen_after:-?} blocked ${rbu_reset_blocked_before:-?}->${rbu_reset_blocked_after:-?} last=${rbu_reset_last_after:-?} options-get=$(opt_get) line=$(opt_line)"
echo "end state: screen=$(screen_now) gamemode=$(gamemode_now) held=$(held_str) swings=$(swings_now)"
