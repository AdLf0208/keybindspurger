#!/usr/bin/env bash
# Probe2 for the spectatorshader slice — corrected instrument (gate addendum in
# spectatorshader-slice/gate-spectatorshader.log, stated pre-play):
#   probe1's countable=1 was instrument drift (unequal shot intervals, a chat
#   insertion between frames, an underground spectate camera). This probe uses
#   a built stone platform, a NoAI creeper summoned ON it 3 blocks east,
#   spectate-nearest within 10 blocks, no chat commands between frames of a
#   pair, and EQUAL-INTERVAL control pairs (shot, wait20, shot) vs tap pairs
#   (tap, wait20, shot) in creative and in the spectator-creeper rig.
#   Countable ONLY on the toggle signature: tap diff >> control diff AND the
#   second tap returns the frame (first->last diff << tap diffs).
#   Counted region: upper-centre x[20%,80%] y[5%,60%] thr>16 (full-screen
#   shader overlay; chat/tips excluded), plus centre/full for the record.
# SELFTEST=1 asserts the bound spectator tap flipped the frame -> FAIL/EXIT:1
# by observing no flip (audit-only outcome).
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
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-f4probe2.XXXXXX")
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
region_diff() { # $1 $2 PNGs; $3 x0% $4 x1% $5 y0% $6 y1%; max-channel-diff > 16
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
state_flatten_diff() { # $1 before.json $2 after.json (volatile segments excluded)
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
pair_diffs() { # $1 label $2 pngA $3 pngB (under $EV/raw) — prints F4COUNT line, upper-centre + centre + full
    local u c f
    u=$(region_diff "$EV/raw/$2" "$EV/raw/$3" 20 80 5 60)
    c=$(region_diff "$EV/raw/$2" "$EV/raw/$3" 20 80 20 80)
    f=$(region_diff "$EV/raw/$2" "$EV/raw/$3" 0 100 0 100)
    echo "F4COUNT $1 uppercentre=$u centre=$c full=$f ($2 vs $3)"
    eval "p2_${1}_u=$u"; eval "p2_${1}_c=$c"; eval "p2_${1}_f=$f"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/spectatorshader-probe2-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch spectatorshader probe2 world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) gamemode=$(gamemode_now) options togglespec=$(opt_get key_key.toggleSpectatorShaderEffects) switch=$(opt_get key_key.debug.switchGameMode)"

say "platform rig: fill stone y99 x[-2,2] z[-2,6], tp (0.5,100,0.5), look -90 0 (east +X)"
fill_reply=$(ctl command "fill -2 99 -2 2 99 6 minecraft:stone" 2>&1); ctl wait 10 >/dev/null
echo "fill reply: $fill_reply"
tp_reply=$(ctl command "tp @s 0.5 100 0.5" 2>&1); ctl wait 10 >/dev/null
echo "tp reply: $tp_reply"
ctl look -90 0 >/dev/null; ctl wait 10 >/dev/null
echo "rig state: $(ctl state | jq -c '{screen, gamemode, selected, player: {position: .player.position, yaw: .player.yaw, pitch: .player.pitch}}')"

say "creative equal-interval: A, wait20, B (control); F4 tap, wait20, C (tap pair); no chat between frames"
ctl state > "$EV/raw/f4p2-creative-before.json"; m0=$(msg_len)
ctl screenshot "$EV/raw/f4p2-creative-a.png" >/dev/null 2>&1 || true
ctl wait 20 >/dev/null
ctl screenshot "$EV/raw/f4p2-creative-b.png" >/dev/null 2>&1 || true
ctl key f4 tap >/dev/null; ctl wait 20 >/dev/null
ctl screenshot "$EV/raw/f4p2-creative-c.png" >/dev/null 2>&1 || true
echo "screenshots: f4p2-creative-a/b/c.png screen=$(screen_now) gamemode=$(gamemode_now) messages_before=$m0"
ctl state > "$EV/raw/f4p2-creative-after.json"; m1=$(msg_len)
echo "F4COUNT creative messages $m0->$m1 (delta $((m1-m0))) state-flatten-diff: $(state_flatten_diff "$EV/raw/f4p2-creative-before.json" "$EV/raw/f4p2-creative-after.json")"
pair_diffs creative_control f4p2-creative-a.png f4p2-creative-b.png
pair_diffs creative_tap f4p2-creative-b.png f4p2-creative-c.png
pair_diffs creative_firstlast f4p2-creative-a.png f4p2-creative-c.png

say "spectator-creeper rig (bound): dispatch first, gamemode spectator, summon on platform, spectate nearest"
snap=$(seen_last "f4-spectator-rig before"); read -r rig_seen_b rig_last_b <<< "$snap"
ctl command "gamemode spectator" >/dev/null; ctl wait 10 >/dev/null
echo "rig gamemode=$(gamemode_now) screen=$(screen_now) (expected spectator/playing)"
[ "$(gamemode_now)" = spectator ] || fail "gamemode spectator did not take (gamemode=$(gamemode_now))"
[ "$(screen_now)" = playing ] || fail "spectator entry left screen != playing (screen=$(screen_now))"
summon_reply=$(ctl command "summon minecraft:creeper 3.5 100 0.5 {NoAI:1b}" 2>&1); ctl wait 10 >/dev/null
echo "summon reply: $summon_reply"
echo "creeper entities near: $(ctl entities 16 minecraft:creeper | jq -c '.entities // .')"
spec_reply=$(ctl command "spectate @e[type=minecraft:creeper,distance=0..10,limit=1,sort=nearest]" 2>&1); ctl wait 20 >/dev/null
echo "spectate reply: $spec_reply"
echo "state after spectate: $(ctl state | jq -c '{screen, gamemode, player: {position: .player.position, yaw: .player.yaw, pitch: .player.pitch}}')"
ctl state > "$EV/raw/f4p2-specrig-before.json"; m0=$(msg_len)
say "spectator equal-interval: A2, wait20, B2 (control); F4, wait20, C2 (tap1); F4, wait20, D2 (tap2); no chat between"
ctl screenshot "$EV/raw/f4p2-spec-a.png" >/dev/null 2>&1 || true
ctl wait 20 >/dev/null
ctl screenshot "$EV/raw/f4p2-spec-b.png" >/dev/null 2>&1 || true
ctl key f4 tap >/dev/null; ctl wait 20 >/dev/null
ctl screenshot "$EV/raw/f4p2-spec-c.png" >/dev/null 2>&1 || true
echo "F4COUNT spec tap1 done screen=$(screen_now) gamemode=$(gamemode_now)"

if [ "$SELFTEST" = 1 ]; then
    pair_diffs spec_control f4p2-spec-a.png f4p2-spec-b.png
    pair_diffs spec_tap1 f4p2-spec-b.png f4p2-spec-c.png
    say "SELFTEST: asserting the impossible (a bound F4 tap flipped the spectator frame)"
    [ "${p2_spec_tap1_u:-99999}" -lt 5000 ] \
        || fail "SELFTEST: the bound F4 tap wrongly flipped the spectator frame (uppercentre=${p2_spec_tap1_u:-?})"
    fail "SELFTEST: the bound F4 tap correctly did not flip the spectator frame (uppercentre=${p2_spec_tap1_u:-?} control=${p2_spec_control_u:-?})"
fi

ctl key f4 tap >/dev/null; ctl wait 20 >/dev/null
ctl screenshot "$EV/raw/f4p2-spec-d.png" >/dev/null 2>&1 || true
echo "screenshots: f4p2-spec-a/b/c/d.png screen=$(screen_now) gamemode=$(gamemode_now)"
ctl state > "$EV/raw/f4p2-specrig-after.json"; m1=$(msg_len)
echo "F4COUNT spec messages $m0->$m1 (delta $((m1-m0))) state-flatten-diff: $(state_flatten_diff "$EV/raw/f4p2-specrig-before.json" "$EV/raw/f4p2-specrig-after.json")"
pair_diffs spec_control f4p2-spec-a.png f4p2-spec-b.png
pair_diffs spec_tap1 f4p2-spec-b.png f4p2-spec-c.png
pair_diffs spec_tap2 f4p2-spec-c.png f4p2-spec-d.png
pair_diffs spec_firstlast f4p2-spec-a.png f4p2-spec-d.png
snap=$(seen_last "f4-spectator-rig after"); read -r rig_seen_a rig_last_a <<< "$snap"
dispatch_verdict "f4-specrig" key.toggleSpectatorShaderEffects "$rig_seen_b" "$rig_last_b" "$rig_seen_a" "$rig_last_a"
ctl command "spectate" >/dev/null; ctl wait 5 >/dev/null
ctl command "gamemode creative" >/dev/null; ctl wait 10 >/dev/null
echo "rig leave gamemode=$(gamemode_now) screen=$(screen_now) (expected creative/playing)"
[ "$(gamemode_now)" = creative ] || fail "gamemode creative did not restore after the rig (gamemode=$(gamemode_now))"

sig=0
if [ "${p2_spec_tap1_u:-0}" -gt 5000 ] && [ "${p2_spec_tap2_u:-0}" -gt 5000 ] \
   && [ "${p2_spec_firstlast_u:-99999}" -lt 5000 ] \
   && [ "${p2_spec_control_u:-0}" -lt 5000 ]; then sig=1; fi
csig=0
if [ "${p2_creative_tap_u:-0}" -gt 5000 ] && [ "${p2_creative_control_u:-0}" -lt 5000 ]; then csig=1; fi
echo "PROBE VERDICT toggle_signature_spec=$sig creative_flip=$csig creative: control_u=${p2_creative_control_u:-?} tap_u=${p2_creative_tap_u:-?} | spec: control_u=${p2_spec_control_u:-?} tap1_u=${p2_spec_tap1_u:-?} tap2_u=${p2_spec_tap2_u:-?} firstlast_u=${p2_spec_firstlast_u:-?} control_c=${p2_spec_control_c:-?} tap1_c=${p2_spec_tap1_c:-?} tap2_c=${p2_spec_tap2_c:-?} firstlast_c=${p2_spec_firstlast_c:-?} dispatch specrig seen $rig_seen_b->$rig_seen_a last $rig_last_b->$rig_last_a"
if [ "$sig" = 1 ] || [ "$csig" = 1 ]; then
    echo "PROBE DONE a bound F4 toggle signature measured — countable, build the leg on this rig"
else
    echo "PROBE DONE no F4 toggle signature in creative or the spectator-creeper rig (equal-interval) — audit-only blocked(no-spectator-shader-toggle-consumer)"
fi
