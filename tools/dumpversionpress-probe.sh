#!/usr/bin/env bash
# Gate probe for the dumpversionpress slice (key.debug.dumpVersion,
# F3+V chord) — evidence only, not shipped. Expected values stated PRE-PLAY in
# dumpversionpress-slice/gate-dumpversionpress.log:
#   candidates re-measured: ctl status .debug has NO version field (keys
#     enumerated; overlay/pause_menu asserted exact invariants);
#   header "Client version info:" + 9 version_lines counted in BOTH .chat
#     and .styled (probe picks the actual carrier; transitional counts
#     pinned in the gate log);
#   beyond-the-line parsed surface: status .keys/.physical_keys polled
#     right after the bound V press and while V is held in O3;
#   control V tap alone (bound, no F3): inert fall-through — screen stays
#     exactly "playing", counts exact;
#   bound O1/O3/O4 chords: header +1 and total dump lines +10 each,
#     screen playing, pos bit-identical;
#   widget-purged chord: counts exact, screen stays "playing" (V inert);
#   dispatch snapshots seen/last per phase (§17).
# A measured pattern other than the expectations is a result (blocked gap), not a
# probe failure. Prints DVCOUNT lines + PROBE VERDICT.
set -uo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND"' ERR

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
EV=$CLONE/ports/_shared/evidence/keybindspurger/dumpversionpress-slice
CTL=${CTL:-}; GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/keybindspurger-e2e.sock}
[ -n "$CTL" ] && [ -x "$CTL" ] || { echo "missing CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing GAME $GAME" >&2; exit 1; }
mkdir -p "$EV/raw" "$(dirname "$SOCK")"
SCRATCH=$(mktemp -d "${E2E_TMP:-/home/adlf/.cache/horizon-e2e/scratch}/kbs-dvprobe.XXXXXX")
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
ov_now() { ctl status | jq -r '.debug.overlay | if . == null then "null" else . end'; }
pm_now() { ctl status | jq -r '.debug.pause_menu | if . == null then "null" else . end'; }
keys_now() { ctl status | jq -c '.keys'; }
phys_now() { ctl status | jq -c '.physical_keys'; }
dv_counts() { # prints "CA ST": header-substring counts in .chat / .styled
    ctl messages 50 | jq -r '
      ([.chat[] | select(contains("Client version info:"))] | length) as $a
      | ([.styled[] | select(tostring | contains("Client version info:"))] | length) as $b
      | "\($a) \($b)"'
}
dv_exact() { # prints "TOT HST": exact-match total of the 10 predicted dump texts in .chat, header-substring in .styled
    ctl messages 50 | jq -r '
      ["[Debug]: Client version info:","id = 26.3","name = 26.3","data = 5023","series = main","protocol = 777 (0x309)","build_time = Tue Sep 15 11:20:48 UTC 2026","pack_resource = 97.1","pack_data = 121.0","stable = yes"] as $txt
      | ([.chat[] | select(. as $x | $txt | index($x))] | length) as $a
      | ([.styled[] | select(tostring | contains("Client version info:"))] | length) as $b
      | "\($a) \($b)"'
}
dv_lines() { ctl messages 15 | jq -r '.chat[]'; }
opt_get() { ctl options-get key_key.debug.dumpVersion | jq -r '.options["key_key.debug.dumpVersion"].value // ""'; }
chat_opt_get() { ctl options-get key_key.chat | jq -r '.options["key_key.chat"].value // ""'; }
opt_file() { find "$SCRATCH" -name 'options.txt' -type f 2>/dev/null | head -1; }
opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.debug\.dumpVersion:' "$f" || echo "ABSENT($f)"
}
chat_opt_line() {
    local f; f=$(opt_file)
    [ -n "$f" ] || { echo "NONE"; return; }
    grep -m1 '^key_key\.chat:' "$f" || echo "ABSENT($f)"
}
seen_last() {
    local st; st=$(line status); echo "status snapshot ($1): $st" >&2
    echo "$(count_tok "$st" seen) $(count_tok "$st" last)"
}
dispatch_verdict() { # $1 label $2 seen_b $3 last_b $4 seen_a $5 last_a
    if [ "$2" != "$4" ] && [ "$5" = "key.debug.dumpVersion" ]; then
        echo "dispatch $1 (key.debug.dumpVersion): seen $2->$4 last $3->$5 verdict=dispatched"
    else
        echo "dispatch $1 (key.debug.dumpVersion): seen $2->$4 last $3->$5 verdict=not-dispatched-agent-route"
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
settle_reload() { # $1 label; dumpVersion has no reload/settle — one frame, counts re-read
    local label=$1 sz
    ctl wait 10 >/dev/null
    ctl screenshot "$EV/raw/dv-settle-$label.png" >/dev/null 2>&1 || true
    sz=$(stat -c %s "$EV/raw/dv-settle-$label.png" 2>/dev/null || echo "-")
    echo "SETTLE $label: screenshot-size=$sz screen=$(screen_now) counts=$(dv_counts) exact=$(dv_exact) keys=$(keys_now) phys=$(phys_now) ts=$(ts)"
}
widget_purge_rrp() { # debug; status in $status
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
    local key=$1 ord=$2 cab stb ovb pmb ppb scrb
    local caa sta ova pma ppa scr_after snap seen_b last_b seen_a last_a
    local keys_pre phys_pre keys_mid phys_mid mid_scr mid_counts
    snap=$(seen_last "dumpVersion $key before"); read -r seen_b last_b <<< "$snap"
    read -r cab stb <<< "$(dv_counts)"; ovb=$(ov_now); pmb=$(pm_now); ppb=$(pos_now); scrb=$(screen_now)
    echo "DVCOUNT $key $ord before: chat_header=$cab styled_header=$stb exact=$(dv_exact) overlay=$ovb pause_menu=$pmb pos=$ppb screen=$scrb keys=$(keys_now) phys=$(phys_now) options-get=$(opt_get) chat=$(chat_opt_get) line=$(opt_line) chat-line=$(chat_opt_line) ts=$(ts)"
    ctl wait 5 >/dev/null
    ctl screenshot "$EV/raw/dv-$key-before.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/dv-$key-before.png"
    case "$ord" in
        o2) ctl key v tap >/dev/null
            mid_scr=$(screen_now); mid_counts=$(dv_counts); keys_mid=$(keys_now); phys_mid=$(phys_now)
            echo "DVCOUNT $key $ord after-v-press (before any close): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid ts=$(ts)"
            ctl screenshot "$EV/raw/dv-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/dv-$key-after.png (playing expected — V inert, no KeyV arm)"
            close_to_playing "$key-o2" ;;
        o1) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "DVCOUNT $key $ord f3-held poll (before v): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key v tap >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(dv_counts)
            echo "DVCOUNT $key $ord after-v-press (before f3 up): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid ts=$(ts)"
            ctl screenshot "$EV/raw/dv-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/dv-$key-after.png (immediately after the v press, before f3 up — dump lines expected already present)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "DVCOUNT $key $ord screen after f3 up: $(screen_now) (screen note if purged left playing)"; close_to_playing "$key-o1"; fi ;;
        o3) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "DVCOUNT $key $ord f3-held poll (before v down): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key v down >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(dv_counts)
            echo "DVCOUNT $key $ord v-held poll: screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid ts=$(ts)"
            ctl screenshot "$EV/raw/dv-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/dv-$key-after.png (v held under held f3)"
            ctl key v up >/dev/null; ctl wait 3 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "DVCOUNT $key $ord screen after ups: $(screen_now)"; close_to_playing "$key-o3"; fi ;;
        o4) ctl key f3 down >/dev/null; ctl wait 5 >/dev/null
            keys_pre=$(keys_now); phys_pre=$(phys_now)
            echo "DVCOUNT $key $ord f3-held poll (before dotted v): keys=$keys_pre phys=$phys_pre ts=$(ts)"
            ctl key key.keyboard.v tap >/dev/null
            keys_mid=$(keys_now); phys_mid=$(phys_now); mid_scr=$(screen_now); mid_counts=$(dv_counts)
            echo "DVCOUNT $key $ord after-dotted-v (before f3 up): screen=$mid_scr counts=$mid_counts keys=$keys_mid phys=$phys_mid ts=$(ts)"
            ctl screenshot "$EV/raw/dv-$key-after.png" >/dev/null 2>&1 || true
            echo "screenshot: $EV/raw/dv-$key-after.png (immediately after dotted v press)"
            ctl wait 5 >/dev/null; ctl key f3 up >/dev/null
            if [ "$(screen_now)" != playing ]; then echo "DVCOUNT $key $ord screen after f3 up: $(screen_now)"; close_to_playing "$key-o1"; fi ;;
        *) fail "unknown ordering $ord" ;;
    esac
    echo "screenshot: $EV/raw/dv-$key-after.png ts=$(ts)"
    ctl wait 10 >/dev/null
    scr_after=$(screen_now)
    ctl screenshot "$EV/raw/dv-$key-after2.png" >/dev/null 2>&1 || true
    echo "screenshot: $EV/raw/dv-$key-after2.png after-screen=$scr_after"
    read -r caa sta <<< "$(dv_counts)"; ova=$(ov_now); pma=$(pm_now); ppa=$(pos_now)
    echo "DVCOUNT $key $ord after: chat_header $cab->$caa styled_header $stb->$sta overlay $ovb->$ova pause_menu $pmb->$pma pos $ppb->$ppa screen=$scr_after keys=$(keys_now) phys=$(phys_now) options-get=$(opt_get) chat=$(chat_opt_get) line=$(opt_line) chat-line=$(chat_opt_line) ts=$(ts)"
    echo "debug object after: $(ctl status | jq -c '.debug') exact=$(dv_exact) recent15: $(dv_lines | tr '\n' '|')"
    snap=$(seen_last "dumpVersion $key after"); read -r seen_a last_a <<< "$snap"
    dispatch_verdict "dumpVersion-$key" "$seen_b" "$last_b" "$seen_a" "$last_a"
    eval "rrp_${key//-/_}_cab='$cab'"; eval "rrp_${key//-/_}_caa='$caa'"
    eval "rrp_${key//-/_}_stb='$stb'"; eval "rrp_${key//-/_}_sta='$sta'"
    eval "rrp_${key//-/_}_ovb='$ovb'"; eval "rrp_${key//-/_}_ova='$ova'"
    eval "rrp_${key//-/_}_pmb='$pmb'"; eval "rrp_${key//-/_}_pma='$pma'"
    eval "rrp_${key//-/_}_ppb='$ppb'"; eval "rrp_${key//-/_}_ppa='$ppa'"
    eval "rrp_${key//-/_}_scr='$scr_after'"
    eval "rrp_${key//-/_}_midscr='$mid_scr'"
    eval "rrp_${key//-/_}_seen_before='$seen_b'"; eval "rrp_${key//-/_}_seen_after='$seen_a'"
    eval "rrp_${key//-/_}_last_after='$last_a'"
}
cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true; sleep 2
    cp "$SCRATCH/game/logs/latest.log" "$EV/dumpversionpress-probe-game.log" 2>/dev/null || true
    if [ "${KEEP_SCRATCH:-0}" != 1 ]; then rm -rf "$SCRATCH"; fi
    echo "EXIT:$status"
}
trap cleanup EXIT

