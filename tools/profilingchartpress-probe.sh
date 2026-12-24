#!/usr/bin/env bash
# Gate probe for the profilingchartpress slice (key.debug.profilingChart,
# F3+Digit1 chord) — evidence only, not shipped. Expected values stated
# PRE-PLAY in profilingchartpress-slice/gate-profilingchartpress.log:
#   the arm (game/interface/debug_keys.rs:845-847) returns true with no
#     line, no state write, no file — PREDICTED vacuous (blocked(
#     profiling-no-surface) audit-only if every bound poll is exact-zero);
#   beyond-the-line polls per chord: chat counts ([Debug]: / "profil" in
#     .chat + .styled, lengths), whole ctl status .debug object, screen,
#     filesystem snapshot delta (added/removed files under the scratch game
#     dir excl. logs/, options.txt sha256, screenshots/debug/profiler dir
#     counts), game-log "profil" line count, parsed pose;
#   routing polls (.selected/.keys/.physical_keys) expected to move bound
#     vs purged/control — measured as routing evidence, never claimed as a
#     profiling surface. .selected is preset to 5 (ctl select 5) per phase:
#     control/purged Digit1 flips it 5->1 (key.hotbar.1 fall-through, §38
#     shape), bound/reset chords leave it 5 exact (consumed at debug_key);
#   control Digit1-alone tap (bound, no F3): .selected 5->1, screen playing;
#   bound O1/O3/O4 chords: screen playing, .selected 5 exact, every
#     profiling poll exact-zero delta, no F3-release overlay toggle;
#   widget-purged chord: debug unbound, hotbar.1 still bound — .selected
#     5->1 (fall-through), profiling polls exact-zero;
#   SELFTEST=1: after the purged phase, asserts a profiling chat flip under
#     the purge and must FAIL/EXIT:1 (fail-capable form of the polls);
#   dispatch snapshots seen/last per phase (§17).
# A measured bound flip on any profiling poll refutes vacuity (gate
# addendum before any leg). Prints PCCOUNT/FSPOLL lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/profilingchartpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-pfcprobe.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
rm -f "$SOCK"; cd "$SCRATCH"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $* =="; }
ts() { date +%s.%N; }
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
chat() { ctl chat "/keybindspurger $*" >/dev/null; ctl wait 3 >/dev/null; ctl messages 12 | jq -r '.chat[]' | grep -m1 '^keybindspurger:' || true; }
line() { chat "$@" | sed 's/^keybindspurger: //'; }
screen_now() { ctl state | jq -r '.screen // ""'; }
count_tok() { echo "$1" | tr ' ' '\n' | grep -m1 "^$2=" | cut -d= -f2; }
pos_now() { ctl state | jq -r '.player.position | @csv'; }
dbg_now() { ctl status | jq -c '.debug'; }
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
pm_now() { ctl status | jq -r '.debug.pause_menu | if . == null then "null" else . end'; }
keys_now() { ctl status | jq -c '.keys'; }
phys_now() { ctl status | jq -c '.physical_keys'; }
sel_now() { ctl state | jq -r '.selected // ""'; }
pc_counts() { # "chatdbg styledbg chatprof styledprof lenchat lenstyled"
    ctl messages 100 | jq -r '
      ([.chat[] | select(contains("[Debug]:"))] | length) as $a
      | ([.styled[] | select(tostring | contains("[Debug]:"))] | length) as $b
      | ([.chat[] | select(ascii_downcase | contains("profil"))] | length) as $c
      | ([.styled[] | select(tostring | ascii_downcase | contains("profil"))] | length) as $d
      | (.chat | length) as $e
      | (.styled | length) as $f
      | "\($a) \($b) \($c) \($d) \($e) \($f)"'
}
opt_get() { ctl options-get key_key.debug.profilingChart | jq -r '.options["key_key.debug.profilingChart"].value // ""'; }
hotbar_opt_get() { ctl options-get key_key.hotbar.1 | jq -r '.options["key_key.hotbar.1"].value // ""'; }
chat_opt_get() { ctl options-get key_key.chat | jq -r '.options["key_key.chat"].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.profilingChart:' "$f" || echo "ABSENT($f)"
}
hotbar_opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.hotbar\.1:' "$f" || echo "ABSENT($f)"
}
log_profil() {
    local c; c=$(grep -ci 'profil' "$SCRATCH/game/logs/latest.log" 2>/dev/null || true)
    [ -n "$c" ] || c=0; echo "$c"
}
FS_PREV="$SCRATCH/fs-prev.txt"; : > "$FS_PREV"
fs_poll() { # $1 label; delta vs previous poll (files under game dir excl logs/)
    local label=$1 cur="$SCRATCH/fs-cur.txt" n added removed optsha shots dbgdir profdir f
    (cd "$SCRATCH/game" 2>/dev/null && find . -type f ! -path './logs/*' | sort) > "$cur" 2>/dev/null || : > "$cur"
    n=$(tr -d ' ' < <(wc -l < "$cur"))
    added=$(comm -13 "$FS_PREV" "$cur" | tr '\n' ' ')
    removed=$(comm -23 "$FS_PREV" "$cur" | tr '\n' ' ')
    cp "$cur" "$FS_PREV"
    f=$(opt_file); optsha="-"
    [ -n "$f" ] && optsha=$(sha256sum "$f" | cut -c1-16)
    shots=$(find "$SCRATCH/game/screenshots" -type f 2>/dev/null | wc -l | tr -d ' ')
    dbgdir=$(find "$SCRATCH/game/debug" -type f 2>/dev/null | wc -l | tr -d ' ')
    profdir=$(find "$SCRATCH/game/profiler" -type f 2>/dev/null | wc -l | tr -d ' ')
    echo "FSPOLL $label: files=$n options_sha=$optsha screenshots=$shots debugdir=$dbgdir profilerdir=$profdir added=[$added] removed=[$removed]"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.profilingChart" ]; then
        echo "dispatch $1 (key.debug.profilingChart): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.profilingChart): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
close_to_playing() { # $1 label; esc up + tap retry ×3 (stuck-escape hardening §57 shape)
    local label=$1 i
    for i in 1 2 3; do
        if [ "$(screen_now)" = playing ]; then echo "close_to_playing $label: already playing (try $i) keys=$(keys_now)"; return 0; fi
        echo "close_to_playing $label try$i: screen=$(screen_now) held-keys=$(keys_now) phys=$(phys_now)"
        ctl key esc up >/dev/null 2>&1 || true
        ctl key esc tap >/dev/null
        ctl wait 5 >/dev/null
    done
    [ "$(screen_now)" = playing ] || fail "close_to_playing $label did not reach playing (screen=$(screen_now))"
    echo "close_to_playing $label: playing after retries keys=$(keys_now)"
}
widget_purge_pf() { # debug; status in $status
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
    local key=$1 ord=$2
    local cab stb cpb spb lcb lsb ovb pmb ppb scrb dbgb lgb
    local caa sta cpa spa lca lsa ova pma ppa scr_after snap seen_b last_b seen_a last_a
    local keys_pre phys_pre keys_mid phys_mid mid_scr mid_counts dbga lga selb sela sel_mid sel_pre
    ctl select 5 >/dev/null; ctl wait 3 >/dev/null
    sel_pre=$(sel_now)
    snap=$(seen_last "profilingchart $key before"); read -r seen_b last_b <<< "$snap"
    read -r cab stb cpb spb lcb lsb <<< "$(pc_counts)"
    ovb=$(ov_now); pmb=$(pm_now); ppb=$(pos_now); scrb=$(screen_now); dbgb=$(dbg_now); lgb=$(log_profil); selb=$(sel_now)
    echo "selected preset (ctl select 5) phase=$key: before=$selb preset-reply=$sel_pre (expected 5)"
    echo "PCCOUNT $key $ord before: chatdbg=$cab styledbg=$stb chatprof=$cpb styledprof=$spb lenchat=$lcb lenstyled=$lsb overlay=$ovb pause_menu=$pmb pos=$ppb screen=$scrb selected=$selb keys=$(keys_now) phys=$(phys_now) debug=$dbgb logprofil=$lgb options-get=$(opt_get) hotbar=$(hotbar_opt_get) chat=$(chat_opt_get) line=$(opt_line) hotbar-line=$(hotbar_opt_line) ts=$(ts)"
    fs_poll "$key-$ord-before"
    ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/pfc-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/pfc-$key-before.png"
    case "$ord" in
        o2) ctl key 1 tap >/dev/null; ctl wait 5 >/dev/null
            mid_scr=$(screen_now); mid_counts=$(pc_counts); keys_mid=$(keys_now); phys_mid=$(phys_now); sel_mid=$(sel_now)
            echo "PCCOUNT $key $ord after-digit1-press (before any close): screen=$mid_scr selected=$sel_mid counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pfc-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pfc-$key-after.png (slot-1 highlight expected — the inventory hotbar fall-through, §38 shape)"
            close_to_playing "$key-o2" ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "PCCOUNT $key $ord f3-held poll (before digit1): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key 1 tap >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(pc_counts); sel_mid=$(sel_now)
            echo "PCCOUNT $key $ord after-digit1-press (before f3 up): screen=$mid_scr selected=$sel_mid counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pfc-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pfc-$key-after.png (immediately after the digit1 press, before f3 up — bound: playing + slot-5 expected, consumed; purged: playing + slot-1 expected, fall-through)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "PCCOUNT $key $ord screen after f3 up: $(screen_now) (fall-through screen to close)"; close_to_playing "$key-o1"; fi ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "PCCOUNT $key $ord f3-held poll (before digit1 down): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key 1 down >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(pc_counts); sel_mid=$(sel_now)
            echo "PCCOUNT $key $ord digit1-held poll: screen=$mid_scr selected=$sel_mid counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pfc-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pfc-$key-after.png (digit1 held under held f3 — bound: playing + slot-5 expected)"
            ctl key 1 up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "PCCOUNT $key $ord screen after ups: $(screen_now)"; close_to_playing "$key-o3"; fi ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "PCCOUNT $key $ord f3-held poll (before dotted digit1): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key key.keyboard.1 tap >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(pc_counts); sel_mid=$(sel_now)
            echo "PCCOUNT $key $ord after-dotted-digit1 (before f3 up): screen=$mid_scr selected=$sel_mid counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pfc-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pfc-$key-after.png (immediately after dotted digit1 press — bound: playing + slot-5 expected)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "PCCOUNT $key $ord screen after f3 up: $(screen_now)"; close_to_playing "$key-o1"; fi ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/pfc-$key-after.png ts=$(ts)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/pfc-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/pfc-$key-after2.png after-screen=$scr_after"
    read -r caa sta cpa spa lca lsa <<< "$(pc_counts)"
    ova=$(ov_now); pma=$(pm_now); ppa=$(pos_now); dbga=$(dbg_now); lga=$(log_profil); sela=$(sel_now)
    echo "PCCOUNT $key $ord after: chatdbg $cab->$caa styledbg $stb->$sta chatprof $cpb->$cpa styledprof $spb->$spa lenchat $lcb->$lca lenstyled $lsb->$lsa overlay $ovb->$ova pause_menu $pmb->$pma pos $ppb->$ppa screen=$scr_after selected $selb->$sela (mid=$sel_mid) keys=$(keys_now) phys=$(phys_now) debug-before=$dbgb debug-after=$dbga logprofil $lgb->$lga options-get=$(opt_get) hotbar=$(hotbar_opt_get) chat=$(chat_opt_get) line=$(opt_line) hotbar-line=$(hotbar_opt_line) ts=$(ts)"
    fs_poll "$key-$ord-after"
    snap=$(seen_last "profilingchart $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "profilingchart-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "pc_${key//-/_}_cab='$cab'"; eval "pc_${key//-/_}_caa='$caa'"
    eval "pc_${key//-/_}_stb='$stb'"; eval "pc_${key//-/_}_sta='$sta'"
    eval "pc_${key//-/_}_cpb='$cpb'"; eval "pc_${key//-/_}_cpa='$cpa'"
    eval "pc_${key//-/_}_spb='$spb'"; eval "pc_${key//-/_}_spa='$spa'"
    eval "pc_${key//-/_}_lcb='$lcb'"; eval "pc_${key//-/_}_lca='$lca'"
    eval "pc_${key//-/_}_lsb='$lsb'"; eval "pc_${key//-/_}_lsa='$lsa'"
    eval "pc_${key//-/_}_ovb='$ovb'"; eval "pc_${key//-/_}_ova='$ova'"
    eval "pc_${key//-/_}_pmb='$pmb'"; eval "pc_${key//-/_}_pma='$pma'"
    eval "pc_${key//-/_}_ppb='$ppb'"; eval "pc_${key//-/_}_ppa='$ppa'"
    eval "pc_${key//-/_}_scr='$scr_after'"
    eval "pc_${key//-/_}_midscr='$mid_scr'"
    eval "pc_${key//-/_}_selb='$selb'"; eval "pc_${key//-/_}_sela='$sela'"; eval "pc_${key//-/_}_selmid='$sel_mid'"
    eval "pc_${key//-/_}_lgb='$lgb'"; eval "pc_${key//-/_}_lga='$lga'"
    eval "pc_${key//-/_}_seen_before='$seen_b'"; eval "pc_${key//-/_}_seen_after='$seen_a'"
    eval "pc_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 2
    cp "$SCRATCH/game/logs/latest.log" "$EV/profilingchartpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch profilingchartpress probe world"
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
echo "status .keys fresh: $(keys_now) .physical_keys fresh: $(phys_now)"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "selected fresh: $(sel_now) (expected 1; phases preset it to 5)"
echo "fresh counts: $(pc_counts) overlay=$(ov_now) pause_menu=$(pm_now) logprofil=$(log_profil) options-get: $(opt_get) hotbar: $(hotbar_opt_get) chat: $(chat_opt_get) line: $(opt_line) hotbar-line: $(hotbar_opt_line)"
fs_poll fresh
case "$st0" in *profilkey=*|*profilingkey=*|*profilingchartkey=*|*chartkey=*|*pfkey=*) echo "NOTE: a profiling status token exists: $st0";; *) echo "no profiling token in fresh status (expected: eight tokens, debugkey=key.debug.overlay, inventorykey=key.keyboard.e)";; esac
ctl screenshot "$EV/raw/pfc-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/pfc-static-rig-before.png (static rig; no profiler chart overlay expected in any bound frame)"

