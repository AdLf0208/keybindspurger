#!/usr/bin/env bash
# Gate probe for the focuspausepress slice (key.debug.focusPause, F3+P chord) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# focuspausepress-slice/gate-focuspausepress.log:
#   primary counted surface: ctl status .debug.pause_on_lost_focus
#     (control.rs:1765 settings.file.bool("pauseOnLostFocus")) — the arm's
#     toggle_option target (game/interface/debug_keys.rs:641-648,721-729);
#     bound chord flips it exact each ordering, control/purged leave it exact,
#     reset flips again;
#   NOT the carrier (re-measured in this probe): ctl state .paused
#     (= self.pause, agent/mod.rs:601, expected false throughout) and
#     ctl status .debug.pause_menu (= self.pause_menu, control.rs:1763,
#     expected unchanged throughout) — neither is written by the arm;
#   secondary: exact "Pause on lost focus: enabled/disabled" counts in
#     ctl messages 50 (+1 per bound chord in the new state's direction)
#     + options.txt pauseOnLostFocus line;
#   P sibling: key.socialInteractions (multiplayer, keybinds.rs:26) shares
#     key.keyboard.p and STAYS bound through a debug purge (options-get
#     == key.keyboard.p every phase) — control P-alone and the purged chord
#     fall through to the play_keys KeyP local arm (action-bar overlay,
#     §27 band x[15%,85%] y[69%,74%] thr>16), bound chords draw nothing;
#   overlay .debug.overlay unchanged by successful chords (used-as-modifier);
#   screen playing + .paused false + pause_menu exact in every phase.
#   Dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints FPCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/focuspausepress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-fpprobe.XXXXXX")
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
fp_now() { ctl status | jq -r '.debug.pause_on_lost_focus | if . == null then "null" else . end'; }
pm_now() { ctl status | jq -r '.debug.pause_menu | if . == null then "null" else . end'; }
paused_now() { ctl state | jq -r '.paused | if . == null then "null" else . end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
en_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Pause on lost focus: enabled" || true; }
dis_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Pause on lost focus: disabled" || true; }
social_count() { ctl messages 50 | jq -r '.chat[]' | grep -c -F "Social Interactions are only available in Multiplayer worlds" || true; }
opt_get() { ctl options-get key_key.debug.focusPause | jq -r '.options["key_key.debug.focusPause"].value // ""'; }
social_opt_get() { ctl options-get key_key.socialInteractions | jq -r '.options["key_key.socialInteractions"].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.focusPause:' "$f" || echo "ABSENT($f)"
}
social_opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.socialInteractions:' "$f" || echo "ABSENT($f)"
}
pause_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^pauseOnLostFocus:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.focusPause" ]; then
        echo "dispatch $1 (key.debug.focusPause): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.focusPause): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
