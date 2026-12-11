//! KeybindsPurger for Horizon — slice 0.1.6 (category completeness).
//!
//! The artefact (`KeybindsPurger-1.4.0-neoforge-1.21.1.jar`) is a client-only
//! mod: four buttons on the Controls screen that unbind all key mappings, all
//! mappings in a category, or all non-vanilla mappings, plus a button that
//! restores a category. The pin cannot patch a vanilla screen, so the port
//! owns a screen with the jar's four button texts. Since slice 0.1.5 the
//! purge actions also perform the real rebind through `set_keybind` over
//! the `all_keybinds()` enumeration (unbound = `key.keyboard.unknown`,
//! reset = each registration's default; the engine saves the settings
//! itself), and the cancellable `key_mapping_pre` / interaction hooks stay
//! as the session guard that drops a purged mapping's press — the route an
//! agent-driven `ctl break` takes, and the guard for any binding the
//! enumeration could not reach. Every rule lives in [`runtime`] and is
//! unit-tested without the game; this file reads the host, calls those
//! rules, executes the rebind plan and writes the result back as a parsed
//! readout. The remaining semantic differences (no vanilla-screen rows)
//! are recorded in `notes.md`.
pub mod runtime;

use std::sync::{Mutex, MutexGuard};

use mod_api::client::widgets::{Button, Outcome, WidgetId, Widgets};
use mod_api::{
    self, ClientHost, ClientTickPostEvent, CommandEvent, Config, ConfigFile, ConfigKind,
    ConfigLoadingEvent, ConfigPath, ConfigReloadingEvent, Flow, Hooks, HostSide, InteractionKey,
    InteractionKeyMappingTriggeredEvent, KeyMappingPreEvent, KeyRegistration, RegisterConfigsEvent,
    Registrar, RegistrationContext, ScreenClosingEvent, ScreenKeyPressedPreEvent,
    ScreenMouseButtonPressedPreEvent, ScreenMouseButtonReleasedPreEvent,
    ScreenMouseDraggedPreEvent, ScreenRenderPostEvent, Text,
};
use runtime::{Action, BindingInput, Category, MOD_ID, Purge, Rebind};

const PANEL_WIDTH: f32 = 420.0;
/// Title, a two-row eight-category widget row (slice 0.1.6), four action
/// buttons and the notice line.
const PANEL_HEIGHT: f32 = 216.0;
const PANEL_PAD: f32 = 8.0;
const TITLE_HEIGHT: f32 = 16.0;
const BUTTON_HEIGHT: f32 = 22.0;
const BUTTON_GAP: f32 = 4.0;
const PANEL_TOP_FRACTION: f32 = 0.14;

const PANEL_COLOUR: u32 = 0xF0_10_10_10;
const LABEL_COLOUR: u32 = 0xFF_FF_FF_FF;
const MUTED_COLOUR: u32 = 0xFF_B0_B0_B0;
const ACTIVE_COLOUR: u32 = 0xFF_7F_FF_7F;

/// The widgets: the eight category-selection buttons (slice 0.1.3, completed
/// in slice 0.1.6) above the four action buttons, in the jar's order.
struct Screen {
    widgets: Widgets,
    categories: [WidgetId; Category::ALL.len()],
    buttons: [WidgetId; 4],
}

#[derive(Default)]
struct State {
    purge: Purge,
    screen: Option<Screen>,
    notice: Option<String>,
    /// Rebinds planned on a `&dyn ClientHost` path (a widget press cannot
    /// call `set_keybind`), drained by the next `client_tick_post`.
    pending: Vec<Rebind>,
    /// A config restore asked for the unbind plan to be re-applied against
    /// the live bindings on the next tick (the game persists bindings
    /// itself; this only re-asserts the restored rules).
    reapply: bool,
}

#[derive(Default)]
struct Mod {
    state: Mutex<State>,
}

