#!/usr/bin/env bash
# Gate probe for the dumpdynamictexturespress slice (key.debug.dumpDynamicTextures,
# F3+S chord) — evidence only, not shipped. Expected values stated PRE-PLAY in
# dumpdynamictexturespress-slice/gate-dumpdynamictexturespress.log:
#   candidates re-measured: ctl status .debug has NO dump field (keys
#     enumerated; overlay/pause_menu asserted exact invariants);
#   chat line "Saved dynamic textures to" counted in BOTH .chat and .styled
#     (probe picks the actual carrier; §42 vs §43 shapes);
#   files screenshots/debug/minecraft_textures_atlas_gui.{png,txt} deleted
#     before each phase: bound/reset present after, control/purged absent;
#   control S tap: counts/files exact, retreat ~0.0; control S HOLD on the
#     §36 platform rig (far end, yaw 0): retreats -Z >2, counts/files exact
#     (key.back fall-through strafe measured in control);
#   bound O1/O3/O4 chords: count +1 each, pos bit-identical, overlay exact;
#   widget-purged chord: counts/files exact (key.back stays bound);
#   dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints DDTCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/dumpdynamictexturespress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-ddtprobe.XXXXXX")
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
pos_x() { ctl state | jq -r '.player.position[0]'; }
pos_z() { ctl state | jq -r '.player.position[2]'; }
sprinting_now() { ctl state | jq -r 'if (.player | has("sprinting")) then (.player.sprinting | tostring) else "ABSENT" end'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
pm_now() { ctl status | jq -r '.debug.pause_menu | if . == null then "null" else . end'; }
dump_counts() { # prints "CA ST": substring counts in .chat / .styled
    ctl messages 50 | jq -r '
      ([.chat[] | select(contains("Saved dynamic textures to"))] | length) as $a
      | ([.styled[] | select(tostring | contains("Saved dynamic textures to"))] | length) as $b
      | "\($a) \($b)"'
}
opt_get() { ctl options-get key_key.debug.dumpDynamicTextures | jq -r '.options["key_key.debug.dumpDynamicTextures"].value // ""'; }
back_opt_get() { ctl options-get key_key.back | jq -r '.options["key_key.back"].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.dumpDynamicTextures:' "$f" || echo "ABSENT($f)"
}
back_opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.back:' "$f" || echo "ABSENT($f)"
}
dump_files() { # prints "png:<size|-> txt:<size|-> dir:<path|->"
    local d; d=$(find "$SCRATCH" -type d -path '*/screenshots/debug' 2>/dev/null | head -1)
    if [ -z "$d" ]; then echo "png:- txt:- dir:-"; return; fi
    local p t
    p=$(stat -c %s "$d/minecraft_textures_atlas_gui.png" 2>/dev/null || echo "-")
    t=$(stat -c %s "$d/minecraft_textures_atlas_gui.txt" 2>/dev/null || echo "-")
    echo "png:$p txt:$t dir:$d"
}
dump_delete() { # delete dump files under $SCRATCH before a phase (countable presence after)
    local f n=0
    while IFS= read -r f; do [ -n "$f" ] && { rm -f "$f"; n=$((n+1)); }; done <<EOF
$(find "$SCRATCH" -name 'minecraft_textures_atlas_gui.png' -o -name 'minecraft_textures_atlas_gui.txt' 2>/dev/null)
EOF
    echo "dump_delete: removed $n file(s); now: $(dump_files)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.dumpDynamicTextures" ]; then
        echo "dispatch $1 (key.debug.dumpDynamicTextures): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.dumpDynamicTextures): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