band_diff() { # $1 $2 PNG paths; action band x[15%,85%] y[69%,74%] thr>16 (§27 shape, retry decoder §57)
    python3 - "$1" "$2" <<'PY'
import struct, sys, time, zlib
def decode(path):
    for attempt in range(4):
        try:
            return _decode_once(path)
        except Exception:
            if attempt == 3:
                raise
            time.sleep(1)
def _decode_once(path):
    d = open(path, 'rb').read(); assert d[:8] == b'\x89PNG\r\n\x1a\n', path
    pos = 8; idat = b''; w = h = bd = ct = None
    while pos < len(d):
        ln, typ = struct.unpack(">I4s", d[pos:pos+8]); chunk = d[pos:pos+8+ln]; pos += 12 + ln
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
for y in range(h*69//100, min(h*74//100, hb)):
    for x in range(w*15//100, min(w*85//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
widget_purge_fp() { # debug; status in $status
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
    local key=$1 ord=$2 hb pb_ pmb ov enb disb socb ph scrb ha pa_ pma ova ena disa soca pa_snap bdiff scr_after snap
    snap=$(seen_last "focusPause $key before"); read -r seen_b last_b <<< "$snap"
    hb=$(fp_now); pb_=$(paused_now); pmb=$(pm_now); ov=$(ov_now); enb=$(en_count); disb=$(dis_count); socb=$(social_count); ph=$(pos_now); scrb=$(screen_now)
    echo "FPCOUNT $key $ord before: pause_on_lost_focus=$hb paused=$pb_ pause_menu=$pmb overlay=$ov enabled=$enb disabled=$disb social_msg=$socb pos=$ph screen=$scrb options-get=$(opt_get) social=$(social_opt_get) line=$(opt_line) social-line=$(social_opt_line) pause-line=$(pause_line)"
    ctl wait 80 >/dev/null
    ctl screenshot "$EV/raw/fp-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/fp-$key-before.png (after 80t overlay-expiry wait; status snapshot taken before this frame)"
    case "$ord" in
        o2) ctl key p tap >/dev/null; ctl screenshot "$EV/raw/fp-$key-after.png" >/dev/null 2>&1 || true ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key p tap >/dev/null; ctl screenshot "$EV/raw/fp-$key-after.png" >/dev/null 2>&1 || true; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key p down >/dev/null; ctl wait 5 >/dev/null; ctl key p up >/dev/null; ctl wait 3 >/dev/null; ctl screenshot "$EV/raw/fp-$key-after.png" >/dev/null 2>&1 || true; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.p tap >/dev/null; ctl screenshot "$EV/raw/fp-$key-after.png" >/dev/null 2>&1 || true; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/fp-$key-after.png (immediately after the p press, before f3 up in chord orderings)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/fp-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/fp-$key-after2.png after-screen=$scr_after"
    ha=$(fp_now); pa_=$(paused_now); pma=$(pm_now); ova=$(ov_now); ena=$(en_count); disa=$(dis_count); soca=$(social_count); pa_snap=$(pos_now)
    bdiff=$(band_diff "$EV/raw/fp-$key-before.png" "$EV/raw/fp-$key-after.png") || bdiff="?"
    echo "FPCOUNT $key $ord after: pause_on_lost_focus $hb -> $ha paused $pb_ -> $pa_ pause_menu $pmb -> $pma overlay $ov -> $ova enabled $enb -> $ena disabled $disb -> $disa social_msg $socb -> $soca pos $ph -> $pa_snap band_diff=$bdiff screen=$scr_after options-get=$(opt_get) social=$(social_opt_get) line=$(opt_line) social-line=$(social_opt_line) pause-line=$(pause_line)"
    echo "debug object after: $(ctl status | jq -c '.debug') state-paused=$(paused_now) recent chat: $(ctl messages 6 | jq -r '.chat[]' | tail -6 | tr '\n' '|')"
    snap=$(seen_last "focusPause $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "focusPause-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "fp_${key//-/_}_hb='$hb'"; eval "fp_${key//-/_}_ha='$ha'"
    eval "fp_${key//-/_}_pb='$pb_'"; eval "fp_${key//-/_}_pa='$pa_'"
    eval "fp_${key//-/_}_pmb='$pmb'"; eval "fp_${key//-/_}_pma='$pma'"
    eval "fp_${key//-/_}_enb='$enb'"; eval "fp_${key//-/_}_ena='$ena'"
    eval "fp_${key//-/_}_disb='$disb'"; eval "fp_${key//-/_}_disa='$disa'"
    eval "fp_${key//-/_}_socb='$socb'"; eval "fp_${key//-/_}_soca='$soca'"
    eval "fp_${key//-/_}_ov='$ova'"; eval "fp_${key//-/_}_bdiff='$bdiff'"
    eval "fp_${key//-/_}_pbpos='$ph'"; eval "fp_${key//-/_}_papos='$pa_snap'"
    eval "fp_${key//-/_}_scr='$scr_after'"
    eval "fp_${key//-/_}_seen_before='$seen_b'"; eval "fp_${key//-/_}_seen_after='$seen_a'"
    eval "fp_${key//-/_}_last_after='$last_a'"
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
    cp "$SCRATCH/game/logs/latest.log" "$EV/focuspausepress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch focuspausepress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state .debug (expected null — lean reply): $(ctl state | jq -c '.debug')"
echo "state .paused fresh (expected false — self.pause, agent/mod.rs:601): $(ctl state | jq -c '.paused')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status .debug fresh: $(ctl status | jq -c '.debug')"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "fresh pause_on_lost_focus=$(fp_now) paused=$(paused_now) pause_menu=$(pm_now) overlay=$(ov_now) enabled=$(en_count) disabled=$(dis_count) social_msg=$(social_count) options-get-raw: $(ctl options-get key_key.debug.focusPause) options-get: $(opt_get) social: $(social_opt_get) line: $(opt_line) social-line: $(social_opt_line) pause-line: $(pause_line)"
case "$st0" in *focuspausekey=*|*focuskey=*|*pausekey=*) echo "NOTE: a focusPause status token exists: $st0";; *) echo "no focusPause token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
ctl look 0 0 >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/fp-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/fp-static-rig-before.png (static rig; the [Debug] pause-focus line + any social overlay are the vision surface)"

say "O2 control: p tap alone (no F3), bound — sibling social overlay draws, bool unchanged"
chord_phase control-p o2
close_if_open control-p

say "bound O1 chord: reset debug first, then f3 down + p tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: pause_on_lost_focus=$(fp_now) paused=$(paused_now) pause_menu=$(pm_now) overlay=$(ov_now) enabled=$(en_count) disabled=$(dis_count) options-get: $(opt_get) social: $(social_opt_get) line: $(opt_line) pause-line: $(pause_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + p down/up + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.p tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord (sibling socialInts stays bound)"
widget_purge_fp
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: pause_on_lost_focus=$(fp_now) paused=$(paused_now) pause_menu=$(pm_now) overlay=$(ov_now) enabled=$(en_count) disabled=$(dis_count) options-get: $(opt_get) social: $(social_opt_get) line: $(opt_line) social-line: $(social_opt_line) pause-line: $(pause_line)"
chord_phase purged o1
close_if_open purged

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: pause_on_lost_focus=$(fp_now) paused=$(paused_now) pause_menu=$(pm_now) overlay=$(ov_now) enabled=$(en_count) disabled=$(dis_count) options-get: $(opt_get) social: $(social_opt_get) line: $(opt_line) pause-line: $(pause_line)"
chord_phase reset o1

echo "PROBE VERDICT (values from FPCOUNT lines; gate verdict rule in gate-focuspausepress.log decides):"
echo "control-p fp ${fp_control_p_hb:-?}->${fp_control_p_ha:-?} paused ${fp_control_p_pb:-?}->${fp_control_p_pa:-?} pm ${fp_control_p_pmb:-?}->${fp_control_p_pma:-?} en ${fp_control_p_enb:-?}->${fp_control_p_ena:-?} dis ${fp_control_p_disb:-?}->${fp_control_p_disa:-?} social ${fp_control_p_socb:-?}->${fp_control_p_soca:-?} overlay-after=${fp_control_p_ov:-?} band=${fp_control_p_bdiff:-?} pos ${fp_control_p_pbpos:-?}->${fp_control_p_papos:-?} screen=${fp_control_p_scr:-?} seen ${fp_control_p_seen_before:-?}->${fp_control_p_seen_after:-?} last=${fp_control_p_last_after:-?}"
echo "bound-o1 fp ${fp_bound_hb:-?}->${fp_bound_ha:-?} paused ${fp_bound_pb:-?}->${fp_bound_pa:-?} pm ${fp_bound_pmb:-?}->${fp_bound_pma:-?} en ${fp_bound_enb:-?}->${fp_bound_ena:-?} dis ${fp_bound_disb:-?}->${fp_bound_disa:-?} social ${fp_bound_socb:-?}->${fp_bound_soca:-?} overlay-after=${fp_bound_ov:-?} band=${fp_bound_bdiff:-?} pos ${fp_bound_pbpos:-?}->${fp_bound_papos:-?} screen=${fp_bound_scr:-?} seen ${fp_bound_seen_before:-?}->${fp_bound_seen_after:-?} last=${fp_bound_last_after:-?}"
echo "bound-o3 fp ${fp_bound_down_hb:-?}->${fp_bound_down_ha:-?} en ${fp_bound_down_enb:-?}->${fp_bound_down_ena:-?} dis ${fp_bound_down_disb:-?}->${fp_bound_down_disa:-?} band=${fp_bound_down_bdiff:-?} seen ${fp_bound_down_seen_before:-?}->${fp_bound_down_seen_after:-?} last=${fp_bound_down_last_after:-?}"
echo "bound-o4 fp ${fp_bound_dotted_hb:-?}->${fp_bound_dotted_ha:-?} en ${fp_bound_dotted_enb:-?}->${fp_bound_dotted_ena:-?} dis ${fp_bound_dotted_disb:-?}->${fp_bound_dotted_disa:-?} band=${fp_bound_dotted_bdiff:-?} seen ${fp_bound_dotted_seen_before:-?}->${fp_bound_dotted_seen_after:-?} last=${fp_bound_dotted_last_after:-?}"
echo "purged-o1 fp ${fp_purged_hb:-?}->${fp_purged_ha:-?} paused ${fp_purged_pb:-?}->${fp_purged_pa:-?} pm ${fp_purged_pmb:-?}->${fp_purged_pma:-?} en ${fp_purged_enb:-?}->${fp_purged_ena:-?} dis ${fp_purged_disb:-?}->${fp_purged_disa:-?} social ${fp_purged_socb:-?}->${fp_purged_soca:-?} overlay-after=${fp_purged_ov:-?} band=${fp_purged_bdiff:-?} pos ${fp_purged_pbpos:-?}->${fp_purged_papos:-?} screen=${fp_purged_scr:-?} seen ${fp_purged_seen_before:-?}->${fp_purged_seen_after:-?} last=${fp_purged_last_after:-?}"
echo "reset-o1 fp ${fp_reset_hb:-?}->${fp_reset_ha:-?} en ${fp_reset_enb:-?}->${fp_reset_ena:-?} dis ${fp_reset_disb:-?}->${fp_reset_disa:-?} band=${fp_reset_bdiff:-?} seen ${fp_reset_seen_before:-?}->${fp_reset_seen_after:-?} last=${fp_reset_last_after:-?}"
echo "end state: screen=$(screen_now) pause_on_lost_focus=$(fp_now) paused=$(paused_now) pause_menu=$(pm_now) overlay=$(ov_now) enabled=$(en_count) disabled=$(dis_count) social_msg=$(social_count) debug=$(ctl status | jq -c '.debug') options-get=$(opt_get) social=$(social_opt_get) line=$(opt_line) pause-line=$(pause_line)"
