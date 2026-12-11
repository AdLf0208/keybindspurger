#!/usr/bin/env bash
# Fail-capable client-oracle check for keybindspurger slice 0.1.0.
#
# SDK-native route: launcher-game.sh builds a game carrying the flat .hmod,
# `env` exports GAME/CTL/CONTROL_GAME/RES, and this script runs inside a
# build-slot lease. One offscreen world, then parsed readouts through horizon-ctl:
#   1. /keybindspurger status is a parsed state reply, not the absence of an error;
#   2. the registered K key opens a mod screen whose four widgets carry the jar's
#      four en_us button texts, read back by `ctl ui` (id, kind, label);
#   3. clicking "Purge all keybinds" changes the parsed readout to all=1;
#   4. a real `ctl break` (the cancellable interaction-key hook, which is the
#      route an agent-driven attack takes at this pin) succeeds before the purge
#      and leaves the block in place after it — a differential independent of
#      our own counter, paired with the parsed seen/blocked counts;
#   5. reset-category restores the attack, purge-category removes it again, and
#      non-vanilla leaves the nine vanilla mappings alone.
#
# CONTROL=1 runs the same world on the unmodded game and must FAIL.
# SELFTEST=1 asserts the impossible on the modded game and must FAIL.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger-e2e
CTL=${CTL:-}
GAME=${GAME:-}
CONTROL_GAME=${CONTROL_GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
SELFTEST=${SELFTEST:-0}
CONTROL=${CONTROL:-0}

[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL from launcher-game.sh env" >&2; exit 1; }
PLAY_GAME=$GAME
if [ "$CONTROL" = 1 ]; then
    [ -n "$CONTROL_GAME" ] && [ -x "$CONTROL_GAME" ] || {
        echo "missing CONTROL_GAME" >&2; exit 1;
    }
    PLAY_GAME=$CONTROL_GAME
fi
[ -x "$PLAY_GAME" ] || { echo "missing game $PLAY_GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources $RES" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"

SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
rm -f "$SOCK"
cd "$SCRATCH"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $* =="; }
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
chat() {
    ctl chat "/keybindspurger $*" >/dev/null
    ctl wait 3 >/dev/null
    ctl messages 12 | jq -r '.chat[]' | grep -m1 '^keybindspurger:' || true
}
line() { chat "$@" | sed 's/^keybindspurger: //'; }
screen_now() { ctl state | jq -r '.screen // ""'; }
blockat() { ctl block "$1" "$2" "$3" | jq -r '.block // ""'; }
setblock() {
    ctl command "setblock $1 $2 $3 minecraft:dirt" >/dev/null
    ctl wait 3 >/dev/null
    [ "$(blockat "$1" "$2" "$3")" = minecraft:dirt ] \
        || fail "setblock did not place the target dirt at $1 $2 $3"
}
count() { # the value of a key=value token in the parsed status
    echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2
}
at_least() { python3 -c 'import sys; sys.exit(0 if int(sys.argv[1]) >= int(sys.argv[2]) else 1)' "$1" "$2"; }

cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/e2e-0.1.0-game.log" 2>/dev/null || \
        cp "$SCRATCH/game/logs/latest.log" "$EV/e2e-control-0.1.0-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then
        rm -rf "$SCRATCH"
    fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch $([ "$CONTROL" = 1 ] && echo unmodded-control || echo modded) --game $PLAY_GAME"
"$CTL" --socket "$SOCK" launch \
    --game "$PLAY_GAME" --world KeybindsPurgerE2E --seed 20261125 --creative --offscreen --wait \
    --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null

status=$(line status)
echo "status: '$status'"

# A dirt block two tiles north of the player at eye height, with its line of
# sight cleared through the console so `ctl break` can always aim at it.
read -r px py pz <<< "$(ctl state | jq -r '.player.position | join(" ")')"
bx=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1])))' "$px")
by=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1]))+1)' "$py")
bz=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1]))-2)' "$pz")
ctl command "setblock $bx $by $((bz+1)) minecraft:air" >/dev/null
ctl command "setblock $bx $((by+1)) $bz minecraft:air" >/dev/null
ctl wait 3 >/dev/null
echo "target block: $bx $by $bz"

