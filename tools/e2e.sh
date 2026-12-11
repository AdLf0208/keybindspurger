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
# Slice 0.1.5 adds the real-unbind readback: the parsed status carries
# `attackkey=<current key of key.attack>` from the `all_keybinds()`
# enumeration, so purge-all must show `key.keyboard.unknown` (the engine's
# unbound name), a reset must show the default `key.mouse.left` again, and
# the unbound state must survive a quit+relaunch on the same game folder
# (the engine saved the settings; our state.toml counters stay 0).
# Slice 0.1.6 adds category completeness: the status also carries
# `chatkey=<current key of key.chat>`, the widget row carries all eight
# category words, and a multiplayer purge must show
# `chatkey=key.keyboard.unknown` with `attackkey` untouched, a multiplayer
# reset restoring `key.keyboard.t`.
# Slice 0.1.7 proves the remaining categories in game: the status also
# carries `debugkey` (key.debug.overlay, default key.keyboard.f3),
# `creativekey` (key.saveToolbarActivator, default key.keyboard.c) and
# `spectatorkey` (key.spectatorHotbar, default key.mouse.middle); each
# category's widget purge must show its own token unbound with
# `attackkey`/`chatkey` untouched, its reset restores the default, and
# the debug purge persists across a quit+relaunch (schema-2 config).
# Slice 0.1.8 proves the last three categories in game: the status also
# carries `jumpkey` (key.jump, default key.keyboard.space, movement),
# `inventorykey` (key.inventory, default key.keyboard.e) and
# `screenshotkey` (key.screenshot, default key.keyboard.f2, misc;
# key.fullbright is no representative — its pin default is already
# key.keyboard.unknown); each widget purge must show its own token
# unbound with `attackkey`/`chatkey`/`debugkey` untouched, its reset
# restores the default, and the misc purge persists across a
# quit+relaunch (schema-2 config).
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
has "$status" "attackkey=key.mouse.left" \
    || fail "a fresh package did not report the default key.attack binding: $status"
has "$status" "chatkey=key.keyboard.t" \
    || fail "a fresh package did not report the default key.chat binding: $status"
has "$status" "debugkey=key.keyboard.f3" \
    || fail "a fresh package did not report the default key.debug.overlay binding: $status"
has "$status" "creativekey=key.keyboard.c" \
    || fail "a fresh package did not report the default key.saveToolbarActivator binding: $status"
has "$status" "spectatorkey=key.mouse.middle" \
    || fail "a fresh package did not report the default key.spectatorHotbar binding: $status"
has "$status" "jumpkey=key.keyboard.space" \
    || fail "a fresh package did not report the default key.jump binding: $status"
has "$status" "inventorykey=key.keyboard.e" \
    || fail "a fresh package did not report the default key.inventory binding: $status"
has "$status" "screenshotkey=key.keyboard.f2" \
    || fail "a fresh package did not report the default key.screenshot binding: $status"
echo "fresh parsed readback: key.attack bound to its default key.mouse.left, key.chat to key.keyboard.t, key.debug.overlay to key.keyboard.f3, key.saveToolbarActivator to key.keyboard.c, key.spectatorHotbar to key.mouse.middle, key.jump to key.keyboard.space, key.inventory to key.keyboard.e, key.screenshot to key.keyboard.f2"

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
# Slice 0.1.3: the category-selection widget row carries the category
# words verbatim, one button each. Slice 0.1.6 completes the row to the
# pin's eight Controls categories.
for word in movement gameplay inventory misc multiplayer creative spectator debug; do
    n=$(echo "$ui" | jq -r --arg t "$word" '[.widgets[] | select(.label == $t)] | length')
    [ "$n" = 1 ] || fail "the parsed ui has no single '$word' category widget (count=$n)"
done
echo "parsed ui carries the four action buttons and the eight category widgets"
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
say "real unbind: the widget purge-all rebound key.attack to the unbound name"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.attack stayed bound after purge-all)"
    has "$status" "attackkey=key.mouse.left" \
        || fail "SELFTEST: purge-all correctly unbound key.attack (attackkey=key.keyboard.unknown)"
    fail "SELFTEST: key.attack wrongly stayed bound after purge-all"
fi
has "$status" "attackkey=key.keyboard.unknown" \
    || fail "purge-all did not really unbind key.attack: $status"
echo "parsed readback after purge-all: attackkey=key.keyboard.unknown (unbound)"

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
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category did not restore the default key.attack binding: $reply"
echo "parsed readback after reset: attackkey=key.mouse.left (default restored)"
setblock "$bx" "$by" "$bz"
ctl break "$bx" "$by" "$bz" --timeout 8 >/dev/null 2>&1 || true
reset_block=$(blockat "$bx" "$by" "$bz")
echo "block after the reset break: $reset_block"
[ "$reset_block" != minecraft:dirt ] || fail "reset-category did not restore the attack: $reset_block"
reply=$(line purge-category gameplay); echo "purge: $reply"
has "$reply" "purged=gameplay" || fail "the category purge was not recorded: $reply"
has "$reply" "attackkey=key.keyboard.unknown" \
    || fail "the category purge did not really unbind key.attack: $reply"
