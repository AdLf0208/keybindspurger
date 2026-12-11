# keybindspurger — notes (slice 0.1.0)

**Class client-ui, tier client** (from `ports/ledger.csv`, which wins over prose).
Approach from `horizon/docs/modpacks.md` §*Classes/Tiers*: client tier is the
client interfaces (`keys`, `ui`, `render`); the artefact is a client-only mod with
no block, item, model, recipe, loot or tag data, so the shape is native Rust with
the jar's three locale files carried verbatim, not a content carry.

**Licence MIT, rank 0**, read from the jar's own `META-INF/neoforge.mods.toml`
(`license = "MIT"`, `authors = "ZedDevStuff"`, version `1.4.0`). MIT covers the
three locale files (934 bytes), which are carried byte-for-byte. Publishing
still needs the maintainer's approval (ARCHITECTURE §8); upstream
`horizon-rust/horizon-mods` answers HTTP 404 at this wave, so this slice is
verified-but-held and makes no registry/PR API call. The source repo recorded in
`ports/_shared/source-map/atm10-sources.csv` is
`ZedDevStuff/KeybindsPurger`; no clone was needed — the family inventory below
is from the cached jar itself. Gates: `precheck-mod.py` exit 0
(`licence=MIT rank=0`, `DISPATCHABLE`), `dispatch-gate.py` exit 0
(`not on main: a first publication`).

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

## 1. The artefact's family inventory (jar, not name)

`ports/_shared/licence-cache/KeybindsPurger-1.4.0-neoforge-1.21.1.jar`: **27
entries, 60,837 uncompressed bytes**. Classes under
`dev/zeddevstuff/keybindspurger/{common,mixin,neoforge}/`, four client mixins,
`keybindspurger.mixins.json`, an access transformer and access widener, three
locale files, `icon.png` and `META-INF/neoforge.mods.toml`. No `data/`,
blockstates, models, textures, recipes, loot tables or tags.

| family (jar evidence) | resolution in 0.1.0 |
|---|---|
| four Controls buttons, `en_us.json`: purge category / purge all / purge non-vanilla / reset category | **tested**: four real widgets with the jar's four texts; `ctl ui` reads labels back; the purge-all button changes the parsed readout |
| `KeyBindsScreenMixin` / `CCKeyBindsScreenMixin` add the global buttons | **adapted**: a mod-owned screen opened by a registered K mapping, because the pin has no surface for patching a vanilla screen; `/keybindspurger open` also opens it |
| `KeyBindsListCategoryEntryMixin` / `CC…EntryMixin` add the per-category buttons | **adapted**: one `category` command selects the category the two category buttons act on; the four category words are `movement`, `gameplay`, `inventory`, `misc` |
| `Utils` / `MixinManager` set `KeyMapping.setKeyCode(NONE)` and restore defaults | **closest supported API**: `key_mapping_pre` cancels the physical press of a purged mapping; the semantic difference is below |
| `Constants`, access widener on `KeyBindsScreen.keyBindsList` and `KeyEntry.key` | `not ported`: no mod-facing access-widener/mixin surface at this pin (same finding as `keybindbundles`) |
| three locale files (`en_us`, `fr_fr`, `zh_cn`) | **tested**: carried verbatim, byte counts 289 / 339 / 306; the four English texts are the widget labels |

## 2. The client-oracle gate (passed, with grep evidence)

Both halves are callable at the pin; the commands and their measured answers:

**Keybind hooks** (`ports/_shared/sdk/0a875da/surface.json`):

```
$ grep -o '"hook:\(input_key\|key_mapping_pre\|interaction_key_mapping_triggered\)"' surface.json
"hook:input_key"
"hook:key_mapping_pre"
"hook:interaction_key_mapping_triggered"
$ grep -o '"method:Hooks::key_mapping_pre"' surface.json
"method:Hooks::key_mapping_pre"
$ grep -o '"trait:KeyMappingsRegistrar"' surface.json
"trait:KeyMappingsRegistrar"
```

