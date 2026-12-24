#!/usr/bin/env bash
# Gate probe for the forwardpress slice (platform rig) — evidence only, not shipped.
# Expected values stated PRE-PLAY in forwardpress-slice/gate-forwardpress.log:
#   ctl state keys + player subkeys re-enumerated; .player.position[2] +
#     .player.sprinting (agent/mod.rs:550,560), fresh sprinting false.
#   BOUND (reset movement, jumpkey=space): w tap -> advance ~0 (<1), sprinting
#     false; w hold -> z advances >2, sprinting FALSE (walk control, no sprint
#     key, holds separated >>7t so the double-tap trigger cannot fire);
#     dotted-name hold -> advance >2, sprinting false; ups clear.
#   WIDGET-PURGED movement (jumpkey=unknown): w hold -> position BIT-IDENTICAL,
#     sprinting false.
#   RESET: w hold -> advance >2 again, sprinting false.
#   Dispatch (§17 method, key.forward while bound): verdict printed.
# A measured pattern other than the expectations above is a result, not a
# probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/forwardpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-fwdprobe.XXXXXX")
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
pos_now() { ctl state | jq -c '.player.position'; }
pos_z() { ctl state | jq -r '.player.position[2]'; }
speed_now() { ctl state | jq -c '.player.velocity | ((.[0]*.[0] + .[2]*.[2]) | sqrt)'; }
ground_now() { ctl state | jq -r '.player.on_ground // "ABSENT"'; }
teleport_home() { # $1 label; tp back to runway start + look +Z
    local rep; rep=$(ctl command "tp @s 0.5 100 0.5")
    echo "teleport_home ($1) reply: $(echo "$rep" | head -c 300)"
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
    echo "after tp ($1): sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) ground=$(ground_now) pos=$(pos_now)"
}
widget_purge_fwd() { # $1 category word; leaves screen=playing, status in $status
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
assert_no_forward_token() { # $1 status $2 phase
    case "$1" in *forwardkey=*) echo "NOTE($2): a forward status token appeared: $1";; *) echo "no forward status token is exposed ($2); jumpkey carries the movement purge readback";; esac
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/forwardpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

rig_platform() { # build flat runway y=99 stone, air 100-102, z -2..40, x -2..2
    echo "fill stone reply: $(ctl command "fill -2 99 -2 2 99 40 minecraft:stone")"
    echo "fill air reply: $(ctl command "fill -2 100 -2 2 102 40 minecraft:air")"
    ctl wait 5 >/dev/null
    teleport_home rigged
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
    echo "rigged state: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) ground=$(ground_now) pos=$(pos_now) yaw=$(ctl state | jq -r '.player.yaw')"
}
say "launch forwardpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "player subkeys: $(ctl state | jq -c '.player | keys')"
echo "player object (fresh): $(ctl state | jq -c '.player')"
echo "fwd-ish flattened paths (fresh): $(ctl state | jq -r '[paths(scalars) as $p | $p | join(".")] | map(select(test("forward|sprint"; "i"))) | join(",")')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"
echo "fresh sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now)"
st0=$(line status); echo "fresh status: $st0"; assert_no_forward_token "$st0" fresh

say "idle reads (field stability)"
ctl wait 5 >/dev/null
echo "idle read1 sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"
ctl wait 5 >/dev/null
echo "idle read2 sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"

say "bound phase: platform rig, reset movement, tap then holds (long waits between forward entries)"
rig_platform
reply=$(line reset-category movement); echo "movement reset: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump: $reply"
assert_no_forward_token "$reply" bound-reset
teleport_home bound-start
snap=$(seen_last "forward bound before"); read -r seen_b last_b <<< "$snap"
echo "bound baseline sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now)"
tap_z0=$(pos_z)
ctl key w tap >/dev/null; ctl wait 10 >/dev/null
echo "bound TAP (w tap): sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now) z $tap_z0 -> $(pos_z) (expect advance ~0, sprinting false)"
ctl wait 20 >/dev/null
teleport_home bound-hold
hold_z0=$(pos_z)
ctl key w down >/dev/null; ctl wait 10 >/dev/null
echo "bound HOLD (w down): sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) z $hold_z0 -> $(pos_z) (expect advance >2, sprinting false)"
ctl screenshot "$EV/raw/fp-bound-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/fp-bound-held.png"
ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "bound after w up: sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now)"
ctl wait 10 >/dev/null
teleport_home bound-dotted
dot_z0=$(pos_z)
ctl key key.keyboard.w down >/dev/null; ctl wait 10 >/dev/null
echo "bound DOTTED HOLD (key.keyboard.w down): sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now) z $dot_z0 -> $(pos_z) (expect advance >2, sprinting false)"
ctl screenshot "$EV/raw/fp-bound-dotted.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/fp-bound-dotted.png"
ctl key key.keyboard.w up >/dev/null; ctl wait 10 >/dev/null
echo "bound after dotted up: sprinting=$(sprinting_now) pos=$(pos_now)"
snap=$(seen_last "forward bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict forward-bound key.forward "$seen_b" "$last_b" "$seen_a" "$last_a"

say "purged phase: widget purge movement, tp back, held W hold"
widget_purge_fwd movement
has "$status" "jumpkey=key.keyboard.unknown" || fail "probe purge did not unbind key.jump: $status"
assert_no_forward_token "$status" purged
teleport_home purged-start
snap=$(seen_last "forward purged before"); read -r seen_b last_b <<< "$snap"
purged_base_pos=$(pos_now)
echo "purged baseline sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$purged_base_pos"
ctl screenshot "$EV/raw/fp-before-purged.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/fp-before-purged.png"
ctl key w down >/dev/null; ctl wait 10 >/dev/null
echo "purged HOLD (w down): sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) base=$purged_base_pos (expect BIT-IDENTICAL, sprinting false)"
ctl screenshot "$EV/raw/fp-purged-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/fp-purged-held.png"
ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "purged after w up: sprinting=$(sprinting_now) pos=$(pos_now) base=$purged_base_pos"
snap=$(seen_last "forward purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict forward-purged key.forward "$seen_b" "$last_b" "$seen_a" "$last_a"

say "reset phase: reset movement, tp back, held W hold"
reply=$(line reset-category movement); echo "movement reset after purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump after purge: $reply"
teleport_home reset-start
snap=$(seen_last "forward reset before"); read -r seen_b last_b <<< "$snap"
reset_z0=$(pos_z)
echo "reset baseline sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now)"
ctl key w down >/dev/null; ctl wait 10 >/dev/null
echo "reset HOLD (w down): sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) z $reset_z0 -> $(pos_z) (expect advance >2, sprinting false)"
ctl screenshot "$EV/raw/fp-reset-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/fp-reset-held.png"
ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "reset after w up: sprinting=$(sprinting_now) pos=$(pos_now)"
snap=$(seen_last "forward reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict forward-reset key.forward "$seen_b" "$last_b" "$seen_a" "$last_a"

echo "PROBE VERDICT printed above (expect: fresh false; tap ~0 advance; bound/dotted/reset holds advance >2 with sprinting false; purged bit-identical; dispatch not-dispatched-agent-route)"
echo "end state: screen=$(screen_now) sprinting=$(sprinting_now) pos=$(pos_now)"