say "O2 control tap: digit1 tap alone (no F3), bound — hotbar fall-through (.selected 5->1) expected"
chord_phase control-tap o2

say "bound O1 chord: reset debug first, then f3 down + digit1 tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: counts $(pc_counts) overlay=$(ov_now) options-get: $(opt_get) hotbar: $(hotbar_opt_get) line: $(opt_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + digit1 down/up (held) + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.1 tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_pf
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "inventorykey=key.keyboard.e" || fail "probe purge wrongly touched key.inventory (hotbar.1 sibling category must stay bound): $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
[ "$(hotbar_opt_get)" = "key.keyboard.1" ] || fail "probe purge wrongly touched key.hotbar.1: $(hotbar_opt_get)"
[ "$(opt_get)" = "key.keyboard.unknown" ] || fail "probe purge did not unbind key.debug.profilingChart: $(opt_get)"
echo "purged: counts $(pc_counts) overlay=$(ov_now) options-get: $(opt_get) hotbar: $(hotbar_opt_get) line: $(opt_line) hotbar-line: $(hotbar_opt_line)"
chord_phase purged o1

if [ "${SELFTEST:-0}" = 1 ]; then
    say "SELFTEST: asserting a profiling surface flipped under the purge (must FAIL)"
    [ "${pc_purged_cpa:-0}" -gt "${pc_purged_cpb:-0}" ] || fail "SELFTEST: profiling chat count correctly stayed exact under its purge (${pc_purged_cpb:-?}->${pc_purged_cpa:-?})"
