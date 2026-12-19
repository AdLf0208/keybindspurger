#!/usr/bin/env bash
# Gate probe for the improvedtransparencypress slice
# (key.debug.improvedTransparency, F3+X chord) — evidence only, not shipped.
# Expected values stated PRE-PLAY in
# improvedtransparencypress-slice/gate-improvedtransparencypress.log:
#   the arm (game/interface/debug_keys.rs:759-769) flips
#     settings.improved_transparency, saves options, prints the exact
#     on/off [Debug] line for the NEW state;
#   predicted carriers measured here before asserting: exact
#     "[Debug]: Improved transparency: enabled|disabled" counts in
#     .chat AND .styled of ctl messages 100, the options-get
#     improvedTransparency bool, the options.txt
#     `improvedTransparency:` line, whole ctl status .debug object
#     (predicted exact — no transparency field), .selected, screen,
#     parsed pose, seen/last dispatch snapshots;
#   control X-alone tap (bound, no F3): inert load-activator
#     fall-through — 0 KeyX arms in play_keys.rs, every carrier exact;
#   bound O1/O3/O4 chords flip the value each fire; O3 measures the
#     held-X repeat (any non-up ctl action sends Press,
#     control.rs:858-860; the crash suppression needs C held) —
#     predicted to fire AGAIN; widget-purged chord leaves every
#     carrier exact (load sibling still bound); reset flips again
#     (closure: entry false, on+2/off+2 over bound+reset chords);
#   SELFTEST=1 asserts the value flipped under the purge and must
#     FAIL/EXIT:1 (fail-capable form of the polls).
# Prints ITCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/improvedtransparencypress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-itpprobe.XXXXXX")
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
it_counts() { # "chaton styledon chatoff styledoff lenchat lenstyled"
    ctl messages 100 | jq -r '
      ([.chat[] | select(contains("Improved transparency: enabled"))] | length) as $a
      | ([.styled[] | select(tostring | contains("Improved transparency: enabled"))] | length) as $b
      | ([.chat[] | select(contains("Improved transparency: disabled"))] | length) as $c
      | ([.styled[] | select(tostring | contains("Improved transparency: disabled"))] | length) as $d
      | (.chat | length) as $e
      | (.styled | length) as $f
      | "\($a) \($b) \($c) \($d) \($e) \($f)"'
}
itv_now() { # options-get improvedTransparency bool ("null" if absent — jq // would eat false)
    ctl options-get improvedTransparency | jq -r 'if (.options.improvedTransparency.value == null) then "null" else .options.improvedTransparency.value end'
}
opt_get() { ctl options-get "$1" | jq -r --arg k "$1" '.options[$k].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
itv_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^improvedTransparency:' "$f" || echo "ABSENT($f)"
}
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 "^$1:" "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.improvedTransparency" ]; then
        echo "dispatch $1 (key.debug.improvedTransparency): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.improvedTransparency): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
    fi
}
close_to_playing() { # $1 label; esc up + tap retry x3 (stuck-escape hardening §57 shape)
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
widget_purge_itp() { # debug; status in $status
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
    local cab stb cob sdb lcb lsb ovb pmb ppb scrb dbgb ivb selb
    local caa sta coa sda lca lsa ova pma ppa scr_after snap seen_b last_b seen_a last_a
    local keys_pre phys_pre keys_mid phys_mid mid_scr mid_counts mid_iv sel_mid iv_mid rep_iv rep_counts
    snap=$(seen_last "improvedtransparency $key before"); read -r seen_b last_b <<< "$snap"
    read -r cab stb cob sdb lcb lsb <<< "$(it_counts)"
    ivb=$(itv_now)
    ovb=$(ov_now); pmb=$(pm_now); ppb=$(pos_now); scrb=$(screen_now); dbgb=$(dbg_now); selb=$(sel_now)
    echo "ITCOUNT $key $ord before: chaton=$cab styledon=$stb chatoff=$cob styledoff=$sdb lenchat=$lcb lenstyled=$lsb value=$ivb overlay=$ovb pause_menu=$pmb pos=$ppb screen=$scrb selected=$selb keys=$(keys_now) phys=$(phys_now) debug=$dbgb options-get-it=$(opt_get key_key.debug.improvedTransparency) load=$(opt_get key_key.loadToolbarActivator) line-itv=$(itv_line) line-it=$(opt_line 'key_key\.debug\.improvedTransparency') line-load=$(opt_line 'key_key\.loadToolbarActivator') ts=$(ts)"
    ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/itp-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/itp-$key-before.png"
    case "$ord" in
        o2) ctl key x tap >/dev/null; ctl wait 5 >/dev/null
            mid_scr=$(screen_now); mid_counts=$(it_counts); mid_iv=$(itv_now); keys_mid=$(keys_now); phys_mid=$(phys_now); sel_mid=$(sel_now)
            echo "ITCOUNT $key $ord after-x-alone (before any close): screen=$mid_scr selected=$sel_mid value=$mid_iv counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/itp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/itp-$key-after.png (X alone expected inert — load activator fall-through, no digit held)"
            close_to_playing "$key-o2" ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "ITCOUNT $key $ord f3-held poll (before x): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key x tap >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(it_counts); mid_iv=$(itv_now); sel_mid=$(sel_now)
            echo "ITCOUNT $key $ord after-x-press (before f3 up): screen=$mid_scr selected=$sel_mid value=$mid_iv counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/itp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/itp-$key-after.png (immediately after x press, before f3 up — the on/off line expected newest in chat)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "ITCOUNT $key $ord screen after f3 up: $(screen_now) (fall-through screen to close)"; close_to_playing "$key-o1"; fi ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "ITCOUNT $key $ord f3-held poll (before x down): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key x down >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(it_counts); mid_iv=$(itv_now); sel_mid=$(sel_now)
            echo "ITCOUNT $key $ord x-held poll (after ONE x press): screen=$mid_scr selected=$sel_mid value=$mid_iv counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/itp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/itp-$key-after.png (x held under held f3 — exactly one flip expected so far)"
            ctl key x tap >/dev/null; ctl wait 5 >/dev/null
            rep_iv=$(itv_now); rep_counts=$(it_counts)
            echo "ITCOUNT $key $ord after-held-x-repeat-tap: value=$rep_iv counts=$rep_counts keys=$(keys_now) phys=$(phys_now) (repeat re-fires the arm predicted — control.rs:858-860 every non-up is Press; no crash gate on X)"
            ctl key x up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "ITCOUNT $key $ord screen after ups: $(screen_now)"; close_to_playing "$key-o3"; fi ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "ITCOUNT $key $ord f3-held poll (before dotted x): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key key.keyboard.x tap >/dev/null; ctl wait 5 >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(it_counts); mid_iv=$(itv_now); sel_mid=$(sel_now)
            echo "ITCOUNT $key $ord after-dotted-x (before f3 up): screen=$mid_scr selected=$sel_mid value=$mid_iv counts=$mid_counts keys=$keys_mid phys=$phys_mid debug=$(dbg_now) ts=$(ts)"
            ctl screenshot "$EV/raw/itp-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/itp-$key-after.png (immediately after dotted x press — the on/off line expected newest in chat)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "ITCOUNT $key $ord screen after f3 up: $(screen_now)"; close_to_playing "$key-o1"; fi ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/itp-$key-after.png ts=$(ts)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/itp-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/itp-$key-after2.png after-screen=$scr_after"
    read -r caa sta coa sda lca lsa <<< "$(it_counts)"
    local iva; iva=$(itv_now)
    ova=$(ov_now); pma=$(pm_now); ppa=$(pos_now); dbga=$(dbg_now); sela=$(sel_now)
    echo "ITCOUNT $key $ord after: chaton $cab->$caa styledon $stb->$sta chatoff $cob->$coa styledoff $sdb->$sda lenchat $lcb->$lca lenstyled $lsb->$lsa value $ivb->$iva overlay $ovb->$ova pause_menu $pmb->$pma pos $ppb->$ppa screen=$scr_after selected $selb->$sela (mid=$sel_mid) keys=$(keys_now) phys=$(phys_now) debug-before=$dbgb debug-after=$dbga options-get-it=$(opt_get key_key.debug.improvedTransparency) load=$(opt_get key_key.loadToolbarActivator) line-itv=$(itv_line) line-it=$(opt_line 'key_key\.debug\.improvedTransparency') line-load=$(opt_line 'key_key\.loadToolbarActivator') ts=$(ts)"
    snap=$(seen_last "improvedtransparency $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "improvedtransparency-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "it_${key//-/_}_cab='$cab'"; eval "it_${key//-/_}_caa='$caa'"
    eval "it_${key//-/_}_stb='$stb'"; eval "it_${key//-/_}_sta='$sta'"
    eval "it_${key//-/_}_cob='$cob'"; eval "it_${key//-/_}_coa='$coa'"
    eval "it_${key//-/_}_sdb='$sdb'"; eval "it_${key//-/_}_sda='$sda'"
    eval "it_${key//-/_}_lcb='$lcb'"; eval "it_${key//-/_}_lca='$lca'"
    eval "it_${key//-/_}_lsb='$lsb'"; eval "it_${key//-/_}_lsa='$lsa'"
    eval "it_${key//-/_}_ivb='$ivb'"; eval "it_${key//-/_}_iva='$iva'"
    eval "it_${key//-/_}_midiv='$mid_iv'"
    eval "it_${key//-/_}_repiv='${rep_iv:-}'"
    eval "it_${key//-/_}_ovb='$ovb'"; eval "it_${key//-/_}_ova='$ova'"
    eval "it_${key//-/_}_pmb='$pmb'"; eval "it_${key//-/_}_pma='$pma'"
    eval "it_${key//-/_}_ppb='$ppb'"; eval "it_${key//-/_}_ppa='$ppa'"
    eval "it_${key//-/_}_scr='$scr_after'"
    eval "it_${key//-/_}_midscr='$mid_scr'"
    eval "it_${key//-/_}_selb='$selb'"; eval "it_${key//-/_}_sela='$sela'"; eval "it_${key//-/_}_selmid='$sel_mid'"
    eval "it_${key//-/_}_seen_before='$seen_b'"; eval "it_${key//-/_}_seen_after='$seen_a'"
    eval "it_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 2
    cp "$SCRATCH/game/logs/latest.log" "$EV/improvedtransparencypress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch improvedtransparencypress probe world"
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
echo "options-get improvedTransparency fresh (raw): $(ctl options-get improvedTransparency)"
echo "status .keys fresh: $(keys_now) .physical_keys fresh: $(phys_now)"
echo "options.txt candidates:"; find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null
st0=$(line status); echo "fresh status: $st0"
echo "selected fresh: $(sel_now)"
echo "fresh counts: $(it_counts) value=$(itv_now) overlay=$(ov_now) pause_menu=$(pm_now) options-get-it: $(opt_get key_key.debug.improvedTransparency) load: $(opt_get key_key.loadToolbarActivator) line-itv: $(itv_line) line-it: $(opt_line 'key_key\.debug\.improvedTransparency') line-load: $(opt_line 'key_key\.loadToolbarActivator')"
case "$st0" in *transparencykey=*|*improvedkey=*|*itkey=*) echo "NOTE: a transparency status token exists: $st0";; *) echo "no transparency token in fresh status (expected: eight tokens, debugkey=key.debug.overlay, creativekey=key.keyboard.c)";; esac
ctl screenshot "$EV/raw/itp-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/itp-static-rig-before.png (static rig; no on/off line expected yet)"

