#!/usr/bin/env bash
# Gate probe 3 for the sprintpress slice (platform rig; sampled reads) — evidence only, not shipped.
# Expected values stated PRE-PLAY in sprintpress-slice/gate-sprintpress.log:
#   ctl state keys + player subkeys re-enumerated; .player.sprinting expected
#     present (state_value, agent/mod.rs:560), fresh false.
#   BOUND (reset movement, jumpkey=space): stationary lctrl hold/tap/tap/dotted
#     -> sprinting FALSE (can_start needs forward, sprint.rs); forward-only w
#     -> FALSE (walk control, position advances); w+lctrl -> TRUE, position
#     advances faster, fov >= baseline; lctrl up (w held) -> predicted STAYS
#     true (sprint state survives key release); w up -> FALSE. Dotted-name
#     forward+sprint -> TRUE; up both -> false.
#   WIDGET-PURGED movement (jumpkey=unknown): lctrl/w holds -> FALSE, no motion.
#   RESET: w+lctrl -> TRUE again; up both -> false.
#   Dispatch (§17 method, key.sprint while bound): verdict printed.
# A measured pattern other than the expectations above is a result, not a
# probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/sprintpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-sprintprobe3.XXXXXX")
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
speed_now() { ctl state | jq -c '.player.velocity | ((.[0]*.[0] + .[2]*.[2]) | sqrt)'; }
food_now() { ctl state | jq -r '.player.food // "ABSENT"'; }
ground_now() { ctl state | jq -r '.player.on_ground // "ABSENT"'; }
sample_hold() { # $1 label; reads at cumulative waits 5,5,5,5,10,10 (total 40t)
    local lbl=$1 i
    for i in 1 2 3 4 5 6; do
        if [ $i -le 4 ]; then ctl wait 5 >/dev/null; else ctl wait 10 >/dev/null; fi
        echo "sample $lbl #$i: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) food=$(food_now) ground=$(ground_now) pos=$(pos_now)"
    done
}
teleport_home() { # $1 label; tp back to bound-phase start if tp parses
    local rep; rep=$(ctl command "tp @s 0.5 100 0.5")
    echo "teleport_home ($1) reply: $(echo "$rep" | head -c 300)"
    ctl wait 10 >/dev/null
    echo "after tp ($1): sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) food=$(food_now) ground=$(ground_now) pos=$(pos_now)"
}
widget_purge_sprint() { # $1 category word; leaves screen=playing, status in $status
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
assert_no_sprint_token() { # $1 status $2 phase
    case "$1" in *sprintkey=*) echo "NOTE($2): a sprint status token appeared: $1";; *) echo "no sprint status token is exposed ($2); jumpkey carries the movement purge readback";; esac
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/sprintpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