if [ "$CONTROL" = 1 ]; then
    say "CONTROL: the unmodded game must not answer /keybindspurger"
    [ -n "$status" ] && fail "the control game answered /keybindspurger: $status"
    ctl key k tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] && fail "the control game opened a mod screen with K"
    setblock "$bx" "$by" "$bz"
    control_break=$(ctl break "$bx" "$by" "$bz" --timeout 8 2>&1)
    echo "control break reply: $control_break"
    ctl wait 3 >/dev/null
    after=$(blockat "$bx" "$by" "$bz")
    echo "control block after break: $after"
    [ "$after" != minecraft:dirt ] || fail "the control game did not break the dirt: $after"
    echo "  without the package: no parsed readout, no mod screen, and the attack still breaks a block"
    fail "control run intentionally ends non-zero (the modded assertions do not hold)"
fi

has "$status" "all=0 purged=- nonvanilla=0 exempt=- category=movement seen=0 blocked=0 actions=0" \
    || fail "a fresh package did not report an empty purge: $status"

say "the registered K key opens a screen with the jar's four button texts"
ctl key k tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "K did not open the mod screen (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
for text in "Purge all keybinds in this category" "Purge all keybinds" \
            "Purge all non-vanilla keybinds" "Reset all keybinds in this category"; do
    n=$(echo "$ui" | jq -r --arg t "$text" '[.widgets[] | select(.label == $t)] | length')
    [ "$n" = 1 ] || fail "the parsed ui has no single '$text' button (count=$n)"
done
# Slice 0.1.3: the category-selection widget row carries the four category
# words verbatim, one button each.
for word in movement gameplay inventory misc; do
    n=$(echo "$ui" | jq -r --arg t "$word" '[.widgets[] | select(.label == $t)] | length')
    [ "$n" = 1 ] || fail "the parsed ui has no single '$word' category widget (count=$n)"
done
echo "parsed ui carries the four action buttons and the four category widgets"
button_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds") | .id' | head -1)
echo "purge-all button id: $button_id"
[ -n "$button_id" ] || fail "no purge-all button id in the parsed ui"
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen (screen=$(screen_now))"

say "differential: a real attack breaks a block before the purge, and is dropped after it"
setblock "$bx" "$by" "$bz"
break_reply=$(ctl break "$bx" "$by" "$bz" --timeout 8 2>&1)
echo "break reply: $break_reply"
broken=$(blockat "$bx" "$by" "$bz")
echo "block after the first break: $broken"
before=$(line status); echo "status before purge: $before"
[ "$broken" != minecraft:dirt ] || fail "the attack did not break the block before the purge: $broken"
at_least "$(count "$before" seen)" 1 || fail "the hook never saw the attack: $before"
[ "$(count "$before" last)" = key.attack ] || fail "the last observed mapping is not key.attack: $before"

say "reopen the screen and click the purge-all widget"
ctl key k tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "K did not reopen the mod screen (screen=$(screen_now))"
ctl click "$button_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the widget click: $status"
has "$status" "all=1" || fail "the widget button did not purge all mappings: $status"
has "$status" "actions=1" || fail "the button press was not counted: $status"

say "category widgets: a movement selection leaves purged=-, gameplay purges gameplay only"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
movement_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "movement") | .id' | head -1)
gameplay_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "gameplay") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "category widget ids: movement=$movement_id gameplay=$gameplay_id purge-category=$purge_cat_id"
[ -n "$movement_id" ] && [ -n "$gameplay_id" ] && [ -n "$purge_cat_id" ] \
    || fail "a category widget id was missing from the parsed ui"
ctl click "$movement_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the movement widget click: $status"
has "$status" "category=movement" || fail "the movement widget did not select movement: $status"
has "$status" "purged=-" || fail "a bare movement selection purged something: $status"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (a movement selection purged gameplay)"
    has "$status" "purged=gameplay" \
        || fail "SELFTEST: the movement selection correctly left purged=-"
    fail "SELFTEST: the movement selection wrongly purged gameplay"
