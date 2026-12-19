#!/usr/bin/env bash
# Gate probe for the perspectivepress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in perspectivepress-slice/gate-perspectivepress.log:
#   ctl state keys re-enumerated; NO camera/perspective field expected, and a
#     flattened before/after diff across a bound F5 tap (volatile excluded)
#     expected empty.
#   Idle pair hand-region diff (x[65%,100%] y[55%,100%], max-channel-diff>16)
#     expected <1000.
#   BOUND F5 tap (reset misc, screenshotkey=f2): hand diff >5000
#     (first-person -> third-person-back); vision hand+stone -> player body.
#   WIDGET-PURGED misc F5 tap (screenshotkey=unknown): hand diff <1000.
#   RESET F5 tap: hand diff >5000 again.
#   Dispatch (§17 method, key.togglePerspective while bound): verdict printed.
#   Camera cycle is 3-state (first -> back -> front -> first): bound sequence
#     taps 3x to restore first-person before the purged pair; reset sequence
#     taps 2 more times at the end to restore first-person.
#   No chat command between the two frames of any pair (chat shift contaminates).
# A measured pattern other than the expectations above is a result, not a
# probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/perspectivepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-ppprobe.XXXXXX")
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
widget_purge_pp() { # $1 category word; leaves screen=playing, status in $status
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
held_str() {
    ctl state | jq -r '.held | if . == null then "null" else "\(.item)x\(.count)" end'
}
state_diff_py() { # $1 before-json-file $2 after-json-file $3 label
    python3 - "$1" "$2" "$3" <<'PY'
import json, sys
def flatten(v, pre=""):
    out = {}
    if isinstance(v, dict):
        for k in sorted(v): out.update(flatten(v[k], f"{pre}.{k}" if pre else k))
    elif isinstance(v, list):
        for i, x in enumerate(v): out.update(flatten(x, f"{pre}[{i}]"))
    else:
        out[pre] = v
    return out
VOL = ("ticks", "time.", "time", "fps", "frames", "input", "swings", "uptime")
def vol(p): return any(p == v or p.startswith(v if v.endswith(".") else v + "[") or p.startswith(v + ".") for v in VOL)
a = flatten(json.load(open(sys.argv[1]))); b = flatten(json.load(open(sys.argv[2])))
diffs = [f"{p}: {a.get(p)!r} -> {b.get(p)!r}" for p in sorted(set(a) | set(b))
         if a.get(p) != b.get(p) and not vol(p)]
cam = [p for p in sorted(set(a) | set(b)) if any(s in p.lower() for s in ("camera", "perspective", "third", "first_person"))]
print(f"STATEDIFF {sys.argv[3]} cameraish_paths={cam} npaths={len(set(a)|set(b))} nonvolatile_diffs={diffs}")
PY
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/perspectivepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

cat > "$SCRATCH/pngdiff_pp.py" <<'PY'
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
hand = diff(A, B, w*65//100, w, h*55//100, h)   # pre-stated hand region
whole = diff(A, B, 0, w, 0, h)
sky = diff(A, B, 0, w//5, 0, h//5)
print(f"PPCOUNT {label} hand={hand} whole={whole} sky={sky} size={w}x{h}")
PY

say "launch perspectivepress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "camera-ish state paths (fresh): $(ctl state | jq -r '[paths(scalars) as $p | $p | join(".")] | map(select(test("camera|perspective|third|first_person"; "i"))) | join(",")')"
echo "player subkeys: $(ctl state | jq -c '.player | keys')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"

say "freeze daylight (printed reply; scene gauge is the sky diff either way)"
gr=$(ctl command "gamerule do_daylight_cycle false"); echo "gamerule do_daylight_cycle false reply: $gr"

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

say "rig held stone x1 (first-person hand surface)"
ctl give minecraft:stone 1 >/dev/null; ctl wait 5 >/dev/null
ctl select minecraft:stone >/dev/null; ctl wait 3 >/dev/null
h=$(held_str); echo "rigged held=$h state=$(ctl state | jq -c '{screen, selected, held}')"
[ "$h" = "minecraft:stonex1" ] || fail "stone rig did not leave held minecraft:stonex1 (held=$h)"

say "idle pair (noise floor): shot idle-a, shot idle-b, no tap between"
ctl screenshot "$EV/raw/pp-idle-a.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-idle-a.png"
ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/pp-idle-b.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-idle-b.png"
python3 "$SCRATCH/pngdiff_pp.py" idle-a-b "$EV/raw/pp-idle-a.png" "$EV/raw/pp-idle-b.png"

say "bound phase: reset misc (screenshotkey=f2), dispatch snapshot, F5 pair, restore first"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset misc wrongly touched key.attack: $reply"
case "$reply" in *perspectivekey=*|*camerakey=*) echo "NOTE: a perspective status token appeared: $reply";; *) echo "no perspective status token is exposed; screenshotkey carries the misc purge readback";; esac
ctl state > "$SCRATCH/state-bound-before.json"
snap=$(seen_last "f5 bound before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/pp-fresh-first.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-fresh-first.png"
ctl key f5 tap >/dev/null; ctl wait 5 >/dev/null
ctl state > "$SCRATCH/state-bound-after1.json"
ctl screenshot "$EV/raw/pp-bound-thirdback.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-bound-thirdback.png"
ctl key f5 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/pp-bound-thirdfront.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-bound-thirdfront.png"
ctl key f5 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/pp-bound-restored.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-bound-restored.png"
snap=$(seen_last "f5 bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f5-bound key.togglePerspective "$seen_b" "$last_b" "$seen_a" "$last_a"
state_diff_py "$SCRATCH/state-bound-before.json" "$SCRATCH/state-bound-after1.json" bound-tap1
python3 "$SCRATCH/pngdiff_pp.py" bound-first-thirdback "$EV/raw/pp-fresh-first.png" "$EV/raw/pp-bound-thirdback.png"
python3 "$SCRATCH/pngdiff_pp.py" bound-thirdback-thirdfront "$EV/raw/pp-bound-thirdback.png" "$EV/raw/pp-bound-thirdfront.png"
python3 "$SCRATCH/pngdiff_pp.py" bound-first-restored "$EV/raw/pp-fresh-first.png" "$EV/raw/pp-bound-restored.png"

say "purged phase: widget purge misc (screenshotkey=unknown), F5 tap pair"
widget_purge_pp misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "probe purge did not unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
case "$status" in *perspectivekey=*|*camerakey=*) echo "NOTE: a perspective status token appeared: $status";; *) echo "no perspective status token is exposed; screenshotkey carries the misc purge readback";; esac
ctl state > "$SCRATCH/state-purged-before.json"
snap=$(seen_last "f5 purged before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/pp-purged-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-purged-before.png"
ctl key f5 tap >/dev/null; ctl wait 5 >/dev/null
ctl state > "$SCRATCH/state-purged-after.json"
ctl screenshot "$EV/raw/pp-purged-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-purged-after.png"
snap=$(seen_last "f5 purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f5-purged key.togglePerspective "$seen_b" "$last_b" "$seen_a" "$last_a"
state_diff_py "$SCRATCH/state-purged-before.json" "$SCRATCH/state-purged-after.json" purged-tap
python3 "$SCRATCH/pngdiff_pp.py" purged-pair "$EV/raw/pp-purged-before.png" "$EV/raw/pp-purged-after.png"

say "reset phase: reset misc (screenshotkey=f2), F5 tap pair, restore first"
reply=$(line reset-category misc); echo "misc reset after purge: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot after purge: $reply"
snap=$(seen_last "f5 reset before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/pp-reset-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-reset-before.png"
ctl key f5 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/pp-reset-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/pp-reset-after.png"
ctl key f5 tap >/dev/null; ctl wait 3 >/dev/null
ctl key f5 tap >/dev/null; ctl wait 3 >/dev/null
snap=$(seen_last "f5 reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict f5-reset key.togglePerspective "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_pp.py" reset-pair "$EV/raw/pp-reset-before.png" "$EV/raw/pp-reset-after.png"
echo "PROBE VERDICT printed above (expect: no camera field; idle hand <1000; bound hand >5000; purged hand <1000; reset hand >5000; dispatch not-dispatched-agent-route)"
echo "end state: screen=$(screen_now) held=$(held_str) keys=$(ctl state | jq -r 'keys | join(",")')"
