# keybindspurger 0.1.8 — validation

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