**Fail-capable client readback** (same catalog + the pin's `horizon-ctl`):

```
$ grep -o '"handle:client::widgets::\(Widgets::add_button\|Widgets::draw\|Button::new\)"' surface.json
"handle:client::widgets::Widgets::add_button"
"handle:client::widgets::Widgets::draw"
"handle:client::widgets::Button::new"
$ grep -o '"method:prelude::ClientInputClientHost::\(mapping\|is_down\)"' surface.json
"method:prelude::ClientInputClientHost::mapping"
"method:prelude::ClientInputClientHost::is_down"
ctl: screen | ui (id, kind, label, bounds, value) | input-log --origin game | state (.player.position) | messages
```

`ports/keybindbundles/notes.md` §2 proved this same path at this exact pin.
The in-game assertions below use the parsed `ctl ui` labels, the parsed
`/keybindspurger status` reply, and a movement differential from `ctl state`.

**API gap (stated, not faked):** the pin has no key-code write. A grep over
`surface.json` for `unset|reset|set_key|keycode|set_mapping` finds no mapping
write (only `set_mapping_down`, which changes held state, and `click_mapping`,
which dispatches an action). The jar's `setKeyCode(NONE)` is therefore expressed
as cancellable suppression: the key no longer acts for the session, but Controls
still lists the binding and the suppression is not persisted. This is the
closest supported API, not a reproduction of the write.

**Measured at the pin:** `key_mapping_pre` is declared in the catalog and the
mod implements it, but a real `ctl key space down` in a fresh world produced a
jump with `seen=0 last=-` in the parsed readout — the control-socket key route
did not dispatch that hook on the nightly game build. The fail-capable in-game
proof therefore uses the other cancellable key surface at the pin,
`interaction_key_mapping_triggered` (`hook:`/`method:` both in `surface.json`,
wired to `native_interaction_key`), which an agent-driven `ctl break` goes
through. `key_mapping_pre` stays implemented for a window key press; no claim
about it rests on the control socket.

## 3. TDD evidence

Red (`ports/_shared/evidence/keybindspurger/sdk-test-red.log`), before any rule
was implemented — 18 `E0599` errors, e.g.:

```
error[E0599]: no function or associated item named `new` found for struct `runtime::Purge` in the current scope
error[E0599]: no variant or associated item named `of` found for enum `runtime::Category` in the current scope
error[E0599]: no variant or associated item named `parse` found for enum `runtime::Action` in the current scope
error: could not compile `keybindspurger` (lib test) due to 18 previous errors
TEST_EXIT:101
```

Green (`sdk-test.log`): `test result: ok. 16 passed; 0 failed`, `TEST_EXIT:0`.
Clippy/fmt (`sdk-clippy.log`): `cargo fmt --check` clean,
`cargo clippy --all-targets -- -D warnings` `CLIPPY_EXIT:0`, zero warnings.

Every cargo step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`, forwarded to `AdLf-PC` — no `BUILD_LOCAL=1`, no bare
cargo build, no `--target-dir`.

## 4. Upstream differences / deviations (not defects)

1. **Screen.** The jar patches vanilla's Controls screen; the pin has no
   mod-facing mixin/access-widener surface. A mod-owned screen with the same
   four button texts, opened by K, is the supported equivalent.
2. **Unset.** No key-code write exists; `key_mapping_pre` and
   `interaction_key_mapping_triggered` cancel a purged mapping's press/action
   for the session. The Controls UI still shows the binding. The in-game proof
   uses the interaction hook because the control-socket key route did not fire
   `key_mapping_pre` (measured above).
3. **Category selection.** The jar has one button on each category row; the
   port selects the category through `/keybindspurger category <name>`.
4. **Non-vanilla enumeration.** The pin exposes only nine vanilla mappings via
   `ClientHost::mapping`; mod-owned names are classified as `misc`. The rule
   "not one of the nine" is applied to whatever mapping the hook reports.

No upstream *defect* was found: the jar's four buttons, texts and access
widener are internally consistent at this version.

## 5. Coverage (parity rule)

| family | proof |
|---|---|
| four button texts | unit test `the_four_button_texts_come_from_the_jar`; in game `ctl ui` finds exactly one widget for each of the four `en_us` strings |
| purge all | unit tests; widget click → parsed `all=1 actions=1`; a real `ctl break` breaks the dirt before, leaves it in place after |
| purge category | unit test; `/keybindspurger category gameplay` + `purge-category gameplay` → `purged=gameplay`; the attack is dropped again |
| reset category | unit test; `/keybindspurger reset-category gameplay` → `exempt=gameplay`; the attack breaks the block again |
| purge non-vanilla | unit test; `/keybindspurger non-vanilla` → `nonvanilla=1`; a vanilla `key.attack` still breaks the block |
| key hook / seen/blocked counts | pure `observe` rules; parsed `last=key.attack`, `seen`, `blocked` in the status reply (`seen=1 blocked=0` before, `blocked>=1` after) |
| registered K mapping | in game `ctl key k tap` → `screen: mod`; unmodded control K opens no screen |
| three locale files | carried verbatim, byte counts above |

## 6. Gaps

- ~~`blocked(no-mapping-write)`~~ — **lifted at pin `11cd443` and closed in
  slice 0.1.5 (§13)**: `set_keybind` + `all_keybinds()` exist, the purge
  actions really unbind, and the engine itself persists the bindings. The
  session suppression remains only as a guard (see §13).
- `not ported`: vanilla-screen mixins, per-category row buttons, the five
  access-widener fields, icon packaging.
- **Measured gap:** `key_mapping_pre` is implemented but was not dispatched by
  `ctl key` on the nightly game in a fresh world; the interaction hook is the
  proven cancellable route. A later pin that wires the former can replace the
  fallback and re-run the ladder and differential.

## 7. Publishing

First publication, `Add keybindspurger 0.1.0`, **held**: upstream answers HTTP
404, so no registry or PR API call is made. The package and evidence are the
deliverable; `ports/ledger.csv` and the registry entry are the orchestrator's.

## 8. Slice — persisted purge state (2026-12-09, SDK 11cd443)

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

**Family.** The config half of the 0.1.1 gate: write the four purge rules and
the selected category to the mod's own `config/keybindspurger/state.toml`
through `Hooks::register_configs` + `ConfigFiles::write`, and restore them in
`config_loading` / `config_reloading` on the next launch, so a purged mapping is
still purged after a quit. This is what `## 8 Next slice` named, and it needs no
gameplay hook the pin lacks.

**Gap line it comes from:** §9 `blocked(no-controls-row-surface)` — the
per-category Controls-row half stays blocked (re-measured unchanged, below),
while the config half, already measured `available(ConfigFiles::write)`, is now
implemented and proven.

**Manifest diff** (`repin-port.sh keybindspurger --bump patch --apply`):

```
-version = "0.1.0"                                      ->  version = "0.1.1"
-horizon = "0a875da91dbb0fdcb7ba8c42c11341aa229af51a"     ->  horizon = "11cd4438f756aa5ed1fb90802dfde0cf7a9e38be"
 mixins  = "e59da9094f0c2fdda6c627fe9eff22dec6a906f0"    (unchanged)
```
`Cargo.toml` version raised to 0.1.1 to match; `.horizon/sdk` re-staged at
`11cd443` and both retired-pin caches removed by the same tool.

**What the pin actually offers (measured, `surface.json` at `11cd443`):**

```
trait:ConfigFiles          methods: delete, list, read, stat, write
hook:register_configs      collect  -> &mut Vec<Config>
hook:config_loading        listen   &ConfigFile { mod_id, file, text }
hook:config_reloading      listen   &ConfigFile
type:ConfigPath            ::new / ::owned_by / ::root
```
`ConfigFiles` is reached through `ConfigHost::config_files`; the three hooks are
`side = "both"` and therefore receive `HostSide`, not `&mut dyn ClientHost`
(the first compile error: `E0053` on all three, fixed by that signature).

**Runtime rules (pure, `src/runtime.rs`).** `Purge::to_config` writes five keys
(`all`, `purged`, `non_vanilla`, `exempt`, `category`); `Purge::from_config`
reads them back, treats an empty/comment-only file as a fresh state, and
returns `ConfigParseError::{Unrecognised, UnknownCategory}` rather than
silently clearing the rules. The session counters `seen`/`blocked`/`actions`
are deliberately **not** written: a restored count would invent presses, so
`adopt_counters` keeps this session's values across a restore.

**TDD evidence.** Red (`repin-11cd443/test-red.log`): 8 new tests fail,
`not yet implemented`, while the 16 existing tests still pass —
`test result: FAILED. 16 passed; 8 failed`, exit 101. Two of those failures were
mine to fix and the tests caught them: an empty file was rejected instead of
being a fresh state, and a token test asserted `purged = ["movement"]` where
`purge-all` correctly leaves `purged` empty. Green (`test-green.log`):
`test result: ok. 24 passed; 0 failed`, exit 0.

**Gates.**

| step | result | log |
|---|---|---|
| `cargo test --offline` | 24 passed, 0 failed, exit 0 | `test-green.log` |
| `cargo clippy --all-targets -- -D warnings` | exit 0, zero warnings | `clippy.log` |
| `cargo fmt --check` | exit 0 | `fmt.log` |
| `cargo horizon-mod check keybindspurger.hmod` | exit 0, names `11cd443`, `native-1` | pasted below |
| `cargo horizon-mod fits … --build 11cd443` | `11cd443  made for`, exit 0 | pasted below |
| `check-e2e-logs.py keybindspurger --strict` | `logs=2 ok=2`, exit 0 | — |
| `check-skills.py --notes ports/keybindspurger --strict` | PASS | — |

```
keybindspurger 0.1.1 (native-mod, format native-1/11cd4438f756aa5ed1fb90802dfde0cf7a9e38be/e59da909..., for 26.3)
  18621 bytes, SHA-256 177dda15e74699676a61d9aae3d8c375712603d564a78e9e5db8c3ed3bcee44f, unsigned
KeybindsPurger:
11cd443  made for
```

Clippy earned its keep: it proved `persist` was written and never called — the
state was loaded but never saved. The save now happens inside `press` and
`apply`, i.e. as each rule changes, so a quit cannot lose it.

**In-game proof (both legs under `--strict`).** Default
(`repin-11cd443/e2e-default.log`): `PASS` + `EXIT:0`. The persistence leg
prints the real file, quits, relaunches on **the same game folder**, and asserts:

```
config after the purge:   all = true / exempt = ["gameplay"] / category = "gameplay"
status after the relaunch: 'all=1 purged=- nonvanilla=1 exempt=gameplay category=gameplay seen=0 blocked=0 actions=0 last=-'
block after the restored-purge break: minecraft:air   (exempt gameplay outranks purge-all)
```
`seen=0 blocked=0` after the relaunch is the assertion that a restore does not
import the previous session's counters.

`SELFTEST=1` (`e2e-selftest.log`): `FAIL: SELFTEST: the purged attack correctly
left the dirt in place` + `EXIT:1` — the inverted claim is asserted on the
modded game, so the default leg's absence of that line is meaningful.

**Two assertions of mine were wrong before the code was**, and the game caught
both: a "fresh config" precondition ignored that the earlier legs already
purged and saved, and a post-relaunch `key.attack` assertion ignored that the
leg had exempted gameplay — the restored exempt set correctly outranks
`purge-all`. The rule under test was right; the test was not.

**Coverage additions (parity rule).**

| family | proof |
|---|---|
| persisted rules across a relaunch | unit `purge_all_survives_a_round_trip`, `the_purged_and_exempt_categories_survive_a_round_trip`, `the_selected_category_and_the_non_vanilla_rule_survive_a_round_trip`; in game the config file is printed, the game quit and relaunched, and `all=1`/`exempt=gameplay` read back |
| counters do not persist | unit `the_session_counters_are_not_restored`; in game `seen=0 blocked=0` after the relaunch |
| corrupt/empty config | unit `an_empty_or_missing_config_text_is_a_fresh_purge`, `a_config_text_that_cannot_be_parsed_is_an_error_not_an_empty_state` |

**Re-measured, still blocked.** The per-category Controls-row surface is
unchanged at `11cd443`: a grep of `surface.json` for
`KeyBindsList|KeyBindsScreen|CategoryEntry|ControlsScreen|key_binds_list`
returns nothing, so those rows stay `blocked(no-controls-row-surface)`.

### 8.1 Next slice (queued after this one)

**Family:** the two per-category operations currently act on a category
selected by command; the jar also lets a player purge a category from *inside*
the port's own screen. Add the category selector to the mod-owned screen (a
widget row of the four category words) so `purge-category` / `reset-category`
are reachable without `/keybindspurger category`.

**Exact gap line:** §6 `not ported: … per-category row buttons` — the vanilla
row is `blocked(no-controls-row-surface)`, but the port's **own** screen has
`Widgets`, so the selection belongs there.

**Concrete `ctl` assertion:** open the screen with K, click the `gameplay`
category widget, click `Purge all keybinds in this category`, and assert the
parsed `/keybindspurger status` reads `purged=gameplay` **and**
`category=gameplay` (today the second click can only purge whatever category
the command selected). A `ctl break` then leaves the dirt in place, while the
same click after a `movement` selection must leave `purged=-`.
`SELFTEST=1` selecting `movement` and asserting `purged=gameplay` ends `EXIT:1`.

## 9. Slice 0.1.1 gate evidence (2026-11-25) — `blocked(no-controls-row-surface)`

**Result of the 0.1.1 dispatch:** `blocked(no-controls-row-surface)`. Of the two
surfaces the gate named, the mod-writable config path **exists** at this pin
(§9); the per-category Controls-row surface **does not**. No package, no
version, no registry/PR API call — the gate stopped the slice before red Test,
glue, ladder, e2e or `fits`.

**Family:** a config-only persistence slice, which is the half the pin admits:
persist the four purge rules and the selected category through
`ConfigFiles::write("keybindspurger/<name>")` / `read` under the mod's own
`config/` folder, and restore them in `register_configs` / `config_loading` on
the next launch. This keeps the client tier and needs no new gameplay hook.

**Exact gap line:** §9 — `blocked(no-controls-row-surface)`; the config half is
now `available(ConfigFiles::write)`.

**Concrete `ctl` assertion:** apply `purge-all`, quit, relaunch on a fresh
scratch home, and assert the parsed `/keybindspurger status` reads the same
`all=1`/`purged=` tokens as before the quit; a `ctl break` of a dirt block two
tiles north of the player must leave the block in place because the restored
purge still cancels `key.attack`. `SELFTEST=1` (config write disabled) asserting
the block was broken ends `EXIT:1`.

**Per-category Controls-row buttons** stay `blocked(no-controls-row-surface)`
and are re-checked only at a pin that stamps a vanilla-screen row /
`KeyBindsList` surface — the pin's `Widgets` are documented for a mod-owned
screen only and `ScreenView` exposes no row geometry.



Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

Gate run before any edit/build/test; full verbatim commands and output in
`ports/_shared/evidence/keybindspurger/gate-controls-row-surface.log`.

- **Half 1 — mod-writable config path: PRESENT.** `surface.json` carries
  `method:ConfigFiles::{read,write,list,stat}`,
  `method:prelude::ConfigHost::config_files`, and
  `handle:ConfigPath::{new,owned_by,root}`. The SDK source
  (`content/config_files.rs:18,24,73,114`) defines `ConfigFiles::write` and
  `ConfigPath::owned_by`; `register_configs`/`config_loading` are stamped hooks.
  So on-disk persistence across a relaunch is expressible. The 0.1.0 note
  "the pin cannot persist a config" is corrected here.
- **Half 2 — screen/widget surface for the Controls rows: ABSENT.** A grep over
  `surface.json` for `KeyBindsList|KeyBindsScreen|CategoryEntry|ControlsScreen|
  controls_screen|key_binds_list` returns nothing, and the same grep over every
  `.rs` in `api-source.tar.xz` returns no match. `client/widgets.rs` says the
  widgets are "for a mod's own screens (`ClientHost::mod_screen_open`)", and
  `ScreenView` (`client/types.rs:747`) exposes only `id`, `menu`, `title`,
  `rect`, `slots`, `mouse`, `partial_tick` — no per-category row list or
  geometry. There is no mod-facing mixin/access-widener surface either (0.1.0 §4
  deviation 1, unchanged). Drawing four buttons on the port's own screen is
  what 0.1.0 already adapted and would fake the row surface the gate asks for.

