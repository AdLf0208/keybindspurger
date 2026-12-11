# keybindspurger 0.1.5 — validation

Real-unbind slice (0.1.5) on top of the 0.1.4 icon slice: the purge
actions now really unbind through `set_keybind` over the
`all_keybinds()` enumeration instead of only suppressing the press for
the session. Covered mappings go to `key.keyboard.unknown` (the
engine's unbound name), reset-category restores each registration's
`default_key` / `default_modifiers`, and the parsed status carries
`attackkey=<current key.attack binding>` read back from the same
enumeration. The session suppression guard stays for the synthetic
break route. The vanilla Controls-screen row stays
`blocked(no-controls-row-surface)` and was not reopened. Nothing was
published by this slice; the orchestrator appends 0.1.5 to PR #1914.

## Pin

- Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, horizon-mixins
  `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game `26.3`, `api = "0.2"`,
  format `native-1` (as reported by `cargo horizon-mod check`).

## Gate (measured before any code)

Evidence `realunbind-slice-0.1.5/gate-set-keybind.log`:

- `set_keybind(owner, id, key, modifiers)` and `all_keybinds()` exist
  (`client_input.rs:52,58`); `set_keybind` saves the settings and syncs
  live bindings itself (`client_input_reads.rs:65-67` in the pin
  checkout), so binding persistence is owned by the game.
- `key.keyboard.unknown` is accepted as a valid key explicitly
  (`client_input_reads.rs:181`) and is the default of vanilla's own
  unbound mappings.
- Modifiers: vanilla always 0 (the owner-empty branch ignores them);
  mod owners are masked to `0b0111` engine-side (1 shift, 2 ctrl,
  4 alt).
- Reset = `set_keybind` with the registration's `default_key` /
  `default_modifiers` from the enumeration.
- Vanilla set: the pin's 62-id `MAPPINGS` table
  (`horizon-client-input/src/keybinds.rs:9-76`).

## Ladder (fresh, this slice)

All compile steps ran through `ports/tools/build-slot.sh` with
`BUILD_LOCAL` unset (forwarded to the remote runner),
`CARGO_INCREMENTAL=0`, no bare `cargo`, no `--target-dir`. TDD red
first: 34 compile errors, exit 101 (`test-red.log`). Fresh
`sdk-*.log` copies sit under
`ports/_shared/evidence/keybindspurger/realunbind-slice-0.1.5/` and at
the top level of `ports/_shared/evidence/keybindspurger/`:

| step | command | exit | evidence |
|---|---|---:|---|
| unit | `cargo test --offline` | 0, 39 passed (29 carried + 10 new) | `sdk-test.log` |
| clippy | `cargo clippy --all-targets --offline -- -D warnings` | 0, 0 warnings | `sdk-clippy.log` |
| fmt | `cargo fmt --check` | 0 | `sdk-fmt.log` |
| build x2 | `cargo horizon-mod build` twice, `cmp` identical | 0 | `sdk-build.log`, `sdk-build-second.log`, `build1.hmod` |
| check | `cargo horizon-mod check keybindspurger.hmod` (`HORIZON_SDK_BASE=.../sdk/11cd443/channel`) | 0, names 0.1.5 / `11cd443` | `sdk-check.log` |
| fits | `cargo horizon-mod fits keybindspurger.hmod --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` | 0, "11cd443 made for" | `sdk-fits.log` |
| verify | `python3 ports/tools/verify-sdk-package.py keybindspurger` | 0, 1/1, 39 tests | `verify-sdk-package.log` |

## Package

- `ports/keybindspurger/keybindspurger.hmod` — **45,898 B**, SHA-256
  `4d2d3c8b7b77d2b91c7a7d7b72869c19d9386808374a8e7a23b27b95b3fcb307`,
  10 entries, **no packed `Cargo.lock`**. Two consecutive builds are
  byte-identical (`cmp` clean). The packaged `LICENSE` still carries
  the upstream Kouame Benoit Junior Augustin copyright line first
  (0.1.2) and the root `icon.png` is still packed (0.1.4).

## In-game legs — fresh this slice

Forwarded `--offscreen` legs on the remote Xvfb runner (port-dir
invocation with the launcher env evaluated inside, BUILD_LOCAL unset;
the 0.1.5 export was built locally in a local slot lease —
`launcher-build-local.log` reports `keybindspurger 0.1.5` on
`11cd443`, that one lease ran with BUILD_LOCAL=1 — and rsynced to the
remote export dir, sha256 identical both sides: `horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`0b001c4a19c96cc985bfde4c7a5bca7e52bd38be34f34b82f1e0f9077fefee6f`;
see `rsync-sha.log`. The remote native-build limit is the one
measured in 0.1.3/0.1.4: no ALSA/udev dev files and no sudo). Logs
in `realunbind-slice-0.1.5/`:

- `e2e-default.log` — PASS + EXIT:0 on the 0.1.5 export. Parsed
  readbacks: fresh `attackkey=key.mouse.left`; widget purge-all ->
  `attackkey=key.keyboard.unknown`; reset-category gameplay ->
  `attackkey=key.mouse.left` and the break works; purge-category ->
  `attackkey=key.keyboard.unknown`; non-vanilla ->
  `attackkey=key.mouse.left`. Persistence: exempt gameplay binding
  survives the first relaunch (`seen=0 blocked=0`); after a gameplay
  purge, a second quit+relaunch on the same folder still parses
  `attackkey=key.keyboard.unknown` with `seen=0 blocked=0`, the break
  leaves the dirt, and a reset restores the default so the break works
  again. Screenshot `categorywidget-after-gameplay-purge.png` (read
  back) shows the panel with `category: gameplay`, the four category
  buttons and the four action buttons.
- `e2e-selftest.log` — FAIL + EXIT:1 at the unbound inversion
  (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`).
- `e2e-control.log` — FAIL + EXIT:1 on the unmodded game (no parsed
  readout, no mod screen, the attack still breaks the block).

## Gates

- `python3 ports/tools/check-slice.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-e2e-logs.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-skills.py --notes ports/keybindspurger --strict`
  — PASS (via `verify-sdk-package.py` and directly).
