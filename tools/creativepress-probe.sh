#!/usr/bin/env bash
# Executability + countability + dispatch probe for the creativepress slice — evidence only.
# Expected values stated PRE-PLAY in creativepress-slice/gate-creativepress.log:
#   bound  C+1 -> hotbar.nbt created, selected stays 5
#   purged C+1 -> hotbar.nbt sha unchanged, selected 5 -> 1
#   reset  C+1 -> hotbar.nbt sha changes (after a dirt give), selected stays 5
# Digit arm acts while Screen::Playing in creative gamemode (play_keys.rs:258-293), so every
# press phase first asserts screen=playing. Prints CPCOUNT lines + a PROBE VERDICT line.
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-cpprobe.XXXXXX")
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
selected_now() { ctl state | jq -r '.selected // ""'; }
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
hotbar_file() { find "$SCRATCH" -name 'hotbar.nbt' -type f 2>/dev/null | head -1; }
hotbar_state() { # prints "exists size sha256 stone-marker-count dirt-marker-count"
    local f; f=$(hotbar_file)
    if [ -z "$f" ]; then echo "absent 0 - 0 0"; return; fi
    python3 - "$f" <<'PY'
import hashlib, sys
d = open(sys.argv[1], 'rb').read()
print(f"present {len(d)} {hashlib.sha256(d).hexdigest()} {d.count(b'minecraft:stone')} {d.count(b'minecraft:dirt')}")
PY
}
held_c_digit1() { # the press under test: C down, wait, digit1 tap, wait, C up
    [ "$(screen_now)" = playing ] || fail "held-C press requires screen=playing (screen=$(screen_now))"
    ctl key c down >/dev/null; ctl wait 3 >/dev/null
    ctl key 1 tap >/dev/null; ctl wait 5 >/dev/null
    ctl key c up >/dev/null; ctl wait 3 >/dev/null
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/creativepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch creativepress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "state keys: $(ctl state | jq -c 'keys')"
echo "screen=$(screen_now) gamemode=$(ctl state | jq -c '.gamemode') selected=$(selected_now) held_key_coding: $(ctl state | jq -c '{selected, held}')"
echo "ui while playing: $(ctl ui | jq -c '{widgets: (.widgets // [] | length)}')"
echo "options/hotbar files under scratch:"; find "$SCRATCH" -name 'options.txt' -o -name 'hotbar.nbt' 2>/dev/null
echo "inventory at fresh world:"; ctl inventory | jq -c '.' 2>/dev/null | head -c 2000; echo

say "bound phase: reset creative, remove hotbar.nbt, give stone marker, select 5, C+1"
reply=$(line reset-category creative); echo "creative reset: $reply"
has "$reply" "creativekey=key.keyboard.c" || fail "reset creative did not restore key.saveToolbarActivator: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset creative wrongly touched key.attack: $reply"
rm -f "$(dirname "$(find "$SCRATCH" -name 'options.txt' | head -1)")/hotbar.nbt" "$(hotbar_file)"
echo "CPCOUNT bound-before hotbar=$(hotbar_state) (expect absent)"
ctl give minecraft:stone 1 >/dev/null; ctl wait 5 >/dev/null
echo "inventory after give stone:"; ctl inventory | jq -c '.' 2>/dev/null | head -c 2000; echo
ctl select 5 >/dev/null; ctl wait 3 >/dev/null
echo "selected before bound press: $(selected_now) (expect 5)"
snap=$(seen_last "c+1 bound before"); read -r seen_b last_b <<< "$snap"
held_c_digit1
echo "CPCOUNT bound-after hotbar=$(hotbar_state) selected=$(selected_now) screen=$(screen_now) (expect present+marker, selected 5)"
ctl screenshot "$EV/raw/cp-bound-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/cp-bound-after.png"
echo "messages after bound press:"; ctl messages 12 | jq -r '.chat[]' 2>/dev/null | tail -6
snap=$(seen_last "c+1 bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict c+1 key.saveToolbarActivator "$seen_b" "$last_b" "$seen_a" "$last_a"
bound_state=$(hotbar_state); bound_sel=$(selected_now)
bound_file_ok=0; [ "$bound_state" != absent* ] && bound_file_ok=1
bound_sel_ok=0; [ "$bound_sel" = 5 ] && bound_sel_ok=1

say "purged phase: widget purge creative, select 5, C+1"
widget_purge creative
has "$status" "creativekey=key.keyboard.unknown" || fail "creative probe purge did not unbind key.saveToolbarActivator: $status"
has "$status" "attackkey=key.mouse.left" || fail "creative probe purge wrongly unbound key.attack: $status"
sha_before=$(hotbar_state); echo "CPCOUNT purged-before hotbar=$sha_before"
ctl select 5 >/dev/null; ctl wait 3 >/dev/null
echo "selected before purged press: $(selected_now) (expect 5)"
snap=$(seen_last "c+1 purged before"); read -r seen_b last_b <<< "$snap"
held_c_digit1
echo "CPCOUNT purged-after hotbar=$(hotbar_state) selected=$(selected_now) screen=$(screen_now) (expect sha same, selected 1)"
ctl screenshot "$EV/raw/cp-purged-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/cp-purged-after.png"
snap=$(seen_last "c+1 purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict c+1-purged key.saveToolbarActivator "$seen_b" "$last_b" "$seen_a" "$last_a"
purged_state=$(hotbar_state); purged_sel=$(selected_now)
purged_sha_ok=0; [ "$purged_state" = "$sha_before" ] && purged_sha_ok=1
purged_sel_ok=0; [ "$purged_sel" = 1 ] && purged_sel_ok=1

say "reset phase: reset creative, give dirt, select 5, C+1"
reply=$(line reset-category creative); echo "creative reset after purge: $reply"
has "$reply" "creativekey=key.keyboard.c" || fail "reset creative did not restore after purge: $reply"
ctl give minecraft:dirt 1 >/dev/null; ctl wait 5 >/dev/null
echo "inventory after give dirt:"; ctl inventory | jq -c '.' 2>/dev/null | head -c 2000; echo
sha_before=$(hotbar_state); echo "CPCOUNT reset-before hotbar=$sha_before"
ctl select 5 >/dev/null; ctl wait 3 >/dev/null
echo "selected before reset press: $(selected_now) (expect 5)"
snap=$(seen_last "c+1 reset before"); read -r seen_b last_b <<< "$snap"
held_c_digit1
echo "CPCOUNT reset-after hotbar=$(hotbar_state) selected=$(selected_now) screen=$(screen_now) (expect sha changed, selected 5)"
ctl screenshot "$EV/raw/cp-reset-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/cp-reset-after.png"
snap=$(seen_last "c+1 reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict c+1-reset key.saveToolbarActivator "$seen_b" "$last_b" "$seen_a" "$last_a"
reset_state=$(hotbar_state); reset_sel=$(selected_now)
reset_sha_ok=0; [ "$reset_state" != "$sha_before" ] && reset_sha_ok=1
reset_sel_ok=0; [ "$reset_sel" = 5 ] && reset_sel_ok=1

echo "PROBE VERDICT bound_file_created=$bound_file_ok bound_selected_stays5=$bound_sel_ok purged_sha_unchanged=$purged_sha_ok purged_selected_becomes1=$purged_sel_ok reset_sha_changed=$reset_sha_ok reset_selected_stays5=$reset_sel_ok"
if [ "$bound_file_ok" = 1 ] && [ "$bound_sel_ok" = 1 ] && [ "$purged_sha_ok" = 1 ] && [ "$purged_sel_ok" = 1 ] && [ "$reset_sha_ok" = 1 ] && [ "$reset_sel_ok" = 1 ]; then
    echo "PROBE DONE creative executable+countable (all six expectations measured)"
else
    echo "PROBE DONE creative NOT fully executable/countable as expected — read CPCOUNT lines; pivot rule in gate log"
fi
