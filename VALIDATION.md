# keybindspurger 0.1.6 — validation

Category-completeness slice (0.1.6) on top of the 0.1.5 real-unbind
slice: the port's category set grows from four words to the pin's
eight Controls categories. Multiplayer, creative, spectator and debug
get their own selection and purge semantics instead of folding into
`misc`; `misc` narrows to the pin table's misc bindings (including
`key.toggleSpectatorShaderEffects`, which the pin puts in misc, not
spectator). The parsed status gains `chatkey=<current key.chat
binding>`. A 0.1.5 `state.toml` (no schema marker) migrates
deterministically: a legacy `misc` in `purged`/`exempt` expands to
{misc, multiplayer, creative, spectator, debug} — exactly what it
covered — while the selected category narrows to true misc; new files
write `category_schema = 2` and read literally. Mod-owned declared
categories stay `blocked(no-stable-mod-category-id)` (the SDK surfaces
only a translated label) with the `Misc` fallback. The vanilla
Controls-screen row stays `blocked(no-controls-row-surface)` and was
not reopened. Nothing was published by this slice; the orchestrator
appends 0.1.6 to PR #1914.

## Pin

- Horizon `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, horizon-mixins
  `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, game `26.3`, `api = "0.2"`,
  format `native-1` (as reported by `cargo horizon-mod check`).

## Gate (measured before any code)

Evidence `categories-slice-0.1.6/gate-categories.log`:

- The jar defines no category words: its category-entry mixins act on
  `getKeyMappingsForCategory(category)` for every vanilla Controls
  category entry.
- Pin table `horizon-client-input/src/keybinds.rs:9-76`: 62 vanilla
  bindings — movement 7, misc 8, multiplayer 5 (`key.chat` default
  `key.keyboard.t`), gameplay 3, inventory 12, creative 2, spectator 2,
  debug 23; `CATEGORIES` at `:117-126`. Horizon built-ins:
  `key.emote` multiplayer, `key.fullbright` misc.
- `RegisteredKeyBind.category` is a translated label
  (`key_mapping.rs:105`, filled via `lang::get` engine-side), so
  mod-owned categories have no stable word:
  `blocked(no-stable-mod-category-id)`, fallback `Misc`.
- Vanilla-row symbols (`KeyBindsList`, `KeyBindsScreen`,
  `CategoryEntry`, `ControlsScreen`) count 0 in the pin `surface.json`:
  `blocked(no-controls-row-surface)` stands.

## Ladder (fresh, this slice)

All compile steps ran through `ports/tools/build-slot.sh` with
`BUILD_LOCAL` unset (forwarded to the remote runner),
`CARGO_INCREMENTAL=0`, no bare `cargo`, no `--target-dir`. TDD red
first: 20 compile errors, exit 101 (`test-red.log`). Fresh
`sdk-*.log` copies sit under
`ports/_shared/evidence/keybindspurger/categories-slice-0.1.6/` and at
the top level of `ports/_shared/evidence/keybindspurger/`:

| step | command | exit | evidence |
|---|---|---:|---|
| unit | `cargo test --offline` | 0, 52 passed (39 carried + 13 new) | `sdk-test.log` |
| clippy | `cargo clippy --all-targets --offline -- -D warnings` | 0, 0 warnings | `sdk-clippy.log` |
| fmt | `cargo fmt --check` | 0 | `sdk-fmt.log` |
| build x2 | `cargo horizon-mod build` twice, `cmp` identical | 0 | `sdk-build.log`, `sdk-build-second.log`, `build1.hmod` |
| check | `cargo horizon-mod check keybindspurger.hmod` (`HORIZON_SDK_BASE=.../sdk/11cd443/channel`) | 0, names 0.1.6 / `11cd443` | `sdk-check.log` |
| fits | `cargo horizon-mod fits keybindspurger.hmod --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` | 0, "11cd443 made for" | `sdk-fits.log` |
| verify | `python3 ports/tools/verify-sdk-package.py keybindspurger` | 0, 1/1, 52 tests | `verify-sdk-package.log` |

## Package

- `ports/keybindspurger/keybindspurger.hmod` — **48,634 B**, SHA-256
  `ff43c69c293a9a794943c6869b57e04a7f391dcefd2e3a7a72dd8e8392a2954c`,
  10 entries, **no packed `Cargo.lock`**. Two consecutive builds are
  byte-identical (`cmp` clean). The packaged `LICENSE` still carries
  the upstream Kouame Benoit Junior Augustin copyright line first
  (0.1.2) and the root `icon.png` is still packed (0.1.4).

Forwarded `--offscreen` legs on the remote Xvfb runner (port-dir
invocation with the launcher env evaluated inside, BUILD_LOCAL unset;
the 0.1.6 export was built locally in a local slot lease —
`launcher-build-local.log` reports `keybindspurger 0.1.6` on
`11cd443`, that one lease ran with BUILD_LOCAL=1 — and rsynced to the
remote export dir, sha256 identical both sides: `horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`a994efc32628d771c17903220ad532fef80466df00ec3eb603b901cdc49cbd34`;
see `rsync-sha.log`. The remote native-build limit is the one
measured in 0.1.3/0.1.4/0.1.5: no ALSA/udev dev files and no sudo).
Logs in `categories-slice-0.1.6/`:

- `e2e-default.log` — PASS + EXIT:0 on the 0.1.6 export. Fresh parsed
  readbacks `attackkey=key.mouse.left chatkey=key.keyboard.t`; parsed
  `ctl ui` carries one button per each of the eight category words.
  Multiplayer leg: `reset-category multiplayer` ->
  `chatkey=key.keyboard.t` (attack untouched); widget click
  `multiplayer` -> `category=multiplayer purged=-`; purge-category
  click -> `purged=multiplayer chatkey=key.keyboard.unknown` with
  `attackkey=key.mouse.left`; reset -> `chatkey=key.keyboard.t`
  restored. Persistence legs carried in the same run read the
  schema-2 config (`category_schema = 2`) across both relaunches with
  `seen=0 blocked=0`. Screenshots
  `categorywidget-after-multiplayer-purge.png` and
  `categorywidget-after-gameplay-purge.png` (both read back) show the
  panel with the eight category buttons in two rows of four and the
  green `category:` line for multiplayer / gameplay respectively,
  agreeing with the parsed status tokens.
- `e2e-selftest.log` — FAIL + EXIT:1 at the harness's first inversion
  (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`); the multiplayer leg carries its
  own SELFTEST block asserting chat stayed bound.
- `e2e-control.log` — FAIL + EXIT:1 on the unmodded game (no parsed
  readout, no mod screen, the attack still breaks the block).

## Gates

- `python3 ports/tools/check-slice.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-e2e-logs.py keybindspurger --strict` — exit 0.
- `python3 ports/tools/check-skills.py --notes ports/keybindspurger --strict`
  — PASS (via `verify-sdk-package.py` and directly).