echo "parsed readback after the category purge: attackkey=key.keyboard.unknown"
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
has "$reply" "attackkey=key.mouse.left" \
    || fail "the non-vanilla purge wrongly unbound the vanilla key.attack: $reply"
echo "parsed readback under non-vanilla: attackkey=key.mouse.left (vanilla untouched)"
setblock "$bx" "$by" "$bz"
ctl break "$bx" "$by" "$bz" --timeout 8 >/dev/null 2>&1 || true
nonvanilla_block=$(blockat "$bx" "$by" "$bz")
echo "block after the non-vanilla break: $nonvanilla_block"
[ "$nonvanilla_block" != minecraft:dirt ] \
    || fail "the non-vanilla purge wrongly cancelled the vanilla key.attack: $nonvanilla_block"
probe=$(line status); echo "status at the end: $probe"
has "$probe" "last=key.attack" || fail "the parsed last mapping is wrong: $probe"

# ---- Slice 0.1.6: category completeness — multiplayer gets its own purge ----
# The widget row now carries multiplayer/creative/spectator/debug instead of
# folding them into misc. Selecting multiplayer by click and purging the
# category must really unbind key.chat (parsed chatkey) while key.attack
# stays on its default; a multiplayer reset restores key.keyboard.t.
say "category completeness: the multiplayer widget purges chat only, reset restores key.keyboard.t"
# The widget purge-all leg above left purge-all on (only gameplay exempt),
# so key.chat is unbound here. Reset multiplayer first: its defaults must
# come back while key.attack stays on its own default.
reply=$(line reset-category multiplayer); echo "multiplayer reset before the widget purge: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category multiplayer did not restore key.chat before the widget purge: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category multiplayer wrongly touched key.attack before the widget purge: $reply"
echo "parsed readbacks before the multiplayer widget purge: chatkey=key.keyboard.t attackkey=key.mouse.left"
# The purge-all leg above also unbound this port's own open_screen mapping
# (the documented 0.1.5 divergence: the jar registers no key of its own), so
# K cannot reopen the screen here; the command path still can.
line open >/dev/null
ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "the open command did not reopen the mod screen for the multiplayer leg (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
multiplayer_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "multiplayer") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "multiplayer widget id: $multiplayer_id purge-category id: $purge_cat_id"
[ -n "$multiplayer_id" ] && [ -n "$purge_cat_id" ] \
    || fail "a multiplayer-leg widget id was missing from the parsed ui"
ctl click "$multiplayer_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the multiplayer widget click: $status"
has "$status" "category=multiplayer" || fail "the multiplayer widget did not select multiplayer: $status"
has "$status" "purged=-" || fail "a bare multiplayer selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the multiplayer purge-category click: $status"
has "$status" "purged=multiplayer" || fail "the multiplayer purge was not recorded: $status"
has "$status" "category=multiplayer" || fail "the selected category changed under the multiplayer purge: $status"
has "$status" "chatkey=key.keyboard.unknown" \
    || fail "the multiplayer purge did not really unbind key.chat: $status"
has "$status" "attackkey=key.mouse.left" \
    || fail "the multiplayer purge wrongly unbound key.attack: $status"
echo "parsed readbacks after the multiplayer purge: chatkey=key.keyboard.unknown attackkey=key.mouse.left (attack untouched)"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.chat stayed bound after the multiplayer purge)"
    has "$status" "chatkey=key.keyboard.t" \
        || fail "SELFTEST: the multiplayer purge correctly unbound key.chat (chatkey=key.keyboard.unknown)"
    fail "SELFTEST: key.chat wrongly stayed bound after the multiplayer purge"
fi
ctl screenshot "$EV/raw/categorywidget-after-multiplayer-purge.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/categorywidget-after-multiplayer-purge.png"
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen after the multiplayer leg (screen=$(screen_now))"
reply=$(line reset-category multiplayer); echo "multiplayer reset: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category multiplayer did not restore the default key.chat binding: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category multiplayer wrongly touched key.attack: $reply"
echo "parsed readbacks after the multiplayer reset: chatkey=key.keyboard.t attackkey=key.mouse.left (default restored)"

# ---- Slice 0.1.7: creative/spectator/debug get their in-game purge legs ----
# Unit-proven since 0.1.6, multiplayer-only in game so far. Each leg resets
# its category first (the widget purge-all above unbound every category),
# selects the category by widget click, purges it by widget click, and
# asserts its own parsed token unbound with attackkey/chatkey untouched;
# a reset then restores the pin default.
say "catpurges: the debug widget purges key.debug.overlay only, reset restores key.keyboard.f3"
reply=$(line reset-category debug); echo "debug reset before the widget purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category debug did not restore key.debug.overlay before the widget purge: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category debug wrongly touched key.attack before the widget purge: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category debug wrongly touched key.chat before the widget purge: $reply"
echo "parsed readbacks before the debug widget purge: debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t"
line open >/dev/null
ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "the open command did not reopen the mod screen for the debug leg (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
debug_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "debug") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "debug widget id: $debug_id purge-category id: $purge_cat_id"
[ -n "$debug_id" ] && [ -n "$purge_cat_id" ] \
    || fail "a debug-leg widget id was missing from the parsed ui"
