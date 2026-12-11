# keybindspurger 0.1.2 — validation

Licence-and-packaging slice closing the PR #1914 reviewer item on the packaged
`LICENSE`, plus this build proof. No compiled behaviour changed: `src/lib.rs`
and `src/runtime.rs` are byte-identical to 0.1.1; the changes are the
`LICENSE` copyright lines, the version bump to 0.1.2
(`horizon-mod.toml` + `Cargo.toml`), and this file. The registry entry's
multiplayer warning was added by the orchestrator separately (2026-12-11);
nothing was published by this slice.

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

All steps ran through `ports/tools/build-slot.sh` with `BUILD_LOCAL` unset
(forwarded to the remote runner), `CARGO_INCREMENTAL=0`, no bare `cargo`, no
`--target-dir`. Logs in
`ports/_shared/evidence/keybindspurger/license-slice-0.1.2/` (fresh copies
also at the top-level `sdk-*.log` names under
`ports/_shared/evidence/keybindspurger/`):

| step | command | exit | evidence |
|---|---|---:|---|
| unit | `cargo test --offline` | 0, 24 passed | `sdk-test.log` |
| clippy | `cargo clippy --all-targets --offline -- -D warnings` | 0, 0 warnings | `sdk-clippy.log` |
| fmt | `cargo fmt --check` | 0 | `sdk-fmt.log` |
| build x2 | `rm -f Cargo.lock`, `cargo horizon-mod build` twice, `cmp` identical | 0 | `sdk-build.log`, `sdk-build-second.log` |
| check | `cargo horizon-mod check keybindspurger.hmod` (`HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | 0 | `sdk-check.log` |
| fits | `cargo horizon-mod fits keybindspurger.hmod --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` | 0, "11cd443 made for" | `sdk-fits.log` |
| verify | `python3 ports/tools/verify-sdk-package.py keybindspurger` | 0, 1/1 | `verify-sdk-package.log` |

Fail-capable packaging leg (fresh): unpacking the 0.1.1 archive shows the
Kouame line absent; unpacking the 0.1.2 archive shows it present verbatim,
the ZedDevStuff and Rust-port lines retained, version `0.1.2`, and no packed
`Cargo.lock` (`package-census.log`).

## Package

- `ports/keybindspurger/keybindspurger.hmod` — **18,642 B**, SHA-256
  `10b3f923ca47e4df239c8c275f0d8a5497c5a7cbe627d00bb82d9d91d33387c2`, 9 entries
  (`horizon-mod.toml`, `Cargo.toml`, `LICENSE`,
  `assets/keybindspurger/lang/{en_us,fr_fr,zh_cn}.json`, `src/lib.rs`,
  `src/runtime.rs`, `uses.json`), **no packed `Cargo.lock`**. Two consecutive
  builds are byte-identical (`cmp` clean).

## In-game legs — carried, not re-run (stated honestly)

No fresh e2e game leg was run in this text/packaging-only slice, and none is
claimed for 0.1.2. Carried from 0.1.1
(`ports/_shared/evidence/keybindspurger/repin-11cd443/`, same compiled
sources):

- `e2e-default.log` — PASS + EXIT:0 (four widget labels read back through
  `ctl ui`; widget-click purge-all; a real `ctl break` breaks dirt before
  the purge and leaves it after; reset-category restores the attack,
  purge-category re-purges it, non-vanilla leaves vanilla `key.attack`
  working; persisted rules read back after a relaunch with
  `seen=0 blocked=0`).
- `e2e-selftest.log` — FAIL + EXIT:1 (`FAIL: SELFTEST: the purged attack
  correctly left the dirt in place`), the inverted counterfactual.

Carrying is sound because this slice changed no compiled code: only the
packaged `LICENSE` text, the version strings, and this validation file.

## Gates

- `python3 ports/tools/check-slice.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-e2e-logs.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-skills.py --notes ports/keybindspurger --strict`
  — PASS (via `verify-sdk-package.py` and directly).
