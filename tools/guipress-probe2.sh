#!/usr/bin/env bash
# Stabilized countability probe (v2) for the guipress slice — evidence only.
# Fixes probe1's two contaminants, measured there: (1) the player was still falling
# between early shots, (2) a /keybindspurger status chat line between a screenshot
# pair shifts the whole chat history. Here: a stable-position gate first, and no
# chat command between the two shots of any pair. Prints GPCOUNT2 lines.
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-probe2.XXXXXX")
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
widget_purge() {
    line open >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] || fail "open did not reopen mod screen for $1 probe2 purge (screen=$(screen_now))"
    ui=$(ctl ui)
    leg_cat_id=$(echo "$ui" | jq -r --arg t "$1" '.widgets[] | select(.label == $t) | .id' | head -1)
    leg_purge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
    [ -n "$leg_cat_id" ] && [ -n "$leg_purge_id" ] || fail "a $1 probe2 widget id was missing"
    ctl click "$leg_cat_id" >/dev/null; ctl wait 3 >/dev/null
    ctl click "$leg_purge_id" >/dev/null; ctl wait 3 >/dev/null
    status=$(line status); echo "status after the $1 probe2 widget purge: $status"
    ctl wait 3 >/dev/null; ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = playing ] || fail "Escape did not close mod screen after $1 probe2 purge (screen=$(screen_now))"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/probe2-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

cat > "$SCRATCH/pngdiff2.py" <<'PY'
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
            if pa[i:i+ba] != pb[j:j+bb]: n += 1
    return n
label = sys.argv[1]; A = decode(sys.argv[2]); B = decode(sys.argv[3]); w, h = A[0], A[1]
strip = diff(A, B, w*3//10, w*7//10, h*9//10, h)          # probe1 strip (comparison)
tight = diff(A, B, w*29//100, w*71//100, h*37//40, h)     # hotbar box only, below chat
sky = diff(A, B, 0, w//5, 0, h//5)                        # scene-noise gauge (clouds)
print(f"GPCOUNT2 {label} tight={tight} strip={strip} sky={sky} size={w}x{h}")
PY

say "launch probe2 world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null
echo "player object schema (first read): $(ctl state | jq -c '.player')"
echo "state keys: $(ctl state | jq -c 'keys')"
gr=$(ctl command "gamerule do_daylight_cycle" 2>&1); echo "gamerule do_daylight_cycle query: $gr"
ctl command "gamerule do_daylight_cycle false" >/dev/null 2>&1 || true
gr2=$(ctl command "gamerule do_daylight_cycle" 2>&1); echo "gamerule do_daylight_cycle after set false: $gr2"

say "stable-position gate: position identical across two reads 20 ticks apart"
stable=0
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    p1=$(ctl state | jq -c '.player.position')
    ctl wait 20 >/dev/null
    p2=$(ctl state | jq -c '.player.position')
    echo "stability try $i: $p1 -> $p2"
    if [ "$p1" = "$p2" ]; then stable=1; break; fi
done
[ "$stable" = 1 ] || fail "player position never stabilized"
ctl look 0 0 >/dev/null; ctl wait 5 >/dev/null
echo "stable at $(ctl state | jq -c '.player.position') yaw/pitch keys: $(ctl state | jq -c '{screen, selected}')"

say "F1 bound pair: snapshot, shot A, f1 tap, shot B, f1 tap, shot C (no chat between pair shots)"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
snap=$(seen_last "f1 bound before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/g2-A-visible.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/g2-A-visible.png"
ctl key f1 tap >/dev/null; ctl wait 3 >/dev/null
ctl screenshot "$EV/raw/g2-B-hidden.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/g2-B-hidden.png"
ctl key f1 tap >/dev/null; ctl wait 3 >/dev/null
ctl screenshot "$EV/raw/g2-C-visible.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/g2-C-visible.png"
snap=$(seen_last "f1 bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f1 key.toggleGui "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff2.py" A-B "$EV/raw/g2-A-visible.png" "$EV/raw/g2-B-hidden.png"
python3 "$SCRATCH/pngdiff2.py" A-C "$EV/raw/g2-A-visible.png" "$EV/raw/g2-C-visible.png"

say "F1 purged pair: widget purge misc, snapshot, shot D, f1 tap, shot E"
widget_purge misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "misc probe2 purge did not unbind key.screenshot: $status"
snap=$(seen_last "f1 purged before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/g2-D-visible.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/g2-D-visible.png"
ctl key f1 tap >/dev/null; ctl wait 3 >/dev/null
ctl screenshot "$EV/raw/g2-E-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/g2-E-after.png"
snap=$(seen_last "f1 purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f1-purged key.toggleGui "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff2.py" D-E "$EV/raw/g2-D-visible.png" "$EV/raw/g2-E-after.png"

say "F1 reset pair: reset misc, snapshot, shot F, f1 tap, shot G"
reply=$(line reset-category misc); echo "misc reset after purge: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore after purge: $reply"
snap=$(seen_last "f1 reset before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/g2-F-visible.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/g2-F-visible.png"
ctl key f1 tap >/dev/null; ctl wait 3 >/dev/null
ctl screenshot "$EV/raw/g2-G-hidden.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/g2-G-hidden.png"
snap=$(seen_last "f1 reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f1-reset key.toggleGui "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff2.py" F-G "$EV/raw/g2-F-visible.png" "$EV/raw/g2-G-hidden.png"
ctl key f1 tap >/dev/null; ctl wait 3 >/dev/null
echo "PROBE2 DONE (counts above)"