cat > "$SCRATCH/pngdiff_sprint.py" <<'PY'
import struct, sys, zlib
def decode(path):
    d = open(path, 'rb').read(); assert d[:8] == b'\x89PNG\r\n\x1a\n', path
    pos = 8; idat = b''; w = h = bd = ct = None
    while pos < len(d):
        ln, typ = struct.unpack(">I4s", d[pos:pos+8]); chunk = d[pos+8:pos+8+ln]; pos += 12 + ln
        if typ == b'IHDR': w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        elif typ == b'IDAT': idat += chunk
        elif typ == b'IEND': break
    raw = zlib.decompress(idat)
    ch = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ct]; bpp = ch * (bd // 8); stride = w * bpp
    out = bytearray(h * stride); prev = bytearray(stride); p = 0
    for y in range(h):
        f = raw[p]; p += 1; row = bytearray(raw[p:p+stride]); p += stride
        if f == 1:
            for i in range(bpp, stride): row[i] = (row[i] + row[i-bpp]) & 255
        elif f == 2:
            for i in range(stride): row[i] = (row[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0
                row[i] = (row[i] + ((a + prev[i]) // 2)) & 255
        elif f == 4:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0; b = prev[i]; c = prev[i-bpp] if i >= bpp else 0
                pp = a + b - c; pa, pb, pc = abs(pp-a), abs(pp-b), abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
        out[y*stride:(y+1)*stride] = row; prev = row
    return w, h, bpp, bytes(out)
def diff(A, B, x0, x1, y0, y1):
    wa, ha, ba, pa = A; wb, hb, bb, pb = B; n = 0
    for y in range(max(y0, 0), min(y1, ha, hb)):
        for x in range(max(x0, 0), min(x1, wa, wb)):
            i = (y*wa+x)*ba; j = (y*wb+x)*bb
            if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
    return n
label = sys.argv[1]; A = decode(sys.argv[2]); B = decode(sys.argv[3]); w, h = A[0], A[1]
whole = diff(A, B, 0, w, 0, h)
print(f"SNCOUNT {label} whole={whole} size={w}x{h}")
PY

rig_platform() { # build flat runway y=99 stone, air 100-102, z -2..22, x -2..2
    echo "fill stone reply: $(ctl command "fill -2 99 -2 2 99 22 minecraft:stone")"
    echo "fill air reply: $(ctl command "fill -2 100 -2 2 102 22 minecraft:air")"
    ctl wait 5 >/dev/null
    teleport_home rigged
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
    echo "rigged state: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) food=$(food_now) ground=$(ground_now) pos=$(pos_now) yaw=$(ctl state | jq -r '.player.yaw')"
}
say "launch sprintpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "player subkeys: $(ctl state | jq -c '.player | keys')"
echo "player object (fresh): $(ctl state | jq -c '.player')"
echo "sprint-ish flattened paths (fresh): $(ctl state | jq -r '[paths(scalars) as $p | $p | join(".")] | map(select(test("sprint"; "i"))) | join(",")')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"
echo "fresh sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now)"
HOME_POS=$(pos_now); HX=$(echo "$HOME_POS" | jq -r '.[0]'); HY=$(echo "$HOME_POS" | jq -r '.[1]'); HZ=$(echo "$HOME_POS" | jq -r '.[2]')
echo "home pos captured: $HOME_POS (tp target $HX $HY $HZ)"
echo "scratch options.txt toggleSprint line: $(grep -i 'toggleSprint' "$SCRATCH/game/options.txt" 2>/dev/null || echo '(no line)')"

say "idle reads (field stability)"
ctl wait 5 >/dev/null
echo "idle read1 sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"
ctl wait 5 >/dev/null
echo "idle read2 sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"

say "bound phase: platform rig, reset movement, sampled forward+sprint hold"
rig_platform
reply=$(line reset-category movement); echo "movement reset: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump: $reply"
snap=$(seen_last "sprint bound before"); read -r seen_b last_b <<< "$snap"
echo "bound baseline sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) food=$(food_now) ground=$(ground_now) pos=$(pos_now)"
ctl key w down >/dev/null; ctl key lctrl down >/dev/null
sample_hold bound-w+lctrl
ctl screenshot "$EV/raw/sp3-bound-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp3-bound-held.png"
ctl key lctrl up >/dev/null; ctl wait 5 >/dev/null
echo "bound after lctrl up (w held): sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now)"
ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "bound after w up: sprinting=$(sprinting_now) pos=$(pos_now)"
ctl key lctrl down >/dev/null; ctl wait 5 >/dev/null
echo "bound STATIONARY hold after platform (w up): sprinting=$(sprinting_now) (expect false)"
ctl key lctrl up >/dev/null
snap=$(seen_last "sprint bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sprint-bound key.sprint "$seen_b" "$last_b" "$seen_a" "$last_a"

say "purged phase: widget purge movement, tp back, sampled forward+sprint hold"
widget_purge_sprint movement
has "$status" "jumpkey=key.keyboard.unknown" || fail "probe purge did not unbind key.jump: $status"
teleport_home purged-start
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
snap=$(seen_last "sprint purged before"); read -r seen_b last_b <<< "$snap"
echo "purged baseline sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) food=$(food_now) pos=$(pos_now)"
ctl key w down >/dev/null; ctl key lctrl down >/dev/null
sample_hold purged-w+lctrl
ctl screenshot "$EV/raw/sp3-purged-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp3-purged-held.png"
ctl key lctrl up >/dev/null; ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "purged after ups: sprinting=$(sprinting_now) pos=$(pos_now)"
snap=$(seen_last "sprint purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sprint-purged key.sprint "$seen_b" "$last_b" "$seen_a" "$last_a"

say "reset phase: reset movement, tp back, sampled forward+sprint hold"
reply=$(line reset-category movement); echo "movement reset after purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump after purge: $reply"
teleport_home reset-start
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
snap=$(seen_last "sprint reset before"); read -r seen_b last_b <<< "$snap"
echo "reset baseline sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) food=$(food_now) ground=$(ground_now) pos=$(pos_now)"
ctl key w down >/dev/null; ctl key lctrl down >/dev/null
sample_hold reset-w+lctrl
ctl screenshot "$EV/raw/sp3-reset-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp3-reset-held.png"
ctl key lctrl up >/dev/null; ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "reset after ups: sprinting=$(sprinting_now) pos=$(pos_now)"
snap=$(seen_last "sprint reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sprint-reset key.sprint "$seen_b" "$last_b" "$seen_a" "$last_a"

echo "PROBE VERDICT printed above (expect: fresh false; stationary false; walk-only false; forward+sprint TRUE bound/reset, FALSE purged; w-up clears; dispatch not-dispatched-agent-route)"
echo "end state: screen=$(screen_now) sprinting=$(sprinting_now) pos=$(pos_now)"
