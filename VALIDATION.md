# keybindspurger 0.1.3 — validation

Category-selection widget row slice (0.1.3) on top of the 0.1.2
licence-and-packaging slice: the port's own screen gains a row of four
category widgets (`movement`, `gameplay`, `inventory`, `misc`) above the four
action buttons, so the selected category can be changed by clicking instead
of only through `/keybindspurger category`. The vanilla Controls-screen row
stays `blocked(no-controls-row-surface)` and was not reopened. Nothing was
published by this slice; the orchestrator appends 0.1.3 to PR #1914.

## Pin

- Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, horizon-mixins
  `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game `26.3`, `api = "0.2"`,
  format `native-1` (as reported by `cargo horizon-mod check`).

## LICENSE before / after

Upstream evidence (saved in
`ports/_shared/evidence/keybindspurger/license-slice-0.1.2/upstream-LICENSE.txt`):
the jar `KeybindsPurger-1.4.0-neoforge-1.21.1.jar` ships no LICENSE file; its
`META-INF/neoforge.mods.toml` declares `license = "MIT"`,
`authors = "ZedDevStuff"`. The upstream repository
`ZedDevStuff/KeybindsPurger` (default branch `cloche`, LICENSE sha
`eb20d190e985b1acaf2267968c7b8e599082ef2a`) carries the MIT text with line 3:

```
Copyright (c) 2026 Kouame Benoit Junior Augustin
```

Packaged `LICENSE` before this slice (0.1.1, quoted from the published archive):

```
Copyright (c) 2024 ZedDevStuff (original KeybindsPurger mod)
Copyright (c) 2026 AdLf0208 (Rust port)
```

Packaged `LICENSE` after this slice (0.1.2, verified by unpacking the new
archive):

```
Copyright (c) 2026 Kouame Benoit Junior Augustin
Copyright (c) 2024 ZedDevStuff (original KeybindsPurger mod)
Copyright (c) 2026 AdLf0208 (Rust port)
```

The upstream line is retained verbatim alongside the existing notices, as MIT
requires.

## Ladder (fresh, this slice)

All compile steps ran through `ports/tools/build-slot.sh` with `BUILD_LOCAL`
unset (forwarded to the remote runner), `CARGO_INCREMENTAL=0`, no bare
`cargo`, no `--target-dir`. Logs in
`ports/_shared/evidence/keybindspurger/categorywidget-slice-0.1.3/` (fresh
copies also at the top-level `sdk-*.log` names under
`ports/_shared/evidence/keybindspurger/`):

| step | command | exit | evidence |
|---|---|---:|---|
| unit | `cargo test --offline` | 0, 29 passed | `sdk-test.log` |
| clippy | `cargo clippy --all-targets --offline -- -D warnings` | 0, 0 warnings | `sdk-clippy.log` |
| fmt | `cargo fmt --check` | 0 | `sdk-fmt.log` |
| build x2 | `cargo horizon-mod build` twice, `cmp` identical | 0 | `sdk-build.log`, `sdk-build-second.log` |
| check | `cargo horizon-mod check keybindspurger.hmod` (`HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | 0 | `sdk-check.log` |
| fits | `cargo horizon-mod fits keybindspurger.hmod --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` | 0, "11cd443 made for" | `sdk-fits.log` |
| verify | `python3 ports/tools/verify-sdk-package.py keybindspurger` | 0, 1/1 | `verify-sdk-package.log` |

TDD red first: the five `category_widget_tests` failed to compile against
0.1.2 with 7× E0599 (`Category::ALL`, `widget_label`, `select_category_widget`
missing), exit 101 (`test-red.log`); green after the pure rules landed, 29
passed (`sdk-test.log`).

## Package

- `ports/keybindspurger/keybindspurger.hmod` — **19,557 B**, SHA-256
  `88e411c575e2555eee9b619decd90b95c48d6f7dfbdc264e1dc82a83ce4316e7`, 9 entries
  (`horizon-mod.toml`, `Cargo.toml`, `LICENSE`,
  `assets/keybindspurger/lang/{en_us,fr_fr,zh_cn}.json`, `src/lib.rs`,
  `src/runtime.rs`, `uses.json`), **no packed `Cargo.lock`**. Two consecutive
  builds are byte-identical (`cmp` clean). The packaged `LICENSE` still
  carries the upstream Kouame Benoit Junior Augustin line first (0.1.2).

## In-game legs — fresh this slice

Forwarded `--offscreen` legs on the remote Xvfb runner (port-dir invocation
with the launcher env evaluated inside), game built by
`launcher-game.sh build keybindspurger --rebuild` at pin `11cd443` and
exported to the remote box (the remote native-build lacks ALSA/udev dev
files and has no sudo; the four SDK-index files were seeded into its
`repin-exec/dl/` cache per the tool's own instruction). Logs in
`categorywidget-slice-0.1.3/`:

- `e2e-default.log` — PASS + EXIT:0. `ctl ui` reads exactly one widget per
  category word plus the four action buttons; clicking `movement` reads
  `category=movement` with `purged=-`; clicking `gameplay` then
  `Purge all keybinds in this category` reads `purged=gameplay` and
  `category=gameplay`; the following `ctl break` leaves the dirt in place;
  screenshot `categorywidget-after-gameplay-purge.png` (read back) shows the
  category row with `category: gameplay` selected. The carried legs (widget
  purge-all, reset/purge-category, non-vanilla, config persistence across a
  relaunch with `seen=0 blocked=0`) are green in the same run.
- `e2e-selftest.log` — FAIL + EXIT:1 (`FAIL: SELFTEST: the movement selection
  correctly left purged=-`), the inverted counterfactual at the new leg.
- `e2e-control.log` — FAIL + EXIT:1 on the unmodded game (no parsed readout,
  no mod screen, the attack still breaks the block).

## Gates

- `python3 ports/tools/check-slice.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-e2e-logs.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-skills.py --notes ports/keybindspurger --strict`
  — PASS (via `verify-sdk-package.py` and directly).