say "O2 control tap: x tap alone (no F3), bound — load-activator fall-through inert expected"
chord_phase control-tap o2

say "bound O1 chord: reset debug first, then f3 down + x tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: counts $(it_counts) value=$(itv_now) overlay=$(ov_now) options-get-it: $(opt_get key_key.debug.improvedTransparency) load: $(opt_get key_key.loadToolbarActivator) line-itv: $(itv_line)"
chord_phase bound o1

say "bound O3 chord: f3 down + x down (fire) + x tap while held (repeat) + x up + f3 up"
chord_phase bound-down o3

say "bound O4 chord: f3 down + dotted key.keyboard.x tap + f3 up"
chord_phase bound-dotted o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_itp
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "creativekey=key.keyboard.c" || fail "probe purge wrongly touched key.saveToolbarActivator: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
[ "$(opt_get key_key.loadToolbarActivator)" = "key.keyboard.x" ] || fail "probe purge wrongly touched key.loadToolbarActivator: $(opt_get key_key.loadToolbarActivator)"
[ "$(opt_get key_key.debug.improvedTransparency)" = "key.keyboard.unknown" ] || fail "probe purge did not unbind key.debug.improvedTransparency: $(opt_get key_key.debug.improvedTransparency)"
echo "purged: counts $(it_counts) value=$(itv_now) overlay=$(ov_now) options-get-it: $(opt_get key_key.debug.improvedTransparency) load: $(opt_get key_key.loadToolbarActivator) line-itv: $(itv_line) line-it: $(opt_line 'key_key\.debug\.improvedTransparency') line-load: $(opt_line 'key_key\.loadToolbarActivator')"
chord_phase purged o1