ctl click "$debug_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the debug widget click: $status"
has "$status" "category=debug" || fail "the debug widget did not select debug: $status"
has "$status" "purged=-" || fail "a bare debug selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the debug purge-category click: $status"
has "$status" "purged=debug" || fail "the debug purge was not recorded: $status"
has "$status" "category=debug" || fail "the selected category changed under the debug purge: $status"
has "$status" "debugkey=key.keyboard.unknown" \
    || fail "the debug purge did not really unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" \
    || fail "the debug purge wrongly unbound key.attack: $status"
has "$status" "chatkey=key.keyboard.t" \
    || fail "the debug purge wrongly unbound key.chat: $status"
echo "parsed readbacks after the debug purge: debugkey=key.keyboard.unknown attackkey=key.mouse.left chatkey=key.keyboard.t (attack/chat untouched)"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.debug.overlay stayed bound after the debug purge)"
    has "$status" "debugkey=key.keyboard.f3" \
        || fail "SELFTEST: the debug purge correctly unbound key.debug.overlay (debugkey=key.keyboard.unknown)"
    fail "SELFTEST: key.debug.overlay wrongly stayed bound after the debug purge"
fi
ctl screenshot "$EV/raw/categorywidget-after-debug-purge.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/categorywidget-after-debug-purge.png"
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen after the debug leg (screen=$(screen_now))"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category debug did not restore the default key.debug.overlay binding: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category debug wrongly touched key.attack: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category debug wrongly touched key.chat: $reply"
echo "parsed readbacks after the debug reset: debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t (default restored)"

say "catpurges: the creative widget purges key.saveToolbarActivator only, reset restores key.keyboard.c"
reply=$(line reset-category creative); echo "creative reset before the widget purge: $reply"
has "$reply" "creativekey=key.keyboard.c" \
    || fail "reset-category creative did not restore key.saveToolbarActivator before the widget purge: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category creative wrongly touched key.attack before the widget purge: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category creative wrongly touched key.chat before the widget purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category creative wrongly touched key.debug.overlay: $reply"
echo "parsed readbacks before the creative widget purge: creativekey=key.keyboard.c debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t"
line open >/dev/null
ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "the open command did not reopen the mod screen for the creative leg (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
creative_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "creative") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "creative widget id: $creative_id purge-category id: $purge_cat_id"
[ -n "$creative_id" ] && [ -n "$purge_cat_id" ] \
    || fail "a creative-leg widget id was missing from the parsed ui"
ctl click "$creative_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the creative widget click: $status"
has "$status" "category=creative" || fail "the creative widget did not select creative: $status"
has "$status" "purged=-" || fail "a bare creative selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the creative purge-category click: $status"
has "$status" "purged=creative" || fail "the creative purge was not recorded: $status"
has "$status" "category=creative" || fail "the selected category changed under the creative purge: $status"
has "$status" "creativekey=key.keyboard.unknown" \
    || fail "the creative purge did not really unbind key.saveToolbarActivator: $status"
has "$status" "attackkey=key.mouse.left" \
    || fail "the creative purge wrongly unbound key.attack: $status"
has "$status" "chatkey=key.keyboard.t" \
    || fail "the creative purge wrongly unbound key.chat: $status"
has "$status" "debugkey=key.keyboard.f3" \
    || fail "the creative purge wrongly unbound key.debug.overlay: $status"
echo "parsed readbacks after the creative purge: creativekey=key.keyboard.unknown debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t (others untouched)"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.saveToolbarActivator stayed bound after the creative purge)"
    has "$status" "creativekey=key.keyboard.c" \
        || fail "SELFTEST: the creative purge correctly unbound key.saveToolbarActivator (creativekey=key.keyboard.unknown)"
    fail "SELFTEST: key.saveToolbarActivator wrongly stayed bound after the creative purge"
fi
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen after the creative leg (screen=$(screen_now))"
reply=$(line reset-category creative); echo "creative reset: $reply"
has "$reply" "creativekey=key.keyboard.c" \
    || fail "reset-category creative did not restore the default key.saveToolbarActivator binding: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category creative wrongly touched key.attack: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category creative wrongly touched key.chat: $reply"
echo "parsed readbacks after the creative reset: creativekey=key.keyboard.c attackkey=key.mouse.left chatkey=key.keyboard.t (default restored)"

say "catpurges: the spectator widget purges key.spectatorHotbar only, reset restores key.mouse.middle"
reply=$(line reset-category spectator); echo "spectator reset before the widget purge: $reply"
has "$reply" "spectatorkey=key.mouse.middle" \
    || fail "reset-category spectator did not restore key.spectatorHotbar before the widget purge: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category spectator wrongly touched key.attack before the widget purge: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category spectator wrongly touched key.chat before the widget purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category spectator wrongly touched key.debug.overlay: $reply"
has "$reply" "creativekey=key.keyboard.c" \
    || fail "reset-category spectator wrongly touched key.saveToolbarActivator: $reply"
