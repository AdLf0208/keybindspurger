#!/usr/bin/env bash
# Executability + countability + dispatch probe for the spectatorpress slice — evidence only.
# Expected values stated PRE-PLAY in spectatorpress-slice/gate-spectatorpress.log:
#   spectator bound middle click -> bottom-band diff LARGE; purged -> brief expects ~noise,
#     pin source predicts LARGE too (agent mouse route bypasses binding translate); probe decides.
#   X sibling (only counted if spectator fails): bound held-X+1 loads the saved row
#     (snowball wiped, selected stays 5); purged -> selected 1, snowball stays; reset -> loads again.
# Prints SPCOUNT/SPXCOUNT lines + PROBE VERDICT lines. A measured purged-large is a result, not a probe failure.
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-spprobe.XXXXXX")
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
selected_now() { ctl state | jq -r '.selected // ""'; }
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
spectator_press_phase() { # $1 label (bound|purged|reset); screenshots sp-$1-before/after.png; sets diff vars
    enter_spectator
    snap=$(seen_last "$1 before"); read -r seen_b last_b <<< "$snap"
    echo "state before $1 press: $(ctl state | jq -c '{gamemode, screen, menu, selected}')"
    ctl screenshot "$EV/raw/sp-$1-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sp-$1-before.png"
    ctl mouse middle click >/dev/null; ctl wait 5 >/dev/null
    echo "state after $1 press: $(ctl state | jq -c '{gamemode, screen, menu, selected}')"
    ctl screenshot "$EV/raw/sp-$1-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/sp-$1-after.png"
    snap=$(seen_last "$1 after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "middle-$1" key.spectatorHotbar "$seen_b" "$last_b" "$seen_a" "$last_a"
    d=$(bottom_band_diff "$EV/raw/sp-$1-before.png" "$EV/raw/sp-$1-after.png")
    echo "SPCOUNT $1 bottom-band diff (idle spectator vs after middle click) = $d"
    eval "sp_${1}_diff=$d"
}
hotbar_items() { ctl inventory | jq -c '[.hotbar[] | select(.item) | {slot, item, count}]'; }
snowball_slots() { ctl inventory | jq -r '[.hotbar[] | select(.item=="minecraft:snowball") | .slot] | join(",")'; }
hotbar_file() { find "$SCRATCH" -name 'hotbar.nbt' -type f 2>/dev/null | head -1; }
held_digit1() { # $1 activator key letter (c|x): down, wait, digit1 tap, wait, up
    [ "$(screen_now)" = playing ] || fail "held-$1 press requires screen=playing (screen=$(screen_now))"
    ctl key "$1" down >/dev/null; ctl wait 3 >/dev/null
    ctl key 1 tap >/dev/null; ctl wait 5 >/dev/null
    ctl key "$1" up >/dev/null; ctl wait 3 >/dev/null
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/spectatorpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch spectatorpress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "state keys: $(ctl state | jq -c 'keys')"
echo "screen=$(screen_now) gamemode=$(gamemode_now) selected=$(selected_now)"

say "spectator bound phase: reset spectator, enter spectator, middle click"
reply=$(line reset-category spectator); echo "spectator reset: $reply"
has "$reply" "spectatorkey=key.mouse.middle" || fail "reset spectator did not restore key.spectatorHotbar: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset spectator wrongly touched key.attack: $reply"
spectator_press_phase bound
leave_spectator
echo "SPCOUNT bound-idle-check diff(bound-before vs bound-before-after-fadeout-wait)"
ctl screenshot "$EV/raw/sp-bound-idle.png" >/dev/null 2>&1 || true
# idle noise floor in spectator: two shots with no press between (menu already faded during leave sleep is NOT re-shot here; this pair is fresh)
enter_spectator
ctl screenshot "$EV/raw/sp-idle-a.png" >/dev/null 2>&1 || true
ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/sp-idle-b.png" >/dev/null 2>&1 || true
idle_diff=$(bottom_band_diff "$EV/raw/sp-idle-a.png" "$EV/raw/sp-idle-b.png")
echo "SPCOUNT idle-idle bottom-band diff = $idle_diff (expect ~noise)"
leave_spectator

say "spectator purged phase: widget purge spectator, enter spectator, middle click"
widget_purge spectator
has "$status" "spectatorkey=key.keyboard.unknown" || fail "spectator probe purge did not unbind key.spectatorHotbar: $status"
has "$status" "attackkey=key.mouse.left" || fail "spectator probe purge wrongly unbound key.attack: $status"
spectator_press_phase purged
leave_spectator

say "spectator reset phase: reset spectator, enter spectator, middle click"
reply=$(line reset-category spectator); echo "spectator reset after purge: $reply"
has "$reply" "spectatorkey=key.mouse.middle" || fail "reset spectator did not restore after purge: $reply"
spectator_press_phase reset
leave_spectator

bound_ok=0; [ "${sp_bound_diff:-0}" -gt 2000 ] 2>/dev/null && bound_ok=1
purged_small_ok=0; [ "${sp_purged_diff:-999999}" -lt 1000 ] 2>/dev/null && purged_small_ok=1
reset_ok=0; [ "${sp_reset_diff:-0}" -gt 2000 ] 2>/dev/null && reset_ok=1
echo "PROBE VERDICT spectator bound_large=$bound_ok purged_small=$purged_small_ok reset_large=$reset_ok bound_diff=${sp_bound_diff:-?} purged_diff=${sp_purged_diff:-?} reset_diff=${sp_reset_diff:-?} idle_diff=$idle_diff"
if [ "$bound_ok" = 1 ] && [ "$purged_small_ok" = 1 ] && [ "$reset_ok" = 1 ]; then
    echo "PROBE DONE spectator executable+countable as functional death (brief route works)"
else
    echo "PROBE DONE spectator route FAILS as functional death on the agent mouse route — measured gaps above; sibling next"
fi

say "X sibling precondition: rm hotbar.nbt, give stone, select 5, held C+1 saves row0"
# back in creative gamemode after leave_spectator
reply=$(line reset-category creative); echo "creative reset: $reply"
has "$reply" "creativekey=key.keyboard.c" || fail "reset creative did not restore key.saveToolbarActivator: $reply"
opt_dir=$(dirname "$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)")
[ -n "$opt_dir" ] || fail "no options.txt under scratch"
rm -f "$opt_dir/hotbar.nbt" "$(hotbar_file)"
ctl give minecraft:stone 1 >/dev/null; ctl wait 5 >/dev/null
echo "SPXCOUNT precondition inventory after stone give: $(hotbar_items)"
ctl select 5 >/dev/null; ctl wait 3 >/dev/null
held_digit1 c
echo "SPXCOUNT precondition after C+1 save: hotbar_file=$(hotbar_file) selected=$(selected_now) (expect file present, selected 5)"

say "X bound phase: give snowball, select 5, held X+1 loads row0"
ctl give minecraft:snowball 1 >/dev/null; ctl wait 5 >/dev/null
echo "SPXCOUNT bound-before inventory: $(hotbar_items) snowball_slots=$(snowball_slots)"
ctl select 5 >/dev/null; ctl wait 3 >/dev/null
echo "selected before bound X press: $(selected_now) (expect 5)"
snap=$(seen_last "x+1 bound before"); read -r seen_b last_b <<< "$snap"
held_digit1 x
echo "SPXCOUNT bound-after inventory: $(hotbar_items) snowball_slots=$(snowball_slots) selected=$(selected_now) (expect snowball gone, selected 5)"
ctl screenshot "$EV/raw/spx-bound-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/spx-bound-after.png"
snap=$(seen_last "x+1 bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict x+1-bound key.loadToolbarActivator "$seen_b" "$last_b" "$seen_a" "$last_a"
x_bound_sel=$(selected_now); x_bound_snow=$(snowball_slots)

say "X purged phase: widget purge creative, give snowball, select 5, held X+1"
widget_purge creative
has "$status" "creativekey=key.keyboard.unknown" || fail "creative probe purge did not unbind save activator: $status"
ctl give minecraft:snowball 1 >/dev/null; ctl wait 5 >/dev/null
echo "SPXCOUNT purged-before inventory: $(hotbar_items) snowball_slots=$(snowball_slots)"
ctl select 5 >/dev/null; ctl wait 3 >/dev/null
echo "selected before purged X press: $(selected_now) (expect 5)"
snap=$(seen_last "x+1 purged before"); read -r seen_b last_b <<< "$snap"
held_digit1 x
echo "SPXCOUNT purged-after inventory: $(hotbar_items) snowball_slots=$(snowball_slots) selected=$(selected_now) (expect snowball stays, selected 1)"
ctl screenshot "$EV/raw/spx-purged-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/spx-purged-after.png"
snap=$(seen_last "x+1 purged after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict x+1-purged key.loadToolbarActivator "$seen_b" "$last_b" "$seen_a" "$last_a"
x_purged_sel=$(selected_now); x_purged_snow=$(snowball_slots)

say "X reset phase: reset creative, select 5 (snowball still there), held X+1 loads again"
reply=$(line reset-category creative); echo "creative reset after purge: $reply"
has "$reply" "creativekey=key.keyboard.c" || fail "reset creative did not restore after purge: $reply"
echo "SPXCOUNT reset-before inventory: $(hotbar_items) snowball_slots=$(snowball_slots)"
ctl select 5 >/dev/null; ctl wait 3 >/dev/null
echo "selected before reset X press: $(selected_now) (expect 5)"
snap=$(seen_last "x+1 reset before"); read -r seen_b last_b <<< "$snap"
held_digit1 x
echo "SPXCOUNT reset-after inventory: $(hotbar_items) snowball_slots=$(snowball_slots) selected=$(selected_now) (expect snowball gone, selected 5)"
ctl screenshot "$EV/raw/spx-reset-after.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/spx-reset-after.png"
snap=$(seen_last "x+1 reset after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict x+1-reset key.loadToolbarActivator "$seen_b" "$last_b" "$seen_a" "$last_a"
x_reset_sel=$(selected_now); x_reset_snow=$(snowball_slots)

xb_ok=0; [ "$x_bound_sel" = 5 ] && [ -z "$x_bound_snow" ] && xb_ok=1
xp_ok=0; [ "$x_purged_sel" = 1 ] && [ -n "$x_purged_snow" ] && xp_ok=1
xr_ok=0; [ "$x_reset_sel" = 5 ] && [ -z "$x_reset_snow" ] && xr_ok=1
echo "PROBE VERDICT sibling bound_loads=$xb_ok purged_no_load=$xp_ok reset_loads=$xr_ok"
if [ "$xb_ok" = 1 ] && [ "$xp_ok" = 1 ] && [ "$xr_ok" = 1 ]; then
    echo "PROBE DONE sibling X+digit executable+countable (all six expectations measured)"
else
    echo "PROBE DONE sibling NOT fully executable/countable as expected — read SPXCOUNT lines"
fi
