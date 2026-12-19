#!/usr/bin/env bash
# Gate probe for the leftpress slice (platform rig, yaw +90 re-aim) — evidence only, not shipped.
# Expected values stated PRE-PLAY in leftpress-slice/gate-leftpress.log:
#   ctl state keys + player subkeys re-enumerated; .player.position[2] advance
#     along +Z at yaw 90 (left of west-facing), .player.position[0] ~constant,
#     .player.yaw 90.0 after `look 90 0`, .player.sprinting exact false.
#   BOUND (reset movement, jumpkey=space): a tap -> advance ~0 (<0.5), sprinting
#     false; a hold -> z advances >2, x ~0.5, sprinting FALSE (walk control);
#     dotted-name hold -> z advance >2, sprinting false; ups clear.
#   WIDGET-PURGED movement (jumpkey=unknown): a hold -> position BIT-IDENTICAL,
#     sprinting false.
#   RESET: a hold -> z advances >2 again, sprinting false.
#   Dispatch (§17 method, key.left while bound): verdict printed.
# A measured pattern other than the expectations above is a result, not a
# probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/leftpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-leftprobe.XXXXXX")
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
sprinting_now() { ctl state | jq -r 'if (.player | has("sprinting")) then (.player.sprinting | tostring) else "ABSENT" end'; }
fov_now() { ctl state | jq -r '.player.fov_modifier // "ABSENT"'; }
yaw_now() { ctl state | jq -r '.player.yaw // "ABSENT"'; }
pos_now() { ctl state | jq -c '.player.position'; }
pos_x() { ctl state | jq -r '.player.position[0]'; }
pos_z() { ctl state | jq -r '.player.position[2]'; }
speed_now() { ctl state | jq -c '.player.velocity | ((.[0]*.[0] + .[2]*.[2]) | sqrt)'; }
ground_now() { ctl state | jq -r '.player.on_ground // "ABSENT"'; }
teleport_home_left() { # $1 label; tp back to runway start + look 90 0 (facing west, left = +Z)
    local rep; rep=$(ctl command "tp @s 0.5 100 0.5")
    echo "teleport_home_left ($1) reply: $(echo "$rep" | head -c 300)"
    ctl look 90 0 >/dev/null; ctl wait 10 >/dev/null
    echo "after tp ($1): yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) ground=$(ground_now) pos=$(pos_now)"
}
widget_purge_left() { # $1 category word; leaves screen=playing, status in $status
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
assert_no_left_token() { # $1 status $2 phase
    case "$1" in *leftkey=*) echo "NOTE($2): a left status token appeared: $1";; *) echo "no left status token is exposed ($2); jumpkey carries the movement purge readback";; esac
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/leftpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

rig_platform() { # build flat runway y=99 stone, air 100-102, z -2..40, x -2..2
    echo "fill stone reply: $(ctl command "fill -2 99 -2 2 99 40 minecraft:stone")"
    echo "fill air reply: $(ctl command "fill -2 100 -2 2 102 40 minecraft:air")"
    ctl wait 5 >/dev/null
    teleport_home_left rigged
    ctl wait 10 >/dev/null
    echo "rigged state: yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) ground=$(ground_now) pos=$(pos_now)"
}
say "launch leftpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "player subkeys: $(ctl state | jq -c '.player | keys')"
echo "player object (fresh): $(ctl state | jq -c '.player')"
echo "left-ish flattened paths (fresh): $(ctl state | jq -r '[paths(scalars) as $p | $p | join(".")] | map(select(test("left|sprint"; "i"))) | join(",")')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"
echo "fresh yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now)"
st0=$(line status); echo "fresh status: $st0"; assert_no_left_token "$st0" fresh

say "idle reads (field stability)"
ctl wait 5 >/dev/null
echo "idle read1 yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"
ctl wait 5 >/dev/null
echo "idle read2 yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"

