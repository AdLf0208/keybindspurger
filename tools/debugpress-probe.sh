#!/usr/bin/env bash
# Countability + dispatch probe for the debugpress slice — evidence only.
# Adapted from guipress-probe2.sh (stable-position gate, no chat command between
# the two shots of a pair). Region/threshold stated pre-play in
# debugpress-slice/gate-debugpress.log: left overlay column x[0%,40%] y[0%,38%],
# max channel diff > 16. Prints DPCOUNT lines (region + top-strip comparison).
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-dpprobe.XXXXXX")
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
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/debugpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

cat > "$SCRATCH/pngdiffdp.py" <<'PY'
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
def diff(A, B, x0, x1, y0, y1, thr=16):
    wa, ha, ba, pa = A; wb, hb, bb, pb = B; n = 0
    for y in range(max(y0, 0), min(y1, ha, hb)):
        for x in range(max(x0, 0), min(x1, wa, wb)):
            i = (y*wa+x)*ba; j = (y*wb+x)*bb
            if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > thr: n += 1
    return n
label = sys.argv[1]; A = decode(sys.argv[2]); B = decode(sys.argv[3]); w, h = A[0], A[1]
region = diff(A, B, 0, w*40//100, 0, h*38//100)              # left overlay column (stated region)
topall = diff(A, B, 0, w, 0, h*38//100)                      # comparison: whole top strip
print(f"DPCOUNT {label} region={region} topall={topall} size={w}x{h}")
PY

say "launch debugpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null
echo "state keys: $(ctl state | jq -c 'keys')"
echo "state .debug before any f3: $(ctl state | jq -c '.debug') screen=$(screen_now)"
echo "ui while playing: $(ctl ui | jq -c '{widgets: (.widgets // [] | length)}')"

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
echo "stable at $(ctl state | jq -c '.player.position')"

say "F3 bound phase: reset debug, snapshot, shot A (off), f3 tap, shot B (on), f3 tap, shot C (off)"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
snap=$(seen_last "f3 bound before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/dp-A-off.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/dp-A-off.png"
ctl key f3 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/dp-B-on.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/dp-B-on.png"
ctl key f3 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/dp-C-off.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/dp-C-off.png"
snap=$(seen_last "f3 bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f3 key.debug.overlay "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiffdp.py" A-B "$EV/raw/dp-A-off.png" "$EV/raw/dp-B-on.png"
python3 "$SCRATCH/pngdiffdp.py" A-C "$EV/raw/dp-A-off.png" "$EV/raw/dp-C-off.png"

say "F3 purged phase: widget purge debug, snapshot, shot D, f3 tap, shot E"
widget_purge debug
has "$status" "debugkey=key.keyboard.unknown" || fail "debug probe purge did not unbind key.debug.overlay: $status"
snap=$(seen_last "f3 purged before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/dp-D-off.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/dp-D-off.png"
ctl key f3 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/dp-E-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/dp-E-after.png"
snap=$(seen_last "f3 purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f3-purged key.debug.overlay "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiffdp.py" D-E "$EV/raw/dp-D-off.png" "$EV/raw/dp-E-after.png"

say "F3 reset phase: reset debug, snapshot, shot F, f3 tap, shot G"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore after purge: $reply"
snap=$(seen_last "f3 reset before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/dp-F-off.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/dp-F-off.png"
ctl key f3 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/dp-G-on.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/dp-G-on.png"
snap=$(seen_last "f3 reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f3-reset key.debug.overlay "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiffdp.py" F-G "$EV/raw/dp-F-off.png" "$EV/raw/dp-G-on.png"
ctl key f3 tap >/dev/null; ctl wait 5 >/dev/null
echo "PROBE DONE (counts above)"
