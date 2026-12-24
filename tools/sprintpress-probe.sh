#!/usr/bin/env bash
# Gate probe for the sprintpress slice — evidence only, not shipped.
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-sprintprobe.XXXXXX")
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
echo "scratch options.txt toggleSprint line: $(grep -i 'toggleSprint' "$SCRATCH/game/options.txt" 2>/dev/null || echo '(no line)')"

say "idle reads (field stability)"
ctl wait 5 >/dev/null
echo "idle read1 sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"
ctl wait 5 >/dev/null
echo "idle read2 sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"

say "bound phase: reset movement (jumpkey=space), dispatch snapshot, stationary variants, walk-only, forward+sprint"
reply=$(line reset-category movement); echo "movement reset: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset movement wrongly touched key.attack: $reply"
assert_no_sprint_token "$reply" "bound"
snap=$(seen_last "sprint bound before"); read -r seen_b last_b <<< "$snap"
base_pos=$(pos_now); base_fov=$(fov_now)
echo "bound baseline sprinting=$(sprinting_now) fov=$base_fov speed=$(speed_now) pos=$base_pos screen=$(screen_now)"
ctl key lctrl down >/dev/null; ctl wait 5 >/dev/null
echo "bound STATIONARY HOLD lctrl down: sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now) (expect false: can_start needs forward)"
ctl key lctrl up >/dev/null; ctl wait 5 >/dev/null
echo "bound after lctrl up: sprinting=$(sprinting_now) (expect false)"
ctl key lctrl tap >/dev/null; ctl wait 5 >/dev/null
echo "bound TAP1 (stationary): sprinting=$(sprinting_now) (expect false)"
ctl key lctrl tap >/dev/null; ctl wait 5 >/dev/null
echo "bound TAP2 (stationary): sprinting=$(sprinting_now) (expect false: no latch, no forward)"
ctl key key.keyboard.left.control down >/dev/null; ctl wait 5 >/dev/null
echo "bound STATIONARY HOLD dotted-name down: sprinting=$(sprinting_now) (expect false: name parses, field needs forward)"
ctl key key.keyboard.left.control up >/dev/null; ctl wait 5 >/dev/null
echo "bound after dotted-name up: sprinting=$(sprinting_now) (expect false)"
echo "walk-only baseline pos=$(pos_now) fov=$(fov_now)"
ctl screenshot "$EV/raw/sp-walk-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-walk-before.png"
walk_pos0=$(pos_now)
ctl key w down >/dev/null; ctl wait 20 >/dev/null
echo "bound WALK-ONLY w down+wait20: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) (expect sprinting false, pos advanced from $walk_pos0)"
ctl screenshot "$EV/raw/sp-walk-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-walk-held.png"
ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "bound after w up: sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now) (expect false)"
echo "sprint baseline pos=$(pos_now) fov=$(fov_now)"
ctl screenshot "$EV/raw/sp-sprint-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-sprint-before.png"
sprint_pos0=$(pos_now)
ctl key w down >/dev/null; ctl key lctrl down >/dev/null; ctl wait 20 >/dev/null
echo "bound FORWARD+SPRINT w+lctrl down+wait20: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) (expect TRUE, pos advanced from $sprint_pos0)"
ctl screenshot "$EV/raw/sp-sprint-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-sprint-held.png"
ctl key lctrl up >/dev/null; ctl wait 5 >/dev/null
echo "bound after lctrl up (w still held): sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now) (predict STAYS true: sprint state latch while forward held)"
ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "bound after w up: sprinting=$(sprinting_now) speed=$(speed_now) pos=$(pos_now) (expect false: forward release stops it)"
ctl key w down >/dev/null; ctl key key.keyboard.left.control down >/dev/null; ctl wait 20 >/dev/null
echo "bound FORWARD+DOTTED w+dotted down+wait20: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) (expect TRUE)"
ctl screenshot "$EV/raw/sp-dotted-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-dotted-held.png"
ctl key key.keyboard.left.control up >/dev/null; ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "bound after dotted+w up: sprinting=$(sprinting_now) pos=$(pos_now) (expect false)"
snap=$(seen_last "sprint bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sprint-bound key.sprint "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_sprint.py" walk-before-held "$EV/raw/sp-walk-before.png" "$EV/raw/sp-walk-held.png"
python3 "$SCRATCH/pngdiff_sprint.py" sprint-before-held "$EV/raw/sp-sprint-before.png" "$EV/raw/sp-sprint-held.png"

say "purged phase: widget purge movement (jumpkey=unknown), stationary + forward holds"
widget_purge_sprint movement
has "$status" "jumpkey=key.keyboard.unknown" || fail "probe purge did not unbind key.jump: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
assert_no_sprint_token "$status" "purged"
snap=$(seen_last "sprint purged before"); read -r seen_b last_b <<< "$snap"
echo "purged baseline sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now) (expect false)"
ctl key lctrl down >/dev/null; ctl wait 5 >/dev/null
echo "purged STATIONARY HOLD lctrl down: sprinting=$(sprinting_now) (expect false)"
ctl key lctrl up >/dev/null; ctl wait 5 >/dev/null
purged_pos0=$(pos_now); echo "purged before forward hold pos=$purged_pos0"
ctl screenshot "$EV/raw/sp-purged-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-purged-before.png"
ctl key w down >/dev/null; ctl key lctrl down >/dev/null; ctl wait 20 >/dev/null
echo "purged FORWARD+SPRINT w+lctrl down+wait20: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) (expect FALSE, pos unchanged from $purged_pos0)"
ctl screenshot "$EV/raw/sp-purged-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-purged-held.png"
ctl key lctrl up >/dev/null; ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "purged after ups: sprinting=$(sprinting_now) pos=$(pos_now) (expect false)"
snap=$(seen_last "sprint purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sprint-purged key.sprint "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_sprint.py" purged-before-held "$EV/raw/sp-purged-before.png" "$EV/raw/sp-purged-held.png"

say "reset phase: reset movement (jumpkey=space), w+lctrl hold pair"
reply=$(line reset-category movement); echo "movement reset after purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump after purge: $reply"
snap=$(seen_last "sprint reset before"); read -r seen_b last_b <<< "$snap"
echo "reset baseline sprinting=$(sprinting_now) fov=$(fov_now) pos=$(pos_now)"
reset_pos0=$(pos_now)
ctl screenshot "$EV/raw/sp-reset-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-reset-before.png"
ctl key w down >/dev/null; ctl key lctrl down >/dev/null; ctl wait 20 >/dev/null
echo "reset FORWARD+SPRINT w+lctrl down+wait20: sprinting=$(sprinting_now) fov=$(fov_now) speed=$(speed_now) pos=$(pos_now) (expect TRUE, advanced from $reset_pos0)"
ctl screenshot "$EV/raw/sp-reset-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-reset-held.png"
ctl key lctrl up >/dev/null; ctl key w up >/dev/null; ctl wait 10 >/dev/null
echo "reset after ups: sprinting=$(sprinting_now) pos=$(pos_now) (expect false)"
snap=$(seen_last "sprint reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sprint-reset key.sprint "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_sprint.py" reset-before-held "$EV/raw/sp-reset-before.png" "$EV/raw/sp-reset-held.png"
echo "PROBE VERDICT printed above (expect: fresh false; stationary false; walk-only false; forward+sprint TRUE bound/reset, FALSE purged; w-up clears; dispatch not-dispatched-agent-route)"
echo "end state: screen=$(screen_now) sprinting=$(sprinting_now) pos=$(pos_now)"