say "bound phase: platform rig yaw 90, reset movement, tap then holds"
rig_platform
reply=$(line reset-category movement); echo "movement reset: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump: $reply"
assert_no_left_token "$reply" bound-reset
teleport_home_left bound-start
snap=$(seen_last "left bound before"); read -r seen_b last_b <<< "$snap"
echo "bound baseline yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now)"
tap_z0=$(pos_z); tap_x0=$(pos_x)
ctl key a tap >/dev/null; ctl wait 10 >/dev/null
echo "bound TAP (a tap): yaw=$(yaw_now) sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now) x $tap_x0 -> $(pos_x) z $tap_z0 -> $(pos_z) (expect advance ~0, x constant, sprinting false)"
ctl wait 20 >/dev/null
teleport_home_left bound-hold
hold_x0=$(pos_x); hold_z0=$(pos_z)
ctl key a down >/dev/null; ctl wait 10 >/dev/null
echo "bound HOLD (a down): yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) x $hold_x0 -> $(pos_x) z $hold_z0 -> $(pos_z) (expect z advance >2, x constant, sprinting false)"
ctl screenshot "$EV/raw/lp-bound-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/lp-bound-held.png"
ctl key a up >/dev/null; ctl wait 10 >/dev/null
echo "bound after a up: sprinting=$(sprinting_now) pos=$(pos_now)"
ctl wait 10 >/dev/null
teleport_home_left bound-dotted
dot_x0=$(pos_x); dot_z0=$(pos_z)
ctl key key.keyboard.a down >/dev/null; ctl wait 10 >/dev/null
echo "bound DOTTED HOLD (key.keyboard.a down): yaw=$(yaw_now) sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now) x $dot_x0 -> $(pos_x) z $dot_z0 -> $(pos_z) (expect z advance >2, x constant, sprinting false)"
ctl screenshot "$EV/raw/lp-bound-dotted.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/lp-bound-dotted.png"
ctl key key.keyboard.a up >/dev/null; ctl wait 10 >/dev/null
echo "bound after dotted up: sprinting=$(sprinting_now) pos=$(pos_now)"
snap=$(seen_last "left bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict left-bound key.left "$seen_b" "$last_b" "$seen_a" "$last_a"

say "purged phase: widget purge movement, tp back yaw 90, held A hold"
widget_purge_left movement
has "$status" "jumpkey=key.keyboard.unknown" || fail "probe purge did not unbind key.jump: $status"
assert_no_left_token "$status" purged
teleport_home_left purged-start
snap=$(seen_last "left purged before"); read -r seen_b last_b <<< "$snap"
purged_base_pos=$(pos_now)
echo "purged baseline yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$purged_base_pos"
ctl screenshot "$EV/raw/lp-before-purged.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/lp-before-purged.png"
ctl key a down >/dev/null; ctl wait 10 >/dev/null
echo "purged HOLD (a down): yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) base=$purged_base_pos (expect BIT-IDENTICAL, sprinting false)"
ctl screenshot "$EV/raw/lp-purged-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/lp-purged-held.png"
ctl key a up >/dev/null; ctl wait 10 >/dev/null
echo "purged after a up: sprinting=$(sprinting_now) pos=$(pos_now) base=$purged_base_pos"
snap=$(seen_last "left purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict left-purged key.left "$seen_b" "$last_b" "$seen_a" "$last_a"

say "reset phase: reset movement, tp back yaw 90, held A hold"
reply=$(line reset-category movement); echo "movement reset after purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump after purge: $reply"
teleport_home_left reset-start
snap=$(seen_last "left reset before"); read -r seen_b last_b <<< "$snap"
reset_x0=$(pos_x); reset_z0=$(pos_z)
echo "reset baseline yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now)"
ctl key a down >/dev/null; ctl wait 10 >/dev/null
echo "reset HOLD (a down): yaw=$(yaw_now) sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) x $reset_x0 -> $(pos_x) z $reset_z0 -> $(pos_z) (expect z advance >2, x constant, sprinting false)"
ctl screenshot "$EV/raw/lp-reset-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/lp-reset-held.png"
ctl key a up >/dev/null; ctl wait 10 >/dev/null
echo "reset after a up: sprinting=$(sprinting_now) pos=$(pos_now)"
snap=$(seen_last "left reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict left-reset key.left "$seen_b" "$last_b" "$seen_a" "$last_a"

echo "PROBE VERDICT printed above (expect: fresh false; tap ~0 advance; bound/dotted/reset holds advance z >2 with x constant and sprinting false; purged bit-identical; dispatch not-dispatched-agent-route)"
echo "end state: screen=$(screen_now) yaw=$(yaw_now) sprinting=$(sprinting_now) pos=$(pos_now)"