teleport_far() { # $1 label; tp to runway far end + look 0 0 (facing +Z, back = -Z)
    local rep; rep=$(ctl command "tp @s 0.5 100 35.5")
    echo "teleport_far ($1) reply: $(echo "$rep" | head -c 300)"
    ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
    echo "after tp ($1): yaw=$(ctl state | jq -r '.player.yaw') sprinting=$(sprinting_now) pos=$(pos_now)"
}
widget_purge_ddt() { # debug; status in $status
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
    local key=$1 ord=$2 cab stb ovb pmb phpx phpz scrb caa sta ova pma papx papz scr_after snap seen_b last_b seen_a last_a delmsg
    delmsg=$(dump_delete)
    snap=$(seen_last "dumpDynamicTextures $key before"); read -r seen_b last_b <<< "$snap"
    read -r cab stb <<< "$(dump_counts)"; ovb=$(ov_now); pmb=$(pm_now); phpx=$(pos_x); phpz=$(pos_z); scrb=$(screen_now)
    echo "DDTCOUNT $key $ord before: chat_dump=$cab styled_dump=$stb overlay=$ovb pause_menu=$pmb pos=[$phpx,$phpz] screen=$scrb files=[$(dump_files)] options-get=$(opt_get) back=$(back_opt_get) line=$(opt_line) back-line=$(back_opt_line) ($delmsg)"
    ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/ddt-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/ddt-$key-before.png"
    case "$ord" in
        o2) ctl key s tap >/dev/null; ctl screenshot "$EV/raw/ddt-$key-after.png" >/dev/null 2>&1 || true ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key s tap >/dev/null; ctl screenshot "$EV/raw/ddt-$key-after.png" >/dev/null 2>&1 || true; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key s down >/dev/null; ctl wait 5 >/dev/null; ctl key s up >/dev/null; ctl wait 3 >/dev/null; ctl screenshot "$EV/raw/ddt-$key-after.png" >/dev/null 2>&1 || true; ctl key f3 up >/dev/null ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null; ctl key key.keyboard.s tap >/dev/null; ctl screenshot "$EV/raw/ddt-$key-after.png" >/dev/null 2>&1 || true; ctl wait 5 >/dev/null; ctl key f3 up >/dev/null ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/ddt-$key-after.png (immediately after the s press, before f3 up in chord orderings)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/ddt-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/ddt-$key-after2.png after-screen=$scr_after"
    read -r caa sta <<< "$(dump_counts)"; ova=$(ov_now); pma=$(pm_now); papx=$(pos_x); papz=$(pos_z)
    echo "DDTCOUNT $key $ord after: chat_dump $cab->$caa styled_dump $stb->$sta overlay $ovb->$ova pause_menu $pmb->$pma pos=[$phpx,$phpz]->[$papx,$papz] screen=$scr_after files=[$(dump_files)] options-get=$(opt_get) back=$(back_opt_get) line=$(opt_line) back-line=$(back_opt_line) sprinting=$(sprinting_now)"
    echo "debug object after: $(ctl status | jq -c '.debug') recent chat: $(ctl messages 6 | jq -r '.chat[]' | tail -6 | tr '\n' '|')"
    snap=$(seen_last "dumpDynamicTextures $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "dumpDynamicTextures-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "ddt_${key//-/_}_cab='$cab'"; eval "ddt_${key//-/_}_caa='$caa'"
    eval "ddt_${key//-/_}_stb='$stb'"; eval "ddt_${key//-/_}_sta='$sta'"
    eval "ddt_${key//-/_}_ovb='$ovb'"; eval "ddt_${key//-/_}_ova='$ova'"
    eval "ddt_${key//-/_}_pmb='$pmb'"; eval "ddt_${key//-/_}_pma='$pma'"
    eval "ddt_${key//-/_}_pxb='$phpx'"; eval "ddt_${key//-/_}_pza='$papz'"
    eval "ddt_${key//-/_}_pxa='$papx'"; eval "ddt_${key//-/_}_pzb='$phpz'"
    eval "ddt_${key//-/_}_scr='$scr_after'"
    eval "ddt_${key//-/_}_seen_before='$seen_b'"; eval "ddt_${key//-/_}_seen_after='$seen_a'"
    eval "ddt_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 1
    cp "$SCRATCH/game/logs/latest.log" "$EV/dumpdynamictexturespress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch dumpdynamictexturespress probe world"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world KeybindsPurgerE2E --seed 20261125 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" >/dev/null \
    || fail "the game did not launch"
ctl wait-ready 180 >/dev/null || fail "the world never became ready"
ctl look 0 0 >/dev/null; ctl wait 10 >/dev/null
echo "screen=$(screen_now) state keys: $(ctl state | jq -r 'keys | join(",")')"
echo "state .debug (expected null — lean reply): $(ctl state | jq -c '.debug')"
echo "status keys: $(ctl status | jq -r 'keys | join(",")')"
echo "status .debug keys fresh: $(ctl status | jq -r '.debug | keys | join(",")')"
echo "status .debug fresh: $(ctl status | jq -c '.debug')"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
echo "dump files fresh: $(dump_files)"
st0=$(line status); echo "fresh status: $st0"
echo "fresh counts chat/styled: $(dump_counts) overlay=$(ov_now) pause_menu=$(pm_now) options-get: $(opt_get) back: $(back_opt_get) line: $(opt_line) back-line: $(back_opt_line)"
case "$st0" in *dumpkey=*|*dumpDynamickey=*|*texturekey=*) echo "NOTE: a dump status token exists: $st0";; *) echo "no dump token in fresh status (expected: eight tokens, debugkey=key.debug.overlay)";; esac
teleport_far fresh-anchor >/dev/null 2>&1 || true
ctl screenshot "$EV/raw/ddt-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/ddt-static-rig-before.png (static rig; the [Debug] dump line is the vision surface)"

