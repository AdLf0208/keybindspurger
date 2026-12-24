#!/usr/bin/env bash
# Gate probe for the profilingpress slice (key.debug.profiling, F3+L chord)
# — evidence only, not shipped. Expected values stated PRE-PLAY in
# profilingpress-slice/gate-profilingpress.log:
#   the arm (game/interface/debug_keys.rs:847) returns true with no line, no
#     state write, no file — PREDICTED vacuous (blocked(profiling-no-surface)
#     audit-only if every bound poll is exact-zero);
#   beyond-the-line polls per chord: chat counts ([Debug]: / "profil" in
#     .chat + .styled, lengths), whole ctl status .debug object, screen,
#     filesystem snapshot delta (added/removed files under the scratch game
#     dir excl. logs/, options.txt sha256, screenshots/debug/profiler dir
#     counts), game-log "profil" line count;
#   routing polls (keys/physical_keys) expected to move bound vs purged —
#     measured as routing evidence, never claimed as a profiling surface;
#   control L-alone tap (bound, no F3): fall-through to advancements
#     (key.advancements, misc — L's same-key layer), Esc closes;
#   bound O1/O3/O4 chords: screen playing (L consumed, no advancements, no
#     F3-release overlay toggle), every profiling poll exact-zero delta;
#   widget-purged chord: debug unbound, advancements still bound — screen
#     advancements (fall-through), profiling polls exact-zero;
#   dispatch snapshots seen/last per phase (§17).
# A measured bound flip on any profiling poll refutes vacuity (gate
# addendum before any leg). Prints PPCOUNT/FSPOLL lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/profilingpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-pfprobe.XXXXXX")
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
pf_counts() { # "chatdbg styledbg chatprof styledprof lenchat lenstyled"
    ctl messages 100 | jq -r '
      ([.chat[] | select(contains("[Debug]:"))] | length) as $a
      | ([.styled[] | select(tostring | contains("[Debug]:"))] | length) as $b
      | ([.chat[] | select(ascii_downcase | contains("profil"))] | length) as $c
      | ([.styled[] | select(tostring | ascii_downcase | contains("profil"))] | length) as $d
      | (.chat | length) as $e
      | (.styled | length) as $f
      | "\($a) \($b) \($c) \($d) \($e) \($f)"'
}
opt_get() { ctl options-get key_key.debug.profiling | jq -r '.options["key_key.debug.profiling"].value // ""'; }
adv_opt_get() { ctl options-get key_key.advancements | jq -r '.options["key_key.advancements"].value // ""'; }
chat_opt_get() { ctl options-get key_key.chat | jq -r '.options["key_key.chat"].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.profiling:' "$f" || echo "ABSENT($f)"
}
adv_opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.advancements:' "$f" || echo "ABSENT($f)"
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
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.profiling" ]; then
        echo "dispatch $1 (key.debug.profiling): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.profiling): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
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
    local keys_pre phys_pre keys_mid phys_mid mid_scr mid_counts dbga lga
    snap=$(seen_last "profiling $key before"); read -r seen_b last_b <<< "$snap"
    read -r cab stb cpb spb lcb lsb <<< "$(pf_counts)"
    ovb=$(ov_now); pmb=$(pm_now); ppb=$(pos_now); scrb=$(screen_now); dbgb=$(dbg_now); lgb=$(log_profil)
    echo "PPCOUNT $key $ord before: chatdbg=$cab styledbg=$stb chatprof=$cpb styledprof=$spb lenchat=$lcb lenstyled=$lsb overlay=$ovb pause_menu=$pmb pos=$ppb screen=$scrb keys=$(keys_now) phys=$(phys_now) debug=$dbgb logprofil=$lgb options-get=$(opt_get) adv=$(adv_opt_get) chat=$(chat_opt_get) line=$(opt_line) adv-line=$(adv_opt_line) ts=$(ts)"
    fs_poll "$key-$ord-before"
    ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/pf-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/pf-$key-before.png"
    case "$ord" in
        o2) ctl key l tap >/dev/null
            mid_scr=$(screen_now); mid_counts=$(pf_counts); keys_mid=$(keys_now); phys_mid=$(phys_now)
            echo "PPCOUNT $key $ord after-l-press (before any close): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pf-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pf-$key-after.png (advancements window expected — the misc fall-through, §25 shape)"
            close_to_playing "$key-o2" ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "PPCOUNT $key $ord f3-held poll (before l): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key l tap >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(pf_counts)
            echo "PPCOUNT $key $ord after-l-press (before f3 up): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pf-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pf-$key-after.png (immediately after the l press, before f3 up — bound: playing expected, consumed; purged: advancements expected, fall-through)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "PPCOUNT $key $ord screen after f3 up: $(screen_now) (fall-through screen to close)"; close_to_playing "$key-o1"; fi ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "PPCOUNT $key $ord f3-held poll (before l down): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key l down >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(pf_counts)
            echo "PPCOUNT $key $ord l-held poll: screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pf-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pf-$key-after.png (l held under held f3 — bound: playing expected)"
            ctl key l up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "PPCOUNT $key $ord screen after ups: $(screen_now)"; close_to_playing "$key-o3"; fi ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "PPCOUNT $key $ord f3-held poll (before dotted l): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key key.keyboard.l tap >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(pf_counts)
            echo "PPCOUNT $key $ord after-dotted-l (before f3 up): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) logprofil=$(log_profil) ts=$(ts)"
            ctl screenshot "$EV/raw/pf-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/pf-$key-after.png (immediately after dotted l press — bound: playing expected)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "PPCOUNT $key $ord screen after f3 up: $(screen_now)"; close_to_playing "$key-o1"; fi ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/pf-$key-after.png ts=$(ts)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/pf-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/pf-$key-after2.png after-screen=$scr_after"
    read -r caa sta cpa spa lca lsa <<< "$(pf_counts)"
    ova=$(ov_now); pma=$(pm_now); ppa=$(pos_now); dbga=$(dbg_now); lga=$(log_profil)
    echo "PPCOUNT $key $ord after: chatdbg $cab->$caa styledbg $stb->$sta chatprof $cpb->$cpa styledprof $spb->$spa lenchat $lcb->$lca lenstyled $lsb->$lsa overlay $ovb->$ova pause_menu $pmb->$pma pos $ppb->$ppa screen=$scr_after keys=$(keys_now) phys=$(phys_now) debug-before=$dbgb debug-after=$dbga logprofil $lgb->$lga options-get=$(opt_get) adv=$(adv_opt_get) chat=$(chat_opt_get) line=$(opt_line) adv-line=$(adv_opt_line) ts=$(ts)"
    fs_poll "$key-$ord-after"
    snap=$(seen_last "profiling $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "profiling-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "pp_${key//-/_}_cab='$cab'"; eval "pp_${key//-/_}_caa='$caa'"
    eval "pp_${key//-/_}_stb='$stb'"; eval "pp_${key//-/_}_sta='$sta'"
    eval "pp_${key//-/_}_cpb='$cpb'"; eval "pp_${key//-/_}_cpa='$cpa'"
    eval "pp_${key//-/_}_spb='$spb'"; eval "pp_${key//-/_}_spa='$spa'"
    eval "pp_${key//-/_}_lcb='$lcb'"; eval "pp_${key//-/_}_lca='$lca'"
    eval "pp_${key//-/_}_lsb='$lsb'"; eval "pp_${key//-/_}_lsa='$lsa'"
    eval "pp_${key//-/_}_ovb='$ovb'"; eval "pp_${key//-/_}_ova='$ova'"
    eval "pp_${key//-/_}_pmb='$pmb'"; eval "pp_${key//-/_}_pma='$pma'"
    eval "pp_${key//-/_}_ppb='$ppb'"; eval "pp_${key//-/_}_ppa='$ppa'"
    eval "pp_${key//-/_}_scr='$scr_after'"
    eval "pp_${key//-/_}_midscr='$mid_scr'"
    eval "pp_${key//-/_}_lgb='$lgb'"; eval "pp_${key//-/_}_lga='$lga'"
    eval "pp_${key//-/_}_seen_before='$seen_b'"; eval "pp_${key//-/_}_seen_after='$seen_a'"
    eval "pp_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 2
    cp "$SCRATCH/game/logs/latest.log" "$EV/profilingpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch profilingpress probe world"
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
echo "fresh counts: $(pf_counts) overlay=$(ov_now) pause_menu=$(pm_now) logprofil=$(log_profil) options-get: $(opt_get) adv: $(adv_opt_get) chat: $(chat_opt_get) line: $(opt_line) adv-line: $(adv_opt_line)"
fs_poll fresh
case "$st0" in *profilkey=*|*profilingkey=*|*pfkey=*) echo "NOTE: a profiling status token exists: $st0";; *) echo "no profiling token in fresh status (expected: eight tokens, debugkey=key.debug.overlay, screenshotkey=key.keyboard.f2)";; esac
ctl screenshot "$EV/raw/pf-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/pf-static-rig-before.png (static rig; no profiler overlay expected in any bound frame)"