echo "parsed readbacks before the spectator widget purge: spectatorkey=key.mouse.middle debugkey=key.keyboard.f3 creativekey=key.keyboard.c attackkey=key.mouse.left chatkey=key.keyboard.t"
line open >/dev/null
ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "the open command did not reopen the mod screen for the spectator leg (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
spectator_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "spectator") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "spectator widget id: $spectator_id purge-category id: $purge_cat_id"
[ -n "$spectator_id" ] && [ -n "$purge_cat_id" ] \
    || fail "a spectator-leg widget id was missing from the parsed ui"
ctl click "$spectator_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the spectator widget click: $status"
has "$status" "category=spectator" || fail "the spectator widget did not select spectator: $status"
has "$status" "purged=-" || fail "a bare spectator selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the spectator purge-category click: $status"
has "$status" "purged=spectator" || fail "the spectator purge was not recorded: $status"
has "$status" "category=spectator" || fail "the selected category changed under the spectator purge: $status"
has "$status" "spectatorkey=key.keyboard.unknown" \
    || fail "the spectator purge did not really unbind key.spectatorHotbar: $status"
has "$status" "attackkey=key.mouse.left" \
    || fail "the spectator purge wrongly unbound key.attack: $status"
has "$status" "chatkey=key.keyboard.t" \
    || fail "the spectator purge wrongly unbound key.chat: $status"
has "$status" "debugkey=key.keyboard.f3" \
    || fail "the spectator purge wrongly unbound key.debug.overlay: $status"
has "$status" "creativekey=key.keyboard.c" \
    || fail "the spectator purge wrongly unbound key.saveToolbarActivator: $status"
echo "parsed readbacks after the spectator purge: spectatorkey=key.keyboard.unknown debugkey=key.keyboard.f3 creativekey=key.keyboard.c attackkey=key.mouse.left chatkey=key.keyboard.t (others untouched)"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.spectatorHotbar stayed bound after the spectator purge)"
    has "$status" "spectatorkey=key.mouse.middle" \
        || fail "SELFTEST: the spectator purge correctly unbound key.spectatorHotbar (spectatorkey=key.keyboard.unknown)"
    fail "SELFTEST: key.spectatorHotbar wrongly stayed bound after the spectator purge"
fi
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen after the spectator leg (screen=$(screen_now))"
reply=$(line reset-category spectator); echo "spectator reset: $reply"
has "$reply" "spectatorkey=key.mouse.middle" \
    || fail "reset-category spectator did not restore the default key.spectatorHotbar binding: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category spectator wrongly touched key.attack: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category spectator wrongly touched key.chat: $reply"
echo "parsed readbacks after the spectator reset: spectatorkey=key.mouse.middle attackkey=key.mouse.left chatkey=key.keyboard.t (default restored)"

# ---- Slice 0.1.8: movement/inventory/misc get their in-game purge legs ----
# Unit-proven since 0.1.6, selection-tested in game so far. Each leg resets
# its category first (the widget purge-all above unbound every category),
# selects the category by widget click, purges it by widget click, and
# asserts its own parsed token unbound with attackkey/chatkey/debugkey
# untouched; a reset then restores the pin default. `attackkey` is
# gameplay (pin keybinds.rs:10), so it never covered the movement leg:
# the movement representative is key.jump (space, line 16). The misc
# representative is key.screenshot (F2, line 33); key.fullbright already
# defaults to key.keyboard.unknown (line 89) and cannot prove a purge.
say "catpurges2: the movement widget purges key.jump only, reset restores key.keyboard.space"
reply=$(line reset-category movement); echo "movement reset before the widget purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" \
    || fail "reset-category movement did not restore key.jump before the widget purge: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category movement wrongly touched key.attack before the widget purge: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category movement wrongly touched key.chat before the widget purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category movement wrongly touched key.debug.overlay before the widget purge: $reply"
echo "parsed readbacks before the movement widget purge: jumpkey=key.keyboard.space debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t"
line open >/dev/null
ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "the open command did not reopen the mod screen for the movement leg (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
movementpurge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "movement") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "movement widget id: $movementpurge_id purge-category id: $purge_cat_id"
[ -n "$movementpurge_id" ] && [ -n "$purge_cat_id" ] \
    || fail "a movement-leg widget id was missing from the parsed ui"
ctl click "$movementpurge_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the movement widget click: $status"
has "$status" "category=movement" || fail "the movement widget did not select movement: $status"
has "$status" "purged=-" || fail "a bare movement selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the movement purge-category click: $status"
has "$status" "purged=movement" || fail "the movement purge was not recorded: $status"
has "$status" "category=movement" || fail "the selected category changed under the movement purge: $status"
has "$status" "jumpkey=key.keyboard.unknown" \
    || fail "the movement purge did not really unbind key.jump: $status"
has "$status" "attackkey=key.mouse.left" \
    || fail "the movement purge wrongly unbound key.attack: $status"
has "$status" "chatkey=key.keyboard.t" \
    || fail "the movement purge wrongly unbound key.chat: $status"
has "$status" "debugkey=key.keyboard.f3" \
    || fail "the movement purge wrongly unbound key.debug.overlay: $status"
