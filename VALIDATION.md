# keybindspurger 0.1.9 — validation

Pin-move slice (0.1.9) at Horizon
`7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game 26.3, api 0.2). The
re-cut (manifest pin + version 0.1.9) was already applied when this
spawn resumed; this spawn re-ran the gate, finished the harness at the
new pin and deployed the rebuilt package. The 0.1.8 record below stays
as history.

- **Gate:** `licence-gate.py` exit 0; `dispatch-gate.py` exit 6 (ours on
  main -> Update of the existing entry, never an Add); registry main
  `3f6ad911` newest `[[versions]]` 0.1.8; no open `submit/keybindspurger-*`
  PR; next version 0.1.9. Jar census unchanged (27 entries, 60,837 B,
  MIT).
- **Agent-route re-verification at 7ec3f5b:** `fullbright_key_press`
  (`options.rs:907`) and `smooth_camera_action` (`play_input.rs:167`)
  are called only from the window route (`game.rs:10824/11263`,
  `game.rs:10818/11253`) plus the pad for smoothCamera
  (`pad/mod.rs:782`); `control.rs` carries 0 of both, 0
  `key_press_canceled`/`key_mapping_pre`/`mapped_key_down`; the only
  production `key_press_canceled` caller is `game.rs:11233`. The three
  verdicts are re-confirmed. `key.spectatorOutlines` gained its first
  production consumer (`glowing.rs:54-59` via `mapped_key_down`), so
  `blocked(no-spectator-outlines-consumer)` is closed; the press leg is
  surface-limited to a second player entity the single-client harness
  lacks (`blocked(no-second-player-entity)`). The mapping table is
  unchanged (62 names both sides).
- **Package:** hosted run 50267417497 on `ubuntu-24.04`; 56 unit tests,
  clippy/fmt exit 0, package built twice byte-identical,
  `cargo horizon-mod check` exit 0, `fits --build 7ec3f5b` exit 0.
  Delivered `keybindspurger.hmod` 28,301 B sha256
  `128857a52c05e306ac7fb6d15c2a4086a5c0a0f8b3eaab31661e3a933b686807`.
  Known packaging gap: the hosted prepare subset does not copy the
  port-root `icon.png`, so this hosted package has no icon.
- **In game:** default leg `PASS` + `EXIT:0`; inverted leg
  `FAIL: SELFTEST: purge-all correctly unbound key.attack … (selftest, must fail)`
  + `EXIT:1`.
- **Gates:** `check-slice.py --strict`, `check-e2e-logs.py --strict`,
  `check-skills.py --notes --strict`, `--vision`, `--ci`,
  `verify-sdk-package.py` all exit 0.

## 0.1.8 record (history)

Movement/inventory/misc in-game purge-leg slice (0.1.8) on top of the
0.1.7 creative/spectator/debug slice: the parsed status now also
carries `jumpkey=<current key.jump binding>`,
`inventorykey=<current key.inventory binding>` and
`screenshotkey=<current key.screenshot binding>`, read from the same
`all_keybinds()` enumeration the rebind plans execute over through the
pure `status_key_tokens` helper. Each of the three categories is
driven in game through widget selection, widget purge-category and
reset, and the misc purge persists across a quit+relaunch reading the
schema-2 config. Every one of the eight Controls categories now has
an individual in-game purge leg. The vanilla Controls-screen row
stays `blocked(no-controls-row-surface)` and was not reopened.
Mod-owned declared categories stay
`blocked(no-stable-mod-category-id)` with the `Misc` fallback. Nothing
was published by this slice; the orchestrator appends 0.1.8 to PR
#1914.


## Pin

- Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, horizon-mixins
  `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game `26.3`, `api = "0.2"`,
  format `native-1` (as reported by `cargo horizon-mod check`).

## Gate (measured before any code)

Evidence `catpurges2-slice-0.1.8/gate-catpurges2.log`:

- Pin table `horizon-client-input/src/keybinds.rs`:
  `key.jump` on `key.keyboard.space` in movement (line 16),
  `key.inventory` on `key.keyboard.e` in inventory (line 20),
  `key.screenshot` on `key.keyboard.f2` in misc (line 33);
  differentials `key.attack` on `key.mouse.left` in gameplay
  (line 10), `key.chat` on `key.keyboard.t` (line 21),
  `key.debug.overlay` on `key.keyboard.f3` (line 44).
- `attackkey` does not cover movement (`key.attack` is gameplay), so a
  new token is needed. `key.fullbright` is rejected as the misc
  representative: its pin default is already `key.keyboard.unknown`
  (line 89). Status tokens before this slice: `attackkey`, `chatkey`,
  `debugkey`, `creativekey`, `spectatorkey`. Expected fresh values are
  the pin defaults above, purge reads `key.keyboard.unknown`, reset
  restores the default.