fi
ctl click "$gameplay_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the gameplay widget click: $status"
has "$status" "category=gameplay" || fail "the gameplay widget did not select gameplay: $status"
has "$status" "purged=-" || fail "a bare gameplay selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the purge-category widget click: $status"
has "$status" "purged=gameplay" || fail "the purge-category widget did not purge gameplay: $status"
has "$status" "category=gameplay" || fail "the selected category changed under the purge: $status"
ctl screenshot "$EV/raw/categorywidget-after-gameplay-purge.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/categorywidget-after-gameplay-purge.png"
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen (screen=$(screen_now))"

setblock "$bx" "$by" "$bz"
ctl break "$bx" "$by" "$bz" --timeout 8 >/dev/null 2>&1 || true
after_block=$(blockat "$bx" "$by" "$bz")
echo "block after the purged break: $after_block"
after=$(line status); echo "status after purge: $after"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (a purged attack still breaks the block)"
    [ "$after_block" != minecraft:dirt ] \
        || fail "SELFTEST: the purged attack correctly left the dirt in place"
    at_least "$(count "$after" blocked)" 1 \
        || fail "SELFTEST: the parsed blocked counter stayed alive: $after"
    fail "SELFTEST: a purged attack broke the block and blocked stayed 0"
fi
[ "$after_block" = minecraft:dirt ] || fail "the purged attack still broke the block: $after_block"
at_least "$(count "$after" blocked)" 1 || fail "the cancelled attack was not counted: $after"

say "reset-category restores the attack; purge-category removes it again"
reply=$(line category gameplay); echo "category: $reply"
has "$reply" "category=gameplay" || fail "the category was not selected: $reply"
reply=$(line reset-category gameplay); echo "reset: $reply"
has "$reply" "exempt=gameplay" || fail "reset did not exempt gameplay: $reply"
setblock "$bx" "$by" "$bz"
ctl break "$bx" "$by" "$bz" --timeout 8 >/dev/null 2>&1 || true
reset_block=$(blockat "$bx" "$by" "$bz")
echo "block after the reset break: $reset_block"
[ "$reset_block" != minecraft:dirt ] || fail "reset-category did not restore the attack: $reset_block"
reply=$(line purge-category gameplay); echo "purge: $reply"
has "$reply" "purged=gameplay" || fail "the category purge was not recorded: $reply"
setblock "$bx" "$by" "$bz"
ctl break "$bx" "$by" "$bz" --timeout 8 >/dev/null 2>&1 || true
repurge_block=$(blockat "$bx" "$by" "$bz")
echo "block after the re-purged break: $repurge_block"
[ "$repurge_block" = minecraft:dirt ] || fail "re-purging the category did not drop the attack: $repurge_block"

say "non-vanilla: a vanilla attack stays reachable under a non-vanilla purge"
reply=$(line reset-category gameplay); echo "reset: $reply"
has "$reply" "exempt=gameplay" || fail "the second reset did not restore gameplay: $reply"
reply=$(line non-vanilla); echo "non-vanilla: $reply"
has "$reply" "nonvanilla=1" || fail "the non-vanilla purge was not recorded: $reply"
setblock "$bx" "$by" "$bz"
ctl break "$bx" "$by" "$bz" --timeout 8 >/dev/null 2>&1 || true
nonvanilla_block=$(blockat "$bx" "$by" "$bz")
echo "block after the non-vanilla break: $nonvanilla_block"
[ "$nonvanilla_block" != minecraft:dirt ] \
    || fail "the non-vanilla purge wrongly cancelled the vanilla key.attack: $nonvanilla_block"
probe=$(line status); echo "status at the end: $probe"
has "$probe" "last=key.attack" || fail "the parsed last mapping is wrong: $probe"