echo "parsed readbacks after the movement purge: jumpkey=key.keyboard.unknown debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t (attack/chat/debug untouched)"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.jump stayed bound after the movement purge)"
    has "$status" "jumpkey=key.keyboard.space" \
        || fail "SELFTEST: the movement purge correctly unbound key.jump (jumpkey=key.keyboard.unknown)"
    fail "SELFTEST: key.jump wrongly stayed bound after the movement purge"
fi
ctl screenshot "$EV/raw/categorywidget-after-movement-purge.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/categorywidget-after-movement-purge.png"
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen after the movement leg (screen=$(screen_now))"
reply=$(line reset-category movement); echo "movement reset: $reply"
has "$reply" "jumpkey=key.keyboard.space" \
    || fail "reset-category movement did not restore the default key.jump binding: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category movement wrongly touched key.attack: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category movement wrongly touched key.chat: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category movement wrongly touched key.debug.overlay: $reply"
echo "parsed readbacks after the movement reset: jumpkey=key.keyboard.space attackkey=key.mouse.left chatkey=key.keyboard.t debugkey=key.keyboard.f3 (default restored)"

say "catpurges2: the inventory widget purges key.inventory only, reset restores key.keyboard.e"
reply=$(line reset-category inventory); echo "inventory reset before the widget purge: $reply"
has "$reply" "inventorykey=key.keyboard.e" \
    || fail "reset-category inventory did not restore key.inventory before the widget purge: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category inventory wrongly touched key.attack before the widget purge: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category inventory wrongly touched key.chat before the widget purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category inventory wrongly touched key.debug.overlay before the widget purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" \
    || fail "reset-category inventory wrongly touched key.jump before the widget purge: $reply"
echo "parsed readbacks before the inventory widget purge: inventorykey=key.keyboard.e jumpkey=key.keyboard.space debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t"
line open >/dev/null
ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "the open command did not reopen the mod screen for the inventory leg (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
inventory_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "inventory") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "inventory widget id: $inventory_id purge-category id: $purge_cat_id"
[ -n "$inventory_id" ] && [ -n "$purge_cat_id" ] \
    || fail "an inventory-leg widget id was missing from the parsed ui"
ctl click "$inventory_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the inventory widget click: $status"
has "$status" "category=inventory" || fail "the inventory widget did not select inventory: $status"
has "$status" "purged=-" || fail "a bare inventory selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the inventory purge-category click: $status"
has "$status" "purged=inventory" || fail "the inventory purge was not recorded: $status"
has "$status" "category=inventory" || fail "the selected category changed under the inventory purge: $status"
has "$status" "inventorykey=key.keyboard.unknown" \
    || fail "the inventory purge did not really unbind key.inventory: $status"
has "$status" "attackkey=key.mouse.left" \
    || fail "the inventory purge wrongly unbound key.attack: $status"
has "$status" "chatkey=key.keyboard.t" \
    || fail "the inventory purge wrongly unbound key.chat: $status"
has "$status" "debugkey=key.keyboard.f3" \
    || fail "the inventory purge wrongly unbound key.debug.overlay: $status"
has "$status" "jumpkey=key.keyboard.space" \
    || fail "the inventory purge wrongly unbound key.jump: $status"
echo "parsed readbacks after the inventory purge: inventorykey=key.keyboard.unknown jumpkey=key.keyboard.space debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t (others untouched)"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.inventory stayed bound after the inventory purge)"
    has "$status" "inventorykey=key.keyboard.e" \
        || fail "SELFTEST: the inventory purge correctly unbound key.inventory (inventorykey=key.keyboard.unknown)"
    fail "SELFTEST: key.inventory wrongly stayed bound after the inventory purge"
fi
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen after the inventory leg (screen=$(screen_now))"
reply=$(line reset-category inventory); echo "inventory reset: $reply"
has "$reply" "inventorykey=key.keyboard.e" \
    || fail "reset-category inventory did not restore the default key.inventory binding: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category inventory wrongly touched key.attack: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category inventory wrongly touched key.chat: $reply"
echo "parsed readbacks after the inventory reset: inventorykey=key.keyboard.e attackkey=key.mouse.left chatkey=key.keyboard.t (default restored)"

say "catpurges2: the misc widget purges key.screenshot only, reset restores key.keyboard.f2"
reply=$(line reset-category misc); echo "misc reset before the widget purge: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" \
    || fail "reset-category misc did not restore key.screenshot before the widget purge: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category misc wrongly touched key.attack before the widget purge: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category misc wrongly touched key.chat before the widget purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset-category misc wrongly touched key.debug.overlay before the widget purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" \
    || fail "reset-category misc wrongly touched key.jump before the widget purge: $reply"
has "$reply" "inventorykey=key.keyboard.e" \
    || fail "reset-category misc wrongly touched key.inventory before the widget purge: $reply"
echo "parsed readbacks before the misc widget purge: screenshotkey=key.keyboard.f2 inventorykey=key.keyboard.e jumpkey=key.keyboard.space debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t"
line open >/dev/null
ctl wait 3 >/dev/null
[ "$(screen_now)" = mod ] || fail "the open command did not reopen the mod screen for the misc leg (screen=$(screen_now))"
ui=$(ctl ui)
echo "$ui" | jq -c '.widgets[] | {id,kind,label,value}'
misc_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "misc") | .id' | head -1)
purge_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
echo "misc widget id: $misc_id purge-category id: $purge_cat_id"
[ -n "$misc_id" ] && [ -n "$purge_cat_id" ] \
    || fail "a misc-leg widget id was missing from the parsed ui"
