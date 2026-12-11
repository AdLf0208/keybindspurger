# keybindspurger 0.1.4 — validation

Icon-packaging slice (0.1.4) on top of the 0.1.3 category-widget slice:
the upstream jar's `icon.png` is packaged at the package root,
byte-identical to the jar's, so the launcher shows a mod icon. No code
changed. The vanilla Controls-screen row stays
`blocked(no-controls-row-surface)` and was not reopened; the section 6
"not ported: icon packaging" item is closed. Nothing was published by
this slice; the orchestrator appends 0.1.4 to PR #1914.

## Pin

- Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, horizon-mixins
  `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game `26.3`, `api = "0.2"`,
  format `native-1` (as reported by `cargo horizon-mod check`).

## Icon census (the fail-capable packaging leg)

Evidence in `ports/_shared/evidence/keybindspurger/icon-slice-0.1.4/`:

- `census-before.log` — jar
  `ports/_shared/licence-cache/KeybindsPurger-1.4.0-neoforge-1.21.1.jar`:
  root `icon.png`, 25,031 B, sha256
  `6d2655e12c520b414fa6889193de8550543772ba4e8090b65661652f67d2a99f`,
  512x512; `META-INF/neoforge.mods.toml` declares `license = "MIT"` and
  `logoFile = "icon.png"` (rank 0, carried verbatim). The delivered 0.1.3
  archive (19,557 B, sha256
  `88e411c575e2555eee9b619decd90b95c48d6f7dfbdc264e1dc82a83ce4316e7`)
  lists 9 entries and no `icon.png`.
- Convention verdicts in the same log: the pin packs a root `icon.png`
  with no manifest field (`AGENT_MOD_STRUCTURE.md` section 0;
  `crates/horizon-mod-package/src/icon.rs` lines 4-5, 20-21, 64-82;
  `manifest.rs` entry `icon.png`), and 18 delivered in-tree `.hmod`
  files carry a root `icon.png` (precedents `imfast`, `torchmaster`,
  `restrictions`: packed bytes equal the tree's, manifest silent).
- `census-after.log` — the 0.1.4 archive carries root `icon.png`
  (25,031 B, 512x512), sha256 equal to the jar's
  (`packed_equals_jar: True`), packed bytes equal to the tree's
  `ports/keybindspurger/icon.png`.

The icon image itself (read back) is a 512x512 picture of the vanilla
Controls screen with this mod's Purge buttons on the category rows.

## Ladder (fresh, this slice)

All compile steps ran through `ports/tools/build-slot.sh` with
`BUILD_LOCAL` unset (forwarded to the remote runner),
`CARGO_INCREMENTAL=0`, no bare `cargo`, no `--target-dir`. Fresh
`sdk-*.log` copies sit under
`ports/_shared/evidence/keybindspurger/icon-slice-0.1.4/` and at the top
level of `ports/_shared/evidence/keybindspurger/`:

| step | command | exit | evidence |
|---|---|---:|---|
| unit | `cargo test --offline` | 0, 29 passed | `sdk-test.log` |
| clippy | `cargo clippy --all-targets --offline -- -D warnings` | 0, 0 warnings | `sdk-clippy.log` |
| fmt | `cargo fmt --check` | 0 | `sdk-fmt.log` |
| build x2 | `cargo horizon-mod build` twice, `cmp` identical | 0 | `sdk-build.log`, `sdk-build-second.log`, `build1.hmod` |
| check | `cargo horizon-mod check keybindspurger.hmod` (`HORIZON_SDK_BASE=.../sdk/11cd443/channel`) | 0, names 0.1.4 / `11cd443` | `sdk-check.log` |
| fits | `cargo horizon-mod fits keybindspurger.hmod --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` | 0, "11cd443 made for" | `sdk-fits.log` |
| verify | `python3 ports/tools/verify-sdk-package.py keybindspurger` | 0, 1/1 | `verify-sdk-package.log` |

No new unit test: this slice changes no Rust. The fail-capable leg is
the census above (absent in 0.1.3, present byte-identical in 0.1.4).

## Package

- `ports/keybindspurger/keybindspurger.hmod` — **41,005 B**, SHA-256
  `b1950141c77e83faade8c4a46f1ee8e8b8ccc776b5edca301ad0f1be7f985e1d`,
  10 entries (`horizon-mod.toml`, `Cargo.toml`, `LICENSE`, `icon.png`,
  `assets/keybindspurger/lang/{en_us,fr_fr,zh_cn}.json`, `src/lib.rs`,
  `src/runtime.rs`, `uses.json`), **no packed `Cargo.lock`**. Two
  consecutive builds are byte-identical (`cmp` clean). The packaged
  `LICENSE` still carries the upstream Kouame Benoit Junior Augustin
  copyright line first (0.1.2).

## In-game legs — fresh this slice

Forwarded `--offscreen` legs on the remote Xvfb runner (port-dir
invocation with the launcher env evaluated inside, BUILD_LOCAL unset;
the 0.1.4 export was built locally in a local slot lease —
`launcher-build-local.log` reports `keybindspurger 0.1.4` on `11cd443` —
and rsynced to the remote export dir, sha256 identical both sides:
`horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`e124e3639599aa1ddc36578327f50a504406a74aaad82b80bb2428254b873c73`;
the remote native-build limit is the one measured in 0.1.3: no
ALSA/udev dev files and no sudo). Logs in `icon-slice-0.1.4/`:

- `e2e-default.log` — PASS + EXIT:0 on the 0.1.4 export. Parsed `ctl ui`
  carries the four category widgets and the four action buttons;
  movement click reads `category=movement` with `purged=-`; gameplay
  click plus purge-category reads `purged=gameplay` and
  `category=gameplay`; the following `ctl break` leaves the dirt in
  place; config persistence across a relaunch reads `seen=0 blocked=0`;
  screenshot `categorywidget-after-gameplay-purge.png` (read back)
  shows the panel with `category: gameplay`.
- `e2e-selftest.log` — FAIL + EXIT:1 as the prior harness defines it
  (`FAIL: SELFTEST: the movement selection correctly left purged=-`).
- `e2e-control.log` — FAIL + EXIT:1 on the unmodded game (no parsed
  readout, no mod screen, the attack still breaks the block).

## Gates

- `python3 ports/tools/check-slice.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-e2e-logs.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-skills.py --notes ports/keybindspurger --strict`
  — PASS (via `verify-sdk-package.py` and directly).

## Next-slice probe (recorded, not done here)

`icon-slice-0.1.4/next-slice-gate-probe.log`: at pin `11cd443`,
`ClientInputClientHost::set_keybind` and `all_keybinds` exist
(`client_input.rs:58,52`), so the historical
`blocked(no-mapping-write)` premise no longer holds. The next slice
gate must pin down the unbound key name, the modifiers encoding and
reset-from-default before any code changes.
