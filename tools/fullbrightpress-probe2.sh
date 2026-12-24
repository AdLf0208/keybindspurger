#!/usr/bin/env bash
# Positive-control probe for the fullbright slice — evidence only, not shipped.
# Pre-stated in fullbright-slice/gate-fullbright.log: hand-edit the extras
# SWITCH `fullbright:true` (binding left unknown), relaunch the same folder,
# same pose (look 0 0): the screenshot brightness diff (central region,
# max-channel-diff >16) must exceed the switch-off idle-idle noise by a wide
# margin. This proves the brightness instrument discriminates; it does not
# prove the bind route. Prints FBCOUNT lines + PROBE2 VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/fullbright-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-fbprobe2.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
rm -f "$SOCK"; cd "$SCRATCH"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $* =="; }
extras_file() { echo "$SCRATCH/game/horizon-extras.txt"; }
extras_val() {
    local f; f=$(extras_file)
    [ -f "$f" ] || { echo "ABSENT"; return; }
    grep -m1 "^$1:" "$f" | cut -d: -f2- || echo "ABSENT($f)"
}
set_extras() {
    local f=$SCRATCH/game/horizon-extras.txt
    mkdir -p "$SCRATCH/game"
    python3 - "$f" "$1" "$2" <<'PYEOF'
import sys, os
path, key, val = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(path).read().splitlines() if os.path.exists(path) else []
out, done = [], False
for ln in lines:
    if ln.startswith(key + ":"):
        if not done: out.append(f"{key}:{val}"); done = True
    else: out.append(ln)
if not done: out.append(f"{key}:{val}")
open(path, "w").write("\n".join(out) + "\n")
print(f"extras edited: {key}:{val} -> {path}")
PYEOF
}
bright_diff() { # pure-python PNG decode (guipress-probe2 precedent; remote python3 has no PIL)
    python3 - "$1" "$2" <<'PYEOF'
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
wa, ha, ba, pa = decode(sys.argv[1]); wb, hb, bb, pb = decode(sys.argv[2])
w, h = wa, ha
x0, y0, x1, y1 = int(w*.25), int(h*.15), int(w*.85), int(h*.50)
n = 0; sa = sb = 0.0
for y in range(y0, y1):
    for x in range(x0, x1):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        ra, ga, baa = pa[i], pa[i+1], pa[i+2]; rb, gb, bbb = pb[j], pb[j+1], pb[j+2]
        if max(abs(ra-rb), abs(ga-gb), abs(baa-bbb)) > 16: n += 1
        sa += ra+ga+baa; sb += rb+gb+bbb
t = (x1-x0)*(y1-y0)
print(f"{n} {sa/t/3:.2f} {sb/t/3:.2f}")
PYEOF
}
bright_night() { # $1 A $2 B -> terrain band x[20%,80%] y[45%,85%] (gate addendum 2)
    python3 - "$1" "$2" <<'PYEOF'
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
wa, ha, ba, pa = decode(sys.argv[1]); wb, hb, bb, pb = decode(sys.argv[2])
w, h = wa, ha
x0, y0, x1, y1 = int(w*.20), int(h*.45), int(w*.80), int(h*.85)
n = 0; sa = sb = 0.0
for y in range(y0, y1):
    for x in range(x0, x1):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        ra, ga, baa = pa[i], pa[i+1], pa[i+2]; rb, gb, bbb = pb[j], pb[j+1], pb[j+2]
        if max(abs(ra-rb), abs(ga-gb), abs(baa-bbb)) > 16: n += 1
        sa += ra+ga+baa; sb += rb+gb+bbb
t = (x1-x0)*(y1-y0)
print(f"{n} {sa/t/3:.2f} {sb/t/3:.2f}")
PYEOF
}
launch_game() {
    rm -f "$SOCK"
    "$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
        --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
        || fail "the game did not launch"
    ctl wait-ready 180 >/dev/null || fail "the world never became ready"
    ctl look 0 0 >/dev/null; ctl wait 15 >/dev/null
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/fullbrightpress-probe2-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch positive-control world (switch off, default)"
launch_game
echo "extras switch/key: switch=$(extras_val fullbright) key=$(extras_val fullbrightKey)"
ctl screenshot "$EV/raw/fb2-off-a.png" >/dev/null 2>&1 || true
ctl wait 10 >/dev/null
ctl screenshot "$EV/raw/fb2-off-b.png" >/dev/null 2>&1 || true
idle=$(bright_diff "$EV/raw/fb2-off-a.png" "$EV/raw/fb2-off-b.png")
echo "FBCOUNT off-idle: [$idle]"
ctl quit >/dev/null 2>&1 || true; sleep 2

say "hand-edit extras switch fullbright:true, relaunch same folder (positive control)"
set_extras fullbright true
set_extras fullbrightKey key.keyboard.unknown
echo "extras after hand-edit: switch=$(extras_val fullbright) key=$(extras_val fullbrightKey)"
launch_game
echo "after relaunch: switch=$(extras_val fullbright) key=$(extras_val fullbrightKey)"
ctl screenshot "$EV/raw/fb2-on.png" >/dev/null 2>&1 || true
ctl wait 10 >/dev/null
ctl screenshot "$EV/raw/fb2-on-b.png" >/dev/null 2>&1 || true
onidle=$(bright_diff "$EV/raw/fb2-on.png" "$EV/raw/fb2-on-b.png")
toggle=$(bright_diff "$EV/raw/fb2-off-a.png" "$EV/raw/fb2-on.png")
echo "FBCOUNT on-idle: [$onidle]"
echo "FBCOUNT off-to-on: [$toggle]"

say "night rig (gate addendum 2): on-night pair (switch still true)"
ctl command "time set night" >/dev/null; ctl wait 20 >/dev/null; ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
ctl screenshot "$EV/raw/fb2-on-night-a.png" >/dev/null 2>&1 || true
ctl wait 10 >/dev/null
ctl screenshot "$EV/raw/fb2-on-night-b.png" >/dev/null 2>&1 || true
on_night_idle=$(bright_night "$EV/raw/fb2-on-night-a.png" "$EV/raw/fb2-on-night-b.png")
echo "FBCOUNT on-night-idle: [$on_night_idle] switch=$(extras_val fullbright)"
ctl quit >/dev/null 2>&1 || true; sleep 2

say "night rig: switch off, relaunch, off-night pair"
set_extras fullbright false
launch_game
ctl command "time set night" >/dev/null; ctl wait 20 >/dev/null; ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
ctl screenshot "$EV/raw/fb2-off-night-a.png" >/dev/null 2>&1 || true
ctl wait 10 >/dev/null
ctl screenshot "$EV/raw/fb2-off-night-b.png" >/dev/null 2>&1 || true
off_night_idle=$(bright_night "$EV/raw/fb2-off-night-a.png" "$EV/raw/fb2-off-night-b.png")
night_toggle=$(bright_night "$EV/raw/fb2-off-night-a.png" "$EV/raw/fb2-on-night-a.png")
echo "FBCOUNT off-night-idle: [$off_night_idle] switch=$(extras_val fullbright)"
echo "FBCOUNT night off-to-on: [$night_toggle]"

python3 - "$idle" "$toggle" "$off_night_idle" "$night_toggle" <<'PYEOF'
import sys
idle_c, idle_ma, idle_mb = sys.argv[1].split()
tog_c, tog_ma, tog_mb = sys.argv[2].split()
nidle_c, nidle_ma, nidle_mb = sys.argv[3].split()
ntog_c, ntog_ma, ntog_mb = sys.argv[4].split()
dmean = float(ntog_mb) - float(ntog_ma)
idle_dmean = abs(float(nidle_mb) - float(nidle_ma))
disc = dmean > 10.0 and dmean > 5 * max(idle_dmean, 0.1)
print(f"PROBE2 VERDICT night_instrument_discriminates={disc} night_idle_count={nidle_c} night_idle_dmean={idle_dmean:.2f} night_toggle_count={ntog_c} night_toggle_dmean={dmean:+.2f} means {ntog_ma}->{ntog_mb} (day: idle_count={idle_c} toggle_count={tog_c} day_dmean={float(tog_mb)-float(tog_ma):+.2f} — noon does not discriminate, gate addendum 2)")
print("PROBE2 DONE night brightness instrument discriminates the switch (positive control holds at night)" if disc
      else "PROBE2 DONE night instrument did NOT discriminate either — brightness not countable in this rig; extras line remains the counted surface")
PYEOF