ctl click "$misc_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the misc widget click: $status"
has "$status" "category=misc" || fail "the misc widget did not select misc: $status"
has "$status" "purged=-" || fail "a bare misc selection purged something: $status"
ctl click "$purge_cat_id" >/dev/null; ctl wait 3 >/dev/null
status=$(line status); echo "status after the misc purge-category click: $status"
has "$status" "purged=misc" || fail "the misc purge was not recorded: $status"
has "$status" "category=misc" || fail "the selected category changed under the misc purge: $status"
has "$status" "screenshotkey=key.keyboard.unknown" \
    || fail "the misc purge did not really unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" \
    || fail "the misc purge wrongly unbound key.attack: $status"
has "$status" "chatkey=key.keyboard.t" \
    || fail "the misc purge wrongly unbound key.chat: $status"
has "$status" "debugkey=key.keyboard.f3" \
    || fail "the misc purge wrongly unbound key.debug.overlay: $status"
has "$status" "jumpkey=key.keyboard.space" \
    || fail "the misc purge wrongly unbound key.jump: $status"
has "$status" "inventorykey=key.keyboard.e" \
    || fail "the misc purge wrongly unbound key.inventory: $status"
echo "parsed readbacks after the misc purge: screenshotkey=key.keyboard.unknown inventorykey=key.keyboard.e jumpkey=key.keyboard.space debugkey=key.keyboard.f3 attackkey=key.mouse.left chatkey=key.keyboard.t (others untouched)"
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: assert the impossible (key.screenshot stayed bound after the misc purge)"
    has "$status" "screenshotkey=key.keyboard.f2" \
        || fail "SELFTEST: the misc purge correctly unbound key.screenshot (screenshotkey=key.keyboard.unknown)"
    fail "SELFTEST: key.screenshot wrongly stayed bound after the misc purge"
fi
ctl screenshot "$EV/raw/categorywidget-after-misc-purge.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/categorywidget-after-misc-purge.png"
ctl wait 3 >/dev/null
ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
[ "$(screen_now)" = playing ] || fail "Escape did not close the mod screen after the misc leg (screen=$(screen_now))"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" \
    || fail "reset-category misc did not restore the default key.screenshot binding: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset-category misc wrongly touched key.attack: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "reset-category misc wrongly touched key.chat: $reply"
echo "parsed readbacks after the misc reset: screenshotkey=key.keyboard.f2 attackkey=key.mouse.left chatkey=key.keyboard.t (default restored)"

# ---- Slice 0.1.8: the misc purge persists across a quit+relaunch ----
# Purge misc by command, print the schema-2 config, quit, and relaunch on
# the same game folder: the parsed screenshotkey must still read unbound
# with the session counters at zero, then a reset restores key.keyboard.f2.
say "catpurges2 persistence: purge misc, quit, relaunch — key.screenshot stays unbound (schema-2)"
reply=$(line purge-category misc); echo "misc purge before the quit: $reply"
has "$reply" "screenshotkey=key.keyboard.unknown" \
    || fail "the misc purge did not unbind key.screenshot before the quit: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "the misc purge wrongly unbound key.attack before the quit: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "the misc purge wrongly unbound key.chat before the quit: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "the misc purge wrongly unbound key.debug.overlay before the quit: $reply"
MISC_CONF="$SCRATCH/game/config/keybindspurger/state.toml"
[ -f "$MISC_CONF" ] || fail "the package never registered config/keybindspurger/state.toml"
echo "config before the misc-persistence quit:"
sed 's/^/    /' "$MISC_CONF"
misc_conf=$(cat "$MISC_CONF")
has "$misc_conf" "category_schema = 2" || fail "the config did not carry the schema-2 marker: $misc_conf"
has "$misc_conf" '"misc"' || fail "the config did not record the misc purge: $misc_conf"
ctl quit >/dev/null 2>&1 || true
sleep 3
cp "$SCRATCH/game/logs/latest.log" "$EV/e2e-0.1.8-misc-first-launch.log" 2>/dev/null || true
"$CTL" --socket "$SOCK" launch \
    --game "$PLAY_GAME" --world KeybindsPurgerE2E --seed 20261125 --creative --offscreen --wait \
    --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null || fail "the misc-persistence relaunch failed"
ctl wait-ready 180 >/dev/null || fail "the misc-persistence relaunched world never became ready"
ctl look 0 0 >/dev/null
restored_misc=$(line status); echo "status after the misc-persistence relaunch: '$restored_misc'"
has "$restored_misc" "screenshotkey=key.keyboard.unknown" \
    || fail "key.screenshot did not stay unbound after the relaunch: $restored_misc"
has "$restored_misc" "attackkey=key.mouse.left" \
    || fail "the misc persistence relaunch wrongly unbound key.attack: $restored_misc"
has "$restored_misc" "chatkey=key.keyboard.t" \
    || fail "the misc persistence relaunch wrongly unbound key.chat: $restored_misc"
