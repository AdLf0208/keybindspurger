#!/usr/bin/env bash
# Countability/dispatch probe for the playerlistpress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in playerlistpress-slice/gate-playerlistpress.log:
#   tap pair ~= idle (<500); bound hold pair large (>1500); purged hold ~= idle;
#   reset hold large; dispatch verdict printed per phase (§17 method).
# Rig: scoreboard list objective (code-named local-world route), no LAN guest.
# Prints PLCOUNT lines + PROBE VERDICT. A measured pattern other than the
# expectations above is a result (blocked gap), not a probe failure.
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-plprobe.XXXXXX")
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
top_center_diff() { # $1 $2 PNG paths; counted differing pixels x[30%,70%] y[0%,12%], max-channel-diff > 16
    python3 - "$1" "$2" <<'PY'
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
A = decode(sys.argv[1]); B = decode(sys.argv[2]); w, h = A[0], A[1]
wa, ha, ba, pa = A; wb, hb, bb, pb = B; n = 0
for y in range(0, min(h*12//100, hb)):
    for x in range(w*30//100, min(w*70//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
hold_phase() { # $1 label (bound|purged|reset): before shot, tab down, held shot, tab up, released shot
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
    snap=$(seen_last "tab-$1 before"); read -r seen_b last_b <<< "$snap"
    echo "state before $1 hold: $(ctl state | jq -c '{screen, gamemode, selected}')"
    ctl screenshot "$EV/raw/pl-$1-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/pl-$1-before.png"
    ctl key tab down >/dev/null; ctl wait 5 >/dev/null
    echo "state while $1 held: $(ctl state | jq -c '{screen, gamemode, selected}')"
    ctl screenshot "$EV/raw/pl-$1-held.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/pl-$1-held.png"
    ctl key tab up >/dev/null; ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/pl-$1-released.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/pl-$1-released.png"
    snap=$(seen_last "tab-$1 after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "tab-$1" key.playerlist "$seen_b" "$last_b" "$seen_a" "$last_a"
    d_held=$(top_center_diff "$EV/raw/pl-$1-before.png" "$EV/raw/pl-$1-held.png")
    d_rel=$(top_center_diff "$EV/raw/pl-$1-held.png" "$EV/raw/pl-$1-released.png")
    echo "PLCOUNT $1 hold top-centre diff (before vs held) = $d_held ; held-vs-released = $d_rel"
    eval "pl_${1}_diff=$d_held"; eval "pl_${1}_rel_diff=$d_rel"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/playerlistpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch playerlistpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"

say "rig: reset multiplayer, then the list-objective scoreboard route"
reply=$(line reset-category multiplayer); echo "multiplayer reset: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset multiplayer did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset multiplayer wrongly touched key.attack: $reply"
echo "ctl command add: $(ctl command 'scoreboard objectives add pllist dummy' 2>&1)"
ctl wait 5 >/dev/null
echo "ctl command setdisplay: $(ctl command 'scoreboard objectives setdisplay list pllist' 2>&1)"
ctl wait 5 >/dev/null
echo "messages after scoreboard setup:"; ctl messages 12 | jq -r '.chat[]' | tail -6
echo "ctl command list: $(ctl command 'scoreboard objectives list' 2>&1)"
ctl wait 5 >/dev/null
echo "messages after objectives list:"; ctl messages 12 | jq -r '.chat[]' | tail -6

say "idle-idle noise floor (no press between the pair)"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
ctl screenshot "$EV/raw/pl-idle-a.png" >/dev/null 2>&1 || true
ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/pl-idle-b.png" >/dev/null 2>&1 || true
idle_diff=$(top_center_diff "$EV/raw/pl-idle-a.png" "$EV/raw/pl-idle-b.png")
echo "PLCOUNT idle-idle top-centre diff = $idle_diff (expect <500)"

say "tap semantics: before shot, ctl key tab tap, after shot"
ctl screenshot "$EV/raw/pl-tap-before.png" >/dev/null 2>&1 || true
ctl key tab tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/pl-tap-after.png" >/dev/null 2>&1 || true
tap_diff=$(top_center_diff "$EV/raw/pl-tap-before.png" "$EV/raw/pl-tap-after.png")
echo "PLCOUNT tap top-centre diff (before vs after tap returns) = $tap_diff (expect ~= idle)"

say "bound hold phase: reset multiplayer held, tab down"
hold_phase bound

say "purged hold phase: widget purge multiplayer, chatkey readback, tab down"
widget_purge multiplayer
has "$status" "chatkey=key.keyboard.unknown" || fail "probe purge did not unbind key.chat: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
hold_phase purged

say "reset hold phase: reset multiplayer, tab down"
reply=$(line reset-category multiplayer); echo "multiplayer reset after purge: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset after purge did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset after purge wrongly touched key.attack: $reply"
hold_phase reset

bound_ok=0; [ "${pl_bound_diff:-0}" -gt 1500 ] 2>/dev/null && bound_ok=1
purged_small_ok=0; [ "${pl_purged_diff:-999999}" -lt 500 ] 2>/dev/null && purged_small_ok=1
reset_ok=0; [ "${pl_reset_diff:-0}" -gt 1500 ] 2>/dev/null && reset_ok=1
idle_ok=0; [ "${idle_diff:-999999}" -lt 500 ] 2>/dev/null && idle_ok=1
tap_small_ok=0; [ "${tap_diff:-999999}" -lt 500 ] 2>/dev/null && tap_small_ok=1
echo "PROBE VERDICT idle_small=$idle_ok tap_small=$tap_small_ok bound_large=$bound_ok purged_small=$purged_small_ok reset_large=$reset_ok bound_diff=${pl_bound_diff:-?} purged_diff=${pl_purged_diff:-?} reset_diff=${pl_reset_diff:-?} idle_diff=$idle_diff tap_diff=$tap_diff"
if [ "$bound_ok" = 1 ] && [ "$purged_small_ok" = 1 ] && [ "$reset_ok" = 1 ]; then
    echo "PROBE DONE Tab hold is countable via the top-centre screenshot diff on the list-objective rig"
else
    echo "PROBE DONE Tab hold does NOT measure as stated — blocked gap above; read PLCOUNT lines"
fi
