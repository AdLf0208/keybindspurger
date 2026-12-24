#!/usr/bin/env bash
# Gate probe for the sneakpress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in sneakpress-slice/gate-sneakpress.log:
#   ctl state keys + player subkeys re-enumerated; .player.sneaking expected
#     present (state_value, agent/mod.rs:559), fresh false.
#   BOUND (reset movement, jumpkey=space): lshift tap -> sneaking false after
#     (down+up inside one ctl call); second tap -> false (no agent-route
#     toggle latch); lshift down -> sneaking TRUE while held; dotted-name
#     key.keyboard.left.shift down -> TRUE while held; lshift up -> FALSE.
#   WIDGET-PURGED movement (jumpkey=unknown): lshift down -> sneaking FALSE.
#   RESET: lshift down -> TRUE again; up -> false.
#   Dispatch (§17 method, key.sneak while bound): verdict printed.
#   No chat command between a before/held screenshot pair.
# A measured pattern other than the expectations above is a result, not a
# probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/sneakpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-sneakprobe.XXXXXX")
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
sneaking_now() { ctl state | jq -r '.player.sneaking // "ABSENT"'; }
eye_now() { ctl state | jq -r '.player.eye[1] // "ABSENT"'; }
pos_now() { ctl state | jq -c '.player.position'; }
widget_purge_sneak() { # $1 category word; leaves screen=playing, status in $status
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
assert_no_sneak_token() { # $1 status $2 phase
    case "$1" in *sneakkey=*) echo "NOTE($2): a sneak status token appeared: $1";; *) echo "no sneak status token is exposed ($2); jumpkey carries the movement purge readback";; esac
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/sneakpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