has "$restored_misc" "debugkey=key.keyboard.f3" \
    || fail "the misc persistence relaunch wrongly unbound key.debug.overlay: $restored_misc"
has "$restored_misc" "seen=0" || fail "the misc-persistence relaunch invented presses: $restored_misc"
has "$restored_misc" "blocked=0" || fail "the misc-persistence relaunch invented blocked presses: $restored_misc"
echo "parsed readback after the misc-persistence relaunch: screenshotkey=key.keyboard.unknown (still unbound, counters 0)"
reply=$(line reset-category misc); echo "misc reset after the relaunch: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" \
    || fail "reset after the misc-persistence relaunch did not restore key.screenshot: $reply"
echo "parsed readback after the post-relaunch misc reset: screenshotkey=key.keyboard.f2 (default restored)"

# ---- Slice 0.1.7: the debug purge persists across a quit+relaunch ----
# Purge debug by command, print the schema-2 config, quit, and relaunch on
# the same game folder: the parsed debugkey must still read unbound with
# the session counters at zero, then a reset restores key.keyboard.f3.
say "catpurges persistence: purge debug, quit, relaunch — key.debug.overlay stays unbound (schema-2)"
reply=$(line purge-category debug); echo "debug purge before the quit: $reply"
has "$reply" "debugkey=key.keyboard.unknown" \
    || fail "the debug purge did not unbind key.debug.overlay before the quit: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "the debug purge wrongly unbound key.attack before the quit: $reply"
has "$reply" "chatkey=key.keyboard.t" \
    || fail "the debug purge wrongly unbound key.chat before the quit: $reply"
DEBUG_CONF="$SCRATCH/game/config/keybindspurger/state.toml"
[ -f "$DEBUG_CONF" ] || fail "the package never registered config/keybindspurger/state.toml"
echo "config before the debug-persistence quit:"
sed 's/^/    /' "$DEBUG_CONF"
debug_conf=$(cat "$DEBUG_CONF")
has "$debug_conf" "category_schema = 2" || fail "the config did not carry the schema-2 marker: $debug_conf"
has "$debug_conf" '"debug"' || fail "the config did not record the debug purge: $debug_conf"
ctl quit >/dev/null 2>&1 || true
sleep 3
cp "$SCRATCH/game/logs/latest.log" "$EV/e2e-0.1.7-debug-first-launch.log" 2>/dev/null || true
"$CTL" --socket "$SOCK" launch \
    --game "$PLAY_GAME" --world KeybindsPurgerE2E --seed 20261125 --creative --offscreen --wait \
    --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null || fail "the debug-persistence relaunch failed"
ctl wait-ready 180 >/dev/null || fail "the debug-persistence relaunched world never became ready"
ctl look 0 0 >/dev/null
restored_debug=$(line status); echo "status after the debug-persistence relaunch: '$restored_debug'"
has "$restored_debug" "debugkey=key.keyboard.unknown" \
    || fail "key.debug.overlay did not stay unbound after the relaunch: $restored_debug"
has "$restored_debug" "attackkey=key.mouse.left" \
    || fail "the debug persistence relaunch wrongly unbound key.attack: $restored_debug"
has "$restored_debug" "chatkey=key.keyboard.t" \
    || fail "the debug persistence relaunch wrongly unbound key.chat: $restored_debug"
has "$restored_debug" "seen=0" || fail "the debug-persistence relaunch invented presses: $restored_debug"
has "$restored_debug" "blocked=0" || fail "the debug-persistence relaunch invented blocked presses: $restored_debug"
echo "parsed readback after the debug-persistence relaunch: debugkey=key.keyboard.unknown (still unbound, counters 0)"
reply=$(line reset-category debug); echo "debug reset after the relaunch: $reply"
has "$reply" "debugkey=key.keyboard.f3" \
    || fail "reset after the debug-persistence relaunch did not restore key.debug.overlay: $reply"
echo "parsed readback after the post-relaunch debug reset: debugkey=key.keyboard.f3 (default restored)"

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
# Slice 0.1.8: the movement/inventory/misc legs above left every category
# exempt, so the token is the full set; assert gameplay membership in the
# parsed exempt list rather than the historic sole `exempt=gameplay` form.
case ",$(count "$reply" exempt)," in *",gameplay,"*) ;; *) fail "the pre-leg reset failed: $reply";; esac
reply=$(line purge-all); echo "purge-all: $reply"
has "$reply" "all=1" || fail "purge-all was not applied: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "the exempt gameplay binding was wrongly unbound by purge-all: $reply"
echo "parsed readback before the quit: attackkey=key.mouse.left (exempt gameplay stays bound)"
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
case ",$(count "$restored" exempt)," in *",gameplay,"*) ;; *) fail "the exempt category did not survive the relaunch: $restored";; esac
has "$restored" "attackkey=key.mouse.left" \
    || fail "the exempt key.attack binding did not survive the relaunch: $restored"
echo "parsed readback after the relaunch: attackkey=key.mouse.left (exempt binding persisted)"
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