say "launch dumpversionpress probe world"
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
echo "fresh counts chat/styled: $(dv_counts) overlay=$(ov_now) pause_menu=$(pm_now) options-get: $(opt_get) chat: $(chat_opt_get) line: $(opt_line) chat-line: $(chat_opt_line)"
case "$st0" in *dumpkey=*|*versionkey=*|*dvkey=*) echo "NOTE: a dumpVersion status token exists: $st0";; *) echo "no dumpVersion token in fresh status (expected: eight tokens, debugkey=key.debug.overlay, chatkey=key.keyboard.t)";; esac
ctl screenshot "$EV/raw/dv-static-rig-before.png" >/dev/null 2>&1 || true
echo "screenshot: $EV/raw/dv-static-rig-before.png (static rig; the [Debug] version header lines are the vision surface)"

say "O2 control tap: v tap alone (no F3), bound — inert fall-through expected"
chord_phase control-tap o2

say "bound O1 chord: reset debug first, then f3 down + v tap + f3 up"
reply=$(line reset-category debug); echo "debug reset: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay: $reply"
echo "after reset: counts $(dv_counts) overlay=$(ov_now) options-get: $(opt_get) chat: $(chat_opt_get) line: $(opt_line)"
chord_phase bound o1
settle_reload bound-o1