impl Mod {
    fn state(&self) -> MutexGuard<'_, State> {
        self.state
            .lock()
            .expect("the purge state lock covers only a few pure calls")
    }

    fn is_open(&self, host: &dyn ClientHost) -> bool {
        host.mod_screen() == Some(MOD_ID) && self.state().screen.is_some()
    }

    fn say(host: &mut dyn ClientHost, line: impl Into<String>) {
        let _ = host.chat_line(Text::literal(line.into()));
    }

    fn open(&self, host: &mut dyn ClientHost) {
        let mut state = self.state();
        if state.screen.is_some() && host.mod_screen() == Some(MOD_ID) {
            return;
        }
        if !host.mod_screen_open(MOD_ID) {
            return;
        }
        let mut widgets = Widgets::new();
        let categories = Category::ALL.map(|category| {
            widgets.add_button(Button::new(
                [0.0; 4],
                Text::literal(category.widget_label()),
            ))
        });
        let buttons = [
            widgets.add_button(Button::new(
                [0.0; 4],
                Text::literal(Action::PurgeCategory.label()),
            )),
            widgets.add_button(Button::new(
                [0.0; 4],
                Text::literal(Action::PurgeAll.label()),
            )),
            widgets.add_button(Button::new(
                [0.0; 4],
                Text::literal(Action::PurgeNonVanilla.label()),
            )),
            widgets.add_button(Button::new(
                [0.0; 4],
                Text::literal(Action::ResetCategory.label()),
            )),
        ];
        state.screen = Some(Screen {
            widgets,
            categories,
            buttons,
        });
    }

    /// A widget press: a category widget selects its category (and persists
    /// the selection); the four action buttons apply the jar's four
    /// operations to the selected category.
    fn press(&self, host: &dyn ClientHost, outcome: Outcome) {
        let Outcome::Pressed(pressed) = outcome else {
            return;
        };
        let selected = {
            let state = self.state();
            let Some(screen) = state.screen.as_ref() else {
                return;
            };
            screen
                .categories
                .iter()
                .position(|id| *id == pressed)
                .and_then(|index| Category::ALL.get(index).copied())
        };
        if let Some(category) = selected {
            let mut state = self.state();
            if state.purge.select_category_widget(category.widget_label()) {
                state.notice = Some(format!("category={}", category.as_str()));
                drop(state);
                self.persist(host);
            }
            return;
        }
        let action = {
            let state = self.state();
            let Some(screen) = state.screen.as_ref() else {
                return;
            };
            screen
                .buttons
                .iter()
                .position(|id| *id == pressed)
                .and_then(|index| {
                    [
                        Action::PurgeCategory,
                        Action::PurgeAll,
                        Action::PurgeNonVanilla,
                        Action::ResetCategory,
                    ]
                    .get(index)
                    .copied()
                })
        };
        if let Some(action) = action {
            let mut state = self.state();
            let category = state.purge.category();
            state.purge.apply(action, category);
            state.notice = Some(format!("{} [{}]", action.label(), category.as_str()));
            drop(state);
            // A widget press holds only `&dyn ClientHost`, which cannot
            // `set_keybind`: plan the real rebinds now and let the next
            // client tick execute them.
            let plan = self.plan(host, action, category);
            self.state().pending.extend(plan);
            // The purge is written as it happens, so a quit keeps it.
            self.persist(host);
        }
    }

    /// The enumerated bindings, copied into the pure plan's input shape.
    fn bindings(host: &dyn ClientHost) -> Vec<BindingInput> {
        host.all_keybinds()
            .into_iter()
            .map(|bind| {
                let category = runtime::binding_category(&bind.owner, &bind.id);
                BindingInput {
                    owner: bind.owner,
                    id: bind.id,
                    key: bind.key,
                    modifiers: bind.modifiers,
                    default_key: bind.default_key,
                    default_modifiers: bind.default_modifiers,
                    category,
                }
            })
            .collect()
    }

    /// Execute a rebind plan through the host. `set_keybind` refuses an
    /// unknown owner/id or an invalid key name by returning `false`; the
    /// plan only ever names enumerated bindings and valid key names, so a
    /// refusal here means the live table changed under us and the session
    /// suppression guard still covers it.
    fn execute(host: &mut dyn ClientHost, plan: &[Rebind]) {
        for rebind in plan {
            host.set_keybind(&rebind.owner, &rebind.id, &rebind.key, rebind.modifiers);
        }
    }

    /// The rebinds `action` performs under the state as it now stands.
    fn plan(&self, host: &dyn ClientHost, action: Action, category: Category) -> Vec<Rebind> {
        let purge = self.state().purge.clone();
        purge.plan_for(action, category, &Self::bindings(host))
    }

    /// Command path: the host is `&mut`, so the real rebinds run at once,
    /// before the parsed reply reads the binding back.
    fn apply(&self, host: &mut dyn ClientHost, action: Action, category: Category) {
        {
            let mut state = self.state();
            state.purge.apply(action, category);
            state.notice = Some(format!("{} [{}]", action.label(), category.as_str()));
        }
        let plan = self.plan(host, action, category);
        Self::execute(host, &plan);
        self.persist(host);
    }

    /// The state file inside this mod's own `config/keybindspurger/` folder.
    fn config_path() -> Option<ConfigPath> {
        ConfigPath::new(&format!("{MOD_ID}/{}", Purge::STATE_FILE)).ok()
    }

    /// Write the purge state to its config file. A refused write (no calling
    /// mod, no folder) is not fatal: the session keeps its rules in memory.
    fn persist(&self, host: &dyn ClientHost) {
        let Some(path) = Self::config_path() else {
            return;
        };
        let text = self.state().purge.to_config();
        let _ = host.config_files().write(&path, text.as_bytes());
    }

    /// Replace the live state with what a config file said. A corrupt file
    /// keeps the current rules and says so once, instead of clearing them.
    fn restore(&self, text: &str) {
        match Purge::from_config(text) {
            Ok(purge) => {
                let mut state = self.state();
                let (seen, blocked, actions, last) = (
                    state.purge.seen(),
                    state.purge.blocked(),
                    state.purge.actions(),
                    state.purge.last().map(str::to_owned),
                );
                state.purge = purge;
                // The counters belong to this session, so a restore keeps them.
                state.purge.adopt_counters(seen, blocked, actions, last);
                // Re-assert the restored rules against the live bindings on
                // the next tick: the game persisted the bindings itself,
                // but a hand-edited options file must not silently un-purge.
                state.reapply = true;
            }
            Err(error) => {
                self.state().notice = Some(format!("config not loaded: {error}"));
            }
        }
    }

    fn status(&self, host: &dyn ClientHost) -> String {
        let state = self.state();
        let mut line = state.purge.status_line();
        if let Some(notice) = state.notice.as_deref() {
            line.push_str(&format!(" notice={notice}"));
        }
        drop(state);
        // The parsed real-binding readbacks: what `key.attack` and
        // `key.chat` are bound to right now, read from the same enumeration
        // the plans execute over. `chatkey` is the multiplayer leg's parsed
        // token (slice 0.1.6): a multiplayer purge must show it unbound
        // while `attackkey` stays on its default.
        let bindings = Self::bindings(host);
        let key_of = |id: &str| {
            bindings
                .iter()
                .find(|binding| binding.owner.is_empty() && binding.id == id)
                .map(|binding| binding.key.as_str())
                .unwrap_or("-")
        };
        line.push_str(&format!(
            " attackkey={} chatkey={}",
            key_of("key.attack"),
            key_of("key.chat")
        ));
        line
    }
}

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// One key mapping opens the port's screen. The jar registers none of its
    /// own: it patches vanilla's Controls screen, which the pin cannot express.
    fn register(&self, registrar: &mut dyn Registrar, _: &RegistrationContext) {
        registrar.register_key_mapping(
            KeyRegistration::new(runtime::OPEN_SCREEN_ID, runtime::OPEN_SCREEN_DEFAULT)
                .label(runtime::OPEN_SCREEN_LABEL)
                .category("key.categories.misc"),
        );
    }

    /// Register the state file so the game creates `config/keybindspurger/state.toml`
    /// with the fresh-state text on first launch, and reads it back every time.
    fn register_configs(&self, _: HostSide<'_>, event: &mut RegisterConfigsEvent<'_>) {
        let default = Purge::new().to_config();
        event.configs.push(
            Config::new(MOD_ID, ConfigKind::Client, &default)
                .file(&format!("{MOD_ID}/{}", Purge::STATE_FILE)),
        );
    }

    /// The game read our config: restore the four rules and the selected
    /// category, so a relaunch keeps what the player purged.
    fn config_loading(&self, _: HostSide<'_>, event: &mut ConfigLoadingEvent<'_>) {
        let ConfigFile { mod_id, text, .. } = event.config;
        if mod_id == MOD_ID {
            self.restore(text);
        }
    }

    /// The player edited the file: take its text as the new state, exactly as
    /// an initial load does.
    fn config_reloading(&self, _: HostSide<'_>, event: &mut ConfigReloadingEvent<'_>) {
        let ConfigFile { mod_id, text, .. } = event.config;
        if mod_id == MOD_ID {
            self.restore(text);
            self.state().notice = Some("config reloaded".to_owned());
        }
    }

    /// The registered key's click opens the purge screen (`ctl key k tap` takes
    /// the same control-socket route as a window key).
    fn client_tick_post(&self, host: &mut dyn ClientHost, _: &mut ClientTickPostEvent) {
        // Widget presses planned rebinds they could not execute (`&dyn`
        // host); run them now, then any re-apply a config restore asked
        // for. Both are idempotent against the live enumeration.
        let pending = std::mem::take(&mut self.state().pending);
        Self::execute(host, &pending);
        if self.state().reapply {
            self.state().reapply = false;
            let purge = self.state().purge.clone();
            let plan = purge.unbind_plan(&Self::bindings(host));
            Self::execute(host, &plan);
        }
        if host.consume_click(MOD_ID, runtime::OPEN_SCREEN_ID) {
            self.open(host);
        }
    }

    /// The jar's `setKeyCode(NONE)` is now a real `set_keybind` rebind
    /// (slice 0.1.5, planned in [`runtime`] and executed by `apply` /
    /// the tick drain). This hook stays as the session guard: it drops a
    /// physical press for a currently-purged mapping before the game acts
    /// on it, which also covers any binding the enumeration could not
    /// reach. Controls shows the real binding either way.
    fn key_mapping_pre(&self, _: &mut dyn ClientHost, event: &mut KeyMappingPreEvent<'_>) -> Flow {
        if self.state().purge.observe(event.mapping, event.pressed) {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    /// The interaction hook is the second cancellable key surface at the pin
    /// (attack / use / pick block). It is what an agent-driven `ctl break` goes
    /// through — a synthetic click that reaches the action even when
    /// `key.attack` is really unbound — so the session guard here is what
    /// keeps a purged attack dropped on that route too.
    fn interaction_key_mapping_triggered(
        &self,
        _: &mut dyn ClientHost,
        event: &mut InteractionKeyMappingTriggeredEvent,
    ) -> Flow {
        let mapping = match event.key {
            InteractionKey::Attack => "key.attack",
            InteractionKey::Use => "key.use",
            InteractionKey::PickBlock => "key.pickItem",
            _ => "unknown",
        };
        if self.state().purge.observe(mapping, true) {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    /// `/keybindspurger …`: the parsed readout the in-game oracle asserts.
    fn command(&self, host: &mut dyn ClientHost, event: &mut CommandEvent<'_>) -> Flow {
        let mut words = event.command.split_whitespace();
        if words.next() != Some(MOD_ID) {
            return Flow::Continue;
        }
        let action = words.next().unwrap_or("status").to_owned();
        let category = words
            .next()
            .and_then(Category::parse)
            .unwrap_or_else(|| self.state().purge.category());
        match action.as_str() {
            "open" => self.open(host),
            "close" => host.mod_screen_close(MOD_ID),
            "status" => {
                let line = self.status(host);
                Self::say(host, line);
            }
            "category" => {
                self.state().purge.set_category(category);
                self.persist(host);
                Self::say(
                    host,
                    format!("keybindspurger: category={}", category.as_str()),
                );
            }
            other => match Action::parse(other) {
                Some(applied) => {
                    self.apply(host, applied, category);
                    let line = self.status(host);
                    Self::say(host, line);
                }
                None => Self::say(
                    host,
                    format!("keybindspurger: unknown action {other:?} (try /keybindspurger help)"),
                ),
            },
        }
        Flow::Cancel
    }

    fn screen_closing(&self, _: &dyn ClientHost, event: &mut ScreenClosingEvent<'_>) {
        if event.screen.id == "mod" {
            self.state().screen = None;
        }
    }

    fn screen_key_pressed_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenKeyPressedPreEvent<'_>,
    ) -> Flow {
        if !self.is_open(host) || event.key == "key.keyboard.escape" {
            return Flow::Continue;
        }
        let outcome = {
            let mut state = self.state();
            let Some(screen) = state.screen.as_mut() else {
                return Flow::Continue;
            };
            screen.widgets.key_pressed(host, event.key, event.modifiers)
        };
        self.press(host, outcome);
        if outcome.handled() {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    fn screen_mouse_button_pressed_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenMouseButtonPressedPreEvent<'_>,
    ) -> Flow {
        if !self.is_open(host) {
            return Flow::Continue;
        }
        let outcome = {
            let mut state = self.state();
            let Some(screen) = state.screen.as_mut() else {
                return Flow::Continue;
            };
            screen
                .widgets
                .mouse_pressed(host, event.screen.mouse, event.button, event.modifiers)
        };
        self.press(host, outcome);
        if outcome.handled() {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    fn screen_mouse_button_released_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenMouseButtonReleasedPreEvent<'_>,
    ) -> Flow {
        if !self.is_open(host) {
            return Flow::Continue;
        }
        let mut state = self.state();
        let Some(screen) = state.screen.as_mut() else {
            return Flow::Continue;
        };
        let outcome = screen.widgets.mouse_released(event.button);
        if outcome.handled() {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    fn screen_mouse_dragged_pre(
        &self,
        host: &dyn ClientHost,
        event: &mut ScreenMouseDraggedPreEvent<'_>,
    ) -> Flow {
        if !self.is_open(host) {
            return Flow::Continue;
        }
        let mut state = self.state();
        let Some(screen) = state.screen.as_mut() else {
            return Flow::Continue;
        };
        let outcome = screen
            .widgets
            .mouse_dragged(host, event.screen.mouse, event.button);
        if outcome.handled() {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    /// A mod-owned screen draws nothing by itself: the frame, the four buttons
    /// and the current category are painted here.
    fn screen_render_post(&self, host: &dyn ClientHost, event: &mut ScreenRenderPostEvent<'_>) {
        if !self.is_open(host) {
            return;
        }
        let mut state = self.state();
        let category = state.purge.category().as_str();
        let notice = state.notice.clone().unwrap_or_default();
        let Some(screen) = state.screen.as_mut() else {
            return;
        };
        let [width, height] = event.draw.size();
        let frame = [
            ((width - PANEL_WIDTH) / 2.0).floor().max(0.0),
            (height * PANEL_TOP_FRACTION).floor().max(0.0),
            PANEL_WIDTH,
            PANEL_HEIGHT,
        ];
        let draw = &mut *event.draw;
        draw.fill(frame, PANEL_COLOUR);
        draw.text(
            "Purge keybinds",
            [frame[0] + PANEL_PAD, frame[1] + PANEL_PAD],
            LABEL_COLOUR,
            true,
        );
        draw.text(
            &format!("category: {category}"),
            [frame[0] + PANEL_PAD, frame[1] + PANEL_PAD + TITLE_HEIGHT],
            ACTIVE_COLOUR,
            false,
        );
        let row_y = frame[1] + PANEL_PAD + TITLE_HEIGHT * 2.0;
        // Eight category words in two rows of four, so `multiplayer` and
        // `spectator` stay legible at the panel width.
        const CATEGORY_COLUMNS: usize = 4;
        let category_width =
            (frame[2] - PANEL_PAD * 2.0 - BUTTON_GAP * (CATEGORY_COLUMNS - 1) as f32)
                / CATEGORY_COLUMNS as f32;
        for (index, id) in screen.categories.iter().enumerate() {
            let rect = [
                frame[0]
                    + PANEL_PAD
                    + (index % CATEGORY_COLUMNS) as f32 * (category_width + BUTTON_GAP),
                row_y + (index / CATEGORY_COLUMNS) as f32 * (BUTTON_HEIGHT + BUTTON_GAP),
                category_width,
                BUTTON_HEIGHT,
            ];
            if let Some(button) = screen.widgets.button_mut(*id) {
                button.rect = rect;
            }
        }
        let category_rows = screen.categories.len().div_ceil(CATEGORY_COLUMNS) as f32;
        for (index, id) in screen.buttons.iter().enumerate() {
            let rect = [
                frame[0] + PANEL_PAD,
                row_y
                    + category_rows * (BUTTON_HEIGHT + BUTTON_GAP)
                    + index as f32 * (BUTTON_HEIGHT + BUTTON_GAP),
                frame[2] - PANEL_PAD * 2.0,
                BUTTON_HEIGHT,
            ];
            if let Some(button) = screen.widgets.button_mut(*id) {
                button.rect = rect;
            }
        }
        if !notice.is_empty() {
            draw.text(
                &notice,
                [
                    frame[0] + PANEL_PAD,
                    frame[1] + frame[3] - PANEL_PAD - TITLE_HEIGHT,
                ],
                MUTED_COLOUR,
                false,
            );
        }
        let _ = screen.widgets.draw(draw, host, event.screen.mouse);
    }
}