say "O2 control tap: l tap alone (no F3), bound — advancements fall-through expected"
chord_phase control-tap o2

say "bound O1 chord: reset debug first, then f3 down + l tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: counts $(pf_counts) overlay=$(ov_now) options-get: $(opt_get) adv: $(adv_opt_get) line: $(opt_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + l down/up (held) + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.l tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_pf
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "screenshotkey=key.keyboard.f2" || fail "probe purge wrongly touched key.screenshot (advancements sibling must stay bound): $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: counts $(pf_counts) overlay=$(ov_now) options-get: $(opt_get) adv: $(adv_opt_get) line: $(opt_line) adv-line: $(adv_opt_line)"
chord_phase purged o1

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: counts $(pf_counts) overlay=$(ov_now) options-get: $(opt_get) adv: $(adv_opt_get) line: $(opt_line)"
chord_phase reset o1

echo "game-log profil lines: $(grep -ci 'profil' "$SCRATCH"/game/logs/latest.log 2>/dev/null || echo 0)"
echo "PROBE VERDICT (values from PPCOUNT/FSPOLL lines; gate verdict rule in gate-profilingpress.log decides):"
echo "control-tap chatdbg ${pp_control_tap_cab:-?}->${pp_control_tap_caa:-?} styledbg ${pp_control_tap_stb:-?}->${pp_control_tap_sta:-?} chatprof ${pp_control_tap_cpb:-?}->${pp_control_tap_cpa:-?} styledprof ${pp_control_tap_spb:-?}->${pp_control_tap_spa:-?} lenchat ${pp_control_tap_lcb:-?}->${pp_control_tap_lca:-?} lenstyled ${pp_control_tap_lsb:-?}->${pp_control_tap_lsa:-?} overlay ${pp_control_tap_ovb:-?}->${pp_control_tap_ova:-?} pos ${pp_control_tap_ppb:-?}->${pp_control_tap_ppa:-?} mid-screen=${pp_control_tap_midscr:-?} screen=${pp_control_tap_scr:-?} logprofil ${pp_control_tap_lgb:-?}->${pp_control_tap_lga:-?} seen ${pp_control_tap_seen_before:-?}->${pp_control_tap_seen_after:-?} last=${pp_control_tap_last_after:-?}"
echo "bound-o1 chatdbg ${pp_bound_cab:-?}->${pp_bound_caa:-?} styledbg ${pp_bound_stb:-?}->${pp_bound_sta:-?} chatprof ${pp_bound_cpb:-?}->${pp_bound_cpa:-?} styledprof ${pp_bound_spb:-?}->${pp_bound_spa:-?} lenchat ${pp_bound_lcb:-?}->${pp_bound_lca:-?} lenstyled ${pp_bound_lsb:-?}->${pp_bound_lsa:-?} overlay ${pp_bound_ovb:-?}->${pp_bound_ova:-?} pos ${pp_bound_ppb:-?}->${pp_bound_ppa:-?} mid-screen=${pp_bound_midscr:-?} screen=${pp_bound_scr:-?} logprofil ${pp_bound_lgb:-?}->${pp_bound_lga:-?} seen ${pp_bound_seen_before:-?}->${pp_bound_seen_after:-?} last=${pp_bound_last_after:-?}"
echo "bound-o3 chatdbg ${pp_bound_down_cab:-?}->${pp_bound_down_caa:-?} chatprof ${pp_bound_down_cpb:-?}->${pp_bound_down_cpa:-?} mid-screen=${pp_bound_down_midscr:-?} screen=${pp_bound_down_scr:-?} logprofil ${pp_bound_down_lgb:-?}->${pp_bound_down_lga:-?} seen ${pp_bound_down_seen_before:-?}->${pp_bound_down_seen_after:-?} last=${pp_bound_down_last_after:-?}"
echo "bound-o4 chatdbg ${pp_bound_dotted_cab:-?}->${pp_bound_dotted_caa:-?} chatprof ${pp_bound_dotted_cpb:-?}->${pp_bound_dotted_cpa:-?} mid-screen=${pp_bound_dotted_midscr:-?} screen=${pp_bound_dotted_scr:-?} logprofil ${pp_bound_dotted_lgb:-?}->${pp_bound_dotted_lga:-?} seen ${pp_bound_dotted_seen_before:-?}->${pp_bound_dotted_seen_after:-?} last=${pp_bound_dotted_last_after:-?}"
echo "purged-o1 chatdbg ${pp_purged_cab:-?}->${pp_purged_caa:-?} styledbg ${pp_purged_stb:-?}->${pp_purged_sta:-?} chatprof ${pp_purged_cpb:-?}->${pp_purged_cpa:-?} styledprof ${pp_purged_spb:-?}->${pp_purged_spa:-?} lenchat ${pp_purged_lcb:-?}->${pp_purged_lca:-?} lenstyled ${pp_purged_lsb:-?}->${pp_purged_lsa:-?} overlay ${pp_purged_ovb:-?}->${pp_purged_ova:-?} pos ${pp_purged_ppb:-?}->${pp_purged_ppa:-?} mid-screen=${pp_purged_midscr:-?} screen=${pp_purged_scr:-?} logprofil ${pp_purged_lgb:-?}->${pp_purged_lga:-?} seen ${pp_purged_seen_before:-?}->${pp_purged_seen_after:-?} last=${pp_purged_last_after:-?}"
echo "reset-o1 chatdbg ${pp_reset_cab:-?}->${pp_reset_caa:-?} chatprof ${pp_reset_cpb:-?}->${pp_reset_cpa:-?} mid-screen=${pp_reset_midscr:-?} screen=${pp_reset_scr:-?} logprofil ${pp_reset_lgb:-?}->${pp_reset_lga:-?} seen ${pp_reset_seen_before:-?}->${pp_reset_seen_after:-?} last=${pp_reset_last_after:-?}"
echo "end state: screen=$(screen_now) counts $(pf_counts) overlay=$(ov_now) pause_menu=$(pm_now) options-get=$(opt_get) adv=$(adv_opt_get) keys=$(keys_now) phys=$(phys_now) logprofil=$(log_profil)"
fs_poll end
