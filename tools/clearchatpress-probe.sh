#!/usr/bin/env bash
# Gate probe for the clearchatpress slice (key.debug.clearChat, F3+D chord) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# clearchatpress-slice/gate-clearchatpress.log:
#   seed N=4 marker lines; bound chord O1 (f3 down, d tap, f3 up) clears the
#     flipping surface to 0 exact, position bit-identical;
#   O2 d-alone tap (no F3) -> no clear; O3 (f3 down, d down held, d up, f3 up)
#     -> clear with position bit-identical despite held D;
#   O4 dotted key.keyboard.d under held f3 -> clear;
#   D-hold alone (no F3) -> position advances if terrain allows (recorded);
#   widget-purged debug (debugkey=unknown) O1 seeded -> counts unchanged exact;
#   reset debug -> O1 clears again. Dispatch snapshots seen/last per phase (§17).
# Surfaces recorded per phase: A marker-in-.chat, B marker-in-.styled,
# C len(.chat), D len(.styled), pos, overlay diff, chat-region diff.
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints CCPCOUNT lines + PROBE VERDICT; counters name carriers only.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/clearchatpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-ccpprobe.XXXXXX")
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
count_tok() { echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2; }
pos_now() { ctl state | jq -r '.player.position | @csv'; }
MARKER=CCSEEDCLEARCHAT
counts_now() { # prints "A B C D": marker-in-.chat, marker-in-.styled, len(.chat), len(.styled)
    ctl messages 50 | jq -r --arg m "$MARKER" '
      ([.chat[] | select(contains($m))] | length) as $a
      | ([.styled[] | select(tostring | contains($m))] | length) as $b
      | "\($a) \($b) \(.chat | length) \(.styled | length)"'
}
opt_get() { ctl options-get key_key.debug.clearChat | jq -r '.options["key_key.debug.clearChat"].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.clearChat:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.clearChat" ]; then
        echo "dispatch $1 (key.debug.clearChat): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.clearChat): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
png_diff_region() { # $1 $2 x0% x1% y0% y1% ; thr>16 counted pixels (stdlib decoder, e2e.sh shape)
    python3 - "$1" "$2" "$3" "$4" "$5" "$6" <<'PY'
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
                a = row[i-bpp] if i >= bpp else 0
                b = prev[i]; c = prev[i-bpp] if i >= bpp else 0
                pp = a + b - c
                pa = abs(pp-a); pb = abs(pp-b); pc = abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
        out[y*stride:(y+1)*stride] = row; prev = row
    return w, h, bpp, bytes(out)
A = decode(sys.argv[1]); B = decode(sys.argv[2]); w, h = A[0], A[1]
wa, ha, ba, pa = A; wb, hb, bb, pb = B
x0, x1, y0, y1 = int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
n = 0
for y in range(y0*h//100, min(y1*h//100, hb)):
    for x in range(x0*w//100, min(x1*w//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
SEED_METHOD=""
seed_markers() { # $1 label; tops markers in .styled up by seeding 4 via say (tellraw fallback)
    local a b c d i
    read -r a b c d <<< "$(counts_now)"
    if [ "$b" -ge 4 ]; then SEED_METHOD="already-present"; echo "seed $1: markers already present (A=$a B=$b C=$c D=$d), no seeding"; return; fi
    for i in 1 2 3 4; do ctl command "say $MARKER" >/dev/null; ctl wait 3 >/dev/null; done
    ctl wait 10 >/dev/null
    read -r a b c d <<< "$(counts_now)"
    if [ "$a" = 0 ] && [ "$b" = 0 ]; then
        echo "seed $1: say landed 0 in both surfaces (A=$a B=$b C=$c D=$d); tellraw fallback"
        for i in 1 2 3 4; do ctl command "tellraw @s {\"text\":\"$MARKER\"}" >/dev/null; ctl wait 3 >/dev/null; done
        ctl wait 10 >/dev/null
        read -r a b c d <<< "$(counts_now)"
        SEED_METHOD=tellraw
    else
        SEED_METHOD=say
    fi
    echo "seed $1 via $SEED_METHOD: A=$a B=$b C=$c D=$d"
}
widget_purge_ccp() { # debug; status in $status
    line open >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] || fail "open did not reopen mod screen for probe purge (screen=$(screen_now))"
    local ui leg_cat_id leg_purge_id
    ui=$(ctl ui)
    leg_cat_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "debug") | .id' | head -1)
    leg_purge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
    [ -n "$leg_cat_id" ] && [ -n "$leg_purge_id" ] || fail "a debug probe widget id was missing"
    ctl click "$leg_cat_id" >/dev/null; ctl wait 3 >/dev/null
    ctl click "$leg_purge_id" >/dev/null; ctl wait 3 >/dev/null
    status=$(line status); echo "status after the probe widget purge: $status"
    ctl wait 3 >/dev/null; ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = playing ] || fail "Escape did not close mod screen after probe purge (screen=$(screen_now))"
}
chord_phase() { # $1 key-label $2 ordering (o1|o2|o3|o4|hold) $3 seed-first (1|0)
    local key=$1 ord=$2 seed=$3 snap cb ca pb pa ov cv
    snap=$(seen_last "clearchat $key before"); read -r seen_b last_b <<< "$snap"
    [ "$seed" = 1 ] && seed_markers "$key"
    read -r mai_a mai_b len_c len_d <<< "$(counts_now)"
    # shellcheck disable=SC2086
    :
    cb="$mai_a/$mai_b/$len_c/$len_d"; pb=$(pos_now)
    echo "CCPCOUNT $key $ord before: A/B/C/D=$cb pos=$pb screen=$(screen_now) options-get=$(opt_get) line=$(opt_line) seed_method=$SEED_METHOD"
    ctl screenshot "$EV/raw/ccp-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/ccp-$key-before.png"
    case "$ord" in
        o2) ctl key d tap >/dev/null ;;
        hold) ctl key d down >/dev/null; ctl wait 20 >/dev/null; ctl key d up >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key d tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key d down >/dev/null; ctl wait 10 >/dev/null; ctl key d up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.d tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    ctl wait 10 >/dev/null
    ctl screenshot "$EV/raw/ccp-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/ccp-$key-after.png"
    read -r mai_a2 mai_b2 len_c2 len_d2 <<< "$(counts_now)"
    ca="$mai_a2/$mai_b2/$len_c2/$len_d2"; pa=$(pos_now)
    ov=$(png_diff_region "$EV/raw/ccp-$key-before.png" "$EV/raw/ccp-$key-after.png" 0 40 0 38)
    cv=$(png_diff_region "$EV/raw/ccp-$key-before.png" "$EV/raw/ccp-$key-after.png" 0 45 60 100)
    echo "CCPCOUNT $key $ord after: A/B/C/D $cb -> $ca pos $pb -> $pa overlay_diff=$ov chat_diff=$cv screen=$(screen_now) options-get=$(opt_get) line=$(opt_line)"
    echo "recent chat: $(ctl messages 8 | jq -r '.chat[]' | tail -8 | tr '\n' '|')"
    snap=$(seen_last "clearchat $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "clearchat-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "ccp_${key//-/_}_cb='$cb'"; eval "ccp_${key//-/_}_ca='$ca'"
    eval "ccp_${key//-/_}_ov='$ov'"; eval "ccp_${key//-/_}_cv='$cv'"
    eval "ccp_${key//-/_}_pb='$pb'"; eval "ccp_${key//-/_}_pa='$pa'"
    eval "ccp_${key//-/_}_seen_before='$seen_b'"; eval "ccp_${key//-/_}_seen_after='$seen_a'"
    eval "ccp_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/clearchatpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch clearchatpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "messages keys: $(ctl messages 5 | jq -r 'keys | join(",")')"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "fresh counts: $(counts_now) options-get-raw: $(ctl options-get key_key.debug.clearChat) options-get: $(opt_get) line: $(opt_line)"

say "O2 control: d tap alone (no F3), bound, seeded"
chord_phase control-d o2 1

say "D-hold alone control (no F3): held d should advance if terrain allows"
chord_phase hold-alone hold 0

say "bound O1 chord: reset debug first, markers carried (still seeded), then f3 down + d tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: counts $(counts_now) options-get: $(opt_get) line: $(opt_line)"
chord_phase bound o1 0

say "bound O3 chord: re-seed, f3 down + d down held + d up + f3 up"
chord_phase bound-held o3 1

say "bound O4 chord: re-seed, f3 down + dotted key.keyboard.d tap + f3 up"
chord_phase bound-dotted o4 1

say "purged O1 chord: widget purge debug, re-seed, same chord"
widget_purge_ccp
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: counts $(counts_now) options-get: $(opt_get) line: $(opt_line)"
chord_phase purged o1 1

say "reset O1 chord: reset debug, markers carried, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: counts $(counts_now) options-get: $(opt_get) line: $(opt_line)"
chord_phase reset o1 0

echo "PROBE VERDICT (values from CCPCOUNT lines; gate verdict rule in gate-clearchatpress.log decides):"
echo "control-o2 A/B/C/D ${ccp_control_d_cb:-?} -> ${ccp_control_d_ca:-?} chat_diff=${ccp_control_d_cv:-?} pos ${ccp_control_d_pb:-?} -> ${ccp_control_d_pa:-?} seen ${ccp_control_d_seen_before:-?}->${ccp_control_d_seen_after:-?}"
echo "hold-alone A/B/C/D ${ccp_hold_alone_cb:-?} -> ${ccp_hold_alone_ca:-?} pos ${ccp_hold_alone_pb:-?} -> ${ccp_hold_alone_pa:-?}"
echo "bound-o1 A/B/C/D ${ccp_bound_cb:-?} -> ${ccp_bound_ca:-?} overlay=${ccp_bound_ov:-?} chat_diff=${ccp_bound_cv:-?} pos ${ccp_bound_pb:-?} -> ${ccp_bound_pa:-?} seen ${ccp_bound_seen_before:-?}->${ccp_bound_seen_after:-?} last=${ccp_bound_last_after:-?}"
echo "bound-o3 A/B/C/D ${ccp_bound_held_cb:-?} -> ${ccp_bound_held_ca:-?} overlay=${ccp_bound_held_ov:-?} chat_diff=${ccp_bound_held_cv:-?} pos ${ccp_bound_held_pb:-?} -> ${ccp_bound_held_pa:-?} seen ${ccp_bound_held_seen_before:-?}->${ccp_bound_held_seen_after:-?} last=${ccp_bound_held_last_after:-?}"
echo "bound-o4 A/B/C/D ${ccp_bound_dotted_cb:-?} -> ${ccp_bound_dotted_ca:-?} overlay=${ccp_bound_dotted_ov:-?} chat_diff=${ccp_bound_dotted_cv:-?} pos ${ccp_bound_dotted_pb:-?} -> ${ccp_bound_dotted_pa:-?}"
echo "purged-o1 A/B/C/D ${ccp_purged_cb:-?} -> ${ccp_purged_ca:-?} overlay=${ccp_purged_ov:-?} chat_diff=${ccp_purged_cv:-?} pos ${ccp_purged_pb:-?} -> ${ccp_purged_pa:-?} seen ${ccp_purged_seen_before:-?}->${ccp_purged_seen_after:-?} last=${ccp_purged_last_after:-?}"
echo "reset-o1 A/B/C/D ${ccp_reset_cb:-?} -> ${ccp_reset_ca:-?} overlay=${ccp_reset_ov:-?} chat_diff=${ccp_reset_cv:-?} pos ${ccp_reset_pb:-?} -> ${ccp_reset_pa:-?}"
echo "seed_method=$SEED_METHOD"
echo "end state: screen=$(screen_now) counts=$(counts_now) options-get=$(opt_get) line=$(opt_line)"