cat > "$SCRATCH/pngdiff_sneak.py" <<'PY'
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
hand = diff(A, B, w*65//100, w, h*55//100, h)   # §30 fallback hand region
whole = diff(A, B, 0, w, 0, h)
print(f"SNCOUNT {label} hand={hand} whole={whole} size={w}x{h}")
PY

say "launch sneakpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "player subkeys: $(ctl state | jq -c '.player | keys')"
echo "player object (fresh): $(ctl state | jq -c '.player')"
echo "sneaking-ish flattened paths (fresh): $(ctl state | jq -r '[paths(scalars) as $p | $p | join(".")] | map(select(test("sneak"; "i"))) | join(",")')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"
echo "fresh sneaking=$(sneaking_now) eye=$(eye_now) pos=$(pos_now)"
echo "scratch options.txt toggleCrouch line: $(grep -i 'toggleCrouch' "$SCRATCH/game/options.txt" 2>/dev/null || echo '(no line)')"

say "idle pair (noise floor + field stability): two reads, then shot pair"
echo "idle read1 sneaking=$(sneaking_now) eye=$(eye_now)"
ctl wait 5 >/dev/null
echo "idle read2 sneaking=$(sneaking_now) eye=$(eye_now)"
ctl screenshot "$EV/raw/sp-idle-a.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-idle-a.png"
ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/sp-idle-b.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-idle-b.png"
python3 "$SCRATCH/pngdiff_sneak.py" idle-a-b "$EV/raw/sp-idle-a.png" "$EV/raw/sp-idle-b.png"

say "bound phase: reset movement (jumpkey=space), dispatch snapshot, tap/tap, holds by both names, up"
reply=$(line reset-category movement); echo "movement reset: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset movement wrongly touched key.attack: $reply"
assert_no_sneak_token "$reply" "bound"
snap=$(seen_last "sneak bound before"); read -r seen_b last_b <<< "$snap"
base_eye=$(eye_now); echo "bound baseline sneaking=$(sneaking_now) eye=$base_eye pos=$(pos_now) screen=$(screen_now)"
ctl screenshot "$EV/raw/sp-bound-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-bound-before.png"
ctl key lshift tap >/dev/null; ctl wait 5 >/dev/null
echo "bound TAP1: sneaking=$(sneaking_now) eye=$(eye_now) (expect false: down+up inside one ctl call)"
ctl key lshift tap >/dev/null; ctl wait 5 >/dev/null
echo "bound TAP2: sneaking=$(sneaking_now) eye=$(eye_now) (expect false: no agent-route toggle latch)"
ctl key lshift down >/dev/null; ctl wait 5 >/dev/null
echo "bound HOLD lshift down: sneaking=$(sneaking_now) eye=$(eye_now) (expect true while held) baseline-eye=$base_eye"
ctl screenshot "$EV/raw/sp-bound-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-bound-held.png"
ctl key lshift up >/dev/null; ctl wait 5 >/dev/null
echo "bound after lshift up: sneaking=$(sneaking_now) eye=$(eye_now) (expect false: release closes)"
ctl key key.keyboard.left.shift down >/dev/null; ctl wait 5 >/dev/null
echo "bound HOLD dotted-name down: sneaking=$(sneaking_now) eye=$(eye_now) (expect true while held)"
ctl key key.keyboard.left.shift up >/dev/null; ctl wait 5 >/dev/null
echo "bound after dotted-name up: sneaking=$(sneaking_now) eye=$(eye_now) (expect false)"
ctl key shift down >/dev/null; ctl wait 5 >/dev/null
echo "bound HOLD alias 'shift' down: sneaking=$(sneaking_now) eye=$(eye_now) (expect true while held)"
ctl key shift up >/dev/null; ctl wait 5 >/dev/null
echo "bound after alias up: sneaking=$(sneaking_now) eye=$(eye_now) (expect false)"
snap=$(seen_last "sneak bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sneak-bound key.sneak "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_sneak.py" bound-before-held "$EV/raw/sp-bound-before.png" "$EV/raw/sp-bound-held.png"

say "purged phase: widget purge movement (jumpkey=unknown), lshift hold pair"
widget_purge_sneak movement
has "$status" "jumpkey=key.keyboard.unknown" || fail "probe purge did not unbind key.jump: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
assert_no_sneak_token "$status" "purged"
snap=$(seen_last "sneak purged before"); read -r seen_b last_b <<< "$snap"
echo "purged baseline sneaking=$(sneaking_now) eye=$(eye_now) (expect false / baseline-eye)"
ctl screenshot "$EV/raw/sp-purged-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-purged-before.png"
ctl key lshift down >/dev/null; ctl wait 5 >/dev/null
echo "purged HOLD lshift down: sneaking=$(sneaking_now) eye=$(eye_now) (expect false)"
ctl screenshot "$EV/raw/sp-purged-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-purged-held.png"
ctl key lshift up >/dev/null; ctl wait 5 >/dev/null
echo "purged after lshift up: sneaking=$(sneaking_now) eye=$(eye_now) (expect false)"
snap=$(seen_last "sneak purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sneak-purged key.sneak "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_sneak.py" purged-before-held "$EV/raw/sp-purged-before.png" "$EV/raw/sp-purged-held.png"

say "reset phase: reset movement (jumpkey=space), lshift hold pair"
reply=$(line reset-category movement); echo "movement reset after purge: $reply"
has "$reply" "jumpkey=key.keyboard.space" || fail "reset movement did not restore key.jump after purge: $reply"
snap=$(seen_last "sneak reset before"); read -r seen_b last_b <<< "$snap"
echo "reset baseline sneaking=$(sneaking_now) eye=$(eye_now)"
ctl screenshot "$EV/raw/sp-reset-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-reset-before.png"
ctl key lshift down >/dev/null; ctl wait 5 >/dev/null
echo "reset HOLD lshift down: sneaking=$(sneaking_now) eye=$(eye_now) (expect true while held)"
ctl screenshot "$EV/raw/sp-reset-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/sp-reset-held.png"
ctl key lshift up >/dev/null; ctl wait 5 >/dev/null
echo "reset after lshift up: sneaking=$(sneaking_now) eye=$(eye_now) (expect false)"
snap=$(seen_last "sneak reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict sneak-reset key.sneak "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_sneak.py" reset-before-held "$EV/raw/sp-reset-before.png" "$EV/raw/sp-reset-held.png"
echo "PROBE VERDICT printed above (expect: fresh false; taps false; holds true bound/reset; purged hold false; ups false; dispatch not-dispatched-agent-route)"
echo "end state: screen=$(screen_now) sneaking=$(sneaking_now) pos=$(pos_now)"
