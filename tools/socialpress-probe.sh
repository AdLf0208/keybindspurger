#!/usr/bin/env bash
# Gate probe for the socialpress slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in socialpress-slice/gate-socialpress.log:
#   local world arm A (message): screen stays "playing", the action-bar overlay text
#   "Social Interactions are only available in Multiplayer worlds" is drawn for 60
#   ticks (screenshot band diff large), and NO new ctl messages line is expected
#   (say_system_now is narrator-only at this pin).
#   purged (widget multiplayer): chatkey=key.keyboard.unknown, band diff ~idle.
#   reset: chatkey=key.keyboard.t, band diff large again.
#   arm B would show screen "social" — measured either way.
#   dispatch verdict printed per phase (§17 method).
# Prints SPCOUNT lines + PROBE VERDICT. A measured pattern other than the
# expectations above is a result (blocked gap), not a probe failure.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger-e2e
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
TEXT="Social Interactions are only available in Multiplayer worlds"
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-pprobe.XXXXXX")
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
msg_text_count() { # exact-text occurrences in the recent chat history
    ctl messages 25 | jq -r '.chat[]' | grep -c -F "$TEXT" || true
}
action_band_diff() { # $1 $2 PNG paths; counted differing pixels x[15%,85%] y[69%,74%], max-channel-diff > 16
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
for y in range(h*69//100, min(h*74//100, hb)):
    for x in range(w*15//100, min(w*85//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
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
press_phase() { # $1 label (fresh|bound|purged|reset)
    local label=$1
    if [ "$label" != fresh ]; then
        snap=$(seen_last "p-$label before"); read -r seen_b last_b <<< "$snap"
    else
        seen_b="NA"; last_b="NA"
    fi
    ctl screenshot "$EV/raw/sp-$label-before.png" >/dev/null 2>&1 || true
    mc_before=$(msg_text_count)
    echo "SPCOUNT $label screenshot-before: $EV/raw/sp-$label-before.png messages_text_count=$mc_before screen=$(screen_now)"
    echo "state before $label p tap: $(ctl state | jq -c '{screen, gamemode, selected}')"
    ctl key p tap >/dev/null
    ctl screenshot "$EV/raw/sp-$label-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sp-$label-after.png"
    scr=$(screen_now)
    mc_after=$(msg_text_count)
    d=$(action_band_diff "$EV/raw/sp-$label-before.png" "$EV/raw/sp-$label-after.png")
    echo "SPCOUNT $label screen after ctl key p tap = $scr messages_text_count_before=$mc_before after=$mc_after action_band_diff=$d"
    echo "SPCOUNT $label messages tail: $(ctl messages 12 | jq -r '.chat[]' | tail -3 | tr '\n' '|')"
    echo "state after $label p tap: $(ctl state | jq -c '{screen, gamemode, selected}')"
    if [ "$scr" = social ]; then
        ctl key esc tap >/dev/null; ctl wait 3 >/dev/null
        echo "SPCOUNT $label screen after Esc = $(screen_now) (expect playing)"
    fi
    if [ "$label" != fresh ]; then
        snap=$(seen_last "p-$label after"); read -r seen_a last_a <<< "$snap"
        dispatch_verdict "p-$label" key.socialInteractions "$seen_b" "$last_b" "$seen_a" "$last_a"
    fi
    eval "sp_${label}_screen=$scr"
    eval "sp_${label}_diff=$d"
    eval "sp_${label}_mc_after=$mc_after"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/socialpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch socialpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"

say "fresh phase: p tap BEFORE any /keybindspurger chat command (clean measurement)"
press_phase fresh

say "rig: reset multiplayer"
reply=$(line reset-category multiplayer); echo "multiplayer reset: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset multiplayer did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset multiplayer wrongly touched key.attack: $reply"
case "$reply" in *socialkey=*|*socialinteractionskey=*) echo "NOTE: a social status token appeared: $reply";; *) echo "no social status token is exposed; chatkey carries the multiplayer purge readback";; esac

say "bound phase: p tap"
press_phase bound

say "purged phase: widget purge multiplayer, chatkey readback, p tap"
widget_purge multiplayer
has "$status" "chatkey=key.keyboard.unknown" || fail "probe purge did not unbind key.chat: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
press_phase purged

say "reset phase: reset multiplayer, p tap"
reply=$(line reset-category multiplayer); echo "multiplayer reset after purge: $reply"
has "$reply" "chatkey=key.keyboard.t" || fail "reset after purge did not restore key.chat: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset after purge wrongly touched key.attack: $reply"
press_phase reset

echo "PROBE VERDICT fresh_screen=${sp_fresh_screen:-?} fresh_diff=${sp_fresh_diff:-?} bound_screen=${sp_bound_screen:-?} bound_diff=${sp_bound_diff:-?} bound_mc=${sp_bound_mc_after:-?} purged_screen=${sp_purged_screen:-?} purged_diff=${sp_purged_diff:-?} purged_mc=${sp_purged_mc_after:-?} reset_screen=${sp_reset_screen:-?} reset_diff=${sp_reset_diff:-?} reset_mc=${sp_reset_mc_after:-?}"
if [ "${sp_bound_screen:-}" = playing ] && [ "${sp_purged_screen:-}" = playing ] && [ "${sp_reset_screen:-}" = playing ]; then
    echo "PROBE DONE arm A measured locally (screen stays playing); band diff carries the effect"
elif [ "${sp_bound_screen:-}" = social ] && [ "${sp_purged_screen:-}" = playing ] && [ "${sp_reset_screen:-}" = social ]; then
    echo "PROBE DONE arm B measured locally (screen social/playing/social)"
else
    echo "PROBE DONE P tap does NOT measure as stated — blocked gap above; read SPCOUNT lines"
fi
