#!/usr/bin/env bash
# Gate probe for the hitboxespress slice (key.debug.showHitboxes, F3+B chord) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# hitboxespress-slice/gate-hitboxespress.log:
#   primary counted surface: ctl status .debug.hitboxes (control_status,
#     control.rs:1759-1767) — bound chord flips it exact each ordering,
#     widget-purged chord leaves it exact, reset flips again;
#   secondary: exact "Hitboxes: shown"/"Hitboxes: hidden" counts in ctl messages 50;
#   control B-alone tap -> hb + counts unchanged (screen recorded, Esc-closed);
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier),
#   overlay-region diff <5000. Dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints HPCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/hitboxespress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-hpprobe.XXXXXX")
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
hb_now() { ctl status | jq -r '.debug.hitboxes | if . == null then "null" else . end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
shown_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Hitboxes: shown" || true; }
hidden_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Hitboxes: hidden" || true; }
opt_get() { ctl options-get key_key.debug.showHitboxes | jq -r '.options["key_key.debug.showHitboxes"].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.showHitboxes:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.showHitboxes" ]; then
        echo "dispatch $1 (key.debug.showHitboxes): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.showHitboxes): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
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
widget_purge_hp() { # debug; status in $status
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
    snap=$(seen_last "hitboxes $key before"); read -r seen_b last_b <<< "$snap"
    hb=$(hb_now); ov=$(ov_now); sb=$(shown_count); shb=$(hidden_count); ph=$(pos_now)
    echo "HPCOUNT $key $ord before: hitboxes=$hb overlay=$ov shown=$sb hidden=$shb pos=$ph screen=$(screen_now) options-get=$(opt_get) line=$(opt_line)"
    ctl screenshot "$EV/raw/hp-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/hp-$key-before.png"
    case "$ord" in
        o2) ctl key b tap >/dev/null ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key b tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key b down >/dev/null; ctl wait 5 >/dev/null; ctl key b up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.b tap >/dev/null; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/hp-$key-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/hp-$key-after.png after-screen=$scr_after"
    sa=$(hb_now); ovd=$(ov_now); pa_snap=$(pos_now); sha=$(shown_count); sa_n=$(hidden_count)
    odiff=$(overlay_diff "$EV/raw/hp-$key-before.png" "$EV/raw/hp-$key-after.png") || odiff="?"
    echo "HPCOUNT $key $ord after: hitboxes $hb -> $sa overlay $ov -> $ovd shown $sb -> $sha hidden $shb -> $sa_n pos $ph -> $pa_snap overlay_diff=$odiff screen=$scr_after options-get=$(opt_get) line=$(opt_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 6 | jq -r '.chat[]' | tail -6 | tr '\n' '|')"
    snap=$(seen_last "hitboxes $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "hitboxes-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "hp_${key//-/_}_hb='$hb'"; eval "hp_${key//-/_}_ha='$sa'"
    eval "hp_${key//-/_}_sb='$sb'"; eval "hp_${key//-/_}_sa='$sha'"
    eval "hp_${key//-/_}_shb='$shb'"; eval "hp_${key//-/_}_sha='$sa_n'"
    eval "hp_${key//-/_}_ov='$ovd'"; eval "hp_${key//-/_}_ovdiff='$odiff'"
    eval "hp_${key//-/_}_pb='$ph'"; eval "hp_${key//-/_}_pa='$pa_snap'"
    eval "hp_${key//-/_}_scr='$scr_after'"
    eval "hp_${key//-/_}_seen_before='$seen_b'"; eval "hp_${key//-/_}_seen_after='$seen_a'"
    eval "hp_${key//-/_}_last_after='$last_a'"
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
    cp "$SCRATCH/game/logs/latest.log" "$EV/hitboxespress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch hitboxespress probe world"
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
echo "fresh hitboxes=$(hb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get-raw: $(ctl options-get key_key.debug.showHitboxes) options-get: $(opt_get) line: $(opt_line)"
case "$st0" in *showhitboxeskey=*|*"showHitboxes"*) echo "NOTE: a showHitboxes status token exists: $st0";; *) echo "no showHitboxes token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
echo "summon attempt (vision rig for hitbox outlines; failure recorded, not fatal): $(ctl command "summon minecraft:pig ~ ~ ~-3" 2>&1 | head -c 300)"
ctl wait 5 >/dev/null
echo "entities after summon attempt: $(ctl entities 10 2>&1 | head -c 500)"
pig_id=$(ctl entities 10 | jq -r '.entities[] | select(.type == "minecraft:pig") | .id' | head -1)
echo "pig id from entities: ${pig_id:-none}"
if [ -n "$pig_id" ]; then
    echo "look-at-entity attempt: $(ctl look-at-entity "$pig_id" 2>&1 | head -c 300)"
    ctl wait 5 >/dev/null
fi
ctl screenshot "$EV/raw/hp-pig-rig.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/hp-pig-rig.png"

say "O2 control: b tap alone (no F3), bound"
chord_phase control-b o2
close_if_open control-b

say "bound O1 chord: reset debug first, then f3 down + b tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: hitboxes=$(hb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + b down/up + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.b tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_hp
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: hitboxes=$(hb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase purged o1
close_if_open purged

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: hitboxes=$(hb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) options-get: $(opt_get) line: $(opt_line)"
chord_phase reset o1

echo "PROBE VERDICT (values from HPCOUNT lines; gate verdict rule in gate-hitboxespress.log decides):"
echo "control-b hb ${hp_control_b_hb:-?}->${hp_control_b_ha:-?} shown ${hp_control_b_sb:-?}->${hp_control_b_sa:-?} hidden ${hp_control_b_shb:-?}->${hp_control_b_sha:-?} overlay-after=${hp_control_b_ov:-?} overlaydiff=${hp_control_b_ovdiff:-?} pos ${hp_control_b_pb:-?}->${hp_control_b_pa:-?} screen=${hp_control_b_scr:-?} seen ${hp_control_b_seen_before:-?}->${hp_control_b_seen_after:-?} last=${hp_control_b_last_after:-?}"
echo "bound-o1 hb ${hp_bound_hb:-?}->${hp_bound_ha:-?} shown ${hp_bound_sb:-?}->${hp_bound_sa:-?} hidden ${hp_bound_shb:-?}->${hp_bound_sha:-?} overlay-after=${hp_bound_ov:-?} overlaydiff=${hp_bound_ovdiff:-?} pos ${hp_bound_pb:-?}->${hp_bound_pa:-?} screen=${hp_bound_scr:-?} seen ${hp_bound_seen_before:-?}->${hp_bound_seen_after:-?} last=${hp_bound_last_after:-?}"
echo "bound-o3 hb ${hp_bound_down_hb:-?}->${hp_bound_down_ha:-?} shown ${hp_bound_down_sb:-?}->${hp_bound_down_sa:-?} hidden ${hp_bound_down_shb:-?}->${hp_bound_down_sha:-?} overlaydiff=${hp_bound_down_ovdiff:-?} seen ${hp_bound_down_seen_before:-?}->${hp_bound_down_seen_after:-?} last=${hp_bound_down_last_after:-?}"
echo "bound-o4 hb ${hp_bound_dotted_hb:-?}->${hp_bound_dotted_ha:-?} shown ${hp_bound_dotted_sb:-?}->${hp_bound_dotted_sa:-?} hidden ${hp_bound_dotted_shb:-?}->${hp_bound_dotted_sha:-?} overlaydiff=${hp_bound_dotted_ovdiff:-?} seen ${hp_bound_dotted_seen_before:-?}->${hp_bound_dotted_seen_after:-?} last=${hp_bound_dotted_last_after:-?}"
echo "purged-o1 hb ${hp_purged_hb:-?}->${hp_purged_ha:-?} shown ${hp_purged_sb:-?}->${hp_purged_sa:-?} hidden ${hp_purged_shb:-?}->${hp_purged_sha:-?} overlaydiff=${hp_purged_ovdiff:-?} pos ${hp_purged_pb:-?}->${hp_purged_pa:-?} screen=${hp_purged_scr:-?} seen ${hp_purged_seen_before:-?}->${hp_purged_seen_after:-?} last=${hp_purged_last_after:-?}"
echo "reset-o1 hb ${hp_reset_hb:-?}->${hp_reset_ha:-?} shown ${hp_reset_sb:-?}->${hp_reset_sa:-?} hidden ${hp_reset_shb:-?}->${hp_reset_sha:-?} overlaydiff=${hp_reset_ovdiff:-?} seen ${hp_reset_seen_before:-?}->${hp_reset_seen_after:-?} last=${hp_reset_last_after:-?}"
echo "end state: screen=$(screen_now) hitboxes=$(hb_now) overlay=$(ov_now) shown=$(shown_count) hidden=$(hidden_count) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) line=$(opt_line)"