## Ladder (fresh, this slice)

All compile steps ran through `ports/tools/build-slot.sh` with
`BUILD_LOCAL` unset (forwarded to the remote runner),
`CARGO_INCREMENTAL=0`, no bare `cargo`, no `--target-dir`. TDD red
first: 3 token tests failed, 53 passed, exit 101 (`test-red.log`).
Fresh `sdk-*.log` copies sit under
`ports/_shared/evidence/keybindspurger/catpurges2-slice-0.1.8/` and at
the top level of `ports/_shared/evidence/keybindspurger/`:

| step | command | exit | evidence |
|---|---|---:|---|
| unit | `cargo test --offline` | 0, 56 passed (55 carried + 1 new) | `sdk-test.log` |
| clippy | `cargo clippy --all-targets --offline -- -D warnings` | 0, 0 warnings | `sdk-clippy.log` |
| fmt | `cargo fmt --check` | 0 | `sdk-fmt.log` |
| build x2 | `cargo horizon-mod build` twice, `cmp` identical | 0 | `sdk-build.log`, `sdk-build-second.log`, `build1.hmod` |
| check | `cargo horizon-mod check keybindspurger.hmod` (`HORIZON_SDK_BASE=.../sdk/11cd443/channel`) | 0, names 0.1.8 / `11cd443` | `sdk-check.log` |
| fits | `cargo horizon-mod fits keybindspurger.hmod --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` | 0, "11cd443 made for" | `sdk-fits.log` |
| verify | `python3 ports/tools/verify-sdk-package.py keybindspurger` | 0, 1/1, 56 tests | `verify-sdk-package.log` |

## Package

- `ports/keybindspurger/keybindspurger.hmod` — **49,753 B**, SHA-256
  `f4965ba654b65fb0f40cb2c6452e344175c903a83dc0959b015b03b3f69110ba`,
  10 entries, **no packed `Cargo.lock`**. Two consecutive builds are
  byte-identical (`cmp` clean). Before this slice: 0.1.7, 49,321 B,
  SHA-256 `1f1081aae56711d1fabefcc50b4bc34b666ab39c4c26b9e002a480c6fda8afe2`.
  The packaged `LICENSE` still carries the upstream Kouame Benoit
  Junior Augustin copyright line first (0.1.2) and the root
  `icon.png` is still packed (0.1.4).

Forwarded `--offscreen` legs on the remote Xvfb runner (port-dir
invocation with the launcher env evaluated inside, BUILD_LOCAL unset;
the 0.1.8 export was built locally in a local slot lease —
`launcher-build-local.log` reports `keybindspurger 0.1.8` on
`11cd443`, that one lease ran with BUILD_LOCAL=1 — and rsynced to the
remote export dir, sha256 identical both sides: `horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`e247b375764ca4fb08bea2072c478b13d309c589f8fac6d62eaf192b45ff9614`;
see `rsync-sha.log`. The remote native-build limit is the one
measured in 0.1.3/0.1.4/0.1.5/0.1.6/0.1.7: no ALSA/udev dev files and
no sudo). Logs in `catpurges2-slice-0.1.8/`:

- `e2e-default.log` — PASS + EXIT:0 on the 0.1.8 export. Fresh parsed
  readbacks include `jumpkey=key.keyboard.space
  inventorykey=key.keyboard.e screenshotkey=key.keyboard.f2`. Movement
  leg: reset restores space, widget purge reads
  `jumpkey=key.keyboard.unknown` with attackkey/chatkey/debugkey
  untouched, reset restores space. Inventory and misc legs, same shape
  with `inventorykey=key.keyboard.e` and `screenshotkey=key.keyboard.f2`.
  Misc persistence: schema-2 config printed, quit+relaunch still
  reads `screenshotkey=key.keyboard.unknown` with `seen=0 blocked=0`,
  reset restores f2. Carried legs green in the same run.
  `e2e-default-attempt1.log` keeps the first attempt (EXIT:1), which
  failed on a stale harness expectation in the carried 0.1.1 leg
  (full exempt set vs the historic sole `exempt=gameplay` substring);
  the mod behaved correctly throughout.
  Screenshots `categorywidget-after-movement-purge.png` and
  `categorywidget-after-misc-purge.png` (both read back) show the
  panel with the green `category:` line for movement / misc,
  agreeing with the parsed status tokens.
- `e2e-selftest.log` — FAIL + EXIT:1 at the harness first inversion
  (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`); the movement, inventory and
  misc legs each carry their own SELFTEST survival block.
- `e2e-control.log` — FAIL + EXIT:1 on the unmodded game (no parsed
  readout, no mod screen, the attack still breaks the block).

## Gates

- `python3 ports/tools/check-slice.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-e2e-logs.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-skills.py --notes ports/keybindspurger --strict`
  — PASS (via `verify-sdk-package.py` and directly).