Per the brief's stop rule the slice ends here with grep evidence; the
persistence rule's red test, glue, ladder, e2e `EXIT:` lines and both `fits`
are not produced because no package was built.

## 10. Slice 0.1.2 — LICENSE copyright + VALIDATION.md (2026-12-11, pin 11cd443)

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

**Goal.** Close the PR #1914 reviewer items at pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`
(mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`): the packaged LICENSE must
retain the upstream copyright alongside ZedDevStuff, and a VALIDATION.md must
carry the build proof. The entry multiplayer warning was already added by the
orchestrator by entry surgery on 2026-12-11. Nothing was published by this
slice; the orchestrator appends 0.1.2 to PR #1914.

**Upstream evidence (jar wins, then repo).** The jar
`KeybindsPurger-1.4.0-neoforge-1.21.1.jar` ships no LICENSE file; its
`META-INF/neoforge.mods.toml` declares license MIT and authors ZedDevStuff.
The upstream repository ZedDevStuff/KeybindsPurger (default branch cloche,
LICENSE sha eb20d190e985b1acaf2267968c7b8e599082ef2a) carries the MIT text
with line 3: Copyright (c) 2026 Kouame Benoit Junior Augustin (saved verbatim
at `ports/_shared/evidence/keybindspurger/license-slice-0.1.2/upstream-LICENSE.txt`).
Packaged LICENSE before: Copyright (c) 2024 ZedDevStuff (original
KeybindsPurger mod) and Copyright (c) 2026 AdLf0208 (Rust port). After: the
upstream line first, verbatim, then both existing lines retained. Changelog
0.1.2: retain the upstream Kouame Benoit Junior Augustin copyright notice in
the packaged LICENSE alongside the existing notices; add VALIDATION.md with
the pin, ladder and digest; bump the version from 0.1.1 to 0.1.2 in
horizon-mod.toml and Cargo.toml. No compiled source changed.

**Package.** `ports/keybindspurger/keybindspurger.hmod`, 18642 bytes,
sha256 10b3f923ca47e4df239c8c275f0d8a5497c5a7cbe627d00bb82d9d91d33387c2, 9
entries, no packed Cargo.lock. Two consecutive builds byte-identical. The
unpack census is the fail-capable packaging leg: the Kouame line is absent
from the 0.1.1 archive and present verbatim in the 0.1.2 archive.

**Ladder (fresh, all via build-slot.sh, BUILD_LOCAL unset, forwarded).**

| step | exit | evidence |
|---|---|---|
| cargo test --offline (24 passed) | 0 | license-slice-0.1.2/sdk-test.log |
| cargo clippy --all-targets --offline -D warnings | 0 | license-slice-0.1.2/sdk-clippy.log |
| cargo fmt --check | 0 | license-slice-0.1.2/sdk-fmt.log |
| cargo horizon-mod build x2, cmp identical | 0 | license-slice-0.1.2/sdk-build.log, sdk-build-second.log |
| cargo horizon-mod check (HORIZON_SDK_BASE sdk/11cd443/channel) | 0 | license-slice-0.1.2/sdk-check.log |
| cargo horizon-mod fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be | 0, made for | license-slice-0.1.2/sdk-fits.log |
| verify-sdk-package.py keybindspurger | 0, 1/1 | license-slice-0.1.2/verify-sdk-package.log |

Fresh sdk-*.log copies also sit at the top level of
`ports/_shared/evidence/keybindspurger/` for verify-sdk-package.py.

**In-game legs carried (stated honestly).** No fresh e2e leg was run in this
text-and-packaging-only slice. Carried from 0.1.1 in
`ports/_shared/evidence/keybindspurger/repin-11cd443/`: e2e-default.log PASS
EXIT:0 and e2e-selftest.log FAIL EXIT:1, on byte-identical compiled sources.

**Gates.** check-slice.py keybindspurger --strict exit 0;
check-e2e-logs.py keybindspurger --strict exit 0.

## 11. Slice 0.1.3 — category-selection widget row (2026-12-11, pin 11cd443)

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port

**Family (the 0.1.2 next slice, done).** The port's own screen gains a
category-selection widget row — four buttons labelled `movement`,
`gameplay`, `inventory`, `misc` — above the four action buttons, so
purge-category and reset-category are reachable by clicking, without the
`/keybindspurger category` command. The vanilla Controls-screen row stays
`blocked(no-controls-row-surface)` (re-measured unchanged below; not
reopened).

**Gate (grep log `categorywidget-slice-0.1.3/gate-widget-surface.log`).**
Own-screen widget surface at pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`:
`surface.json` carries `Widgets::add_button`, `Widgets::draw`, `Button::new`
and `mod_screen_open`; the SDK `Button` is `rect` + `label` + `active`. The
vanilla-row symbols (`KeyBindsList`, `KeyBindsScreen`, `CategoryEntry`,
`ControlsScreen`) count 0. Category state already round-trips through
`state.toml` (0.1.1); the widget click now persists the selection the same
way the purge buttons persist their rules, and the `category` command
persists too (0.1.2 set it in memory only).

**Pure rules (`src/runtime.rs`, TDD red first).** `Category::ALL` (the four
words in row order), `Category::widget_label`, and
`Purge::select_category_widget(label) -> bool` (a known word selects; an
action-button text selects nothing; selection alone never purges). Red:
7x E0599, exit 101 (`test-red.log`). Green: 29 passed (24 + 5 new:
`the_category_widget_row_is_the_four_category_words_in_order`,
`clicking_the_gameplay_widget_selects_it_without_purging`,
`selecting_movement_leaves_the_purged_set_empty_until_a_purge`,
`an_unknown_widget_label_selects_nothing`,
`a_widget_selection_survives_the_config_round_trip`).

**Glue (`src/lib.rs`).** `Screen` gains `categories: [WidgetId; 4]`; a press
on one calls `select_category_widget`, sets the notice `category=<word>` and
persists. The render hook lays the row out above the action buttons (panel
height 132 -> 190). Version 0.1.3 in `horizon-mod.toml` + `Cargo.toml`;
changelog: add a category-selection widget row (movement/gameplay/
inventory/misc) to the mod's own screen so purge-category and reset-category
are reachable by clicking without the category command; selection persists
to state.toml like the purge rules.

**Ladder (build-slot, BUILD_LOCAL unset, forwarded compiles).** unit 29
passed exit 0; clippy exit 0; fmt exit 0; build x2 byte-identical; `check`
exit 0 naming 0.1.3/`11cd443`; `fits` `11cd443 made for` exit 0;
`verify-sdk-package.py` 1/1 exit 0. Package `keybindspurger.hmod` 19,557 B,
sha256 `88e411c575e2555eee9b619decd90b95c48d6f7dfbdc264e1dc82a83ce4316e7`.

**In game (forwarded offscreen legs, pin 11cd443).** The remote box cannot
native-build (no ALSA/udev dev files, no sudo) and its SDK-index cache lacked
the four small dl files; per the tool's own instruction they were seeded,
the export was built locally in a local slot lease
(`launcher-game.sh build keybindspurger --rebuild`, log
`launcher-build-local.log`) and rsynced to the remote export dir (sha256
identical). Legs invoked from the port dir with the launcher env evaluated
inside, BUILD_LOCAL unset:

- default (`e2e-default.log`): PASS + EXIT:0. Parsed `ctl ui` carries
  exactly one button per category word beside the four action buttons.
  Click `movement` -> `category=movement`, `purged=-`. Click `gameplay` ->
  `category=gameplay`, `purged=-`. Click `Purge all keybinds in this
  category` -> `purged=gameplay` **and** `category=gameplay`; the following
  real `ctl break` leaves the dirt in place (`block after the purged break:
  minecraft:dirt`). Carried legs green in the same run: widget purge-all,
  reset/purge-category by command, non-vanilla, config persistence across a
  relaunch (`seen=0 blocked=0`).
- SELFTEST (`e2e-selftest.log`): FAIL + EXIT:1 at the new leg
  (`FAIL: SELFTEST: the movement selection correctly left purged=-`).
- CONTROL (`e2e-control.log`): FAIL + EXIT:1 on the unmodded game.

**Screenshot (vision, read back).**
`categorywidget-slice-0.1.3/categorywidget-after-gameplay-purge.png` shows
the panel: title `Purge keybinds`, green `category: gameplay`, the four
category buttons `movement | gameplay | inventory | misc` in a row, the four
jar action buttons below, and the notice line `config reloaded` (the reload
notice replaced the press notice after the persist write; the parsed status
lines in the log are the authority and they agree on the selection and the
purge). No visual highlight distinguishes the selected category button; the
drawn `category:` line carries that state.

**Coverage additions (parity rule).**

| family | proof |
|---|---|
| category widget row labels | unit `the_category_widget_row_is_the_four_category_words_in_order`; in game parsed `ctl ui` has exactly one `movement`/`gameplay`/`inventory`/`misc` button |
| widget selection without purge | unit `clicking_the_gameplay_widget_selects_it_without_purging`, `selecting_movement_leaves_the_purged_set_empty_until_a_purge`; in game movement click -> `purged=-`, gameplay click -> `purged=-` |
| widget purge of the selected category | in game gameplay click + purge-category click -> `purged=gameplay category=gameplay`, `ctl break` leaves dirt; SELFTEST inversion EXIT:1; CONTROL EXIT:1 |
| selection persistence | unit `a_widget_selection_survives_the_config_round_trip`; widget and command selection now call `persist` (state.toml `category` key) |

Still `blocked(no-controls-row-surface)`: the vanilla Controls-screen
per-category rows. Still `not ported`: the five access-widener fields, icon
packaging. Nothing published by this slice; the orchestrator appends 0.1.3
to PR #1914.

## 12. Slice 0.1.4 — package the jar icon (2026-12-11, pin 11cd443)

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

**Family (the 0.1.3 next slice, done).** Section 6 "not ported: icon
packaging": the jar ships `icon.png` and the 0.1.3 package carried none.
No code changed; the icon is carried byte-identical from the jar and the
version bumps to 0.1.4. Section 6's icon item is closed by this slice;
the section stays as the historical record.

**Census first (`icon-slice-0.1.4/census-before.log`).** Jar
`ports/_shared/licence-cache/KeybindsPurger-1.4.0-neoforge-1.21.1.jar`
(39,710 B): `icon.png` at the root, 25,031 B, sha256
`6d2655e12c520b414fa6889193de8550543772ba4e8090b65661652f67d2a99f`,
512x512 — square and inside the pin bounds. Its
`META-INF/neoforge.mods.toml` declares `license = "MIT"`,
`authors = "ZedDevStuff"` and `logoFile = "icon.png"`, so the bytes may
be carried verbatim (rank 0). The delivered 0.1.3 archive (19,557 B,
sha256 `88e411c575e2555eee9b619decd90b95c48d6f7dfbdc264e1dc82a83ce4316e7`)
lists 9 entries, no `icon.png` — the fail-capable before picture.

**Pin convention (measured).** Root `icon.png`, no manifest field.
`ports/_shared/AGENT_MOD_STRUCTURE.md` section 0 lists `icon.png` at the
package root (optional, square, at most 512x512, at most 256 KiB); the
pin's `crates/horizon-mod-package/src/icon.rs` lines 4-5 and 20-21
enforce exactly those bounds, its test at lines 64-82 reads a root
`icon.png` from folder and archive, and `manifest.rs` validates an entry
named exactly `icon.png`. In-tree, 18 delivered `.hmod` files carry a
root `icon.png`; the checked precedents (`imfast`, `torchmaster`,
`restrictions`) pack their port-root `icon.png` byte-identical and their
manifests never mention it. The jar's own `logoFile = "icon.png"` agrees.
Verdict: `ports/keybindspurger/icon.png` at the port root, packed at the
root, no `horizon-mod.toml` field beyond the version.

**The icon itself (viewed, file read).** A 512x512 image of the vanilla
Controls screen: `Key Binds` title, the Movement, Gameplay and Inventory
categories with their Reset buttons, and this mod's own `Purge` buttons
on the category rows. The jar's logo is a picture of the feature.

**Change.** `icon.png` added at the port root, extracted byte-identical
from the jar entry; version 0.1.4 in `horizon-mod.toml` and `Cargo.toml`.
Changelog 0.1.4: package the jar icon.png (512x512 at the package root)
so the launcher shows a mod icon; version 0.1.3 to 0.1.4; no behaviour
change.

**Ladder (build-slot, BUILD_LOCAL unset, forwarded compiles).** unit 29
passed exit 0; clippy exit 0; fmt exit 0; `cargo horizon-mod build` x2
byte-identical; `check` exit 0 naming 0.1.4/`11cd443`; `fits`
`11cd443 made for` exit 0; `verify-sdk-package.py` 1/1 exit 0. Package
`keybindspurger.hmod` 41,005 B, sha256
`b1950141c77e83faade8c4a46f1ee8e8b8ccc776b5edca301ad0f1be7f985e1d`,
10 entries, no packed `Cargo.lock`. Logs in
`icon-slice-0.1.4/` (fresh `sdk-*.log` copies at the evidence top level).

**After census (`icon-slice-0.1.4/census-after.log`).** The 0.1.4
archive carries root `icon.png` (25,031 B, 512x512) whose sha256 equals
the jar's (`packed_equals_jar: True`), and the packed bytes equal the
tree's `icon.png`. Before absent, after present with matching hashes:
the census leg can fail both ways and does not pass on the 0.1.3 bytes.

**In game (forwarded offscreen legs, pin 11cd443).** Same measured
infrastructure limit as 0.1.3: the remote box cannot native-build
(ALSA/udev dev files, no sudo), so the 0.1.4 export was built locally in
a local slot lease (`launcher-build-local.log` reports `keybindspurger
0.1.4` on `11cd443`) and rsynced to the remote export dir (sha256
identical both sides: `horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`e124e3639599aa1ddc36578327f50a504406a74aaad82b80bb2428254b873c73`).
Legs invoked from the port dir with the launcher env evaluated inside,
BUILD_LOCAL unset:

- default (`e2e-default.log`): PASS + EXIT:0 on the 0.1.4 export. Parsed
  `ctl ui` carries the four category widgets and four action buttons;
  movement click reads `category=movement` with `purged=-`; gameplay
  click plus purge-category reads `purged=gameplay` and
  `category=gameplay`; the following `ctl break` leaves the dirt
  (`block after the purged break: minecraft:dirt`). Carried legs green
  in the same run: pre-purge break differential, widget purge-all,
  reset/purge-category by command, non-vanilla, and config persistence
  across a relaunch (`seen=0 blocked=0`).
- SELFTEST (`e2e-selftest.log`): FAIL + EXIT:1 as the prior harness
  defines it (`FAIL: SELFTEST: the movement selection correctly left
  purged=-`).
- CONTROL (`e2e-control.log`): FAIL + EXIT:1 on the unmodded game.

**Screenshot (vision, read back).**
`icon-slice-0.1.4/categorywidget-after-gameplay-purge.png` (the harness
screenshot, fetched from the remote evidence dir) shows the `Purge
keybinds` panel: green `category: gameplay`, the four category buttons,
the four action buttons, and the `config reloaded` notice — agreeing
with the parsed status lines. The icon's own picture is the jar file
viewed above; no in-game rendering of the launcher icon is claimed.

**Coverage addition (parity rule).**

| family | proof |
|---|---|
| icon packaging | census-before (no `icon.png` in 0.1.3) -> census-after (root `icon.png` in 0.1.4, sha256 equal to the jar's, 512x512); `cargo horizon-mod check` exit 0 at pin `11cd443` validates the pin icon bounds; forwarded default e2e PASS + EXIT:0 on the 0.1.4 export |

Still `blocked(no-controls-row-surface)`: the vanilla Controls-screen
per-category rows (re-counted 0 in the pin surface during this slice's
probe). Still `not ported`: the five access-widener fields. Nothing
published by this slice; the orchestrator appends 0.1.4 to PR #1914.

**Measured finding for the next slice
(`icon-slice-0.1.4/next-slice-gate-probe.log`).** At pin `11cd443` the
SDK surface carries `ClientInputClientHost::set_keybind(owner, id, key,
modifiers) -> bool` ("Rebinds a mapping ... saves settings, and syncs
live bindings", `client_input.rs:58`) and `all_keybinds()` (line 52).
The section 2 premise `blocked(no-mapping-write)` was measured at the
retired pin `0a875da` and no longer holds; `all_keybinds` also lifts
section 4 deviation 4 (non-vanilla enumeration was limited to the nine
mappings `mapping()` answers for).

## Next slice

**Family:** real unbind through `set_keybind` — replace the session
suppression fallback (sections 2 and 4) with an actual rebind of each
purged mapping to its unbound state, and reset-category restoring each
mapping's default key; enumerate with `all_keybinds()` so
purge-non-vanilla acts on the real registration list instead of the
nine mappings `mapping()` answers for.

**Gap line:** section 6 `blocked(no-mapping-write)` and section 2's API
gap paragraph — now re-measured liftable at `11cd443`
(`client_input.rs:52,58` in the probe log); the vanilla Controls row
stays `blocked(no-controls-row-surface)`, re-checked only at a new pin.

**Why it fits the tier:** still client-ui/client; `set_keybind` and
`all_keybinds` are ClientSetup client-input methods in the same trait
area the port already calls (`mapping`, `is_down`), and the
`ClientSetup` access level matches the mod's own screen and command
paths. The gate must first pin down, from the pin source and not by
guessing: the valid key name that means unbound, the `modifiers: u32`
encoding, and reset from each registration's default key.

**In-game assertion:** click `Purge all keybinds`, then assert the
parsed binding readback (a status field fed by `all_keybinds()` /
`mapping()`) shows `key.attack` unbound while a real `ctl break` still
leaves the dirt; quit and relaunch on the same game folder and assert
the binding is still unbound (the engine saved the setting — distinct
from our `state.toml`, whose counters stay `seen=0 blocked=0`); reset
restores the default key and the break works again. SELFTEST asserting
the binding survived the reset ends EXIT:1. The forwarded default,
SELFTEST and CONTROL legs stay PASS / FAIL / FAIL as the harness
defines them.

## 13. Slice 0.1.5 — real unbind through `set_keybind` (2026-12-11, pin 11cd443)

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

**Family (the 0.1.4 next slice, done).** Replace/augment the session
suppression fallback (sections 2 and 4) with an actual rebind of each
purged mapping, enumerate with `all_keybinds()`, and restore defaults on
reset. The vanilla Controls row stays
`blocked(no-controls-row-surface)` (re-checked only at a new pin; not
reopened).

**Gate first (`realunbind-slice-0.1.5/gate-set-keybind.log`).** At pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` the SDK trait carries
`all_keybinds()` and `set_keybind(owner, id, key, modifiers) -> bool`
(`client_input.rs:52,58`, "saves settings, and syncs live bindings").
Semantics re-derived from the pin source, not guessed:

- **Unbound key name:** `key.keyboard.unknown` — the engine validity
  check special-cases it (`client_input_reads.rs:181` in the pin
  checkout), it is the default of vanilla's own unbound mappings, and
  Controls displays it as None.
- **Modifiers:** vanilla bindings always carry 0 (the owner-empty branch
  ignores the argument); mod-owner bindings are masked to `0b0111`
  (1 shift, 2 ctrl, 4 alt) engine-side. The plan passes 0 for an unbind
  and each registration's `default_modifiers` for a reset.
- **Reset route:** `set_keybind(owner, id, default_key,
  default_modifiers)` from the same enumeration (`RegisteredKeyBind`
  carries current and default key/modifiers); for a mod owner the engine
  clears its override map when the pair equals the default.
- **Persistence owner:** the game. `set_keybind` saves the settings
  itself (`client_input_reads.rs:65-67`), so bindings survive a relaunch
  without this port doing anything; our `state.toml` remains the rule
  record, and a restore re-applies the unbind plan on the next tick so a
  hand-edited options file cannot silently un-purge.

**Pure rules (`src/runtime.rs`, TDD red first).** Red: 34 compile
errors, exit 101 (`test-red.log`: no `UNBOUND_KEY`, `BindingInput`,
`Rebind`, `is_vanilla_binding`, `binding_category`, `unbind_plan`,
`reset_plan`, `plan_for`). Green: 39 passed (29 existing + 10 new:
`the_unbound_key_is_the_engines_unknown_name`,
`purge_all_plan_unbinds_every_enumerated_binding`,
`category_purge_plan_unbinds_only_that_category`,
`reset_plan_restores_each_bindings_default_key_and_modifiers`,
`an_exempt_category_is_never_unbound_and_unbound_bindings_are_skipped`,
`non_vanilla_plan_unbinds_mod_and_horizon_bindings_not_vanilla`,
`binding_category_uses_the_real_vanilla_ids`,
`vanilla_binding_ids_cover_the_mappings_table`,
`a_restored_purge_state_still_plans_the_real_unbind`,
`plan_for_routes_purge_actions_to_unbind_and_reset_to_defaults`).
`blocks()` now delegates to `blocks_binding(category, vanilla)` so the
hook guard and the real-unbind plan apply one rule. Two corrections rode
along, both measured against the pin's `MAPPINGS` table: the vanilla set
is the full 62-id table (so `key.chat` is vanilla and a non-vanilla
purge leaves it alone — section 4 deviation 4 is closed), and
`Category::of` now matches the real ids `key.pickItem` /
`key.swapOffhand` alongside the old snake-case guesses.

**Glue (`src/lib.rs`).** The command path holds `&mut dyn ClientHost`,
so it executes the plan immediately, before its parsed reply. A widget
press holds only `&dyn ClientHost`, which cannot call `set_keybind`, so
it plans and queues; `client_tick_post` drains the queue (and any
restore re-apply) on the next tick. `status` appends the parsed
readback `attackkey=<current key of key.attack>` from the same
enumeration. The suppression hooks stay, deliberately: a `ctl break`
is a synthetic click that reaches the interaction hook even when
`key.attack` is really unbound, and the goalposts of earlier slices
assert on those counters. Divergence from the jar, stated plainly:
purge-all also unbinds this port's own `open_screen` mapping (the jar
registers no key of its own, so there is no upstream counterpart); the
`/keybindspurger open` command still opens the screen.

**Ladder (build-slot, BUILD_LOCAL unset, forwarded compiles).** unit 39
passed exit 0; clippy exit 0; fmt exit 0; build x2 byte-identical;
`check` exit 0 naming 0.1.5/`11cd443`; `fits` `11cd443 made for` exit
0; `verify-sdk-package.py` 1/1 exit 0. Package `keybindspurger.hmod`
45,898 B, sha256
`4d2d3c8b7b77d2b91c7a7d7b72869c19d9386808374a8e7a23b27b95b3fcb307`,
10 entries, no packed `Cargo.lock`. Logs in `realunbind-slice-0.1.5/`
(fresh `sdk-*.log` copies at the evidence top level).

**In game (forwarded offscreen legs, pin 11cd443).** Same measured
infrastructure limit as 0.1.3/0.1.4: the remote box cannot native-build
(ALSA/udev dev files, no sudo), so the 0.1.5 export was built locally
in a local slot lease (`launcher-build-local.log` reports
`keybindspurger 0.1.5` on `11cd443`; that one lease ran with
BUILD_LOCAL=1) and rsynced to the remote export dir, sha256 identical
both sides (`horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`0b001c4a19c96cc985bfde4c7a5bca7e52bd38be34f34b82f1e0f9077fefee6f`; see
`rsync-sha.log`). Legs invoked from the port dir with the launcher env
evaluated inside, BUILD_LOCAL unset:

- default (`e2e-default.log`): PASS + EXIT:0. Parsed readbacks, in
  order: fresh `attackkey=key.mouse.left`; widget purge-all ->
  `attackkey=key.keyboard.unknown`; reset-category gameplay ->
  `attackkey=key.mouse.left` and the break works; purge-category
  gameplay -> `attackkey=key.keyboard.unknown`; non-vanilla ->
  `attackkey=key.mouse.left` (vanilla untouched) and the break works.
  Persistence: the exempt-gameplay binding survives the first relaunch
  (`seen=0 blocked=0`, `attackkey=key.mouse.left`); then gameplay is
  purge-category-unbound, quit, relaunch on the same folder -> still
  `attackkey=key.keyboard.unknown` with `seen=0 blocked=0`, the break
  leaves the dirt, and a reset restores `key.mouse.left` so the break
  works again. Carried legs green in the same run: category widgets,
  widget purge-all, command reset/purge-category, non-vanilla.
- SELFTEST (`e2e-selftest.log`): FAIL + EXIT:1 at the new unbound
  assertion (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`).
- CONTROL (`e2e-control.log`): FAIL + EXIT:1 on the unmodded game.

**Screenshot (vision, read back).**
`realunbind-slice-0.1.5/categorywidget-after-gameplay-purge.png` shows
the `Purge keybinds` panel: green `category: gameplay`, the four
category buttons, the four jar action buttons, notice `config
reloaded` — agreeing with the parsed status lines.

**Coverage additions (parity rule).**

| family | proof |
|---|---|
| purge-all real unbind | unit `purge_all_plan_unbinds_every_enumerated_binding`; in game widget purge-all -> parsed `attackkey=key.keyboard.unknown` |
| category purge real unbind | unit `category_purge_plan_unbinds_only_that_category`; in game purge-category gameplay -> `attackkey=key.keyboard.unknown`, movement untouched by the same legs |
| reset restores defaults | unit `reset_plan_restores_each_bindings_default_key_and_modifiers`; in game reset -> `attackkey=key.mouse.left` and the following `ctl break` breaks the dirt |
| non-vanilla enumeration | unit `non_vanilla_plan_unbinds_mod_and_horizon_bindings_not_vanilla` (mod-owned and Horizon built-ins unbound, vanilla kept); in game non-vanilla -> `attackkey=key.mouse.left` |
| unbind persists across a relaunch | unit `a_restored_purge_state_still_plans_the_real_unbind`; in game second quit+relaunch on the same folder -> `attackkey=key.keyboard.unknown` with `seen=0 blocked=0`, break leaves the dirt, reset restores and the break works |
| modifiers encoding | gate log (engine masks mod owners to 0b0111, vanilla always 0); unit reset carries `default_modifiers` |
| exempt category never unbound | unit `an_exempt_category_is_never_unbound_and_unbound_bindings_are_skipped`; in game purge-all after a gameplay reset reads `attackkey=key.mouse.left` before and after the relaunch |

Changelog 0.1.5: purge now really unbinds through set_keybind over the
all_keybinds enumeration (covered mappings go to
key.keyboard.unknown, reset-category restores each registration
default, and the parsed status carries attackkey=<current key.attack
binding>); the session suppression guard stays for the synthetic break
route; version 0.1.4 to 0.1.5.

Still `blocked(no-controls-row-surface)`: the vanilla Controls-screen
per-category rows. Still `not ported`: the five access-widener fields.
Nothing published by this slice; the orchestrator appends 0.1.5 to
PR #1914.

## Next slice

**Family:** category completeness. The port resolves bindings into the
four category words it started with, so the vanilla multiplayer,
creative, spectator and debug mappings fold into `misc` (the four-word
adaptation of sections 1 and 4, kept by §13's resolved
`binding_category`: `binding_category("", "key.chat")` is Misc today).
The jar's buttons sit on every Controls category entry, so
extend the port's own screen (and command words) with those four
categories instead of folding them.

**Gap line:** §13's classifier deviation (four-category fold) and §4
deviation 3's adapted category selection.

**Why it fits the tier:** still client-ui/client on the mod's own
screen; the enumeration already carries each binding's real Controls
category label, and the pure plan rules are category-parameterised —
only `Category::of` / `binding_category`, the widget row and the
`category` parser grow.

**In-game assertion:** select `multiplayer`, purge-category, and assert
a new parsed readback token (`chatkey=key.keyboard.unknown`, fed by the
same enumeration) while `attackkey=key.mouse.left` is untouched; reset
multiplayer restores `chatkey=key.keyboard.t` and the movement/attack
breaks still work. SELFTEST asserting the chat binding survived the
multiplayer purge ends EXIT:1. The forwarded default/SELFTEST/CONTROL
legs stay PASS / FAIL / FAIL.

## 14. Slice 0.1.6 — category completeness (2026-12-11, pin 11cd443)

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

**Family (the 0.1.5 next slice, done).** `Category` grows from the four
starting words to the pin's eight Controls categories: multiplayer,
creative, spectator and debug get their own selection and purge
semantics instead of folding into `misc`. The section-13 four-category
fold row is closed by this slice. The vanilla Controls row stays
`blocked(no-controls-row-surface)` (re-checked only at a new pin; not
reopened).

**Gate first (`categories-slice-0.1.6/gate-categories.log`).** Taxonomy
re-derived, not guessed:

- The jar defines no category words of its own: its two
  `KeyBindsListCategoryEntryMixin` variants sit on every vanilla
  category entry and act on `getKeyMappingsForCategory(category)`, so
  the taxonomy is vanilla Controls categories. The jar's
  `Constants.VANILLA_KEYBINDS` (35 ids) is its non-vanilla list, not a
  category table.
- At pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` the engine table
  (`horizon-client-input/src/keybinds.rs:9-76`) carries 62 vanilla
  bindings in 8 categories: movement 7, misc 8, multiplayer 5
  (`key.chat` default `key.keyboard.t`), gameplay 3, inventory 12,
  creative 2 (`saveToolbarActivator`/`loadToolbarActivator`), spectator
  2 (`spectatorOutlines`/`spectatorHotbar`), debug 23 (all
  `key.debug.*`); its `CATEGORIES` order is at `keybinds.rs:117-126`.
  Horizon's own bindings (`HORIZON_MAPPINGS`): `key.emote` multiplayer,
  `key.fullbright` misc. Trap measured: `key.toggleSpectatorShaderEffects`
  is **misc** in the pin table, not spectator.
- Per-category verdicts: all eight `available` through the pure id
  table (`Category::of` / `binding_category`). Mod-owned declared
  categories are `blocked(no-stable-mod-category-id)`: the SDK surfaces
  `RegisteredKeyBind.category` only as a translated label
  (`key_mapping.rs:105`; engine fills it via `lang::get` at
  `client_input_reads.rs:81,139-143`), so no stable word exists to
  select by; mod-owned bindings keep the `Misc` fallback. The vanilla
  Controls-row symbols (`KeyBindsList`, `KeyBindsScreen`,
  `CategoryEntry`, `ControlsScreen`) still count 0 in `surface.json`.

**Migration (0.1.5 `state.toml`, stated deterministic).** 0.1.5 files
carry no schema marker and their `misc` covered true misc plus the
folded four. `Purge::to_config` now writes `category_schema = 2`;
`from_config` treats a marker-less file as legacy and expands a legacy
`misc` in `purged`/`exempt` to `{misc, multiplayer, creative,
spectator, debug}`, preserving exactly what the player purged or
exempted, while the selected `category` narrows to true misc (one
selection cannot name five). The next write carries the marker and the
literal expanded set, so migration runs once; a schema-2 `misc` reads
literally. Breakage named: a 0.1.5 selection of `misc` no longer
reselects as the folded set (it selects true misc; the purge/exempt
sets still cover the folded categories until reset per category).

**Pure rules (`src/runtime.rs`, TDD red first).** Red: 20 E0599 errors,
exit 101 (`test-red.log`: no `Multiplayer`/`Creative`/`Spectator`/
`Debug` variants). Green: 52 passed (39 existing + 13 new:
eight-word parse round-trip, multiplayer/creative/spectator/debug id
classification, misc narrowed incl. the spectator-shader trap,
multiplayer purge unbinds chat+emote only with attack untouched,
creative/spectator/debug purge plans, misc no longer swallows,
multiplayer reset restores `key.keyboard.t`, new widget selections do
not purge, legacy misc purge/exemption expansion, schema-2 literal
read, legacy non-misc state unchanged). `Category::ALL` keeps the
historic four first and appends the new four, so existing status-token
order is unchanged.

**Glue (`src/lib.rs`).** The screen's category row grows to eight
buttons laid out in two rows of four (panel height 190 -> 216) so
`multiplayer`/`spectator` stay legible; the `category` command word and
the widget words come from the same `Category::parse`. `status`
appends the parsed readback `chatkey=<current key.chat binding>` from
the same enumeration as `attackkey`. Version 0.1.6 in
`horizon-mod.toml` + `Cargo.toml`. Changelog 0.1.6: complete the
category set — multiplayer, creative, spectator and debug get their
own screen/command selection and purge semantics instead of folding
into misc, the parsed status carries chatkey, and a 0.1.5 state.toml
misc purge/exemption migrates by expanding to the five categories it
covered; version 0.1.5 to 0.1.6.

**Ladder (build-slot, BUILD_LOCAL unset, forwarded compiles).** unit 52
passed exit 0; clippy exit 0; fmt exit 0; build x2 byte-identical;
`check` exit 0 naming 0.1.6/`11cd443`; `fits` `11cd443 made for` exit
0. Package `keybindspurger.hmod` 48,634 B, sha256
`ff43c69c293a9a794943c6869b57e04a7f391dcefd2e3a7a72dd8e8392a2954c`,
10 entries, no packed `Cargo.lock`. Logs in `categories-slice-0.1.6/`
(fresh `sdk-*.log` copies at the evidence top level).

**In game (forwarded offscreen legs, pin 11cd443).** Same measured
infrastructure limit as 0.1.3/0.1.4/0.1.5: the remote box cannot
native-build (ALSA/udev dev files, no sudo), so the 0.1.6 export was
built locally in a local slot lease (`launcher-build-local.log`
reports `keybindspurger 0.1.6` on `11cd443`; that one lease ran with
BUILD_LOCAL=1) and rsynced to the remote export dir, sha256 identical
both sides (`horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`a994efc32628d771c17903220ad532fef80466df00ec3eb603b901cdc49cbd34`;
see `rsync-sha.log`). Legs invoked from the port dir with the launcher
env evaluated inside, BUILD_LOCAL unset:

- default (`e2e-default.log`): PASS + EXIT:0. Fresh parsed readbacks
  `attackkey=key.mouse.left chatkey=key.keyboard.t`; parsed `ctl ui`
  carries exactly one button per each of the eight category words.
  Multiplayer leg, in order: after the carried legs leave purge-all on
  with gameplay exempt (chat unbound), `reset-category multiplayer` ->
  `chatkey=key.keyboard.t` with `attackkey=key.mouse.left`; open the
  screen by command (K was unbound by purge-all, the documented 0.1.5
  divergence), click the `multiplayer` widget ->
  `category=multiplayer purged=-`; click `Purge all keybinds in this
  category` -> `purged=multiplayer category=multiplayer
  chatkey=key.keyboard.unknown` with `attackkey=key.mouse.left`
  untouched; `reset-category multiplayer` -> `chatkey=key.keyboard.t`
  restored. Quit+relaunch persistence carried in the same run now
  reads the schema-2 config (`category_schema = 2`,
  `exempt = ["gameplay", "multiplayer"]`) with `seen=0 blocked=0`.
- SELFTEST (`e2e-selftest.log`): FAIL + EXIT:1 at the harness's first
  inversion (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`); the multiplayer leg carries its
  own SELFTEST block asserting chat stayed bound.
- CONTROL (`e2e-control.log`): FAIL + EXIT:1 on the unmodded game.

Two harness defects of mine were caught and fixed against the running
game before the green run, neither in the mod: the multiplayer leg
first assumed chat was still bound although purge-all had unbound it,
and it first reopened the screen with K although purge-all had
unbound this port's own `open_screen` mapping (the 0.1.5 divergence).
The leg now resets multiplayer first and opens by command.

**Screenshot (vision, read back).**
`categories-slice-0.1.6/categorywidget-after-multiplayer-purge.png`
shows the `Purge keybinds` panel: green `category: multiplayer`, two
rows of four category buttons (`movement | gameplay | inventory |
misc` / `multiplayer | creative | spectator | debug`), the four jar
action buttons, and the `config reloaded` notice.
`categorywidget-after-gameplay-purge.png` shows the same panel with
`category: gameplay` — agreeing with the parsed `ctl ui` labels and
status tokens in the log. No visual highlight distinguishes the
selected category button; the drawn `category:` line carries that
state, as in earlier slices.

**Coverage additions (parity rule).**

| family | proof |
|---|---|
| eight category words | unit `category_words_cover_all_eight_controls_categories`, `the_category_widget_row_is_the_eight_category_words_in_order`; in game parsed `ctl ui` has exactly one button per word |
| multiplayer classification + purge | unit `multiplayer_ids_classify_as_multiplayer_not_misc`, `multiplayer_purge_unbinds_chat_only_attack_and_movement_stay_bound`, `reset_multiplayer_restores_the_chat_default`; in game widget purge -> parsed `chatkey=key.keyboard.unknown` with `attackkey=key.mouse.left`, reset -> `chatkey=key.keyboard.t`; SELFTEST inversion EXIT:1; CONTROL EXIT:1 |
| creative/spectator/debug | unit `creative_spectator_and_debug_ids_classify_to_their_own_category`, `creative_spectator_and_debug_purges_unbind_only_their_category`; in game widget presence (purge legs are the next slice) |
| misc narrowed | unit `misc_is_narrowed_to_the_pins_misc_bindings` (incl. `toggleSpectatorShaderEffects` staying misc), `misc_purge_no_longer_swallows_the_folded_categories` |
| 0.1.5 state migration | unit `a_legacy_misc_purge_expands_to_the_categories_it_covered`, `a_legacy_misc_exemption_expands_and_stays_exempt`, `a_schema2_misc_purge_reads_literally_without_expansion`, `a_legacy_state_without_misc_is_unchanged_by_migration` |

Still `blocked(no-controls-row-surface)`: the vanilla Controls-screen
per-category rows. Still `blocked(no-stable-mod-category-id)`:
mod-owned bindings whose declared category is not misc (fallback
`Misc`). Still `not ported`: the five access-widener fields. Nothing
published by this slice; the orchestrator appends 0.1.6 to PR #1914.

## Next slice

**Family:** prove the remaining new categories in game. Creative,
spectator and debug now classify and plan correctly in unit tests, but
only multiplayer has an in-game purge leg; add parsed readback tokens
for one representative binding per category (toolbar activator for
creative, spectator hotbar for spectator, debug overlay for debug) and
drive each through widget selection + purge-category + reset in the
offscreen e2e.

**Gap line:** §14 coverage table — creative/spectator/debug rows are
unit-proven with the in-game purge legs explicitly deferred to this
slice.

**Why it fits the tier:** still client-ui/client on the mod's own
screen; the enumeration and plan rules already carry these categories,
only the parsed tokens and harness legs grow.

**In-game assertion:** select `debug`, purge-category, assert the new
parsed token reads `debugkey=key.keyboard.unknown` (default
`key.keyboard.f3` for `key.debug.overlay`) while `chatkey=key.keyboard.t`
and `attackkey=key.mouse.left` stay untouched; reset-category debug
restores `debugkey=key.keyboard.f3`. Same shape for creative
(`key.keyboard.c` default, `key.saveToolbarActivator`) and spectator
(`key.mouse.middle` default, `key.spectatorHotbar`). SELFTEST asserting
the debug binding survived its purge ends EXIT:1. The forwarded
default/SELFTEST/CONTROL legs stay PASS / FAIL / FAIL.

## 15. Slice 0.1.7 — creative/spectator/debug in-game purge legs (2026-12-12, pin 11cd443)

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

**Family (the 0.1.6 next slice, done).** Creative, spectator and debug
classify and plan correctly since 0.1.6 and were unit-proven, but only
multiplayer had an in-game purge leg. This slice adds the parsed
representative tokens for those three categories and drives each
through widget selection, widget purge-category and reset in the
offscreen e2e, plus a debug quit+relaunch persistence leg. The section
14 coverage rows deferring those purge legs are closed here. No defect
was measured in game; the purge plans behaved exactly as the pin table
predicts. The vanilla Controls row stays
`blocked(no-controls-row-surface)` (not reopened).

**Derivation first (`catpurges-slice-0.1.7/gate-catpurges.log`), pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, engine table
`horizon-client-input/src/keybinds.rs`:** `key.spectatorHotbar` bound
to `key.mouse.middle` in category spectator (line 38),
`key.saveToolbarActivator` bound to `key.keyboard.c` in category
creative (line 40), `key.debug.overlay` bound to `key.keyboard.f3` in
category debug (line 44). Differentials: `key.attack` on
`key.mouse.left` (line 10), `key.chat` on `key.keyboard.t` (line 21).
The representatives match the 0.1.6 next-slice pointer exactly, each
re-derived from the pin table rather than trusted. Current status
tokens before this slice: `attackkey` and `chatkey` only
(`src/lib.rs` status). The three new tokens belong in the same
appended readback block, in the order `debugkey`, `creativekey`,
`spectatorkey`, fed by the same `all_keybinds()` enumeration the plans
execute over; expected fresh values are the defaults above, purge
reads `key.keyboard.unknown`, reset restores the default.

**Pure rules (`src/runtime.rs`, TDD red first).** The token block moves
into a pure helper, `status_key_tokens(bindings)`, so its rule is
unit-proven without a game: empty-owner id lookup (a mod-owned binding
with the same id never wins), `-` for an absent binding, and the
historic attack/chat order with the three new tokens appended. Red:
3 E0425 errors (`status_key_tokens` not found), exit 101
(`test-red.log`). Green: 55 passed (52 carried + 3 new:
`status_tokens_carry_the_pin_defaults_for_each_representative`,
`status_tokens_read_unknown_for_a_purged_representative`,
`status_tokens_fall_back_to_dash_when_a_binding_is_absent`).
`src/lib.rs` status now appends `runtime::status_key_tokens` instead
of formatting two tokens inline. These tokens are behaviour-adjacent
harness surface shipped in the status string, so the version bumps:
the shipped status strings change in 0.1.7.

**Ladder (build-slot, BUILD_LOCAL unset, forwarded compiles).** unit
55 passed exit 0; clippy exit 0; fmt exit 0 (one test-format diff
applied and re-checked); build x2 byte-identical; `check` exit 0
naming 0.1.7/`11cd443`; `fits` `11cd443 made for` exit 0;
`verify-sdk-package.py` 1/1 exit 0. Package `keybindspurger.hmod`
49,321 B, sha256
`1f1081aae56711d1fabefcc50b4bc34b666ab39c4c26b9e002a480c6fda8afe2`,
10 entries, no packed `Cargo.lock`. Before this slice the delivered
package was 0.1.6, 48,634 B, sha256
`ff43c69c293a9a794943c6869b57e04a7f391dcefd2e3a7a72dd8e8392a2954c`
(`package-before.sha256` / `package-after.sha256`). Logs in
`catpurges-slice-0.1.7/` (fresh `sdk-*.log` copies at the evidence top
level).

**In game (forwarded offscreen legs, pin 11cd443).** Same measured
infrastructure limit as 0.1.3 to 0.1.6: the remote box cannot
native-build (ALSA/udev dev files, no sudo), so the 0.1.7 export was
built locally in a local slot lease (`launcher-build-local.log`
reports `keybindspurger 0.1.7` on `11cd443`; that one lease ran with
BUILD_LOCAL=1) and rsynced to the remote export dir, sha256 identical
both sides (`horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`eaa879681781cb2ee2c84085708c468f6d275758a9d4292a3fc16c22d6c6b9ef`;
see `rsync-sha.log`). Legs invoked from the port dir with the launcher
env evaluated inside, BUILD_LOCAL unset:

- default (`e2e-default.log`): PASS + EXIT:0. Fresh parsed readbacks
  `attackkey=key.mouse.left chatkey=key.keyboard.t
  debugkey=key.keyboard.f3 creativekey=key.keyboard.c
  spectatorkey=key.mouse.middle`. Debug leg, in order:
  `reset-category debug` restores `debugkey=key.keyboard.f3` with
  attack/chat untouched; widget click `debug` selects it with
  `purged=-`; purge-category click reads `purged=debug
  debugkey=key.keyboard.unknown` with `attackkey=key.mouse.left` and
  `chatkey=key.keyboard.t` untouched; `reset-category debug` restores
  `debugkey=key.keyboard.f3`. Creative leg, same shape:
  `creativekey=key.keyboard.unknown` after the widget purge with
  debugkey/attackkey/chatkey on their defaults, reset restores
  `creativekey=key.keyboard.c`. Spectator leg, same shape:
  `spectatorkey=key.keyboard.unknown` after the widget purge with the
  other tokens on their defaults, reset restores
  `spectatorkey=key.mouse.middle`. Debug persistence: purge debug by
  command prints the schema-2 config (`category_schema = 2`,
  `purged = ["debug"]`), quit and relaunch on the same folder reads
  `debugkey=key.keyboard.unknown` with `seen=0 blocked=0`, and a reset
  restores `key.keyboard.f3`. Carried legs green in the same run:
  widget purge-all real unbind, gameplay widget purge, command
  reset/purge-category, non-vanilla, multiplayer, and both earlier
  quit+relaunch persistence legs.