# ---- Slice 0.1.5: the real unbind itself persists across a quit+relaunch ----
# Drop the gameplay exemption so the category purge really unbinds
# key.attack, quit, and relaunch on the same folder: the engine saved the
# settings, so the parsed readback must still show the unbound name while
# our own counters restart at seen=0 blocked=0.
say "real-unbind persistence: purge gameplay, quit, relaunch — key.attack stays unbound"
reply=$(line purge-category gameplay); echo "purge before the second quit: $reply"
has "$reply" "attackkey=key.keyboard.unknown" \
    || fail "the gameplay purge did not unbind key.attack before the quit: $reply"
ctl quit >/dev/null 2>&1 || true
sleep 3
cp "$SCRATCH/game/logs/latest.log" "$EV/e2e-0.1.5-second-launch.log" 2>/dev/null || true
"$CTL" --socket "$SOCK" launch \
    --game "$PLAY_GAME" --world KeybindsPurgerE2E --seed 20261125 --creative --offscreen --wait \
    --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null || fail "the third launch failed"
ctl wait-ready 180 >/dev/null || fail "the second relaunched world never became ready"
ctl look 0 0 >/dev/null

restored2=$(line status); echo "status after the second relaunch: '$restored2'"
has "$restored2" "attackkey=key.keyboard.unknown" \
    || fail "key.attack did not stay unbound after the relaunch: $restored2"
has "$restored2" "seen=0" || fail "the second relaunch invented presses: $restored2"
has "$restored2" "blocked=0" || fail "the second relaunch invented blocked presses: $restored2"
echo "parsed readback after the second relaunch: attackkey=key.keyboard.unknown (still unbound, counters 0)"

read -r px3 py3 pz3 <<< "$(ctl state | jq -r '.player.position | join(" ")')"
ux=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1])))' "$px3")
uy=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1]))+1)' "$py3")
uz=$(python3 -c 'import math,sys;print(math.floor(float(sys.argv[1]))-2)' "$pz3")
ctl command "setblock $ux $((uy+1)) $uz minecraft:air" >/dev/null
ctl wait 3 >/dev/null
setblock "$ux" "$uy" "$uz"
ctl break "$ux" "$uy" "$uz" --timeout 8 >/dev/null 2>&1 || true
unbound_block=$(blockat "$ux" "$uy" "$uz")
echo "block after the still-unbound break: $unbound_block"
[ "$unbound_block" = minecraft:dirt ] \
    || fail "the attack broke the block while key.attack was unbound after the relaunch: $unbound_block"

say "reset after the relaunch restores the default binding and the break works"
reply=$(line reset-category gameplay); echo "reset after the relaunch: $reply"
has "$reply" "attackkey=key.mouse.left" \
    || fail "reset after the relaunch did not restore key.attack: $reply"
setblock "$ux" "$uy" "$uz"
ctl break "$ux" "$uy" "$uz" --timeout 8 >/dev/null 2>&1 || true
rebound_block=$(blockat "$ux" "$uy" "$uz")
echo "block after the reset break: $rebound_block"
[ "$rebound_block" != minecraft:dirt ] \
    || fail "the restored default binding did not break the block: $rebound_block"
echo "parsed readback after the post-relaunch reset: attackkey=key.mouse.left and the block broke"

echo "PASS: the keybindspurger package opens a screen whose four widgets carry the jar's four button texts and whose category row carries the eight category words (movement/gameplay/inventory/misc/multiplayer/creative/spectator/debug), selects a category by clicking its widget (movement leaves purged=-, gameplay then purge-category reads purged=gameplay category=gameplay), applies the purge from a widget click, cancels a real attack that broke a block before the purge, restores it on reset-category, re-purges it on purge-category, and keeps the parsed seen/blocked/category/nonvanilla readout alive; since 0.1.5 the purge also really unbinds through set_keybind (parsed attackkey=key.keyboard.unknown after purge-all and after the category purge, attackkey=key.mouse.left after a reset, the unbound state still parsed after a quit+relaunch on the same folder with seen=0 blocked=0, and the default restored by reset so the break works again); since 0.1.6 multiplayer has its own selection and purge (parsed chatkey=key.keyboard.unknown with attackkey=key.mouse.left untouched after the multiplayer widget purge, chatkey=key.keyboard.t restored by reset-category multiplayer); since 0.1.7 debug/creative/spectator have their own in-game purge legs (parsed debugkey/creativekey/spectatorkey=key.keyboard.unknown after each category widget purge with attackkey=key.mouse.left and chatkey=key.keyboard.t untouched, each default key.keyboard.f3/key.keyboard.c/key.mouse.middle restored by its reset, and the debug purge still unbound after a quit+relaunch on the same folder reading the schema-2 config with seen=0 blocked=0); since 0.1.8 movement/inventory/misc have their own in-game purge legs (parsed jumpkey/inventorykey/screenshotkey=key.keyboard.unknown after each category widget purge with attackkey=key.mouse.left, chatkey=key.keyboard.t and debugkey=key.keyboard.f3 untouched, each default key.keyboard.space/key.keyboard.e/key.keyboard.f2 restored by its reset, and the misc purge still unbound after a quit+relaunch on the same folder reading the schema-2 config with seen=0 blocked=0); the unmodded control and the SELFTEST inversion fail"