say "platform rig (§36 shape): fill stone y=99 z[-2,40], tp far end yaw 0"
echo "fill stone reply: $(ctl command "fill -2 99 -2 2 99 40 minecraft:stone")"
echo "fill air reply: $(ctl command "fill -2 100 -2 2 102 40 minecraft:air")"
ctl wait 5 >/dev/null
teleport_far rigged
echo "rigged pos=$(pos_now) sprinting=$(sprinting_now)"

say "O2 control tap: s tap alone (no F3), bound — key.back fall-through, dump exact"
chord_phase control-tap o2

say "O2 control hold: s held alone on platform rig — key.back strafe measured"
teleport_far control-hold-start
delmsg=$(dump_delete)
snap=$(seen_last "dumpDynamicTextures control-hold before"); read -r ch_seen_b ch_last_b <<< "$snap"
read -r ch_ca_b ch_st_b <<< "$(dump_counts)"
ch_x0=$(pos_x); ch_z0=$(pos_z); ch_scrb=$(screen_now)
echo "DDTCOUNT control-hold before: chat_dump=$ch_ca_b styled_dump=$ch_st_b pos=[$ch_x0,$ch_z0] screen=$ch_scrb files=[$(dump_files)] ($delmsg)"
ctl screenshot "$EV/raw/ddt-control-hold-before.png" >/dev/null 2>&1 || true
ctl key s down >/dev/null; ctl wait 10 >/dev/null
echo "DDTCOUNT control-hold held: pos=$(pos_now) sprinting=$(sprinting_now) (expect z retreat >2 from $ch_z0, x constant $ch_x0)"
ctl screenshot "$EV/raw/ddt-control-hold-held.png" >/dev/null 2>&1 || true; echo "screenshot: $EV/raw/ddt-control-hold-held.png"
ctl key s up >/dev/null; ctl wait 10 >/dev/null
read -r ch_ca_a ch_st_a <<< "$(dump_counts)"
echo "DDTCOUNT control-hold after: chat_dump $ch_ca_b->$ch_ca_a styled_dump $ch_st_b->$ch_st_a pos=[$ch_x0,$ch_z0]->[$(pos_x),$(pos_z)] files=[$(dump_files)] sprinting=$(sprinting_now) overlay=$(ov_now)"
snap=$(seen_last "dumpDynamicTextures control-hold after"); read -r ch_seen_a ch_last_a <<< "$snap"
dispatch_verdict "dumpDynamicTextures-control-hold" "$ch_seen_b" "$ch_last_b" "$ch_seen_a" "$ch_last_a"
teleport_far control-hold-reset

say "bound O1 chord: reset debug first, then f3 down + s tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: counts $(dump_counts) overlay=$(ov_now) options-get: $(opt_get) back: $(back_opt_get) line: $(opt_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + s down/up (held) + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.s tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord (key.back stays bound)"
widget_purge_ddt
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: counts $(dump_counts) overlay=$(ov_now) options-get: $(opt_get) back: $(back_opt_get) line: $(opt_line) back-line: $(back_opt_line)"
chord_phase purged o1

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: counts $(dump_counts) overlay=$(ov_now) options-get: $(opt_get) back: $(back_opt_get) line: $(opt_line)"
chord_phase reset o1

