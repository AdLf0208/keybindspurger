#!/usr/bin/env bash
# Gate probe for the fullscreenpress slice (key.fullscreen, F11, misc) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# fullscreenpress-slice/gate-fullscreenpress.log:
#   toggle_fullscreen() (options.rs:754-777) flips settings.fullscreen and
#   saves options.txt unconditionally, so `ctl options-get fullscreen` and
#   the options.txt `fullscreen:` line should flip false->true->false on
#   bound taps in this offscreen rig; renderer.size / display / screenshot
#   PNG dims are MEASURED secondary surfaces (recorded, not predicted).
#   Widget-purged misc taps must leave the value exact false while
#   screenshotkey and key_key.fullscreen read key.keyboard.unknown.
#   Dispatch verdict printed per phase (§17 method): seen/last unchanged ->
#   not-dispatched-agent-route (only caller game.rs:10657, window route).
# Prints FPCOUNT lines + PROBE VERDICT. A measured no-flip bound tap is a
# result (blocked verdict), not a probe failure.
# SELFTEST=1 asserts the impossible under the purge (fullscreen flipped) ->
# EXIT:1 by observing no flip.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/fullscreenpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
SELFTEST=${SELFTEST:-0}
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
fs_opt() { ctl options-get fullscreen 2>/dev/null | jq -r '.options.fullscreen.value | if . == null then "" else . end'; }
fs_key_opt() { ctl options-get "$1" 2>/dev/null | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
renderer_size() { ctl state 2>/dev/null | jq -c '.renderer.size // null'; }
display_obj() { ctl state 2>/dev/null | jq -c '.display // null'; }
png_dims() { # $1 png path -> "WxH" or MISSING
    python3 - "$1" <<'PY'
import struct, sys
p = sys.argv[1]
try:
    d = open(p, 'rb').read(33)
    w, h = struct.unpack(">IIBB", d[16:26])[0:2]
    print(f"{w}x{h}")
except Exception as e:
    print(f"MISSING({e})")
PY
}
shot() { # $1 label $2 file under $EV/raw
    ctl screenshot "$EV/raw/$2" >/dev/null 2>&1 || true
    echo "FPCOUNT $1 screenshot $2 dims=$(png_dims "$EV/raw/$2") renderer=$(renderer_size) display=$(display_obj) screen=$(screen_now)"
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
tap_record() { # $1 label $2 tag (fresh1/fresh2/bound1/...): tap f11, wait, record surfaces into fp_<tag>_fs / fp_<tag>_line
    local label=$1 tag=$2 before after
    before=$(fs_opt)
    shot "$label-$tag-before" "fp-$tag-before.png"
    ctl key f11 tap >/dev/null; ctl wait 5 >/dev/null
    after=$(fs_opt)
    shot "$label-$tag-after" "fp-$tag-after.png"
    echo "FPCOUNT $label $tag: fullscreen $before -> $after line-before/after: $(opt_line 'fullscreen') (expect exact flip per gate) key_key.fullscreen=$(fs_key_opt key_key.fullscreen) line-key=$(opt_line 'key_key\.fullscreen') screen=$(screen_now)"
    eval "fp_${tag}_fs=$after"
    eval "fp_${tag}_fs_before=$before"
}
press_phase() { # $1 label: two taps (flip there and back while bound; stay while purged)
    local label=$1
    snap=$(seen_last "f11-$label before"); read -r seen_b last_b <<< "$snap"
    echo "state before $label f11 taps: $(ctl state | jq -c '{screen, gamemode, renderer_size: .renderer.size, display}') fullscreen=$(fs_opt) line=$(opt_line 'fullscreen') key_key.fullscreen=$(fs_key_opt key_key.fullscreen)"
    tap_record "$label" "${label}1"
    tap_record "$label" "${label}2"
    snap=$(seen_last "f11-$label after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "f11-$label" key.fullscreen "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "fp_${label}_seen_b=$seen_b"; eval "fp_${label}_seen_a=$seen_a"
    eval "fp_${label}_last_b=$last_b"; eval "fp_${label}_last_a=$last_a"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/fullscreenpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch fullscreenpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "fresh options: fullscreen=$(fs_opt) key_key.fullscreen=$(fs_key_opt key_key.fullscreen) renderer=$(renderer_size) display=$(display_obj)"
echo "options lines: fullscreen=$(opt_line 'fullscreen') key_key.fullscreen=$(opt_line 'key_key\.fullscreen')"

say "fresh phase: f11 taps BEFORE any /keybindspurger chat command (clean bound measurement)"
tap_record fresh fresh1
tap_record fresh fresh2

say "rig: reset misc"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset misc wrongly touched key.attack: $reply"
case "$reply" in *fullscreenkey=*) echo "NOTE: a fullscreen status token appeared: $reply";; *) echo "no fullscreen status token is exposed; screenshotkey carries the misc purge readback";; esac
echo "bound readbacks: fullscreen=$(fs_opt) key_key.fullscreen=$(fs_key_opt key_key.fullscreen)"

say "bound phase: f11 taps after reset misc (dispatch measured while bound)"
press_phase bound

say "purged phase: widget purge misc, screenshotkey readback, f11 taps"
widget_purge misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "probe purge did not unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged readbacks: fullscreen=$(fs_opt) key_key.fullscreen=$(fs_key_opt key_key.fullscreen) line-key=$(opt_line 'key_key\.fullscreen')"
press_phase purged

if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: asserting the impossible (fullscreen flipped under the misc purge)"
    [ "${fp_purged1_fs:-?}" = "${fp_purged1_fs_before:-?}" ] \
        || fail "SELFTEST: fullscreen wrongly flipped under the purge (${fp_purged1_fs_before:-?} -> ${fp_purged1_fs:-?})"
    fail "SELFTEST: fullscreen correctly stayed exact under the misc purge (${fp_purged1_fs_before:-?} -> ${fp_purged1_fs:-?} screenshotkey=key.keyboard.unknown)"
fi

say "reset phase: reset misc, f11 taps"
reply=$(line reset-category misc); echo "misc reset after purge: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset after purge did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset after purge wrongly touched key.attack: $reply"
echo "reset readbacks: fullscreen=$(fs_opt) key_key.fullscreen=$(fs_key_opt key_key.fullscreen)"
press_phase reset

flip2() { # $1 prefix: echo 1 iff fs_before=false fs1=true fs2=false (both directions)
    local p=$1
    local b1 a1 b2 a2
    b1=$(eval echo "\$fp_${p}1_fs_before"); a1=$(eval echo "\$fp_${p}1_fs")
    b2=$(eval echo "\$fp_${p}2_fs_before"); a2=$(eval echo "\$fp_${p}2_fs")
    if [ "$b1" = false ] && [ "$a1" = true ] && [ "$b2" = true ] && [ "$a2" = false ]; then echo 1; else echo 0; fi
}
stay2() { # $1 prefix: echo 1 iff both taps left the value exact false
    local p=$1
    local b1 a1 b2 a2
    b1=$(eval echo "\$fp_${p}1_fs_before"); a1=$(eval echo "\$fp_${p}1_fs")
    b2=$(eval echo "\$fp_${p}2_fs_before"); a2=$(eval echo "\$fp_${p}2_fs")
    if [ "$b1" = false ] && [ "$a1" = false ] && [ "$b2" = false ] && [ "$a2" = false ]; then echo 1; else echo 0; fi
}
echo "PROBE VERDICT fresh_flips=$(flip2 fresh) bound_flips=$(flip2 bound) purged_stays=$(stay2 purged) reset_flips=$(flip2 reset) fresh: ${fp_fresh1_fs_before:-?}->${fp_fresh1_fs:-?}->${fp_fresh2_fs:-?} bound: ${fp_bound1_fs_before:-?}->${fp_bound1_fs:-?}->${fp_bound2_fs:-?} purged: ${fp_purged1_fs_before:-?}->${fp_purged1_fs:-?}->${fp_purged2_fs:-?} reset: ${fp_reset1_fs_before:-?}->${fp_reset1_fs:-?}->${fp_reset2_fs:-?} dispatch bound seen ${fp_bound_seen_b:-?}->${fp_bound_seen_a:-?} last ${fp_bound_last_b:-?}->${fp_bound_last_a:-?}"
if [ "$(flip2 fresh)" = 1 ] && [ "$(flip2 bound)" = 1 ] && [ "$(stay2 purged)" = 1 ] && [ "$(flip2 reset)" = 1 ]; then
    echo "PROBE DONE F11 flips the parsed fullscreen surface both directions bound, stays exact purged, flips again after reset — countable, build the leg on options-get/options.txt"
else
    echo "PROBE DONE F11 does NOT measure as stated — read FPCOUNT lines before deciding countable/blocked"
fi
