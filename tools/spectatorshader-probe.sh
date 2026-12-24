#!/usr/bin/env bash
# Gate probe for the spectatorshader slice (key.toggleSpectatorShaderEffects,
# F4, misc) — evidence only, not shipped. Expected values stated PRE-PLAY in
# spectatorshader-slice/gate-spectatorshader.log:
#   code predicts bound F4 is INERT (0 consumers of the Action, 0 KeyF4 arms in
#   play_keys.rs): every bound tap flips no counted surface (state nonvolatile
#   diff empty, messages delta 0, ui [], screenshot diffs at the idle floor),
#   screen playing + gamemode exact, dispatch seen/last unchanged.
#   Spectator rig: gamemode spectator (parsed) -> summon creeper -> /spectate
#   creeper; whether the spectated-creeper frame differs from own-spectator is
#   measured, then bound F4 taps in that rig (x2).
#   Layers control: plain F4 alone leaves screen/gamemode exact (switchGameMode
#   inert without F3); F3+F4 bound opens gamemode-switcher (§56 shape, Esc close).
# Prints F4COUNT lines + PROBE VERDICT. A measured inert bound tap is a result
# (blocked verdict), not a probe failure.
# SELFTEST=1 asserts the F4 effect SURVIVED its misc purge (a flip on the
# purged tap) -> FAIL/EXIT:1 by observing no flip.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/spectatorshader-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
SELFTEST=${SELFTEST:-0}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-f4probe.XXXXXX")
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
msg_len() { ctl messages 50 | jq '[.chat[]] | length'; }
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
opt_get() { ctl options-get "$1" 2>/dev/null | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_line() {
    local f; f=$(find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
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
region_diff() { # $1 $2 PNGs; $3 x0% $4 x1% $5 y0% $6 y1%; counted differing pixels, max-channel-diff > 16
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
                a = row[i-bpp] if i >= bpp else 0; b = prev[i]; c = prev[i-bpp] if i >= bpp else 0
                pp = a + b - c; pa, pb, pc = abs(pp-a), abs(pp-b), abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
        out[y*stride:(y+1)*stride] = row; prev = row
    return w, h, bpp, bytes(out)
A = decode(sys.argv[1]); B = decode(sys.argv[2]); w, h = A[0], A[1]
wa, ha, ba, pa = A; wb, hb, bb, pb = B
x0, x1, y0, y1 = (int(v) for v in sys.argv[3:7]); n = 0
for y in range(h*y0//100, min(h*y1//100, hb)):
    for x in range(w*x0//100, min(w*x1//100, wb)):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        if max(abs(pa[i+k]-pb[j+k]) for k in range(min(ba, bb))) > 16: n += 1
print(n)
PY
}
state_flatten_diff() { # $1 before.json $2 after.json; nonvolatile differing leaf paths (ticks/time/input/swings segments excluded)
    python3 - "$1" "$2" <<'PY'
import json, sys
def flat(o, pfx, out):
    vol = {"ticks", "time", "input", "swings"}
    if isinstance(o, dict):
        for k in sorted(o):
            if k in vol: continue
            flat(o[k], f"{pfx}.{k}" if pfx else k, out)
    elif isinstance(o, list):
        for i, v in enumerate(o): flat(v, f"{pfx}[{i}]", out)
    else:
        out[pfx] = o
    return out
a = flat(json.load(open(sys.argv[1])), "", {}); b = flat(json.load(open(sys.argv[2])), "", {})
d = [(k, a.get(k, "<absent>"), b.get(k, "<absent>")) for k in sorted(set(a) | set(b)) if a.get(k) != b.get(k)]
print(f"count={len(d)}")
for k, x, y in d[:20]: print(f"  {k}: {x!r} -> {y!r}")
PY
}
f4_tap_phase() { # $1 label; $2 screenshot prefix stem. Sets f4count_<label>_state_n, _msg_d, _centre, _full, _screen, _gamemode
    local label=$1 stem=$2
    ctl state > "$EV/raw/f4-$label-before.json"
    local m0; m0=$(msg_len)
    ctl screenshot "$EV/raw/$stem-before.png" >/dev/null 2>&1 || true
    ctl wait 3 >/dev/null
    ctl screenshot "$EV/raw/$stem-idle.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/$stem-before.png $EV/raw/$stem-idle.png"
    local idle_c idle_f
    idle_c=$(region_diff "$EV/raw/$stem-before.png" "$EV/raw/$stem-idle.png" 20 80 20 80)
    idle_f=$(region_diff "$EV/raw/$stem-before.png" "$EV/raw/$stem-idle.png" 0 100 0 100)
    echo "F4COUNT $label idle-idle centre=$idle_c full=$idle_f (noise floor, stated pre-play class)"
    ctl key f4 tap >/dev/null; ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/$stem-after.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/$stem-after.png"
    ctl state > "$EV/raw/f4-$label-after.json"
    local m1; m1=$(msg_len)
    local dc df scr gm sn mm
    dc=$(region_diff "$EV/raw/$stem-idle.png" "$EV/raw/$stem-after.png" 20 80 20 80)
    df=$(region_diff "$EV/raw/$stem-idle.png" "$EV/raw/$stem-after.png" 0 100 0 100)
    scr=$(screen_now); gm=$(gamemode_now)
    sn=$(state_flatten_diff "$EV/raw/f4-$label-before.json" "$EV/raw/f4-$label-after.json")
    mm=$((m1 - m0))
    echo "F4COUNT $label screen=$scr gamemode=$gm messages $m0->$m1 (delta $mm) centre_diff=$dc (idle $idle_c) full_diff=$df (idle $idle_f) ui=[$(ctl ui | jq -c '.widgets[]? | .label' | head -5 | tr '\n' ';')]"
    echo "F4COUNT $label state-flatten-diff: $sn"
    eval "f4_${label}_centre=$dc"; eval "f4_${label}_full=$df"; eval "f4_${label}_idle_c=$idle_c"
    eval "f4_${label}_msg_d=$mm"; eval "f4_${label}_screen=$scr"; eval "f4_${label}_gamemode=$gm"
    eval "f4_${label}_state_n=$(echo "$sn" | head -1 | sed 's/count=//')"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/spectatorshader-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch spectatorshader probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) gamemode=$(gamemode_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "options togglespec=$(opt_get key_key.toggleSpectatorShaderEffects) switch=$(opt_get key_key.debug.switchGameMode)"
echo "options lines: togglespec=$(opt_line 'key_key\.toggleSpectatorShaderEffects') switch=$(opt_line 'key_key\.debug\.switchGameMode')"

say "fresh phase: plain F4 tap BEFORE any /keybindspurger chat command (clean bound measurement)"
f4_tap_phase fresh f4f-fresh
echo "F4COUNT fresh-after ui-widgets=$(ctl ui | jq -c '.widgets')"

say "fresh dotted phase: ctl key key.keyboard.f4 tap"
ctl state > "$EV/raw/f4-freshdotted-before.json"
ctl key key.keyboard.f4 tap >/dev/null; ctl wait 5 >/dev/null
ctl state > "$EV/raw/f4-freshdotted-after.json"
echo "F4COUNT freshdotted screen=$(screen_now) gamemode=$(gamemode_now) state-flatten-diff: $(state_flatten_diff "$EV/raw/f4-freshdotted-before.json" "$EV/raw/f4-freshdotted-after.json")"

say "bound phase: reset misc, dispatch snapshot, F4 tap"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset misc wrongly touched key.attack: $reply"
case "$reply" in *shaderkey=*|*spectatorshaderkey=*) echo "NOTE: a shader status token appeared: $reply";; *) echo "no shader-effects status token is exposed; screenshotkey carries the misc purge readback";; esac
snap=$(seen_last "f4-bound before"); read -r seen_b last_b <<< "$snap"
f4_tap_phase bound f4f-bound
snap=$(seen_last "f4-bound after"); read -r seen_a last_a <<< "$snap"
dispatch_verdict "f4-bound" key.toggleSpectatorShaderEffects "$seen_b" "$last_b" "$seen_a" "$last_a"

say "spectator rig (bound): gamemode spectator parsed, summon creeper, spectate it, F4 taps"
ctl look 0 0 >/dev/null
ctl command "gamemode spectator" >/dev/null; ctl wait 10 >/dev/null
echo "rig gamemode=$(gamemode_now) screen=$(screen_now) (expected spectator/playing)"
[ "$(gamemode_now)" = spectator ] || fail "gamemode spectator did not take (gamemode=$(gamemode_now))"
[ "$(screen_now)" = playing ] || fail "spectator entry left screen != playing (screen=$(screen_now))"
ctl screenshot "$EV/raw/f4f-spec-idle.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/f4f-spec-idle.png (own-spectator frame, before spectate)"
summon_reply=$(ctl command "summon minecraft:creeper ~ ~ ~ {NoAI:1b}" 2>&1); ctl wait 10 >/dev/null
echo "summon reply: $summon_reply"
echo "creeper entities after summon: $(ctl entities 32 minecraft:creeper | jq -c '.entities // .')"
spec_reply=$(ctl command "spectate @e[type=minecraft:creeper,limit=1]" 2>&1); ctl wait 10 >/dev/null
echo "spectate reply: $spec_reply"
echo "state after spectate: $(ctl state | jq -c '{screen, gamemode, selected, player: {position: .player.position, yaw: .player.yaw}}')"
echo "state keys containing camera/spectat/target: $(ctl state | jq -r 'paths | join(".")' | grep -i "camera\|spectat" | head -10 || true)"
ctl screenshot "$EV/raw/f4f-spec-creeper-before.png" >/dev/null 2>&1 || true
ctl wait 3 >/dev/null
ctl screenshot "$EV/raw/f4f-spec-creeper-idle.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/f4f-spec-creeper-before.png f4f-spec-creeper-idle.png"
rig_centre=$(region_diff "$EV/raw/f4f-spec-idle.png" "$EV/raw/f4f-spec-creeper-before.png" 20 80 20 80)
rig_full=$(region_diff "$EV/raw/f4f-spec-idle.png" "$EV/raw/f4f-spec-creeper-before.png" 0 100 0 100)
echo "F4COUNT spectate-rig own-vs-creeper centre=$rig_centre full=$rig_full (does the rig establish a spectated frame at all?)"
ctl state > "$EV/raw/f4-specrig-before.json"
m0=$(msg_len)
snap=$(seen_last "f4-spectator-rig before"); read -r rig_seen_b rig_last_b <<< "$snap"
ctl key f4 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/f4f-spec-creeper-after1.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/f4f-spec-creeper-after1.png"
ctl state > "$EV/raw/f4-specrig-after1.json"
m1=$(msg_len)
d1c=$(region_diff "$EV/raw/f4f-spec-creeper-idle.png" "$EV/raw/f4f-spec-creeper-after1.png" 20 80 20 80)
d1f=$(region_diff "$EV/raw/f4f-spec-creeper-idle.png" "$EV/raw/f4f-spec-creeper-after1.png" 0 100 0 100)
echo "F4COUNT specrig tap1 screen=$(screen_now) gamemode=$(gamemode_now) messages $m0->$m1 centre=$d1c full=$d1f state-flatten-diff: $(state_flatten_diff "$EV/raw/f4-specrig-before.json" "$EV/raw/f4-specrig-after1.json")"
ctl key f4 tap >/dev/null; ctl wait 5 >/dev/null
ctl screenshot "$EV/raw/f4f-spec-creeper-after2.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/f4f-spec-creeper-after2.png"
d2c=$(region_diff "$EV/raw/f4f-spec-creeper-after1.png" "$EV/raw/f4f-spec-creeper-after2.png" 20 80 20 80)
d2f=$(region_diff "$EV/raw/f4f-spec-creeper-after1.png" "$EV/raw/f4f-spec-creeper-after2.png" 0 100 0 100)
snap=$(seen_last "f4-spectator-rig after"); read -r rig_seen_a rig_last_a <<< "$snap"
dispatch_verdict "f4-specrig" key.toggleSpectatorShaderEffects "$rig_seen_b" "$rig_last_b" "$rig_seen_a" "$rig_last_a"
echo "F4COUNT specrig tap2 screen=$(screen_now) gamemode=$(gamemode_now) centre_vs_tap1=$d2c full_vs_tap1=$d2f"
f4_specrig_centre=$d1c; f4_specrig_full=$d1f; f4_specrig_state_n=$(state_flatten_diff "$EV/raw/f4-specrig-before.json" "$EV/raw/f4-specrig-after1.json" | head -1 | sed 's/count=//')
ctl command "spectate" >/dev/null; ctl wait 5 >/dev/null
ctl command "gamemode creative" >/dev/null; ctl wait 10 >/dev/null
echo "rig leave gamemode=$(gamemode_now) screen=$(screen_now) (expected creative/playing)"
[ "$(gamemode_now)" = creative ] || fail "gamemode creative did not restore after the rig (gamemode=$(gamemode_now))"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null

say "purged phase: widget purge misc (screenshotkey readback), F4 tap"
widget_purge misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "probe purge did not unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged readbacks: togglespec=$(opt_get key_key.toggleSpectatorShaderEffects) switch=$(opt_get key_key.debug.switchGameMode) line-toggle=$(opt_line 'key_key\.toggleSpectatorShaderEffects') line-switch=$(opt_line 'key_key\.debug\.switchGameMode')"

if [ "$SELFTEST" = 1 ]; then
    f4_tap_phase purged f4f-purged
    say "SELFTEST: asserting the impossible (the F4 effect survived its misc purge)"
    [ "${f4_purged_centre:-99999}" -lt 5000 ] && [ "${f4_purged_full:-999999}" -lt 5000 ] && [ "${f4_purged_state_n:-9}" = 0 ] && [ "${f4_purged_msg_d:-9}" = 0 ] \
        || fail "SELFTEST: the F4 effect wrongly flipped under the purge (centre=${f4_purged_centre:-?} full=${f4_purged_full:-?} state_n=${f4_purged_state_n:-?} msg_d=${f4_purged_msg_d:-?})"
    fail "SELFTEST: the F4 effect correctly did not flip under the misc purge (centre=${f4_purged_centre:-?} full=${f4_purged_full:-?} state_n=${f4_purged_state_n:-?} msg_d=${f4_purged_msg_d:-?})"
fi

f4_tap_phase purged f4f-purged

say "layer control: reset misc+debug; plain F4 alone inert; F3+F4 opens switcher (debug layer alive bound)"
reply=$(line reset-category misc); echo "misc reset after purge: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc after purge did not restore key.screenshot: $reply"
echo "reset readbacks: togglespec=$(opt_get key_key.toggleSpectatorShaderEffects) switch=$(opt_get key_key.debug.switchGameMode)"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
[ "$(screen_now)" = playing ] || fail "layer control entry screen != playing (screen=$(screen_now))"
ctl key f4 tap >/dev/null; ctl wait 5 >/dev/null
echo "F4COUNT layer-control plain-f4-alone screen=$(screen_now) gamemode=$(gamemode_now) (expected playing/creative exact — switchGameMode inert without F3)"
plain_screen=$(screen_now); plain_gm=$(gamemode_now)
ctl key f3 down >/dev/null; ctl wait 3 >/dev/null
ctl key f4 tap >/dev/null; ctl wait 5 >/dev/null
chord_screen=$(screen_now)
echo "F4COUNT layer-control f3+f4 chord screen=$chord_screen gamemode=$(gamemode_now) (expected gamemode-switcher/creative, §56 shape)"
ctl screenshot "$EV/raw/f4f-chord-open.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/f4f-chord-open.png"
ctl key esc tap >/dev/null; ctl wait 5 >/dev/null
echo "F4COUNT layer-control after Esc screen=$(screen_now) (expected playing)"
ctl key f3 up >/dev/null; ctl wait 5 >/dev/null
echo "F4COUNT layer-control after f3 up screen=$(screen_now) gamemode=$(gamemode_now)"

countable=0
for v in "${f4_fresh_centre:-0}" "${f4_bound_centre:-0}" "${f4_specrig_centre:-0}"; do [ "$v" -gt 5000 ] 2>/dev/null && countable=1; done
for v in "${f4_fresh_full:-0}" "${f4_bound_full:-0}" "${f4_specrig_full:-0}"; do [ "$v" -gt 5000 ] 2>/dev/null && countable=1; done
for v in "${f4_fresh_state_n:-0}" "${f4_bound_state_n:-0}" "${f4_specrig_state_n:-0}"; do [ "$v" != 0 ] && [ -n "$v" ] && countable=1; done
for v in "${f4_fresh_msg_d:-0}" "${f4_bound_msg_d:-0}"; do [ "$v" != 0 ] && countable=1; done
echo "PROBE VERDICT countable=$countable fresh_centre=${f4_fresh_centre:-?} fresh_full=${f4_fresh_full:-?} fresh_state_n=${f4_fresh_state_n:-?} fresh_msg_d=${f4_fresh_msg_d:-?} bound_centre=${f4_bound_centre:-?} bound_full=${f4_bound_full:-?} bound_state_n=${f4_bound_state_n:-?} bound_msg_d=${f4_bound_msg_d:-?} specrig_centre=${f4_specrig_centre:-?} specrig_full=${f4_specrig_full:-?} specrig_state_n=${f4_specrig_state_n:-?} rig_own_vs_creeper_centre=$rig_centre full=$rig_full purged_centre=${f4_purged_centre:-?} purged_full=${f4_purged_full:-?} purged_state_n=${f4_purged_state_n:-?} plain_screen=$plain_screen plain_gamemode=$plain_gm chord_screen=$chord_screen dispatch bound seen $seen_b->$seen_a last $last_b->$last_a specrig seen $rig_seen_b->$rig_seen_a last $rig_last_b->$rig_last_a"
if [ "$countable" = 1 ]; then
    echo "PROBE DONE bound F4 flips a counted surface — build the functional leg"
else
    echo "PROBE DONE bound F4 flips NOTHING countable in any rig tried — audit-only blocked(<measured gap>)"
fi
