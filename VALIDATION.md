# keybindspurger 0.1.7 — validation

Creative/spectator/debug in-game purge-leg slice (0.1.7) on top of the
0.1.6 category-completeness slice: the parsed status now also carries
`debugkey=<current key.debug.overlay binding>`,
`creativekey=<current key.saveToolbarActivator binding>` and
`spectatorkey=<current key.spectatorHotbar binding>`, read from the
same `all_keybinds()` enumeration the rebind plans execute over
through the pure `status_key_tokens` helper. Each of the three
categories is driven in game through widget selection, widget
purge-category and reset, and the debug purge persists across a
quit+relaunch reading the schema-2 config. The vanilla Controls-screen
row stays `blocked(no-controls-row-surface)` and was not reopened.
Mod-owned declared categories stay
`blocked(no-stable-mod-category-id)` with the `Misc` fallback. Nothing
was published by this slice; the orchestrator appends 0.1.7 to PR
#1914.

## Pin

- Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, horizon-mixins
  `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game `26.3`, `api = "0.2"`,
  format `native-1` (as reported by `cargo horizon-mod check`).

## Gate (measured before any code)

Evidence `catpurges-slice-0.1.7/gate-catpurges.log`:

- Pin table `horizon-client-input/src/keybinds.rs`:
  `key.spectatorHotbar` on `key.mouse.middle` in spectator (line 38),
  `key.saveToolbarActivator` on `key.keyboard.c` in creative
  (line 40), `key.debug.overlay` on `key.keyboard.f3` in debug
  (line 44); differentials `key.attack` on `key.mouse.left` (line 10)
  and `key.chat` on `key.keyboard.t` (line 21).
- Status tokens before this slice: `attackkey`/`chatkey` only. The
  three new tokens extend the same readback block; expected fresh
  values are the pin defaults above, purge reads
  `key.keyboard.unknown`, reset restores the default.

## Ladder (fresh, this slice)

All compile steps ran through `ports/tools/build-slot.sh` with
`BUILD_LOCAL` unset (forwarded to the remote runner),
`CARGO_INCREMENTAL=0`, no bare `cargo`, no `--target-dir`. TDD red
first: 3 compile errors, exit 101 (`test-red.log`). Fresh
`sdk-*.log` copies sit under
`ports/_shared/evidence/keybindspurger/catpurges-slice-0.1.7/` and at
the top level of `ports/_shared/evidence/keybindspurger/`:

| step | command | exit | evidence |
|---|---|---:|---|
| unit | `cargo test --offline` | 0, 55 passed (52 carried + 3 new) | `sdk-test.log` |
| clippy | `cargo clippy --all-targets --offline -- -D warnings` | 0, 0 warnings | `sdk-clippy.log` |
| fmt | `cargo fmt --check` | 0 | `sdk-fmt.log` |
| build x2 | `cargo horizon-mod build` twice, `cmp` identical | 0 | `sdk-build.log`, `sdk-build-second.log`, `build1.hmod` |
| check | `cargo horizon-mod check keybindspurger.hmod` (`HORIZON_SDK_BASE=.../sdk/11cd443/channel`) | 0, names 0.1.7 / `11cd443` | `sdk-check.log` |
| fits | `cargo horizon-mod fits keybindspurger.hmod --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` | 0, "11cd443 made for" | `sdk-fits.log` |
| verify | `python3 ports/tools/verify-sdk-package.py keybindspurger` | 0, 1/1, 55 tests | `verify-sdk-package.log` |

## Package

- `ports/keybindspurger/keybindspurger.hmod` — **49,321 B**, SHA-256
  `1f1081aae56711d1fabefcc50b4bc34b666ab39c4c26b9e002a480c6fda8afe2`,
  10 entries, **no packed `Cargo.lock`**. Two consecutive builds are
  byte-identical (`cmp` clean). Before this slice: 0.1.6, 48,634 B,
  SHA-256 `ff43c69c293a9a794943c6869b57e04a7f391dcefd2e3a7a72dd8e8392a2954c`.
  The packaged `LICENSE` still carries the upstream Kouame Benoit
  Junior Augustin copyright line first (0.1.2) and the root
  `icon.png` is still packed (0.1.4).

Forwarded `--offscreen` legs on the remote Xvfb runner (port-dir
invocation with the launcher env evaluated inside, BUILD_LOCAL unset;
the 0.1.7 export was built locally in a local slot lease —
`launcher-build-local.log` reports `keybindspurger 0.1.7` on
`11cd443`, that one lease ran with BUILD_LOCAL=1 — and rsynced to the
remote export dir, sha256 identical both sides: `horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`eaa879681781cb2ee2c84085708c468f6d275758a9d4292a3fc16c22d6c6b9ef`;
see `rsync-sha.log`. The remote native-build limit is the one
measured in 0.1.3/0.1.4/0.1.5/0.1.6: no ALSA/udev dev files and no
sudo). Logs in `catpurges-slice-0.1.7/`:

- `e2e-default.log` — PASS + EXIT:0 on the 0.1.7 export. Fresh parsed
  readbacks include `debugkey=key.keyboard.f3
  creativekey=key.keyboard.c spectatorkey=key.mouse.middle`. Debug
  leg: reset restores f3, widget purge reads
  `debugkey=key.keyboard.unknown` with attackkey/chatkey untouched,
  reset restores f3. Creative and spectator legs, same shape with
  `creativekey=key.keyboard.c` and `spectatorkey=key.mouse.middle`.
  Debug persistence: schema-2 config printed, quit+relaunch still
  reads `debugkey=key.keyboard.unknown` with `seen=0 blocked=0`,
  reset restores f3. Carried legs green in the same run.
  Screenshots `categorywidget-after-debug-purge.png`,
  `categorywidget-after-gameplay-purge.png` and
  `categorywidget-after-multiplayer-purge.png` (all read back) show
  the panel with the green `category:` line for debug / gameplay /
  multiplayer respectively, agreeing with the parsed status tokens.
- `e2e-selftest.log` — FAIL + EXIT:1 at the harness first inversion
  (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`); the debug, creative and
  spectator legs each carry their own SELFTEST survival block.
- `e2e-control.log` — FAIL + EXIT:1 on the unmodded game (no parsed
  readout, no mod screen, the attack still breaks the block).

## Gates

- `python3 ports/tools/check-slice.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-e2e-logs.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-skills.py --notes ports/keybindspurger --strict`
  — PASS (via `verify-sdk-package.py` and directly).