if [ "${SELFTEST:-0}" = 1 ]; then
    say "SELFTEST: asserting the transparency value flipped under the purge (must FAIL)"
    [ "${it_purged_ivb:-?}" != "${it_purged_iva:-?}" ] || fail "SELFTEST: transparency value correctly stayed exact under its purge (value ${it_purged_ivb:-?}->${it_purged_iva:-?}, chaton ${it_purged_cab:-?}->${it_purged_caa:-?} chatoff ${it_purged_cob:-?}->${it_purged_coa:-?})"
fi

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: counts $(it_counts) value=$(itv_now) overlay=$(ov_now) options-get-it: $(opt_get key_key.debug.improvedTransparency) load: $(opt_get key_key.loadToolbarActivator) line-itv: $(itv_line)"
chord_phase reset o1

echo "PROBE VERDICT (values from ITCOUNT lines; gate verdict rule in gate-improvedtransparencypress.log decides):"
echo "control-tap chaton ${it_control_tap_cab:-?}->${it_control_tap_caa:-?} styledon ${it_control_tap_stb:-?}->${it_control_tap_sta:-?} chatoff ${it_control_tap_cob:-?}->${it_control_tap_coa:-?} styledoff ${it_control_tap_sdb:-?}->${it_control_tap_sda:-?} value ${it_control_tap_ivb:-?}->${it_control_tap_iva:-?} overlay ${it_control_tap_ovb:-?}->${it_control_tap_ova:-?} pos ${it_control_tap_ppb:-?}->${it_control_tap_ppa:-?} mid-screen=${it_control_tap_midscr:-?} screen=${it_control_tap_scr:-?} seen ${it_control_tap_seen_before:-?}->${it_control_tap_seen_after:-?} last=${it_control_tap_last_after:-?} selected ${it_control_tap_selb:-?}->${it_control_tap_sela:-?} (mid=${it_control_tap_selmid:-?})"
echo "bound-o1 chaton ${it_bound_cab:-?}->${it_bound_caa:-?} styledon ${it_bound_stb:-?}->${it_bound_sta:-?} chatoff ${it_bound_cob:-?}->${it_bound_coa:-?} styledoff ${it_bound_sdb:-?}->${it_bound_sda:-?} value ${it_bound_ivb:-?}->${it_bound_iva:-?} (mid=${it_bound_midiv:-?}) overlay ${it_bound_ovb:-?}->${it_bound_ova:-?} pos ${it_bound_ppb:-?}->${it_bound_ppa:-?} mid-screen=${it_bound_midscr:-?} screen=${it_bound_scr:-?} seen ${it_bound_seen_before:-?}->${it_bound_seen_after:-?} last=${it_bound_last_after:-?} selected ${it_bound_selb:-?}->${it_bound_sela:-?} (mid=${it_bound_selmid:-?})"
echo "bound-o3 chaton ${it_bound_down_cab:-?}->${it_bound_down_caa:-?} chatoff ${it_bound_down_cob:-?}->${it_bound_down_coa:-?} value ${it_bound_down_ivb:-?}->${it_bound_down_iva:-?} (mid-after-down=${it_bound_down_midiv:-?} after-held-repeat=${it_bound_down_repiv:-?}) mid-screen=${it_bound_down_midscr:-?} screen=${it_bound_down_scr:-?} seen ${it_bound_down_seen_before:-?}->${it_bound_down_seen_after:-?} last=${it_bound_down_last_after:-?} selected ${it_bound_down_selb:-?}->${it_bound_down_sela:-?}"
echo "bound-o4 chaton ${it_bound_dotted_cab:-?}->${it_bound_dotted_caa:-?} chatoff ${it_bound_dotted_cob:-?}->${it_bound_dotted_coa:-?} value ${it_bound_dotted_ivb:-?}->${it_bound_dotted_iva:-?} (mid=${it_bound_dotted_midiv:-?}) mid-screen=${it_bound_dotted_midscr:-?} screen=${it_bound_dotted_scr:-?} seen ${it_bound_dotted_seen_before:-?}->${it_bound_dotted_seen_after:-?} last=${it_bound_dotted_last_after:-?}"
echo "purged-o1 chaton ${it_purged_cab:-?}->${it_purged_caa:-?} styledon ${it_purged_stb:-?}->${it_purged_sta:-?} chatoff ${it_purged_cob:-?}->${it_purged_coa:-?} styledoff ${it_purged_sdb:-?}->${it_purged_sda:-?} value ${it_purged_ivb:-?}->${it_purged_iva:-?} overlay ${it_purged_ovb:-?}->${it_purged_ova:-?} pos ${it_purged_ppb:-?}->${it_purged_ppa:-?} mid-screen=${it_purged_midscr:-?} screen=${it_purged_scr:-?} seen ${it_purged_seen_before:-?}->${it_purged_seen_after:-?} last=${it_purged_last_after:-?} selected ${it_purged_selb:-?}->${it_purged_sela:-?} (mid=${it_purged_selmid:-?})"
echo "reset-o1 chaton ${it_reset_cab:-?}->${it_reset_caa:-?} chatoff ${it_reset_cob:-?}->${it_reset_coa:-?} value ${it_reset_ivb:-?}->${it_reset_iva:-?} (mid=${it_reset_midiv:-?}) mid-screen=${it_reset_midscr:-?} screen=${it_reset_scr:-?} seen ${it_reset_seen_before:-?}->${it_reset_seen_after:-?} last=${it_reset_last_after:-?}"
echo "end state: screen=$(screen_now) counts $(it_counts) value=$(itv_now) overlay=$(ov_now) pause_menu=$(pm_now) options-get-it=$(opt_get key_key.debug.improvedTransparency) load=$(opt_get key_key.loadToolbarActivator) keys=$(keys_now) phys=$(phys_now) line-itv=$(itv_line)"
