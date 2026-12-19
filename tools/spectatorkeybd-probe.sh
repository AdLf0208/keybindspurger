#!/usr/bin/env bash
# Rebind + translate-route probe for the spectatorkeybd slice — evidence only, not shipped.
# Expected values stated PRE-PLAY in spectatorkeybd-slice/gate-spectatorkeybd.log:
#   options-set key_key.spectatorHotbar key.keyboard.z -> options-get/status/options.txt read z;
#   bound `ctl key z tap` in spectator -> bottom-band diff >2000 (menu via translate);
#   widget-purged z press (spectatorkey=unknown) -> diff <1000;
#   reset (spectatorkey=key.mouse.middle) + ctl mouse middle click -> diff >2000;
#   idle-idle pair -> <1000. Dispatch verdict printed per phase (§17 method).
# Prints SKBCOUNT lines + PROBE VERDICT lines. A measured pattern other than the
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-skbprobe.XXXXXX")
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
gamemode_now() { ctl state | jq -r '.gamemode // ""'; }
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
bottom_band_diff() { # $1 $2 PNG paths; counted differing pixels x[25%,75%] y[88%,100%], max-channel-diff > 16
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
for y in range(h*88//100, min(h, hb)):
    for x in range(w*25//100, min(w*75//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
enter_spectator() {
    ctl look 0 0 >/dev/null
    ctl command "gamemode spectator" >/dev/null; ctl wait 10 >/dev/null
    gm=$(gamemode_now)
    echo "gamemode after enter: $gm screen=$(screen_now) state-subset=$(ctl state | jq -c '{gamemode, screen, menu, selected}')"
    [ "$gm" = spectator ] || fail "gamemode spectator did not take (gamemode=$gm)"
    [ "$(screen_now)" = playing ] || fail "spectator entry left screen != playing (screen=$(screen_now))"
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
}
leave_spectator() {
    sleep 8   # spectator menu fade-out (5000+2000ms) so no menu survives into the next phase
    ctl command "gamemode creative" >/dev/null; ctl wait 10 >/dev/null
    gm=$(gamemode_now)
    echo "gamemode after leave: $gm screen=$(screen_now)"
    [ "$gm" = creative ] || fail "gamemode creative did not take back (gamemode=$gm)"
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
}
keyboard_press_phase() { # $1 label (bound|purged); device: ctl key z tap
    enter_spectator
    snap=$(seen_last "z-$1 before"); read -r seen_b last_b <<< "$snap"
    echo "state before $1 z press: $(ctl state | jq -c '{gamemode, screen, menu, selected}')"
    ctl screenshot "$EV/raw/skb-$1-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/skb-$1-before.png"
    ctl key z tap >/dev/null; ctl wait 5 >/dev/null
    echo "state after $1 z press: $(ctl state | jq -c '{gamemode, screen, menu, selected}')"
    ctl screenshot "$EV/raw/skb-$1-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/skb-$1-after.png"
    snap=$(seen_last "z-$1 after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "z-$1" key.spectatorHotbar "$seen_b" "$last_b" "$seen_a" "$last_a"
    d=$(bottom_band_diff "$EV/raw/skb-$1-before.png" "$EV/raw/skb-$1-after.png")
    echo "SKBCOUNT $1 bottom-band diff (idle spectator vs after ctl key z tap) = $d"
    eval "skb_${1}_diff=$d"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/spectatorkeybd-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch spectatorkeybd probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) gamemode=$(gamemode_now)"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null

say "rebind gate: reset spectator (pin default), then options-set to key.keyboard.z"
reply=$(line reset-category spectator); echo "spectator reset: $reply"
has "$reply" "spectatorkey=key.mouse.middle" || fail "reset spectator did not restore key.spectatorHotbar: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset spectator wrongly touched key.attack: $reply"
ctl wait 10 >/dev/null
echo "options-get before: $(ctl options-get key_key.spectatorHotbar)"
set_reply=$(ctl options-set key_key.spectatorHotbar key.keyboard.z)
echo "options-set reply: $set_reply"
set_ok=$(echo "$set_reply" | jq -r '.ok // false')
set_val=$(echo "$set_reply" | jq -r '.option.value // ""')
echo "options-get after: $(ctl options-get key_key.spectatorHotbar)"
get_val=$(ctl options-get key_key.spectatorHotbar | jq -r '.options["key_key.spectatorHotbar"].value // ""')
status=$(line status); echo "status after options-set: $status"
optfile=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
[ -n "$optfile" ] || fail "no options.txt under scratch after options-set"
optline=$(grep -m1 '^key_key.spectatorHotbar:' "$optfile" || true)
echo "options.txt ($optfile) line: $optline"
rebind_ok=0
if [ "$set_ok" = true ] && [ "$set_val" = key.keyboard.z ] && [ "$get_val" = key.keyboard.z ] \
   && [ "$optline" = "key_key.spectatorHotbar:key.keyboard.z" ]; then rebind_ok=1; fi
has "$status" "spectatorkey=key.keyboard.z" && tok_ok=1 || tok_ok=0
has "$status" "attackkey=key.mouse.left" || fail "options-set wrongly touched key.attack: $status"
echo "SKBCOUNT rebind set_ok=$set_ok set_val=$set_val get_val=$get_val optline=$optline spectatorkey_token_ok=$tok_ok"

say "idle-idle noise floor in spectator (no press between the pair)"
enter_spectator
ctl screenshot "$EV/raw/skb-idle-a.png" >/dev/null 2>&1 || true
ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/skb-idle-b.png" >/dev/null 2>&1 || true
idle_diff=$(bottom_band_diff "$EV/raw/skb-idle-a.png" "$EV/raw/skb-idle-b.png")
echo "SKBCOUNT idle-idle bottom-band diff = $idle_diff (expect <1000)"
leave_spectator

say "bound keyboard phase: spectatorHotbar=z, enter spectator, ctl key z tap"
keyboard_press_phase bound
leave_spectator

say "purged keyboard phase: widget purge spectator, enter spectator, ctl key z tap"
widget_purge spectator
has "$status" "spectatorkey=key.keyboard.unknown" || fail "spectator probe purge did not unbind key.spectatorHotbar: $status"
has "$status" "attackkey=key.mouse.left" || fail "spectator probe purge wrongly touched key.attack: $status"
keyboard_press_phase purged
leave_spectator

say "reset phase: reset spectator (pin default middle), enter spectator, ctl mouse middle click"
reply=$(line reset-category spectator); echo "spectator reset after purge: $reply"
has "$reply" "spectatorkey=key.mouse.middle" || fail "reset spectator did not restore after purge: $reply"
enter_spectator
snap=$(seen_last "middle-reset before"); read -r seen_b last_b <<< "$snap"
echo "state before reset middle press: $(ctl state | jq -c '{gamemode, screen, menu, selected}')"
ctl screenshot "$EV/raw/skb-reset-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/skb-reset-before.png"
ctl mouse middle click >/dev/null; ctl wait 5 >/dev/null
echo "state after reset middle press: $(ctl state | jq -c '{gamemode, screen, menu, selected}')"
ctl screenshot "$EV/raw/skb-reset-after.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/skb-reset-after.png"
snap=$(seen_last "middle-reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict middle-reset key.spectatorHotbar "$seen_b" "$last_b" "$seen_a" "$last_a"
reset_diff=$(bottom_band_diff "$EV/raw/skb-reset-before.png" "$EV/raw/skb-reset-after.png")
echo "SKBCOUNT reset bottom-band diff (idle spectator vs after ctl mouse middle click) = $reset_diff"
leave_spectator

bound_ok=0; [ "${skb_bound_diff:-0}" -gt 2000 ] 2>/dev/null && bound_ok=1
purged_small_ok=0; [ "${skb_purged_diff:-999999}" -lt 1000 ] 2>/dev/null && purged_small_ok=1
reset_ok=0; [ "${reset_diff:-0}" -gt 2000 ] 2>/dev/null && reset_ok=1
idle_ok=0; [ "${idle_diff:-999999}" -lt 1000 ] 2>/dev/null && idle_ok=1
echo "PROBE VERDICT rebind=$rebind_ok token=$tok_ok bound_large=$bound_ok purged_small=$purged_small_ok reset_large=$reset_ok idle_small=$idle_ok bound_diff=${skb_bound_diff:-?} purged_diff=${skb_purged_diff:-?} reset_diff=${reset_diff:-?} idle_diff=$idle_diff"
if [ "$rebind_ok" = 1 ] && [ "$tok_ok" = 1 ] && [ "$bound_ok" = 1 ] && [ "$purged_small_ok" = 1 ] && [ "$reset_ok" = 1 ] && [ "$idle_ok" = 1 ]; then
    echo "PROBE DONE spectator keyboard rebind executable+countable via the translate route"
else
    echo "PROBE DONE spectator keyboard route does NOT measure as functional death — blocked gap above; read SKBCOUNT lines"
fi