say "bound O3 chord: f3 down + v down/up (held) + f3 up"
chord_phase bound-down o3
settle_reload bound-o3

say "bound O4 chord: f3 down + dotted key.keyboard.v tap + f3 up"
chord_phase bound-dotted o4
settle_reload bound-o4

say "purged O1 chord: widget purge debug, then same chord"
widget_purge_rrp
has "$status" "debugkey=key.keyboard.unknown" || fail "probe purge did not unbind key.debug.overlay: $status"
has "$status" "chatkey=key.keyboard.t" || fail "probe purge wrongly touched key.chat: $status"
has "$status" "attackkey=key.mouse.left" || fail "probe purge wrongly touched key.attack: $status"
echo "purged: counts $(dv_counts) overlay=$(ov_now) options-get: $(opt_get) chat: $(chat_opt_get) line: $(opt_line) chat-line: $(chat_opt_line)"
chord_phase purged o1

say "reset O1 chord: reset debug, then same chord"
reply=$(line reset-category debug); echo "debug reset after purge: $reply"
has "$reply" "debugkey=key.keyboard.f3" || fail "reset debug did not restore key.debug.overlay after purge: $reply"
echo "after reset: counts $(dv_counts) overlay=$(ov_now) options-get: $(opt_get) chat: $(chat_opt_get) line: $(opt_line)"
chord_phase reset o1
settle_reload reset-o1