- SELFTEST (`e2e-selftest.log`): FAIL + EXIT:1 at the harness first
  inversion (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`); the debug, creative and spectator
  legs each carry their own SELFTEST block asserting the representative
  binding stayed bound.
- CONTROL (`e2e-control.log`): FAIL + EXIT:1 on the unmodded game.

**Screenshots (vision, read back).**
`catpurges-slice-0.1.7/categorywidget-after-debug-purge.png` shows the
`Purge keybinds` panel: green `category: debug`, two rows of four
category buttons including `creative`, `spectator` and `debug`, the
four jar action buttons, and the `config reloaded` notice — agreeing
with the parsed status lines in the log (the reload notice replaced
the press notice after the persist write, as in earlier slices). The
gameplay and multiplayer screenshots from the same run agree the same
way. No visual highlight distinguishes the selected category button;
the drawn `category:` line carries that state.

**Coverage additions (parity rule), closing the section 14 rows.**

| family | proof |
|---|---|
| debug representative token + purge + reset | unit `status_tokens_carry_the_pin_defaults_for_each_representative`, `status_tokens_read_unknown_for_a_purged_representative`; in game widget purge -> parsed `debugkey=key.keyboard.unknown` with `attackkey=key.mouse.left` and `chatkey=key.keyboard.t` untouched, reset -> `debugkey=key.keyboard.f3`; SELFTEST block asserts survival; CONTROL EXIT:1 |
| creative representative token + purge + reset | unit `creative_spectator_and_debug_purges_unbind_only_their_category` (0.1.6); in game widget purge -> parsed `creativekey=key.keyboard.unknown` with debugkey/attackkey/chatkey on defaults, reset -> `creativekey=key.keyboard.c` |
| spectator representative token + purge + reset | unit as above; in game widget purge -> parsed `spectatorkey=key.keyboard.unknown` with the other tokens on defaults, reset -> `spectatorkey=key.mouse.middle` |
| debug purge persists (schema-2) | in game config printed with `category_schema = 2` and `purged = ["debug"]`, quit+relaunch on the same folder -> `debugkey=key.keyboard.unknown` with `seen=0 blocked=0`, reset restores `key.keyboard.f3` |
| absent representative reads `-` | unit `status_tokens_fall_back_to_dash_when_a_binding_is_absent` |

Changelog 0.1.7: prove creative, spectator and debug in game — the
parsed status now also carries debugkey, creativekey and spectatorkey
for key.debug.overlay, key.saveToolbarActivator and
key.spectatorHotbar, each category has a widget purge and reset leg in
the offscreen e2e, and the debug purge persists across a
quit+relaunch; version 0.1.6 to 0.1.7.

Still `blocked(no-controls-row-surface)`: the vanilla Controls-screen
per-category rows. Still `blocked(no-stable-mod-category-id)`:
mod-owned bindings whose declared category is not misc (fallback
`Misc`). Still `not ported`: the five access-widener fields. Nothing
published by this slice; the orchestrator appends 0.1.7 to PR #1914.

## Next slice

**Family:** the remaining three categories still have no individual
in-game purge leg: movement is selection-tested only, and inventory
and misc classify and plan in unit tests but were never driven through
a widget purge in game. Add parsed representative tokens for one
binding each (a movement binding, `key.inventory` for inventory, a
misc binding such as the GUI toggle) and drive each through widget
selection, purge-category and reset in the offscreen e2e, the same
shape as the 0.1.7 legs.

**Gap line:** section 15 coverage table — debug, creative and spectator
rows closed here; movement, inventory and misc category purges remain
unit-proven with their in-game legs not yet driven (movement purge-all
coverage is not a category leg).

**Why it fits the tier:** still client-ui/client on the mod's own
screen; the enumeration, plan rules and token helper already carry
these categories, so only three more token ids and harness legs grow.
Representative ids and defaults must be re-derived from the pin engine
table at that slice, not guessed from names.

**In-game assertion:** select the category widget, purge-category, and
assert its new parsed token reads `key.keyboard.unknown` while
`attackkey=key.mouse.left`, `chatkey=key.keyboard.t` and `debugkey`
stay on their defaults; reset-category restores the representative
default. SELFTEST asserting the representative binding survived its
purge ends EXIT:1. The forwarded default/SELFTEST/CONTROL legs stay
PASS / FAIL / FAIL.

## 16. Slice 0.1.8 — movement/inventory/misc in-game purge legs (2026-12-12, pin 11cd443)

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

**Family (the 0.1.7 next slice, done).** Movement was selection-tested
only, and inventory and misc classified and planned in unit tests but
were never driven through a widget purge in game. This slice adds the
parsed representative tokens for those three categories and drives
each through widget selection, widget purge-category and reset in the
offscreen e2e, plus a misc quit+relaunch persistence leg. The section
15 coverage remainders are closed here: every one of the eight
Controls categories now has an individual in-game purge leg. No defect
was measured in game; the purge plans behaved exactly as the pin table
predicts. The vanilla Controls row stays
`blocked(no-controls-row-surface)` (not reopened).

**Derivation first (`catpurges2-slice-0.1.8/gate-catpurges2.log`), pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, engine table
`horizon-client-input/src/keybinds.rs`:** `key.jump` bound to
`key.keyboard.space` in category movement (line 16; `key.forward` on
`key.keyboard.w` at line 12 is the alternative movement binding),
`key.inventory` bound to `key.keyboard.e` in category inventory
(line 20), `key.screenshot` bound to `key.keyboard.f2` in category
misc (line 33). Differentials: `key.attack` on `key.mouse.left` in
gameplay (line 10), `key.chat` on `key.keyboard.t` in multiplayer
(line 21), `key.debug.overlay` on `key.keyboard.f3` in debug
(line 44). Two derivation calls, both measured: `attackkey` does not
cover the movement leg, because `key.attack` is a gameplay binding at
this pin, so a new movement token is genuinely needed; and
`key.fullbright` is rejected as the misc representative because its
pin default is already `key.keyboard.unknown` (line 89, Horizon
built-in), which a purge cannot distinguish from the bound state.
Current status tokens before this slice: `attackkey`, `chatkey`,
`debugkey`, `creativekey`, `spectatorkey`. The three new tokens belong
in the same appended readback block, in the order `jumpkey`,
`inventorykey`, `screenshotkey`, fed by the same `all_keybinds()`
enumeration; expected fresh values are the defaults above, purge
reads `key.keyboard.unknown`, reset restores the default.

**Pure rules (`src/runtime.rs`, TDD red first).** Red: 3 token tests
failed, 53 passed, exit 101 (`test-red.log`: the status block carried
only the five historic tokens). Green: 56 passed (55 carried + 1 new:
`movement_inventory_and_misc_purges_unbind_only_their_representative`;
the three token tests were extended in place). `status_key_tokens`
now also reads `key.jump`, `key.inventory` and `key.screenshot`. These
tokens are behaviour-adjacent harness surface shipped in the status
string, so the version bumps: the shipped status strings change in
0.1.8. One fmt diff in the new test was applied locally and re-checked
exit 0.

**Ladder (build-slot, BUILD_LOCAL unset, forwarded compiles).** unit
56 passed exit 0; clippy exit 0; fmt exit 0; build x2 byte-identical;
`check` exit 0 naming 0.1.8/`11cd443`; `fits` `11cd443 made for` exit
0; `verify-sdk-package.py` 1/1 exit 0. Package `keybindspurger.hmod`
49,753 B, sha256
`f4965ba654b65fb0f40cb2c6452e344175c903a83dc0959b015b03b3f69110ba`,
10 entries, no packed `Cargo.lock`. Before this slice the delivered
package was 0.1.7, 49,321 B, sha256
`1f1081aae56711d1fabefcc50b4bc34b666ab39c4c26b9e002a480c6fda8afe2`
(`package-before.sha256` / `package-after.sha256`). Logs in
`catpurges2-slice-0.1.8/` (fresh `sdk-*.log` copies at the evidence
top level, plus `test-red.log` and `fmt-apply.log`).

**In game (forwarded offscreen legs, pin 11cd443).** Same measured
infrastructure limit as 0.1.3 to 0.1.7: the remote box cannot
native-build (ALSA/udev dev files, no sudo), so the 0.1.8 export was
built locally in a local slot lease (`launcher-build-local.log`
reports `keybindspurger 0.1.8` on `11cd443`; that one lease ran with
BUILD_LOCAL=1) and rsynced to the remote export dir, sha256 identical
both sides (`horizon-client`
`61560ea7dc45dc32ebed98f9cc2176ec9efc331922abe9eca70d82f483d24501`,
`libkeybindspurger.so`
`e247b375764ca4fb08bea2072c478b13d309c589f8fac6d62eaf192b45ff9614`;
see `rsync-sha.log`). Legs invoked from the port dir with the launcher
env evaluated inside, BUILD_LOCAL unset:

- default (`e2e-default.log`): PASS + EXIT:0. Fresh parsed readbacks
  `attackkey=key.mouse.left chatkey=key.keyboard.t
  debugkey=key.keyboard.f3 creativekey=key.keyboard.c
  spectatorkey=key.mouse.middle jumpkey=key.keyboard.space
  inventorykey=key.keyboard.e screenshotkey=key.keyboard.f2`.
  Movement leg, in order: `reset-category movement` restores
  `jumpkey=key.keyboard.space` with attack/chat/debug untouched;
  widget click `movement` selects it with `purged=-`; purge-category
  click reads `purged=movement jumpkey=key.keyboard.unknown` with
  `attackkey=key.mouse.left`, `chatkey=key.keyboard.t` and
  `debugkey=key.keyboard.f3` untouched; `reset-category movement`
  restores `jumpkey=key.keyboard.space`. Inventory leg, same shape:
  `inventorykey=key.keyboard.unknown` after the widget purge with
  jumpkey/debugkey/attackkey/chatkey on their defaults, reset
  restores `inventorykey=key.keyboard.e`. Misc leg, same shape:
  `screenshotkey=key.keyboard.unknown` after the widget purge with
  the other tokens on their defaults, reset restores
  `screenshotkey=key.keyboard.f2`. Misc persistence: purge misc by
  command prints the schema-2 config (`category_schema = 2`,
  `purged = ["misc"]`), quit and relaunch on the same folder reads
  `screenshotkey=key.keyboard.unknown` with `seen=0 blocked=0`, and a
  reset restores `key.keyboard.f2`. Carried legs green in the same
  run: widget purge-all real unbind, gameplay widget purge, command
  reset/purge-category, non-vanilla, multiplayer, creative, spectator,
  debug, and the earlier quit+relaunch persistence legs. One harness
  defect of mine was caught and fixed against the running game before
  the green run (`e2e-default-attempt1.log`, EXIT:1 at the carried
  0.1.1 persistence leg): the new legs leave all eight categories
  exempt, so the carried `exempt=gameplay` substring assertions now
  read the full exempt set; both assertions now check gameplay
  membership in the parsed exempt list. The mod behaved correctly
  throughout; only the harness expectation was stale.
- SELFTEST (`e2e-selftest.log`): FAIL + EXIT:1 at the harness first
  inversion (`FAIL: SELFTEST: purge-all correctly unbound key.attack
  (attackkey=key.keyboard.unknown)`); the movement, inventory and
  misc legs each carry their own SELFTEST block asserting the
  representative binding stayed bound.
- CONTROL (`e2e-control.log`): FAIL + EXIT:1 on the unmodded game.

**Screenshots (vision, read back).**
`catpurges2-slice-0.1.8/categorywidget-after-movement-purge.png` shows
the `Purge keybinds` panel: green `category: movement`, two rows of
four category buttons, the four jar action buttons, and the `config
reloaded` notice. `categorywidget-after-misc-purge.png` shows the
same panel with green `category: misc` — agreeing with the parsed
status lines in the log. No visual highlight distinguishes the
selected category button; the drawn `category:` line carries that
state, as in earlier slices.

**Coverage additions (parity rule), closing the section 15 remainders.**

| family | proof |
|---|---|
| movement representative token + purge + reset | unit `movement_inventory_and_misc_purges_unbind_only_their_representative`, `status_tokens_carry_the_pin_defaults_for_each_representative`; in game widget purge -> parsed `jumpkey=key.keyboard.unknown` with `attackkey=key.mouse.left`, `chatkey=key.keyboard.t` and `debugkey=key.keyboard.f3` untouched, reset -> `jumpkey=key.keyboard.space`; SELFTEST block asserts survival; CONTROL EXIT:1 |
| inventory representative token + purge + reset | unit as above; in game widget purge -> parsed `inventorykey=key.keyboard.unknown` with jumpkey/debugkey/attackkey/chatkey on defaults, reset -> `inventorykey=key.keyboard.e` |
| misc representative token + purge + reset | unit as above (incl. the fullbright rejection); in game widget purge -> parsed `screenshotkey=key.keyboard.unknown` with the other tokens on defaults, reset -> `screenshotkey=key.keyboard.f2` |
| misc purge persists (schema-2) | in game config printed with `category_schema = 2` and `purged = ["misc"]`, quit+relaunch on the same folder -> `screenshotkey=key.keyboard.unknown` with `seen=0 blocked=0`, reset restores `key.keyboard.f2` |
| all eight categories have in-game purge legs | this slice closes movement, inventory and misc; gameplay, multiplayer, creative, spectator and debug legs carried green in the same run |

Changelog 0.1.8: prove movement, inventory and misc in game — the
parsed status now also carries jumpkey, inventorykey and screenshotkey
for key.jump, key.inventory and key.screenshot, each category has a
widget purge and reset leg in the offscreen e2e, and the misc purge
persists across a quit+relaunch; version 0.1.7 to 0.1.8.

Still `blocked(no-controls-row-surface)`: the vanilla Controls-screen
per-category rows. Still `blocked(no-stable-mod-category-id)`:
mod-owned bindings whose declared category is not misc (fallback
`Misc`). Still `not ported`: the five access-widener fields. Nothing
published by this slice; the orchestrator appends 0.1.8 to PR #1914.

## Next slice

**Family:** functional press legs for the three categories this slice
proved by binding readback only. A purged movement binding should not
jump, a purged inventory binding should not open the inventory screen,
and a purged misc screenshot binding should write no screenshot file;
drive each through `ctl key` presses after the widget purge and assert
the parsed world effect (or its absence), with reset restoring the
effect. This also re-measures whether `key_mapping_pre` is dispatched
by the control-socket key route at this pin (section 2 measured it
was not, on an older nightly game build), which decides whether the
session guard or the real unbind carries the effect.

**Gap line:** section 16 coverage table — movement, inventory and misc
rows are proven by parsed binding tokens, not by a physical press
effect; section 2 measured gap on `key_mapping_pre` dispatch.

**Why it fits the tier:** still client-ui/client; the purge and reset
plans already carry these categories, so only harness legs grow (no
new shipped tokens, hence no version bump unless the press route
forces a glue change).

**In-game assertion:** purge movement by widget, `ctl key space down`,
wait, and assert parsed `ctl state` player y is unchanged against the
pre-press value, while `jumpkey=key.keyboard.unknown`; reset movement
and the same press raises y. For inventory, `ctl key e tap` after the
purge leaves `ctl state` screen at playing (no inventory screen) and
reset restores it; for misc, F2 after the purge writes no new file in
the scratch screenshots folder and reset restores it. SELFTEST
asserting the press effect survived its purge ends EXIT:1. The
forwarded default/SELFTEST/CONTROL legs stay PASS / FAIL / FAIL.