echo "game-log dump lines: $(grep -i 'dynamic textures' "$SCRATCH"/game/logs/latest.log 2>/dev/null | tail -5 | tr '\n' '|')"
echo "PROBE VERDICT (values from DDTCOUNT lines; gate verdict rule in gate-dumpdynamictexturespress.log decides):"
echo "control-tap chat ${ddt_control_tap_cab:-?}->${ddt_control_tap_caa:-?} styled ${ddt_control_tap_stb:-?}->${ddt_control_tap_sta:-?} overlay ${ddt_control_tap_ovb:-?}->${ddt_control_tap_ova:-?} posx ${ddt_control_tap_pxb:-?}->${ddt_control_tap_pxa:-?} posz ${ddt_control_tap_pzb:-?}->${ddt_control_tap_pza:-?} screen=${ddt_control_tap_scr:-?} seen ${ddt_control_tap_seen_before:-?}->${ddt_control_tap_seen_after:-?} last=${ddt_control_tap_last_after:-?}"
echo "control-hold chat $ch_ca_b->$ch_ca_a styled $ch_st_b->$ch_st_a posz $ch_z0->$(pos_z) posx $ch_x0->$(pos_x) seen $ch_seen_b->$ch_seen_a last=$ch_last_a"
echo "bound-o1 chat ${ddt_bound_cab:-?}->${ddt_bound_caa:-?} styled ${ddt_bound_stb:-?}->${ddt_bound_sta:-?} overlay ${ddt_bound_ovb:-?}->${ddt_bound_ova:-?} posx ${ddt_bound_pxb:-?}->${ddt_bound_pxa:-?} posz ${ddt_bound_pzb:-?}->${ddt_bound_pza:-?} screen=${ddt_bound_scr:-?} seen ${ddt_bound_seen_before:-?}->${ddt_bound_seen_after:-?} last=${ddt_bound_last_after:-?}"
echo "bound-o3 chat ${ddt_bound_down_cab:-?}->${ddt_bound_down_caa:-?} styled ${ddt_bound_down_stb:-?}->${ddt_bound_down_sta:-?} posx ${ddt_bound_down_pxb:-?}->${ddt_bound_down_pxa:-?} posz ${ddt_bound_down_pzb:-?}->${ddt_bound_down_pza:-?} seen ${ddt_bound_down_seen_before:-?}->${ddt_bound_down_seen_after:-?} last=${ddt_bound_down_last_after:-?}"
echo "bound-o4 chat ${ddt_bound_dotted_cab:-?}->${ddt_bound_dotted_caa:-?} styled ${ddt_bound_dotted_stb:-?}->${ddt_bound_dotted_sta:-?} posz ${ddt_bound_dotted_pzb:-?}->${ddt_bound_dotted_pza:-?} seen ${ddt_bound_dotted_seen_before:-?}->${ddt_bound_dotted_seen_after:-?} last=${ddt_bound_dotted_last_after:-?}"
echo "purged-o1 chat ${ddt_purged_cab:-?}->${ddt_purged_caa:-?} styled ${ddt_purged_stb:-?}->${ddt_purged_sta:-?} overlay ${ddt_purged_ovb:-?}->${ddt_purged_ova:-?} posz ${ddt_purged_pzb:-?}->${ddt_purged_pza:-?} screen=${ddt_purged_scr:-?} seen ${ddt_purged_seen_before:-?}->${ddt_purged_seen_after:-?} last=${ddt_purged_last_after:-?}"
echo "reset-o1 chat ${ddt_reset_cab:-?}->${ddt_reset_caa:-?} styled ${ddt_reset_stb:-?}->${ddt_reset_sta:-?} posz ${ddt_reset_pzb:-?}->${ddt_reset_pza:-?} seen ${ddt_reset_seen_before:-?}->${ddt_reset_seen_after:-?} last=${ddt_reset_last_after:-?}"
echo "end state: screen=$(screen_now) counts $(dump_counts) overlay=$(ov_now) pause_menu=$(pm_now) options-get=$(opt_get) back=$(back_opt_get) files=[$(dump_files)]"