echo "game-log version lines: $(grep -i 'Client version info\|id = 26.3\|pack_resource' "$SCRATCH"/game/logs/latest.log 2>/dev/null | tail -8 | tr '\n' '|')"
echo "PROBE VERDICT (values from DVCOUNT lines; gate verdict rule in gate-dumpversionpress.log decides):"
echo "control-tap chat ${rrp_control_tap_cab:-?}->${rrp_control_tap_caa:-?} styled ${rrp_control_tap_stb:-?}->${rrp_control_tap_sta:-?} overlay ${rrp_control_tap_ovb:-?}->${rrp_control_tap_ova:-?} pos ${rrp_control_tap_ppb:-?}->${rrp_control_tap_ppa:-?} mid-screen=${rrp_control_tap_midscr:-?} screen=${rrp_control_tap_scr:-?} seen ${rrp_control_tap_seen_before:-?}->${rrp_control_tap_seen_after:-?} last=${rrp_control_tap_last_after:-?}"
echo "bound-o1 chat ${rrp_bound_cab:-?}->${rrp_bound_caa:-?} styled ${rrp_bound_stb:-?}->${rrp_bound_sta:-?} overlay ${rrp_bound_ovb:-?}->${rrp_bound_ova:-?} pos ${rrp_bound_ppb:-?}->${rrp_bound_ppa:-?} mid-screen=${rrp_bound_midscr:-?} screen=${rrp_bound_scr:-?} seen ${rrp_bound_seen_before:-?}->${rrp_bound_seen_after:-?} last=${rrp_bound_last_after:-?}"
echo "bound-o3 chat ${rrp_bound_down_cab:-?}->${rrp_bound_down_caa:-?} styled ${rrp_bound_down_stb:-?}->${rrp_bound_down_sta:-?} mid-screen=${rrp_bound_down_midscr:-?} screen=${rrp_bound_down_scr:-?} seen ${rrp_bound_down_seen_before:-?}->${rrp_bound_down_seen_after:-?} last=${rrp_bound_down_last_after:-?}"
echo "bound-o4 chat ${rrp_bound_dotted_cab:-?}->${rrp_bound_dotted_caa:-?} mid-screen=${rrp_bound_dotted_midscr:-?} screen=${rrp_bound_dotted_scr:-?} seen ${rrp_bound_dotted_seen_before:-?}->${rrp_bound_dotted_seen_after:-?} last=${rrp_bound_dotted_last_after:-?}"
echo "purged-o1 chat ${rrp_purged_cab:-?}->${rrp_purged_caa:-?} styled ${rrp_purged_stb:-?}->${rrp_purged_sta:-?} pos ${rrp_purged_ppb:-?}->${rrp_purged_ppa:-?} mid-screen=${rrp_purged_midscr:-?} screen=${rrp_purged_scr:-?} seen ${rrp_purged_seen_before:-?}->${rrp_purged_last_after:-?}"
echo "reset-o1 chat ${rrp_reset_cab:-?}->${rrp_reset_caa:-?} mid-screen=${rrp_reset_midscr:-?} screen=${rrp_reset_scr:-?} seen ${rrp_reset_seen_before:-?}->${rrp_reset_seen_after:-?} last=${rrp_reset_last_after:-?}"
echo "end state: screen=$(screen_now) counts $(dv_counts) overlay=$(ov_now) pause_menu=$(pm_now) options-get=$(opt_get) chat=$(chat_opt_get) keys=$(keys_now) phys=$(phys_now)"
