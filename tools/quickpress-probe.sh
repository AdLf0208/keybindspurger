#!/usr/bin/env bash
# Gate probe for the quickpress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in quickpress-slice/gate-quickpress.log:
#   P0 PLAIN RIG bound G tap: screen playing, dialog.open null, centre diff
#     <1000 (vanilla quick_actions tag is empty -> has_quick_actions false).
#   P1 RIGGED bound G tap (world datapack adds test:quickpress to the
#     minecraft:quick_actions tag; /datapack enable + /reload, relaunch
#     fallback): screen exactly "dialog", dialog.open carries "QuickPress
#     Rig", centre diff >5000; Esc -> playing.
#   P2 WIDGET-PURGED misc G tap (screenshotkey=key.keyboard.unknown): screen
#     playing, dialog.open null, centre diff <1000.
#   P3 RESET G tap: screen "dialog" again, centre diff >5000.
#   Idle pair centre diff <1000. Dispatch (§17 method): seen/last snapshots
#     around every bound press, verdict printed.
#   No chat command between the two frames of any pair (snapshot before the
#     before-frame, after the after-frame).
# A measured pattern other than the expectations above is a result, not a
# probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/quickpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-qpprobe.XXXXXX")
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
dialog_open_now() { ctl state | jq -c '.dialog.open // null'; }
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
widget_purge_qp() { # $1 category word; leaves screen=playing, status in $status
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
msg_count() { ctl messages 25 | jq -r '.chat[]' | wc -l; }
close_dialog_if_open() { # Esc up to 2x; prints resulting screen
    local i
    for i in 1 2; do
        [ "$(screen_now)" = dialog ] || break
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
        echo "after Esc try $i: screen=$(screen_now) dialog.open=$(dialog_open_now)"
    done
    echo "close attempt end: screen=$(screen_now) dialog.open=$(dialog_open_now) ui=$(ctl ui | jq -c '{n:(.widgets|length)}')"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/quickpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

cat > "$SCRATCH/pngdiff_qp.py" <<'PY'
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
centre = diff(A, B, w*20//100, w*80//100, h*20//100, h*80//100)   # pre-stated dialog region
whole = diff(A, B, 0, w, 0, h)
print(f"QPCOUNT {label} centre={centre} whole={whole} size={w}x{h}")
PY

launch_world() { # $1 label
    say "launch quickpress probe world ($1)"
    "$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
        --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
        || fail "the game did not launch ($1)"
    ctl wait-ready 180 >/dev/null || fail "the world never became ready ($1)"
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
}

launch_world plain
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "dialog field fresh: $(ctl state | jq -c '.dialog')"
echo "ctl ui while playing: $(ctl ui | jq -c '{n: (.widgets | length), widgets}')"

say "idle pair (noise floor): shot idle-a, shot idle-b, no tap between"
ctl screenshot "$EV/raw/qp-idle-a.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-idle-a.png"
ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/qp-idle-b.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-idle-b.png"
python3 "$SCRATCH/pngdiff_qp.py" idle-a-b "$EV/raw/qp-idle-a.png" "$EV/raw/qp-idle-b.png"

say "P0 PLAIN RIG bound phase: reset misc (screenshotkey=f2), dispatch snapshot, G tap pair"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset misc wrongly touched key.attack: $reply"
case "$reply" in *quickkey=*|*quickActionskey=*) echo "NOTE: a quickActions status token appeared: $reply";; *) echo "no quickActions status token is exposed; screenshotkey carries the misc purge readback";; esac
echo "messages before P0 tap: $(msg_count)"
snap=$(seen_last "g plain bound before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/qp-plain-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-plain-before.png"
ctl key g tap >/dev/null; ctl wait 5 >/dev/null
p0_screen=$(screen_now); p0_dialog=$(dialog_open_now)
echo "P0 after bound G tap (plain rig): screen=$p0_screen dialog.open=$p0_dialog messages=$(msg_count)"
ctl screenshot "$EV/raw/qp-plain-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-plain-after.png"
close_dialog_if_open
snap=$(seen_last "g plain bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict g-plain key.quickActions "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_qp.py" plain-bound "$EV/raw/qp-plain-before.png" "$EV/raw/qp-plain-after.png"
echo "FACTS P0 plain: screen=$p0_screen dialog.open=$p0_dialog"

say "rig: write world datapack quickpress (one notice dialog into the minecraft:quick_actions tag)"
WORLD_DIR=$(find "$SCRATCH/game/saves" -maxdepth 1 -mindepth 1 -type d -name 'KeybindsPurgerE2E' | head -1)
[ -n "$WORLD_DIR" ] || { echo "saves listing:"; ls -R "$SCRATCH/game/saves" 2>/dev/null | head -40; fail "world dir KeybindsPurgerE2E not found under saves"; }
echo "world dir: $WORLD_DIR"
PK="$WORLD_DIR/datapacks/quickpress"
mkdir -p "$PK/data/test/dialog" "$PK/data/minecraft/tags/dialog"
printf '%s\n' '{"pack":{"description":"quickpress rig"}}' > "$PK/pack.mcmeta"
printf '%s\n' '{"type":"minecraft:notice","title":"QuickPress Rig"}' > "$PK/data/test/dialog/quickpress.json"
printf '%s\n' '{"values":["test:quickpress"]}' > "$PK/data/minecraft/tags/dialog/quick_actions.json"
echo "datapack files written:"; find "$PK" -type f | sort; cat "$PK/data/test/dialog/quickpress.json"; cat "$PK/data/minecraft/tags/dialog/quick_actions.json"
if [ -f "$WORLD_DIR/datapacks.json" ]; then echo "datapacks.json before: $(cat "$WORLD_DIR/datapacks.json")"; else echo "datapacks.json before: <absent>"; fi
en_reply=$(ctl command 'datapack enable "file/quickpress"'); echo "datapack enable reply: $en_reply"
ctl wait 5 >/dev/null
echo "datapacks.json after enable: $(cat "$WORLD_DIR/datapacks.json" 2>/dev/null || echo '<absent>')"
re_reply=$(ctl command "reload"); echo "reload reply: $re_reply"
ctl wait 20 >/dev/null
echo "after reload: screen=$(screen_now) dialog=$(ctl state | jq -c '.dialog')"
echo "datapack list reply: $(ctl command "datapack list")"
ctl wait 5 >/dev/null
say "positive control: /dialog show @s test:quickpress (registry+parse health, independent of the G binding)"
ctl command "dialog show @s test:quickpress" >/dev/null; ctl wait 5 >/dev/null
echo "CONTROL after dialog show: screen=$(screen_now) dialog.open=$(dialog_open_now) ui=$(ctl ui | jq -c '{n:(.widgets|length), widgets}')"
ctl screenshot "$EV/raw/qp-control-dialog.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-control-dialog.png"
close_dialog_if_open
echo "FACTS CONTROL dialog-show: screen=$(screen_now) dialog.open=$(dialog_open_now)"

say "P1 RIGGED bound phase (reload route): dispatch snapshot, G tap pair, Esc close"
reply=$(line reset-category misc); echo "misc reset (rigged): $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot (rigged): $reply"
echo "messages before P1 tap: $(msg_count)"
snap=$(seen_last "g rigged bound before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/qp-rigged-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-rigged-before.png"
ctl key g tap >/dev/null; ctl wait 5 >/dev/null
p1_screen=$(screen_now); p1_dialog=$(dialog_open_now)
echo "P1 after bound G tap (reload route): screen=$p1_screen dialog.open=$p1_dialog messages=$(msg_count)"
echo "P1 ctl ui while dialog (if open): $(ctl ui | jq -c '{n:(.widgets|length), widgets}')"
ctl screenshot "$EV/raw/qp-rigged-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-rigged-after.png"
close_dialog_if_open
snap=$(seen_last "g rigged bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict g-rigged key.quickActions "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_qp.py" rigged-bound-reload "$EV/raw/qp-rigged-before.png" "$EV/raw/qp-rigged-after.png"
p1_centre=$(python3 "$SCRATCH/pngdiff_qp.py" rigged-bound-reload-x "$EV/raw/qp-rigged-before.png" "$EV/raw/qp-rigged-after.png")
echo "FACTS P1 reload-route: screen=$p1_screen dialog.open=$p1_dialog count=$p1_centre"

if [ "$p1_screen" != dialog ]; then
    say "P1 fallback RELAUNCH route: quit, relaunch same folder, G tap pair again"
    ctl quit >/dev/null 2>&1 || true; sleep 2
    launch_world relaunch
    reply=$(line reset-category misc); echo "misc reset (relaunched): $reply"
    snap=$(seen_last "g relaunched bound before"); read -r seen_b last_b <<< "$snap"
    ctl screenshot "$EV/raw/qp-relaunch-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-relaunch-before.png"
    ctl key g tap >/dev/null; ctl wait 5 >/dev/null
    p1_screen=$(screen_now); p1_dialog=$(dialog_open_now)
    echo "P1 after bound G tap (relaunch route): screen=$p1_screen dialog.open=$p1_dialog messages=$(msg_count)"
    echo "P1 ctl ui while dialog (if open): $(ctl ui | jq -c '{n:(.widgets|length), widgets}')"
    ctl screenshot "$EV/raw/qp-relaunch-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-relaunch-after.png"
    close_dialog_if_open
    snap=$(seen_last "g relaunched bound after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict g-relaunched key.quickActions "$seen_b" "$last_b" "$seen_a" "$last_a"
    python3 "$SCRATCH/pngdiff_qp.py" rigged-bound-relaunch "$EV/raw/qp-relaunch-before.png" "$EV/raw/qp-relaunch-after.png"
    echo "FACTS P1 relaunch-route: screen=$p1_screen dialog.open=$p1_dialog"
fi

say "P2 purged phase: widget purge misc (screenshotkey=unknown), G tap pair"
widget_purge_qp misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "probe purge did not unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
case "$status" in *quickkey=*|*quickActionskey=*) echo "NOTE: a quickActions status token appeared: $status";; *) echo "no quickActions status token is exposed; screenshotkey carries the misc purge readback";; esac
echo "messages before P2 tap: $(msg_count)"
snap=$(seen_last "g purged before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/qp-purged-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-purged-before.png"
ctl key g tap >/dev/null; ctl wait 5 >/dev/null
p2_screen=$(screen_now); p2_dialog=$(dialog_open_now)
echo "P2 after purged G tap: screen=$p2_screen dialog.open=$p2_dialog messages=$(msg_count)"
ctl screenshot "$EV/raw/qp-purged-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-purged-after.png"
close_dialog_if_open
snap=$(seen_last "g purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict g-purged key.quickActions "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_qp.py" rigged-purged "$EV/raw/qp-purged-before.png" "$EV/raw/qp-purged-after.png"
echo "FACTS P2 purged: screen=$p2_screen dialog.open=$p2_dialog"

say "P3 reset phase: reset misc (screenshotkey=f2), G tap pair, Esc close"
reply=$(line reset-category misc); echo "misc reset after purge: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot after purge: $reply"
snap=$(seen_last "g reset before"); read -r seen_b last_b <<< "$snap"
ctl screenshot "$EV/raw/qp-reset-before.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-reset-before.png"
ctl key g tap >/dev/null; ctl wait 5 >/dev/null
p3_screen=$(screen_now); p3_dialog=$(dialog_open_now)
echo "P3 after reset G tap: screen=$p3_screen dialog.open=$p3_dialog messages=$(msg_count)"
echo "P3 ctl ui while dialog (if open): $(ctl ui | jq -c '{n:(.widgets|length), widgets}')"
ctl screenshot "$EV/raw/qp-reset-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/qp-reset-after.png"
close_dialog_if_open
snap=$(seen_last "g reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict g-reset key.quickActions "$seen_b" "$last_b" "$seen_a" "$last_a"
python3 "$SCRATCH/pngdiff_qp.py" rigged-reset "$EV/raw/qp-reset-before.png" "$EV/raw/qp-reset-after.png"
echo "FACTS P3 reset: screen=$p3_screen dialog.open=$p3_dialog"
echo "PROBE VERDICT printed above (expect per gate log: P0 playing/null/<1000; P1 dialog/QuickPress Rig/>5000; P2 playing/null/<1000; P3 dialog/>5000; dispatch not-dispatched-agent-route)"
echo "end state: screen=$(screen_now) dialog=$(ctl state | jq -c '.dialog')"
