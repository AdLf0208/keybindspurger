#!/usr/bin/env bash
# Gate probe for the chunkborderspress slice (key.debug.showChunkBorders, F3+G chord) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# chunkborderspress-slice/gate-chunkborderspress.log:
#   primary counted surface: ctl status .debug.chunk_borders (control_status,
#     control.rs:1759-1767) — bound chord flips it exact each ordering,
#     widget-purged chord leaves it exact, reset flips again;
#   secondary: exact "Chunk borders: shown"/"Chunk borders: hidden" counts in ctl messages 50;
#   control G-alone tap -> cb + counts unchanged (screen recorded, Esc-closed);
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier),
#   overlay-region diff <5000. Dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints CBCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/chunkborderspress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-cbprobe.XXXXXX")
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
cb_now() { ctl status | jq -r '.debug.chunk_borders | if . == null then "null" else . end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
shown_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Chunk borders: shown" || true; }
hidden_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Chunk borders: hidden" || true; }
opt_get() { ctl options-get key_key.debug.showChunkBorders | jq -r '.options["key_key.debug.showChunkBorders"].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.showChunkBorders:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.showChunkBorders" ]; then
        echo "dispatch $1 (key.debug.showChunkBorders): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.showChunkBorders): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
overlay_diff() { # $1 $2 PNG paths; left overlay column x[0%,40%] y[0%,38%] thr>16 (debugpress shape)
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
for y in range(0, min(h*38//100, hb)):
    for x in range(0, min(w*40//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
widget_purge_cb() { # debug; status in $status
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
chord_phase() { # $1 key-label $2 ordering (o1|o2|o3|o4)
    local key=$1 ord=$2 hb ov sb sa shb sha ph pa_snap ovd scr_after snap odiff sa_n
    snap=$(seen_last "chunk_borders $key before"); read -r seen_b last_b <<< "$snap"
    hb=$(cb_now); ov=$(ov_now); sb=$(shown_count); shb=$(hidden_count); ph=$(pos_now)
    echo "CBCOUNT $key $ord before: chunk_borders=$hb overlay=$ov shown=$sb hidden=$shb pos=$ph screen=$(screen_now) options-get=$(opt_get) line=$(opt_line)"
    ctl screenshot "$EV/raw/cb-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/cb-$key-before.png"
    case "$ord" in
        o2) ctl key g tap >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key g tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key g down >/dev/null; ctl wait 5 >/dev/null; ctl key g up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.g tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/cb-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/cb-$key-after.png after-screen=$scr_after"
    sa=$(cb_now); ovd=$(ov_now); pa_snap=$(pos_now); sha=$(shown_count); sa_n=$(hidden_count)
    odiff=$(overlay_diff "$EV/raw/cb-$key-before.png" "$EV/raw/cb-$key-after.png") || odiff="?"
    echo "CBCOUNT $key $ord after: chunk_borders $hb -> $sa overlay $ov -> $ovd shown $sb -> $sha hidden $shb -> $sa_n pos $ph -> $pa_snap overlay_diff=$odiff screen=$scr_after options-get=$(opt_get) line=$(opt_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 6 | jq -r '.chat[]' | tail -6 | tr '\n' '|')"
    snap=$(seen_last "chunk_borders $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "chunk_borders-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "cb_${key//-/_}_hb='$hb'"; eval "cb_${key//-/_}_ha='$sa'"
    eval "cb_${key//-/_}_sb='$sb'"; eval "cb_${key//-/_}_sa='$sha'"
    eval "cb_${key//-/_}_shb='$shb'"; eval "cb_${key//-/_}_sha='$sa_n'"
    eval "cb_${key//-/_}_ov='$ovd'"; eval "cb_${key//-/_}_ovdiff='$odiff'"
    eval "cb_${key//-/_}_pb='$ph'"; eval "cb_${key//-/_}_pa='$pa_snap'"
    eval "cb_${key//-/_}_scr='$scr_after'"
    eval "cb_${key//-/_}_seen_before='$seen_b'"; eval "cb_${key//-/_}_seen_after='$seen_a'"
    eval "cb_${key//-/_}_last_after='$last_a'"
}
close_if_open() { # $1 label: if screen != playing, Esc once and record
    local scr; scr=$(screen_now)
    if [ "$scr" != "playing" ]; then
        echo "close_if_open $1: screen=$scr != playing; ctl key esc tap"
        ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
        echo "close_if_open $1: screen after esc = $(screen_now)"
    else
        echo "close_if_open $1: screen=playing, nothing to close"
    fi
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/chunkborderspress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch chunkborderspress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state .debug (expected null — lean reply): $(ctl state | jq -c '.debug')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status .debug fresh: $(ctl status | jq -c '.debug')"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "fresh chunk_borders=$(cb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get-raw: $(ctl options-get key_key.debug.showChunkBorders) options-get: $(opt_get) line: $(opt_line)"
case "$st0" in *showchunkborderskey=*|*"showChunkBorders"*) echo "NOTE: a showChunkBorders status token exists: $st0";; *) echo "no showChunkBorders token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
ctl look 0 0 >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/cb-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/cb-static-rig-before.png (static rig: chunk-border gizmo lines are the vision surface when shown; no entity rig)"

say "O2 control: g tap alone (no F3), bound"
chord_phase control-g o2
close_if_open control-g

say "bound O1 chord: reset debug first, then f3 down + g tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: chunk_borders=$(cb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + g down/up + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.g tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_cb
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: chunk_borders=$(cb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase purged o1
close_if_open purged

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: chunk_borders=$(cb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase reset o1

echo "PROBE VERDICT (values from CBCOUNT lines; gate verdict rule in gate-chunkborderspress.log decides):"
echo "control-g hb ${cb_control_g_hb:-?}->${cb_control_g_ha:-?} shown ${cb_control_g_sb:-?}->${cb_control_g_sa:-?} hidden ${cb_control_g_shb:-?}->${cb_control_g_sha:-?} overlay-after=${cb_control_g_ov:-?} overlaydiff=${cb_control_g_ovdiff:-?} pos ${cb_control_g_pb:-?}->${cb_control_g_pa:-?} screen=${cb_control_g_scr:-?} seen ${cb_control_g_seen_before:-?}->${cb_control_g_seen_after:-?} last=${cb_control_g_last_after:-?}"
echo "bound-o1 hb ${cb_bound_hb:-?}->${cb_bound_ha:-?} shown ${cb_bound_sb:-?}->${cb_bound_sa:-?} hidden ${cb_bound_shb:-?}->${cb_bound_sha:-?} overlay-after=${cb_bound_ov:-?} overlaydiff=${cb_bound_ovdiff:-?} pos ${cb_bound_pb:-?}->${cb_bound_pa:-?} screen=${cb_bound_scr:-?} seen ${cb_bound_seen_before:-?}->${cb_bound_seen_after:-?} last=${cb_bound_last_after:-?}"
echo "bound-o3 hb ${cb_bound_down_hb:-?}->${cb_bound_down_ha:-?} shown ${cb_bound_down_sb:-?}->${cb_bound_down_sa:-?} hidden ${cb_bound_down_shb:-?}->${cb_bound_down_sha:-?} overlaydiff=${cb_bound_down_ovdiff:-?} seen ${cb_bound_down_seen_before:-?}->${cb_bound_down_seen_after:-?} last=${cb_bound_down_last_after:-?}"
echo "bound-o4 hb ${cb_bound_dotted_hb:-?}->${cb_bound_dotted_ha:-?} shown ${cb_bound_dotted_sb:-?}->${cb_bound_dotted_sa:-?} hidden ${cb_bound_dotted_shb:-?}->${cb_bound_dotted_sha:-?} overlaydiff=${cb_bound_dotted_ovdiff:-?} seen ${cb_bound_dotted_seen_before:-?}->${cb_bound_dotted_seen_after:-?} last=${cb_bound_dotted_last_after:-?}"
echo "purged-o1 hb ${cb_purged_hb:-?}->${cb_purged_ha:-?} shown ${cb_purged_sb:-?}->${cb_purged_sa:-?} hidden ${cb_purged_shb:-?}->${cb_purged_sha:-?} overlaydiff=${cb_purged_ovdiff:-?} pos ${cb_purged_pb:-?}->${cb_purged_pa:-?} screen=${cb_purged_scr:-?} seen ${cb_purged_seen_before:-?}->${cb_purged_seen_after:-?} last=${cb_purged_last_after:-?}"
echo "reset-o1 hb ${cb_reset_hb:-?}->${cb_reset_ha:-?} shown ${cb_reset_sb:-?}->${cb_reset_sa:-?} hidden ${cb_reset_shb:-?}->${cb_reset_sha:-?} overlaydiff=${cb_reset_ovdiff:-?} seen ${cb_reset_seen_before:-?}->${cb_reset_seen_after:-?} last=${cb_reset_last_after:-?}"
echo "end state: screen=$(screen_now) chunk_borders=$(cb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) line=$(opt_line)"
