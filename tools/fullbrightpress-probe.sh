#!/usr/bin/env bash
# Gate probe for the fullbright slice (key.fullbright, misc) — evidence only,
# not shipped. Expected values stated PRE-PLAY in
# fullbright-slice/gate-fullbright.log:
#   (a) ctl options-set key_key.fullbright -> PREDICTED refused unknown option.
#   (b) options.txt hand-edit + relaunch -> PREDICTED not consumed (load sync
#       overwrites from horizon-extras.txt).
#   (c) horizon-extras.txt fullbrightKey=u + relaunch -> PREDICTED consumed
#       (unrelated gamma save keeps the line iff load consumed it).
#   Bound `ctl key u tap` -> PREDICTED never toggles: the consumer
#   (fullbright_key_press, options.rs:865-872) is window-route only
#   (game.rs:10247,10687); the agent route never calls it. Counted surfaces:
#   extras `fullbright:` line + screenshot brightness diff (probe2 controls).
# Prints FBCOUNT lines + PROBE VERDICT. A measured no-flip is a result
# (blocked verdict), not a probe failure.
# SELFTEST=1 asserts the impossible (bound press toggled / survived purge) ->
# EXIT:1 by observing the measured extras line + counts.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/fullbright-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
SELFTEST=${SELFTEST:-0}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-fbprobe.XXXXXX")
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
opt_val() { ctl options-get "$1" 2>/dev/null | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_file() { find "$SCRATCH/game" -maxdepth 2 -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
extras_file() { find "$SCRATCH/game" -maxdepth 2 -name 'horizon-extras.txt' -type f 2>/dev/null | head -1; }
extras_val() { # $1 key name (fullbrightKey|fullbright)
    local f; f=$(extras_file)
    [ -n "$f" ] || { echo "ABSENT"; return; }
    grep -m1 "^$1:" "$f" | cut -d: -f2- || echo "ABSENT($f)"
}
set_extras() { # $1 key $2 value: create/replace the line in horizon-extras.txt
    local f=$SCRATCH/game/horizon-extras.txt
    mkdir -p "$SCRATCH/game"
    python3 - "$f" "$1" "$2" <<'PYEOF'
import sys, os
path, key, val = sys.argv[1], sys.argv[2], sys.argv[3]
lines = []
if os.path.exists(path):
    lines = open(path).read().splitlines()
out, done = [], False
for ln in lines:
    if ln.startswith(key + ":"):
        if not done:
            out.append(f"{key}:{val}"); done = True
    else:
        out.append(ln)
if not done:
    out.append(f"{key}:{val}")
open(path, "w").write("\n".join(out) + "\n")
print(f"extras edited: {key}:{val} -> {path}")
PYEOF
}
bright_diff() { # $1 A $2 B -> "count meanA meanB" over x[25%,85%] y[15%,50%] (chat-free band; gate addendum), maxdiff>16
    # Pure-python PNG decode (guipress-probe2 precedent): the remote python3 has no PIL.
    python3 - "$1" "$2" <<'PYEOF'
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
wa, ha, ba, pa = decode(sys.argv[1]); wb, hb, bb, pb = decode(sys.argv[2])
w, h = wa, ha
x0, y0, x1, y1 = int(w*.25), int(h*.15), int(w*.85), int(h*.50)
n = 0; sa = sb = 0.0
for y in range(y0, y1):
    for x in range(x0, x1):
        i = (y*wa+x)*ba; j = (y*wb+x)*bb
        ra, ga, baa = pa[i], pa[i+1], pa[i+2]; rb, gb, bbb = pb[j], pb[j+1], pb[j+2]
        if max(abs(ra-rb), abs(ga-gb), abs(baa-bbb)) > 16: n += 1
        sa += ra+ga+baa; sb += rb+gb+bbb
t = (x1-x0)*(y1-y0)
print(f"{n} {sa/t/3:.2f} {sb/t/3:.2f}")
PYEOF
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
launch_game() {
    rm -f "$SOCK"
    "$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
        --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
        || fail "the game did not launch"
    ctl wait-ready 180 >/dev/null || fail "the world never became ready"
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
}
quit_game() { ctl quit >/dev/null 2>&1 || true; sleep 2; }
press_and_count() { # $1 label $2 shotprefix: idle pair, dispatch, u tap, after shot, counts
    local label=$1 pre=$2 snap idle across
    ctl screenshot "$EV/raw/$pre-idle-a.png" >/dev/null 2>&1 || true
    ctl wait 10 >/dev/null
    ctl screenshot "$EV/raw/$pre-idle-b.png" >/dev/null 2>&1 || true
    snap=$(seen_last "u-$label before"); read -r seen_b last_b <<< "$snap"
    ctl key u tap >/dev/null; ctl wait 5 >/dev/null
    snap=$(seen_last "u-$label after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "u-$label" key.fullbright "$seen_b" "$last_b" "$seen_a" "$last_a"
    ctl screenshot "$EV/raw/$pre-after.png" >/dev/null 2>&1 || true
    idle=$(bright_diff "$EV/raw/$pre-idle-a.png" "$EV/raw/$pre-idle-b.png")
    across=$(bright_diff "$EV/raw/$pre-idle-a.png" "$EV/raw/$pre-after.png")
    echo "FBCOUNT $label: extras_fullbright=$(extras_val fullbright) idle=[$idle] across_press=[$across] seen $seen_b->$seen_a last $last_b->$last_a"
    eval "fb_${label}_idle=$(echo "$idle" | cut -d' ' -f1)"
    eval "fb_${label}_across=$(echo "$across" | cut -d' ' -f1)"
    eval "fb_${label}_mean_a=$(echo "$across" | cut -d' ' -f2)"
    eval "fb_${label}_mean_b=$(echo "$across" | cut -d' ' -f3)"
    eval "fb_${label}_seen_b=$seen_b"; eval "fb_${label}_seen_a=$seen_a"
    eval "fb_${label}_last_a=$last_a"
    eval "fb_${label}_switch=$(extras_val fullbright)"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/fullbrightpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch fullbright probe world (fresh)"
launch_game
echo "screen=$(screen_now)"
echo "state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status renderer keys: $(ctl status | jq -r '.renderer | keys | join(",")' 2>/dev/null)"
echo "lighting-ish fields state: $(ctl state | jq -c '{gamma: (.gamma // .player.gamma // "absent"), fullbright: (.fullbright // "absent"), light: (.light // "absent")}') status: $(ctl status | jq -c '{gamma: (.gamma // .renderer.gamma // "absent"), fullbright: (.fullbright // .renderer.fullbright // "absent"), light: (.light // .renderer.light // "absent"), renderer: (.renderer // "absent")}')"
echo "fresh options: fullbright get=[$(opt_val key_key.fullbright)] line=$(opt_line 'key_key\.fullbright') extrasKey=$(extras_val fullbrightKey) extrasSwitch=$(extras_val fullbright) extrasFile=$(extras_file)"
status=$(line status); echo "fresh status: $status"
case "$status" in *fullbrightkey=*|*fullbright=*) echo "NOTE: a fullbright status token appeared fresh: $status";; *) echo "no fullbright status token fresh (eight tokens; screenshotkey carries the misc readback)";; esac
ctl screenshot "$EV/raw/fb-fresh.png" >/dev/null 2>&1 || true

say "route (a): ctl options-set key_key.fullbright key.keyboard.u (predicted refused)"
set_reply=$(ctl options-set key_key.fullbright key.keyboard.u || true)
echo "options-set reply: $set_reply"
ctl wait 3 >/dev/null
echo "FBCOUNT route-a: get=[$(opt_val key_key.fullbright)] line=$(opt_line 'key_key\.fullbright') extrasKey=$(extras_val fullbrightKey)"

say "route (b): options.txt hand-edit key line + relaunch (predicted NOT consumed)"
of=$(opt_file); [ -n "$of" ] || fail "options.txt not found after launch"
grep -q '^key_key\.fullbright:' "$of" || echo "key_key.fullbright:key.keyboard.u" >> "$of"
echo "options.txt line after hand-edit: $(opt_line 'key_key\.fullbright')"
quit_game; launch_game
echo "after relaunch: get=[$(opt_val key_key.fullbright)] line=$(opt_line 'key_key\.fullbright') extrasKey=$(extras_val fullbrightKey)"
ctl options-set gamma 0.9 >/dev/null; ctl wait 3 >/dev/null
echo "after unrelated gamma 0.9 save: extrasKey=$(extras_val fullbrightKey) line=$(opt_line 'key_key\.fullbright')"
ctl options-set gamma 0.5 >/dev/null; ctl wait 3 >/dev/null
echo "FBCOUNT route-b: get=[$(opt_val key_key.fullbright)] extrasKey=$(extras_val fullbrightKey) (u here would mean options.txt WAS consumed)"
ctl screenshot "$EV/raw/fb-route-b.png" >/dev/null 2>&1 || true

say "route (c): horizon-extras.txt fullbrightKey=u hand-edit + relaunch (predicted consumed)"
set_extras fullbrightKey key.keyboard.u
echo "extras line after hand-edit: fullbrightKey=$(extras_val fullbrightKey) file=$(extras_file)"
quit_game; launch_game
echo "after relaunch (BEFORE any press): get=[$(opt_val key_key.fullbright)] extrasKey=$(extras_val fullbrightKey) extrasSwitch=$(extras_val fullbright)"
ctl options-set gamma 0.9 >/dev/null; ctl wait 3 >/dev/null
echo "consumption proof: after unrelated gamma 0.9 save extrasKey=$(extras_val fullbrightKey) (stays u iff load consumed the hand-edit)"
ctl options-set gamma 0.5 >/dev/null; ctl wait 3 >/dev/null
echo "FBCOUNT route-c: extrasKey=$(extras_val fullbrightKey) switch=$(extras_val fullbright)"
status=$(line status); echo "status after route-c rebind (before any press): $status"
case "$status" in *fullbright=*) echo "NOTE: fullbright token appeared: $status";; *) echo "no fullbright status token (expected; extras line is the readback)";; esac
has "$status" "screenshotkey=key.keyboard.f2" || fail "route-c status lost screenshotkey f2: $status"

say "bound phase: idle pair, dispatch snapshot, ctl key u tap, counts"
press_and_count bound fb-bound

say "purged phase: widget purge misc, ctl key u tap, counts"
widget_purge misc
has "$status" "screenshotkey=key.keyboard.unknown" || fail "probe purge did not unbind key.screenshot: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged readbacks: extrasKey=$(extras_val fullbrightKey) switch=$(extras_val fullbright) (key flips to unknown via the mod save predicted)"
press_and_count purged fb-purged

toggled() { # $1 label -> 1 iff extras switch true after press OR mean-luminance delta > +5 (gate addendum)
    local sw; sw=$(eval echo "\$fb_$1_switch")
    local ma mb; ma=$(eval echo "\$fb_$1_mean_a"); mb=$(eval echo "\$fb_$1_mean_b")
    if [ "$sw" = "true" ] || python3 -c "import sys; sys.exit(0 if float('$mb')-float('$ma') > 5.0 else 1)" 2>/dev/null; then echo 1; else echo 0; fi
}

if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: asserting the impossible (bound press toggled / effect survived purge)"
    if [ "$(toggled bound)" = 1 ] && [ "$(toggled purged)" = 1 ]; then
        fail "SELFTEST: fullbright wrongly survived the misc purge (bound switch ${fb_bound_switch:-?} across ${fb_bound_across:-?}; purged switch ${fb_purged_switch:-?} across ${fb_purged_across:-?})"
    fi
    fail "SELFTEST: bound u press correctly never toggled fullbright (bound switch ${fb_bound_switch:-?} across ${fb_bound_across:-?} idle ${fb_bound_idle:-?}; purged switch ${fb_purged_switch:-?} across ${fb_purged_across:-?})"
fi

say "reset phase: reset-category misc restores pin default unknown"
reply=$(line reset-category misc); echo "misc reset: $reply"
has "$reply" "screenshotkey=key.keyboard.f2" || fail "reset misc did not restore key.screenshot: $reply"
has "$reply" "attackkey=key.mouse.left" || fail "reset misc wrongly touched key.attack: $reply"
echo "reset readbacks: extrasKey=$(extras_val fullbrightKey) switch=$(extras_val fullbright) get=[$(opt_val key_key.fullbright)]"
ctl screenshot "$EV/raw/fb-reset.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/fb-reset.png"

echo "PROBE VERDICT bound_toggled=$(toggled bound) purged_toggled=$(toggled purged) bound_switch=${fb_bound_switch:-?} bound_across=${fb_bound_across:-?} bound_idle=${fb_bound_idle:-?} purged_across=${fb_purged_across:-?} bound_seen ${fb_bound_seen_b:-?}->${fb_bound_seen_a:-?} last_a=${fb_bound_last_a:-?} extrasKey_final=$(extras_val fullbrightKey)"
if [ "$(toggled bound)" = 0 ] && [ "$(toggled purged)" = 0 ] && [ "$(extras_val fullbrightKey)" = "key.keyboard.unknown" ]; then
    echo "PROBE DONE rebind measurable via extras route but bound press never toggles on the agent route — audit-only blocked(agent-key-never-toggles-fullbright) close, no vacuous leg"
elif [ "$(toggled bound)" = 1 ] && [ "$(toggled purged)" = 0 ]; then
    echo "PROBE DONE bound press toggles and purge kills it — countable, build the leg on extras line + brightness"
else
    echo "PROBE DONE pattern other than the two stated shapes — read FBCOUNT lines before deciding"
fi