# ---- Slice 0.1.1: the purge rules persist across a relaunch ----
# The rule under test: `purge-all` is written to config/keybindspurger/state.toml
# and read back on the next launch, so a purged attack stays purged after a quit.
say "persistence: purge-all is written to the config, and a relaunch restores it"
CONF="$SCRATCH/game/config/keybindspurger/state.toml"
[ -f "$CONF" ] || fail "the package never registered config/keybindspurger/state.toml"
echo "config before the purge:"
sed 's/^/    /' "$CONF"
conf_before=$(cat "$CONF")
# The earlier legs already purged (and each purge is written as it happens),
# so the file must hold the state this session ends with, not a fresh one.
has "$conf_before" "all = true" || fail "the session's purge was not in the config: $conf_before"

# Put the state into a shape the relaunch can prove unambiguously: gameplay is
# exempt (a reset), and purge-all is on. The exempt category must survive the
# relaunch AND must outrank the purge, which is the rule the 0.1.0 slice proved
# in-session and this leg now proves across a restart.
reply=$(line reset-category gameplay); echo "reset before the persistence leg: $reply"
has "$reply" "exempt=gameplay" || fail "the pre-leg reset failed: $reply"
reply=$(line purge-all); echo "purge-all: $reply"
has "$reply" "all=1" || fail "purge-all was not applied: $reply"
# The purge is persisted as it happens; the file must say so before the quit.
conf_after=$(cat "$CONF")
echo "config after the purge:"
sed 's/^/    /' "$CONF"
has "$conf_after" "all = true" || fail "the purge was not written to the config: $conf_after"

say "quit, then relaunch on the same game folder (the config must survive)"
ctl quit >/dev/null 2>&1 || true
sleep 3
cp "$SCRATCH/game/logs/latest.log" "$EV/e2e-0.1.1-first-launch.log" 2>/dev/null || true
"$CTL" --socket "$SOCK" launch \
    --game "$PLAY_GAME" --world KeybindsPurgerE2E --seed 20261125 --creative --offscreen --wait \
    --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null || fail "the second launch failed"
ctl wait-ready 180 >/dev/null || fail "the relaunched world never became ready"
ctl look 0 0 >/dev/null

restored=$(line status); echo "status after the relaunch: '$restored'"
has "$restored" "all=1" || fail "purge-all did not survive the relaunch: $restored"
has "$restored" "seen=0" || fail "a restored state invented presses: $restored"
has "$restored" "blocked=0" || fail "a restored state invented blocked presses: $restored"

say "the restored rules still hold after the relaunch (exempt gameplay outranks purge-all)"
# `key.attack` is gameplay, and gameplay was exempted before the quit: the
# restored exempt set must keep the attack working even though `all=1`.
has "$restored" "exempt=gameplay" || fail "the exempt category did not survive the relaunch: $restored"
read -r px2 py2 pz2 <<< "$(ctl state | jq -r '.player.position | join(" ")')"
rx=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1])))' "$px2")
ry=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1]))+1)' "$py2")
rz=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1]))-2)' "$pz2")
ctl command "setblock $rx $((ry+1)) $rz minecraft:air" >/dev/null
ctl wait 3 >/dev/null
setblock "$rx" "$ry" "$rz"
ctl break "$rx" "$ry" "$rz" --timeout 8 >/dev/null 2>&1 || true
restored_block=$(blockat "$rx" "$ry" "$rz")
echo "block after the restored-purge break: $restored_block"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (the restored exempt set was lost)"
    [ "$restored_block" != minecraft:dirt ] \
        || fail "SELFTEST: the restored exempt set correctly left the attack working"
    fail "SELFTEST: the relaunched state lost its exempt category and the attack was dropped"
fi
[ "$restored_block" != minecraft:dirt ] \
    || fail "the restored exempt category did not outrank purge-all after the relaunch: $restored_block"

echo "PASS: the keybindspurger package opens a screen whose four widgets carry the jar's four button texts and whose category row carries the four category words, selects a category by clicking its widget (movement leaves purged=-, gameplay then purge-category reads purged=gameplay category=gameplay), applies the purge from a widget click, cancels a real attack that broke a block before the purge, restores it on reset-category, re-purges it on purge-category, and keeps the parsed seen/blocked/category/nonvanilla readout alive; the unmodded control and the SELFTEST inversion fail"