fi

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: counts $(pc_counts) overlay=$(ov_now) options-get: $(opt_get) hotbar: $(hotbar_opt_get) line: $(opt_line)"
chord_phase reset o1

echo "game-log profil lines: $(grep -ci 'profil' "$SCRATCH"/game/logs/latest.log 2>/dev/null || echo 0)"
echo "PROBE VERDICT (values from PCCOUNT/FSPOLL lines; gate verdict rule in gate-profilingchartpress.log decides):"
echo "control-tap chatdbg ${pc_control_tap_cab:-?}->${pc_control_tap_caa:-?} styledbg ${pc_control_tap_stb:-?}->${pc_control_tap_sta:-?} chatprof ${pc_control_tap_cpb:-?}->${pc_control_tap_cpa:-?} styledprof ${pc_control_tap_spb:-?}->${pc_control_tap_spa:-?} lenchat ${pc_control_tap_lcb:-?}->${pc_control_tap_lca:-?} lenstyled ${pc_control_tap_lsb:-?}->${pc_control_tap_lsa:-?} overlay ${pc_control_tap_ovb:-?}->${pc_control_tap_ova:-?} pos ${pc_control_tap_ppb:-?}->${pc_control_tap_ppa:-?} mid-screen=${pc_control_tap_midscr:-?} screen=${pc_control_tap_scr:-?} logprofil ${pc_control_tap_lgb:-?}->${pc_control_tap_lga:-?} seen ${pc_control_tap_seen_before:-?}->${pc_control_tap_seen_after:-?} last=${pc_control_tap_last_after:-?} selected ${pc_control_tap_selb:-?}->${pc_control_tap_sela:-?} (mid=${pc_control_tap_selmid:-?})"
echo "bound-o1 chatdbg ${pc_bound_cab:-?}->${pc_bound_caa:-?} styledbg ${pc_bound_stb:-?}->${pc_bound_sta:-?} chatprof ${pc_bound_cpb:-?}->${pc_bound_cpa:-?} styledprof ${pc_bound_spb:-?}->${pc_bound_spa:-?} lenchat ${pc_bound_lcb:-?}->${pc_bound_lca:-?} lenstyled ${pc_bound_lsb:-?}->${pc_bound_lsa:-?} overlay ${pc_bound_ovb:-?}->${pc_bound_ova:-?} pos ${pc_bound_ppb:-?}->${pc_bound_ppa:-?} mid-screen=${pc_bound_midscr:-?} screen=${pc_bound_scr:-?} logprofil ${pc_bound_lgb:-?}->${pc_bound_lga:-?} seen ${pc_bound_seen_before:-?}->${pc_bound_seen_after:-?} last=${pc_bound_last_after:-?} selected ${pc_bound_selb:-?}->${pc_bound_sela:-?} (mid=${pc_bound_selmid:-?})"
echo "bound-o3 chatdbg ${pc_bound_down_cab:-?}->${pc_bound_down_caa:-?} chatprof ${pc_bound_down_cpb:-?}->${pc_bound_down_cpa:-?} mid-screen=${pc_bound_down_midscr:-?} screen=${pc_bound_down_scr:-?} logprofil ${pc_bound_down_lgb:-?}->${pc_bound_down_lga:-?} seen ${pc_bound_down_seen_before:-?}->${pc_bound_down_seen_after:-?} last=${pc_bound_down_last_after:-?} selected ${pc_bound_down_selb:-?}->${pc_bound_down_sela:-?} (mid=${pc_bound_down_selmid:-?})"
echo "bound-o4 chatdbg ${pc_bound_dotted_cab:-?}->${pc_bound_dotted_caa:-?} chatprof ${pc_bound_dotted_cpb:-?}->${pc_bound_dotted_cpa:-?} mid-screen=${pc_bound_dotted_midscr:-?} screen=${pc_bound_dotted_scr:-?} logprofil ${pc_bound_dotted_lgb:-?}->${pc_bound_dotted_lga:-?} seen ${pc_bound_dotted_seen_before:-?}->${pc_bound_dotted_seen_after:-?} last=${pc_bound_dotted_last_after:-?} selected ${pc_bound_dotted_selb:-?}->${pc_bound_dotted_sela:-?} (mid=${pc_bound_dotted_selmid:-?})"
echo "purged-o1 chatdbg ${pc_purged_cab:-?}->${pc_purged_caa:-?} styledbg ${pc_purged_stb:-?}->${pc_purged_sta:-?} chatprof ${pc_purged_cpb:-?}->${pc_purged_cpa:-?} styledprof ${pc_purged_spb:-?}->${pc_purged_spa:-?} lenchat ${pc_purged_lcb:-?}->${pc_purged_lca:-?} lenstyled ${pc_purged_lsb:-?}->${pc_purged_lsa:-?} overlay ${pc_purged_ovb:-?}->${pc_purged_ova:-?} pos ${pc_purged_ppb:-?}->${pc_purged_ppa:-?} mid-screen=${pc_purged_midscr:-?} screen=${pc_purged_scr:-?} logprofil ${pc_purged_lgb:-?}->${pc_purged_lga:-?} seen ${pc_purged_seen_before:-?}->${pc_purged_seen_after:-?} last=${pc_purged_last_after:-?} selected ${pc_purged_selb:-?}->${pc_purged_sela:-?} (mid=${pc_purged_selmid:-?})"
echo "reset-o1 chatdbg ${pc_reset_cab:-?}->${pc_reset_caa:-?} chatprof ${pc_reset_cpb:-?}->${pc_reset_cpa:-?} mid-screen=${pc_reset_midscr:-?} screen=${pc_reset_scr:-?} logprofil ${pc_reset_lgb:-?}->${pc_reset_lga:-?} seen ${pc_reset_seen_before:-?}->${pc_reset_seen_after:-?} last=${pc_reset_last_after:-?} selected ${pc_reset_selb:-?}->${pc_reset_sela:-?} (mid=${pc_reset_selmid:-?})"
echo "end state: screen=$(screen_now) counts $(pc_counts) overlay=$(ov_now) pause_menu=$(pm_now) options-get=$(opt_get) hotbar=$(hotbar_opt_get) keys=$(keys_now) phys=$(phys_now) logprofil=$(log_profil)"
fs_poll end
