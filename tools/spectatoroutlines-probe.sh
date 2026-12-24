#!/usr/bin/env bash
# Gate probe for the spectatoroutlines slice (key.spectatorOutlines, spectator) —
# evidence only, not shipped. Expected values stated PRE-PLAY in
# spectatoroutlines-slice/gate-spectatoroutlines.log:
#   consumer grep pin-wide finds only the table row (keybinds.rs:37) and the
#   Action declaration (actions.rs:59) — no settings.keys.get reader, no
#   Action::SpectatorOutlines consumer, no KeyJ arm. Per brief the counted
#   surface is probed ONLY if a consumer exists, so this probe measures only
#   the rebind rig: options-set key_key.spectatorOutlines key.keyboard.j
#   readback (options-get + options.txt + status) BEFORE any press, then
#   widget-purge spectator, then reset restores the pin default unknown.
#   No press is attempted and no leg is shipped. Fullbright: read-only row.
# Prints SOCOUNT lines + PROBE VERDICT. A measured no-consumer is a result
# (blocked verdict), not a probe failure.
# SELFTEST=1 asserts the impossible (a bound-j outline surface exists) ->
# EXIT:1 by observing no outline token and spectatorkey staying middle.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/spectatoroutlines-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
SELFTEST=${SELFTEST:-0}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-soprobe.XXXXXX")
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
opt_val() { ctl options-get "$1" 2>/dev/null | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
widget_purge() {
    line open >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = mod ] || fail "open did not reopen mod screen for probe purge (screen=$(screen_now))"
    ui=$(ctl ui)
    leg_cat_id=$(echo "$ui" | jq -r --arg t "$1" '.widgets[] | select(.label == $t) | .id' | head -1)
    leg_purge_id=$(echo "$ui" | jq -r '.widgets[] | select(.label == "Purge all keybinds in this category") | .id' | head -1)
    [ -n "$leg_cat_id" ] && [ -n "$leg_purge_id" ] || fail "a $1 probe widget id was missing"
    ctl click "$leg_cat_id" >/dev/null; ctl wait 3 >/dev/null
    ctl click "$leg_purge_id" >/dev/null; ctl wait 3 >/dev/null
    status=$(line status); echo "status after the $1 probe widget purge: $status"
    ctl wait 3 >/dev/null; ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
    [ "$(screen_now)" = playing ] || fail "Escape did not close mod screen after probe purge (screen=$(screen_now))"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/spectatoroutlines-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch spectatoroutlines probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now)"
echo "state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status debug keys: $(ctl status | jq -c '.debug')"
echo "outline-ish fields state: $(ctl state | jq -c '{outline: (.player.outline // .outline // .spectatorOutlines // "absent")}') status: $(ctl status | jq -c '{outline: (.outline // .spectatorOutlines // "absent")}')"
echo "fresh options: spectatorOutlines=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines') fullbright=$(opt_val key_key.fullbright) line=$(opt_line 'key_key\.fullbright')"
status=$(line status); echo "fresh status: $status"
has "$status" "outlinekey=" && echo "NOTE: an outlinekey token appeared fresh: $status" || echo "no outlinekey token fresh (eight tokens; spectatorkey is spectatorHotbar)"

say "rebind gate: options-set spectatorOutlines to key.keyboard.j, readbacks BEFORE any press"
set_reply=$(ctl options-set key_key.spectatorOutlines key.keyboard.j)
echo "options-set reply: $set_reply"
ctl wait 3 >/dev/null
echo "options-get after: $(ctl options-get key_key.spectatorOutlines)"
echo "options.txt line: $(opt_line 'key_key\.spectatorOutlines')"
status=$(line status); echo "status after options-set: $status"
case "$status" in *outlinekey=*|*spectatorOutlines=*) echo "NOTE: an outlines status token appeared: $status";; *) echo "no spectatorOutlines status token is exposed; spectatorkey (spectatorHotbar) carries the spectator readback";; esac
echo "SOCOUNT rebind: get=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines')"
ctl screenshot "$EV/raw/so-bound.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/so-bound.png"

if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: asserting the impossible (a bound-j outline surface exists)"
    case "$status" in *outlinekey=key.keyboard.j*|*spectatorkey=key.keyboard.j*)
        fail "SELFTEST: bound j wrongly exposed an outline surface (status: $status)" ;;
    esac
    fail "SELFTEST: bound j correctly exposed no outline surface (no outlinekey token; spectatorkey stays $(echo "$status" | tr ' ' '\n' | grep -m1 '^spectatorkey=' | cut -d= -f2); options-get=$(opt_val key_key.spectatorOutlines))"
fi

say "purged phase: widget purge spectator (readbacks only, no press — no consumer)"
widget_purge spectator
has "$status" "spectatorkey=key.keyboard.unknown" || fail "probe purge did not unbind key.spectatorHotbar: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged readbacks: spectatorOutlines get=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines') spectatorkey=key.keyboard.unknown in status above"
ctl screenshot "$EV/raw/so-purged.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/so-purged.png"

say "reset phase: reset-category spectator restores pin defaults (outlines unknown, hotbar middle)"
reply=$(line reset-category spectator); echo "spectator reset: $reply"
has "$reply" "spectatorkey=key.mouse.middle" || fail "reset spectator did not restore key.spectatorHotbar: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset spectator wrongly touched key.attack: $reply"
echo "reset readbacks: spectatorOutlines get=$(opt_val key_key.spectatorOutlines) line=$(opt_line 'key_key\.spectatorOutlines') fullbright get=$(opt_val key_key.fullbright) line=$(opt_line 'key_key\.fullbright')"
ctl screenshot "$EV/raw/so-reset.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/so-reset.png"

echo "PROBE VERDICT spectatorOutlines_rebind_get=$(opt_val key_key.spectatorOutlines) (pin default unknown restored) fullbright_get=$(opt_val key_key.fullbright) (empty/absent: not ctl-options-backed, S73) consumer=none pin-wide (settings.keys.get/Action::SpectatorOutlines/KeyJ-arm all count 0 in gate log)"
if [ "$(opt_val key_key.spectatorOutlines)" = "key.keyboard.unknown" ]; then
    echo "PROBE DONE rebind measurable and restored; no consumer exists to press against — audit-only blocked(no-spectator-outlines-consumer) close, no vacuous leg"
else
    echo "PROBE DONE rebind did not restore to unknown — read SOCOUNT lines before deciding"
fi