Top-up (spectatoroutlinepress, same 0.1.9 package, hosted run
50305831019): the guest-client rig (second headless client on `GSOCK` +
`ctl lan open` + `gctl connect`) closed
`blocked(no-second-player-entity)`: with `key.spectatorOutlines`
rebound to `r` and the host in spectator, the counted centre region
flipped 2259 px around the guest behind a wall while `r` was held
(idle-vs-idle noise 0), and 0 after the spectator widget purge (noise
0, the three purged frames byte-identical); the reset readback restored
the pin default `key.keyboard.unknown`. Default leg `PASS`/`EXIT:0`,
inverted SELFTEST `FAIL`/`EXIT:1`. Package unchanged: 28,301 B sha256
`128857a52c05e306ac7fb6d15c2a4086a5c0a0f8b3eaab31661e3a933b686807`
(two hosted builds byte-identical).

Top-up (spectatorshadertogglepress, same 0.1.9 package, hosted run
50465854373 on `ubuntu-24.04`): the §71 F4 row is closed. With the camera
attached to a spectated NoAI creeper (`/spectate`; aim asserted by
`ctl looking-at` naming the creeper; parsed chat gains exactly one
`Now spectating` line and the parsed player position equals the creeper's,
distance 0.000), a bound F4 tap toggles the creeper post-effect off and back
on (counted centre-region diffs 277437/277437, idle noise 452,
first-vs-last 593), the misc widget purge unbinds F4 (`key.keyboard.unknown`)
and the same tap leaves the region at 0, and reset restores `key.keyboard.f4`
with the tap flipping again (283260). Default leg `PASS`/`EXIT:0`, inverted
SELFTEST `FAIL`/`EXIT:1`. Package unchanged: 28,301 B sha256
`128857a52c05e306ac7fb6d15c2a4086a5c0a0f8b3eaab31661e3a933b686807`
(two hosted builds byte-identical). Full record: `notes.md` §78.

Top-up (selftest-family selection, same 0.1.9 package, hosted runs
50473400090 red -> 50482816500 green -> 50486384691 family proof on
`ubuntu-24.04`): `tools/e2e.sh` now gates all 68 inversion blocks by family
(`selftest_family <name>`), and the workflow's existing `selftest_name`
input (passed as `SELFTEST`) selects which family's inversion runs instead of
always the first one. The selector's unit check is `tools/e2e.sh
--selftest-check` (exact-value matrix + the 68-family gate registry, F4
pinned to `spectatorshadertogglepress`), run at the start of every e2e; no
Rust unit test was added because the .hmod packs `src/` verbatim and a
test-only edit would change the delivered package. Red: the self-check failed
with `68 families declared but 0 inversion gates found`. Green: ladder 56
tests, clippy 0 warnings, fmt clean, package twice byte-identical, check/fits
exit 0, default leg `PASS`/`EXIT:0`, generic SELFTEST `FAIL`/`EXIT:1`. Family
run with `-f selftest_name=spectatorshadertogglepress`: the F4 inversion
ended `FAIL: SELFTEST: the purged F4 tap wrongly flipped the shader (diff=0)
(selftest: must fail)` + `EXIT:1` (the workflow's family marker is the colon
form). The carried F4 reset-noise flake (40,032 px from fading chat) was
fixed with a measured chat-fade wait (reset noise 14 afterwards). Package
unchanged: 28,301 B sha256
`128857a52c05e306ac7fb6d15c2a4086a5c0a0f8b3eaab31661e3a933b686807`. Full
record: `notes.md` §79.

Top-up (per-family SELFTEST for crashpress + spectatoroutlinepress, same
0.1.9 package, hosted GitHub runs 50496950448 and 50534335817 on
`ubuntu-24.04`, head b763e51): the §79 family selector is now proven by name
on two more families. `-f selftest_name=crashpress`: the crashpress leg ran
its countdown/purged-survival shape and ended `FAIL: SELFTEST: crash
correctly did NOT fire under the purge (msg 1->1 warn 3->3 copy 2->2
reports 0->0 screen=playing) (selftest: must fail)` + `EXIT:1`.
`-f selftest_name=spectatoroutlinepress`: the guest rig ran (guest joined,
bound outline diff 2255, purged diff 0) and ended `FAIL: SELFTEST: the guest
outline wrongly survived the spectator purge (diff=0) (selftest: must
fail)` + `EXIT:1`. Both default legs `PASS`/`EXIT:0`; ladder 56 tests,
clippy 0 warnings, fmt clean, package twice byte-identical, check/fits
exit 0. Package unchanged: 28,301 B sha256
`128857a52c05e306ac7fb6d15c2a4086a5c0a0f8b3eaab31661e3a933b686807`.
Full record: `notes.md` §80.
