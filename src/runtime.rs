//! Pure rules for KeybindsPurger — no `mod_api` or game types here.
//!
//! The artefact (`KeybindsPurger-1.4.0-neoforge-1.21.1.jar`) is a client-only mod
//! whose four buttons unbind, or restore, every key mapping in a Controls
//! category. This module is the pure decision rule: which mappings a purge
//! covers, what a reset restores, and how a physical key press is counted. The
//! game glue in `src/lib.rs` only reads the host, calls these rules and writes
//! the result back.

/// The mod id and resource namespace.
pub const MOD_ID: &str = "keybindspurger";

/// The one mapping the port registers to open its purge screen. The jar adds
/// buttons to vanilla's Controls screen; the pin has no surface for patching a
/// vanilla screen, so the port owns a screen and this key opens it.
pub const OPEN_SCREEN_ID: &str = "open_screen";
pub const OPEN_SCREEN_DEFAULT: &str = "key.keyboard.k";
pub const OPEN_SCREEN_LABEL: &str = "key.keybindspurger.open_screen";

/// The four button texts, verbatim from `assets/keybindspurger/lang/en_us.json`.
pub const PURGE_CATEGORY_TEXT: &str = "Purge all keybinds in this category";
pub const PURGE_ALL_TEXT: &str = "Purge all keybinds";
pub const PURGE_NON_VANILLA_TEXT: &str = "Purge all non-vanilla keybinds";
pub const RESET_CATEGORY_TEXT: &str = "Reset all keybinds in this category";

/// The vanilla mappings `ClientHost::mapping` answers for at this pin (the same
/// nine `keybindbundles` and `controlling` measured).
pub const VANILLA_MAPPINGS: [&str; 9] = [
    "key.attack",
    "key.use",
    "key.forward",
    "key.left",
    "key.back",
    "key.right",
    "key.jump",
    "key.sneak",
    "key.sprint",
];

/// The Controls categories a mapping belongs to, at the pin's
/// `keybinds::CATEGORIES` set (movement, misc, multiplayer, gameplay,
/// inventory, creative, spectator, debug). The declaration order here is
/// the port's historic widget order with the four completed categories
/// appended, so existing status tokens keep their order. Mod-owned
/// mappings still fall in `Misc`: the SDK surfaces a mod's declared
/// category only as a translated label, with no stable word to select by
/// (`blocked(no-stable-mod-category-id)` in notes §14).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord)]
pub enum Category {
    #[default]
    Movement,
    Gameplay,
    Inventory,
    Misc,
    Multiplayer,
    Creative,
    Spectator,
    Debug,
}

/// The four operations the jar's buttons perform.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Action {
    PurgeCategory,
    PurgeAll,
    PurgeNonVanilla,
    ResetCategory,
}

/// Why a written config text could not be read back. A corrupt file must be a
/// named error, not a silently empty purge: an empty state would look to the
/// player like "nothing was purged after all".
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ConfigParseError {
    /// The text is not the shape this port writes.
    Unrecognised,
    /// A `category`/`purged`/`exempt` token names no known category.
    UnknownCategory(String),
}

impl std::fmt::Display for ConfigParseError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Unrecognised => f.write_str("not a keybindspurger state file"),
            Self::UnknownCategory(name) => write!(f, "unknown category {name:?}"),
        }
    }
}

impl std::error::Error for ConfigParseError {}

/// Read a TOML `true`/`false` token.
fn parse_bool(value: &str) -> Result<bool, ConfigParseError> {
    match value {
        "true" => Ok(true),
        "false" => Ok(false),
        _ => Err(ConfigParseError::Unrecognised),
    }
}

/// Read a `["movement", "misc"]` array (or `[]`) of category words.
fn parse_categories(value: &str) -> Result<std::collections::BTreeSet<Category>, ConfigParseError> {
    let inner = value
        .strip_prefix('[')
        .and_then(|rest| rest.strip_suffix(']'))
        .ok_or(ConfigParseError::Unrecognised)?;
    let mut set = std::collections::BTreeSet::new();
    for part in inner.split(',') {
        let word = part.trim();
        if word.is_empty() {
            continue;
        }
        let name = word
            .strip_prefix('"')
            .and_then(|rest| rest.strip_suffix('"'))
            .ok_or(ConfigParseError::Unrecognised)?;
        set.insert(
            Category::parse(name)
                .ok_or_else(|| ConfigParseError::UnknownCategory(name.to_owned()))?,
        );
    }
    Ok(set)
}

/// Read the quoted `category` token.
fn parse_category_value(value: &str) -> Result<Category, ConfigParseError> {
    let unquoted = value
        .strip_prefix('"')
        .and_then(|rest| rest.strip_suffix('"'));
    parse_category(unquoted.unwrap_or(value))
}

/// One category from its command word.
fn parse_category(name: &str) -> Result<Category, ConfigParseError> {
    Category::parse(name).ok_or_else(|| ConfigParseError::UnknownCategory(name.to_owned()))
}

/// The session's purge state. Every field is derived from the four operations;
/// nothing here knows about a host, a screen or a key code.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Purge {
    all: bool,
    purged: std::collections::BTreeSet<Category>,
    non_vanilla: bool,
    exempt: std::collections::BTreeSet<Category>,
    category: Category,
    seen: usize,
    blocked: usize,
    actions: usize,
    last: Option<String>,
}

impl Category {
    /// The eight Controls categories, in the order the port's own screen
    /// shows its category-selection widget row: the original four first,
    /// then the four slice 0.1.6 completed.
    pub const ALL: [Category; 8] = [
        Category::Movement,
        Category::Gameplay,
        Category::Inventory,
        Category::Misc,
        Category::Multiplayer,
        Category::Creative,
        Category::Spectator,
        Category::Debug,
    ];

    /// Parse the category names used by the command readout.
    pub fn parse(name: &str) -> Option<Self> {
        match name {
            "movement" => Some(Self::Movement),
            "gameplay" => Some(Self::Gameplay),
            "inventory" => Some(Self::Inventory),
            "misc" => Some(Self::Misc),
            "multiplayer" => Some(Self::Multiplayer),
            "creative" => Some(Self::Creative),
            "spectator" => Some(Self::Spectator),
            "debug" => Some(Self::Debug),
            _ => None,
        }
    }

    /// The label of this category's selection widget on the port's own
    /// screen: the category word itself, so `ctl ui` reads it back verbatim.
    pub fn widget_label(self) -> &'static str {
        self.as_str()
    }

    /// The stable command word for this category.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Movement => "movement",
            Self::Gameplay => "gameplay",
            Self::Inventory => "inventory",
            Self::Misc => "misc",
            Self::Multiplayer => "multiplayer",
            Self::Creative => "creative",
            Self::Spectator => "spectator",
            Self::Debug => "debug",
        }
    }

    /// Classify a mapping name into the Controls column the jar's
    /// per-category button would act on, following the pin's `MAPPINGS`
    /// table (`horizon-client-input/src/keybinds.rs:9-76` at `11cd443`)
    /// and its `HORIZON_MAPPINGS` (`key.emote` is multiplayer,
    /// `key.fullbright` is misc). The pin puts
    /// `key.toggleSpectatorShaderEffects` in misc, so only the two actual
    /// spectator mappings classify as spectator; every `key.debug.*`
    /// mapping is debug. A mod-owned name falls in `Misc` (see
    /// [`binding_category`]).
    pub fn of(mapping: &str) -> Self {
        match mapping {
            "key.forward" | "key.left" | "key.back" | "key.right" | "key.jump" | "key.sneak"
            | "key.sprint" => Self::Movement,
            "key.attack" | "key.use" | "key.pickItem" | "key.pick_item" => Self::Gameplay,
            "key.inventory" | "key.swapOffhand" | "key.swap_offhand" | "key.drop" => {
                Self::Inventory
            }
            "key.repeatRecipeOrTrade" => Self::Inventory,
            "key.chat"
            | "key.playerlist"
            | "key.command"
            | "key.friends"
            | "key.otherPlayers"
            | "key.socialInteractions"
            | "key.emote" => Self::Multiplayer,
            "key.saveToolbarActivator" | "key.loadToolbarActivator" => Self::Creative,
            "key.spectatorOutlines" | "key.spectatorHotbar" => Self::Spectator,
            "key.toggleGui"
            | "key.toggleSpectatorShaderEffects"
            | "key.screenshot"
            | "key.togglePerspective"
            | "key.smoothCamera"
            | "key.fullscreen"
            | "key.advancements"
            | "key.quickActions"
            | "key.fullbright" => Self::Misc,
            _ if mapping.starts_with("key.hotbar.") => Self::Inventory,
            _ if mapping.starts_with("key.debug.") => Self::Debug,
            _ => Self::Misc,
        }
    }
}

impl Action {
    /// Parse the action words used by the command readout.
    pub fn parse(word: &str) -> Option<Self> {
        match word {
            "purge-category" => Some(Self::PurgeCategory),
            "purge-all" => Some(Self::PurgeAll),
            "non-vanilla" => Some(Self::PurgeNonVanilla),
            "reset-category" => Some(Self::ResetCategory),
            _ => None,
        }
    }

    /// The jar's own button text for this action, from `en_us.json`.
    pub fn label(self) -> &'static str {
        match self {
            Self::PurgeCategory => PURGE_CATEGORY_TEXT,
            Self::PurgeAll => PURGE_ALL_TEXT,
            Self::PurgeNonVanilla => PURGE_NON_VANILLA_TEXT,
            Self::ResetCategory => RESET_CATEGORY_TEXT,
        }
    }
}

/// Whether a mapping is one of the vanilla mappings the pin exposes. Since
/// slice 0.1.5 this covers the full enumerated vanilla table
/// ([`VANILLA_BINDING_IDS`]), not only the nine gameplay mappings the
/// `mapping()` read answered for: `key.chat` is vanilla and a
/// non-vanilla purge must leave it alone.
pub fn is_vanilla(mapping: &str) -> bool {
    VANILLA_BINDING_IDS.contains(&mapping)
}

impl Purge {
    /// An empty purge: nothing is suppressed and nothing has been observed.
    pub fn new() -> Self {
        Self::default()
    }

    /// Which category the category buttons currently act on.
    pub fn category(&self) -> Category {
        self.category
    }

    /// Choose the category for the next category button press.
    pub fn set_category(&mut self, category: Category) {
        self.category = category;
    }

    /// Select the category named by a category-widget label. Selection alone
    /// never purges or exempts anything; only a category button press does.
    /// An unknown label (an action button's text, say) selects nothing.
    pub fn select_category_widget(&mut self, label: &str) -> bool {
        match Category::parse(label) {
            Some(category) => {
                self.set_category(category);
                true
            }
            None => false,
        }
    }

    /// Apply one of the jar's four operations. `category` is the selected
    /// Controls category, used by the two per-category operations.
    pub fn apply(&mut self, action: Action, category: Category) {
        self.actions += 1;
        match action {
            Action::PurgeCategory => {
                self.purged.insert(category);
                self.exempt.remove(&category);
            }
            Action::PurgeAll => self.all = true,
            Action::PurgeNonVanilla => self.non_vanilla = true,
            Action::ResetCategory => {
                self.exempt.insert(category);
                self.purged.remove(&category);
            }
        }
    }

    /// Whether a physical press of `mapping` must be dropped. An exempt
    /// category wins over every other rule, which is how a reset restores a
    /// category even after "purge all" was pressed.
    pub fn blocks(&self, mapping: &str) -> bool {
        self.blocks_binding(Category::of(mapping), is_vanilla(mapping))
    }

    /// The purge rule over one enumerated binding's resolved category and
    /// vanilla-ness: the same rule [`Purge::blocks`] applies to a hook
    /// event, stated for a binding so the real-unbind plan and the session
    /// suppression guard can never disagree.
    pub fn blocks_binding(&self, category: Category, vanilla: bool) -> bool {
        if self.exempt.contains(&category) {
            return false;
        }
        if self.all || self.purged.contains(&category) {
            return true;
        }
        self.non_vanilla && !vanilla
    }

    /// Observe one key event. Releases are never cancelled (the game ignores a
    /// cancel on release); presses are counted, and a blocked one is recorded.
    pub fn observe(&mut self, mapping: &str, pressed: bool) -> bool {
        if !pressed {
            return false;
        }
        self.seen += 1;
        self.last = Some(mapping.to_owned());
        let blocked = self.blocks(mapping);
        if blocked {
            self.blocked += 1;
        }
        blocked
    }

    /// Physical presses seen this session.
    pub fn seen(&self) -> usize {
        self.seen
    }

    /// Physical presses dropped by an active purge.
    pub fn blocked(&self) -> usize {
        self.blocked
    }

    /// Button/command operations applied this session.
    pub fn actions(&self) -> usize {
        self.actions
    }

    /// The most recently observed mapping name.
    pub fn last(&self) -> Option<&str> {
        self.last.as_deref()
    }

    /// A parsed, single-line readout: every value is a `key=value` token.
    pub fn status_line(&self) -> String {
        let purged = self
            .purged
            .iter()
            .map(|category| category.as_str())
            .collect::<Vec<_>>()
            .join(",");
        let exempt = self
            .exempt
            .iter()
            .map(|category| category.as_str())
            .collect::<Vec<_>>()
            .join(",");
        format!(
            "keybindspurger: all={} purged={} nonvanilla={} exempt={} category={} seen={} blocked={} actions={} last={}",
            u8::from(self.all),
            if purged.is_empty() { "-" } else { &purged },
            u8::from(self.non_vanilla),
            if exempt.is_empty() { "-" } else { &exempt },
            self.category.as_str(),
            self.seen,
            self.blocked,
            self.actions,
            self.last.as_deref().unwrap_or("-"),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn jump() -> &'static str {
        "key.jump"
    }

    #[test]
    fn a_fresh_purge_blocks_nothing() {
        let purge = Purge::new();
        assert!(!purge.blocks(jump()));
        assert_eq!(purge.seen(), 0);
        assert_eq!(purge.blocked(), 0);
    }

    #[test]
    fn purge_all_blocks_every_mapping() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Movement);
        assert!(purge.blocks(jump()));
        assert!(purge.blocks("key.attack"));
        assert!(purge.blocks("some.mod.binding"));
    }

    #[test]
    fn purge_category_only_blocks_that_category() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeCategory, Category::Movement);
        assert!(purge.blocks("key.forward"));
        assert!(purge.blocks("key.jump"));
        assert!(!purge.blocks("key.attack"));
    }

    #[test]
    fn purge_non_vanilla_leaves_the_nine_vanilla_mappings_alone() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeNonVanilla, Category::Misc);
        for key in VANILLA_MAPPINGS {
            assert!(!purge.blocks(key), "vanilla mapping {key} was purged");
        }
        assert!(purge.blocks("some.mod.binding"));
    }

    #[test]
    fn a_mod_mapping_is_in_the_misc_category() {
        assert_eq!(Category::of("some.mod.binding"), Category::Misc);
        assert_eq!(Category::of("key.hotbar.1"), Category::Inventory);
    }

    #[test]
    fn reset_category_restores_keys_even_after_purge_all() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Movement);
        assert!(purge.blocks("key.forward"));
        purge.apply(Action::ResetCategory, Category::Movement);
        assert!(
            !purge.blocks("key.forward"),
            "reset did not restore movement"
        );
        assert!(
            purge.blocks("key.attack"),
            "reset leaked outside its category"
        );
    }

    #[test]
    fn reset_then_purge_again_blocks_again() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Misc);
        purge.apply(Action::ResetCategory, Category::Movement);
        purge.apply(Action::PurgeCategory, Category::Movement);
        assert!(purge.blocks("key.forward"));
    }

    #[test]
    fn observe_counts_presses_but_not_releases() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Misc);
        assert!(
            !purge.observe(jump(), false),
            "a release must never be cancelled"
        );
        assert_eq!(purge.seen(), 0);
        assert!(purge.observe(jump(), true));
        assert_eq!(purge.seen(), 1);
        assert_eq!(purge.blocked(), 1);
    }

    #[test]
    fn observe_records_the_last_mapping() {
        let mut purge = Purge::new();
        purge.observe("key.jump", true);
        purge.apply(Action::PurgeAll, Category::Misc);
        purge.observe("key.attack", true);
        assert_eq!(purge.last(), Some("key.attack"));
    }

    #[test]
    fn status_line_is_parsable() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Misc);
        purge.observe(jump(), true);
        let line = purge.status_line();
        assert!(line.starts_with("keybindspurger: "));
        assert!(line.contains("all=1"), "{line}");
        assert!(line.contains("seen=1"), "{line}");
        assert!(line.contains("blocked=1"), "{line}");
        assert!(line.contains("last=key.jump"), "{line}");
    }

    #[test]
    fn an_unset_purge_has_no_all_flag() {
        let purge = Purge::new();
        assert!(purge.status_line().contains("all=0"));
    }

    #[test]
    fn action_parse_round_trips() {
        for (word, action) in [
            ("purge-category", Action::PurgeCategory),
            ("purge-all", Action::PurgeAll),
            ("non-vanilla", Action::PurgeNonVanilla),
            ("reset-category", Action::ResetCategory),
        ] {
            assert_eq!(Action::parse(word), Some(action));
        }
        assert_eq!(Action::parse("nonsense"), None);
    }

    #[test]
    fn category_parse_round_trips() {
        for (word, category) in [
            ("movement", Category::Movement),
            ("gameplay", Category::Gameplay),
            ("inventory", Category::Inventory),
            ("misc", Category::Misc),
        ] {
            assert_eq!(Category::parse(word), Some(category));
            assert_eq!(category.as_str(), word);
        }
        assert_eq!(Category::parse("nonsense"), None);
    }

    #[test]
    fn applying_an_action_counts_it_and_tracks_the_category() {
        let mut purge = Purge::new();
        purge.set_category(Category::Gameplay);
        purge.apply(Action::PurgeCategory, purge.category());
        assert_eq!(purge.actions(), 1);
        assert_eq!(purge.category(), Category::Gameplay);
        assert!(purge.blocks("key.attack"));
        assert!(!purge.blocks("key.forward"));
    }

    #[test]
    fn the_four_button_texts_come_from_the_jar() {
        assert_eq!(PURGE_CATEGORY_TEXT, "Purge all keybinds in this category");
        assert_eq!(PURGE_ALL_TEXT, "Purge all keybinds");
        assert_eq!(PURGE_NON_VANILLA_TEXT, "Purge all non-vanilla keybinds");
        assert_eq!(RESET_CATEGORY_TEXT, "Reset all keybinds in this category");
    }

    #[test]
    fn the_registered_key_and_id_are_stable() {
        assert_eq!(MOD_ID, "keybindspurger");
        assert_eq!(OPEN_SCREEN_ID, "open_screen");
        assert_eq!(OPEN_SCREEN_DEFAULT, "key.keyboard.k");
    }
}

// ---- Slice 0.1.1: the purge state persists across a relaunch ----

impl Purge {
    /// The stable on-disk name of this mod's state file inside its own
    /// `config/keybindspurger/` folder.
    pub const STATE_FILE: &'static str = "state.toml";

    /// The `category_schema` value this version writes. A state file
    /// without the marker predates slice 0.1.6, when `misc` also covered
    /// the multiplayer, creative, spectator and debug mappings; such a
    /// legacy `misc` expands on load (see [`Purge::from_config`]) instead
    /// of silently narrowing to the true misc bindings.
    pub const CATEGORY_SCHEMA: u32 = 2;

    /// Serialise the four rules and the selected category as the text written
    /// to the config file. Every token of `status_line` that survives a
    /// relaunch is here; the session counters (`seen`, `blocked`, `actions`,
    /// `last`) are deliberately not, because a restored count would claim
    /// presses that did not happen in this session.
    pub fn to_config(&self) -> String {
        let list = |set: &std::collections::BTreeSet<Category>| {
            if set.is_empty() {
                "[]".to_owned()
            } else {
                let words = set
                    .iter()
                    .map(|category| format!("{:?}", category.as_str()))
                    .collect::<Vec<_>>()
                    .join(", ");
                format!("[{words}]")
            }
        };
        format!(
            "# KeybindsPurger state, written by the mod. Delete it to start fresh.\n\
             category_schema = {}\nall = {}\npurged = {}\nnon_vanilla = {}\nexempt = {}\ncategory = {:?}\n",
            Self::CATEGORY_SCHEMA,
            self.all,
            list(&self.purged),
            self.non_vanilla,
            list(&self.exempt),
            self.category.as_str(),
        )
    }

    /// Keep this session's counters on a state restored from disk: the
    /// counters describe presses that happened here, so a restore must not
    /// zero them (the player is mid-session) nor invent them.
    pub fn adopt_counters(
        &mut self,
        seen: usize,
        blocked: usize,
        actions: usize,
        last: Option<String>,
    ) {
        self.seen = seen;
        self.blocked = blocked;
        self.actions = actions;
        self.last = last;
    }

    /// Read back what [`Purge::to_config`] wrote. A missing or empty text is a
    /// fresh purge; a text this port cannot parse is that error, never a
    /// silently empty state, so a corrupt file cannot look like "nothing
    /// purged".
    pub fn from_config(text: &str) -> Result<Self, ConfigParseError> {
        let mut purge = Self::default();
        let mut assigned = false;
        let mut current_schema = false;
        for raw in text.lines() {
            let line = raw.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let Some((key, value)) = line.split_once('=') else {
                return Err(ConfigParseError::Unrecognised);
            };
            let (key, value) = (key.trim(), value.trim());
            match key {
                "category_schema" => {
                    current_schema = value == Self::CATEGORY_SCHEMA.to_string();
                    continue;
                }
                "all" => purge.all = parse_bool(value)?,
                "non_vanilla" => purge.non_vanilla = parse_bool(value)?,
                "purged" => purge.purged = parse_categories(value)?,
                "exempt" => purge.exempt = parse_categories(value)?,
                "category" => purge.category = parse_category_value(value)?,
                // A key a later version adds is not a reason to lose the rest:
                // skip it, and let the other keys still decide the state.
                _ => continue,
            }
            assigned = true;
        }
        // A file this port has not written yet, or one the player emptied,
        // is a fresh state rather than a corrupt one.
        if !assigned {
            return Ok(Self::default());
        }
        if !current_schema {
            // Slice 0.1.6 migration (deterministic): a pre-0.1.6 file has
            // no `category_schema` marker, and its `misc` covered the true
            // misc bindings plus every multiplayer, creative, spectator
            // and debug binding. Expanding a legacy `misc` in `purged` /
            // `exempt` to exactly that five-category set preserves what
            // the player purged or exempted; the selected `category`
            // narrows to true misc, since one selection cannot name five
            // categories. The next write carries the schema marker and
            // the literal expanded set, so this runs once.
            for set in [&mut purge.purged, &mut purge.exempt] {
                if set.remove(&Category::Misc) {
                    set.extend([
                        Category::Misc,
                        Category::Multiplayer,
                        Category::Creative,
                        Category::Spectator,
                        Category::Debug,
                    ]);
                }
            }
        }
        Ok(purge)
    }
}

#[cfg(test)]
mod persistence_tests {
    use super::*;

    #[test]
    fn a_fresh_purge_round_trips_through_its_config_text() {
        let purge = Purge::new();
        let text = purge.to_config();
        let back = Purge::from_config(&text).expect("a written state must parse");
        assert_eq!(back, purge);
    }

    #[test]
    fn purge_all_survives_a_round_trip() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Movement);
        let back = Purge::from_config(&purge.to_config()).expect("parses");
        assert!(back.blocks("key.jump"), "purge-all was lost");
        assert!(back.blocks("some.mod.binding"), "purge-all was lost");
    }

    #[test]
    fn the_purged_and_exempt_categories_survive_a_round_trip() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeCategory, Category::Movement);
        purge.apply(Action::PurgeCategory, Category::Inventory);
        purge.apply(Action::ResetCategory, Category::Inventory);
        let back = Purge::from_config(&purge.to_config()).expect("parses");
        assert!(back.blocks("key.forward"), "the purged category was lost");
        assert!(!back.blocks("key.hotbar.1"), "the exempt category was lost");
    }

    #[test]
    fn the_selected_category_and_the_non_vanilla_rule_survive_a_round_trip() {
        let mut purge = Purge::new();
        purge.set_category(Category::Gameplay);
        purge.apply(Action::PurgeNonVanilla, purge.category());
        let back = Purge::from_config(&purge.to_config()).expect("parses");
        assert_eq!(back.category(), Category::Gameplay);
        assert!(
            back.blocks("some.mod.binding"),
            "the non-vanilla rule was lost"
        );
        assert!(
            !back.blocks("key.attack"),
            "the non-vanilla rule ate a vanilla key"
        );
    }

    #[test]
    fn the_session_counters_are_not_restored() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Misc);
        purge.observe("key.attack", true);
        assert_eq!(purge.seen(), 1);
        let back = Purge::from_config(&purge.to_config()).expect("parses");
        assert_eq!(back.seen(), 0, "a restored seen count invents presses");
        assert_eq!(
            back.blocked(),
            0,
            "a restored blocked count invents presses"
        );
        assert_eq!(back.actions(), 0, "a restored action count invents presses");
    }

    #[test]
    fn an_empty_or_missing_config_text_is_a_fresh_purge() {
        for text in ["", "   \n\t "] {
            let purge = Purge::from_config(text).expect("an empty config is not an error");
            assert_eq!(purge, Purge::new());
            assert!(!purge.blocks("key.jump"));
        }
    }

    #[test]
    fn a_config_text_that_cannot_be_parsed_is_an_error_not_an_empty_state() {
        assert_eq!(
            Purge::from_config("this is not a keybindspurger state"),
            Err(ConfigParseError::Unrecognised)
        );
        assert_eq!(
            Purge::from_config("category=nowhere"),
            Err(ConfigParseError::UnknownCategory("nowhere".to_owned()))
        );
    }

    #[test]
    fn the_written_text_is_parsable_tokens_not_a_format_secret() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Movement);
        purge.apply(Action::PurgeCategory, Category::Inventory);
        purge.set_category(Category::Gameplay);
        let text = purge.to_config();
        assert!(text.contains("all = true"), "{text}");
        assert!(text.contains("category = \"gameplay\""), "{text}");
        assert!(
            text.contains("purged = [\"inventory\"]"),
            "purge-all must not invent a per-category purge: {text}"
        );
    }
}

// ---- Slice 0.1.3: the category-selection widget row on the port's own screen ----

#[cfg(test)]
mod category_widget_tests {
    use super::*;

    #[test]
    fn the_category_widget_row_is_the_eight_category_words_in_order() {
        let labels: Vec<&str> = Category::ALL
            .iter()
            .map(|category| category.widget_label())
            .collect();
        assert_eq!(
            labels,
            [
                "movement",
                "gameplay",
                "inventory",
                "misc",
                "multiplayer",
                "creative",
                "spectator",
                "debug"
            ]
        );
        for category in Category::ALL {
            assert_eq!(
                Category::parse(category.widget_label()),
                Some(category),
                "widget label {:?} must parse back",
                category.widget_label()
            );
        }
    }

    #[test]
    fn clicking_the_gameplay_widget_selects_it_without_purging() {
        let mut purge = Purge::new();
        assert!(purge.select_category_widget("gameplay"));
        assert_eq!(purge.category(), Category::Gameplay);
        let line = purge.status_line();
        assert!(line.contains("category=gameplay"), "{line}");
        assert!(
            line.contains("purged=-"),
            "selection alone must not purge: {line}"
        );
        purge.apply(Action::PurgeCategory, purge.category());
        let line = purge.status_line();
        assert!(line.contains("purged=gameplay"), "{line}");
        assert!(line.contains("category=gameplay"), "{line}");
        assert!(purge.blocks("key.attack"));
        assert!(!purge.blocks("key.forward"));
    }

    #[test]
    fn selecting_movement_leaves_the_purged_set_empty_until_a_purge() {
        let mut purge = Purge::new();
        assert!(purge.select_category_widget("movement"));
        assert_eq!(purge.category(), Category::Movement);
        let line = purge.status_line();
        assert!(line.contains("purged=-"), "{line}");
        assert!(!purge.blocks("key.forward"));
    }

    #[test]
    fn an_unknown_widget_label_selects_nothing() {
        let mut purge = Purge::new();
        purge.set_category(Category::Inventory);
        assert!(!purge.select_category_widget("Purge all keybinds"));
        assert!(!purge.select_category_widget("nonsense"));
        assert_eq!(purge.category(), Category::Inventory);
    }

    #[test]
    fn a_widget_selection_survives_the_config_round_trip() {
        let mut purge = Purge::new();
        assert!(purge.select_category_widget("gameplay"));
        let back = Purge::from_config(&purge.to_config()).expect("parses");
        assert_eq!(back.category(), Category::Gameplay);
    }
}

// ---- Slice 0.1.5: real unbind plans over the enumerated bindings ----

#[cfg(test)]
mod real_unbind_tests {
    use super::*;

    fn binding(owner: &str, id: &str, key: &str, default_key: &str) -> BindingInput {
        BindingInput {
            owner: owner.to_owned(),
            id: id.to_owned(),
            key: key.to_owned(),
            modifiers: 0,
            default_key: default_key.to_owned(),
            default_modifiers: 0,
            category: binding_category(owner, id),
        }
    }

    fn unbind(owner: &str, id: &str) -> Rebind {
        Rebind {
            owner: owner.to_owned(),
            id: id.to_owned(),
            key: UNBOUND_KEY.to_owned(),
            modifiers: 0,
        }
    }

    fn sample() -> Vec<BindingInput> {
        vec![
            binding("", "key.attack", "key.mouse.left", "key.mouse.left"),
            binding("", "key.forward", "key.keyboard.w", "key.keyboard.w"),
            binding("", "key.jump", "key.keyboard.space", "key.keyboard.space"),
            binding(
                "keybindspurger",
                "open_screen",
                "key.keyboard.k",
                "key.keyboard.k",
            ),
        ]
    }

    #[test]
    fn the_unbound_key_is_the_engines_unknown_name() {
        assert_eq!(UNBOUND_KEY, "key.keyboard.unknown");
    }

    #[test]
    fn purge_all_plan_unbinds_every_enumerated_binding() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Movement);
        let plan = purge.unbind_plan(&sample());
        assert_eq!(
            plan,
            vec![
                unbind("", "key.attack"),
                unbind("", "key.forward"),
                unbind("", "key.jump"),
                unbind("keybindspurger", "open_screen"),
            ]
        );
    }

    #[test]
    fn category_purge_plan_unbinds_only_that_category() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeCategory, Category::Gameplay);
        let plan = purge.unbind_plan(&sample());
        assert_eq!(plan, vec![unbind("", "key.attack")]);
    }

    #[test]
    fn reset_plan_restores_each_bindings_default_key_and_modifiers() {
        let mut mod_binding = binding("demo", "sort", "key.keyboard.g", "key.keyboard.r");
        mod_binding.modifiers = 1;
        let mut attack = binding("", "key.attack", UNBOUND_KEY, "key.mouse.left");
        attack.key = UNBOUND_KEY.to_owned();
        let bindings = vec![attack, mod_binding];
        let purge = Purge::new();
        let plan = purge.reset_plan(Category::Misc, &bindings);
        assert_eq!(
            plan,
            vec![Rebind {
                owner: "demo".to_owned(),
                id: "sort".to_owned(),
                key: "key.keyboard.r".to_owned(),
                modifiers: 0,
            }]
        );
        let plan = purge.reset_plan(Category::Gameplay, &bindings);
        assert_eq!(
            plan,
            vec![Rebind {
                owner: String::new(),
                id: "key.attack".to_owned(),
                key: "key.mouse.left".to_owned(),
                modifiers: 0,
            }]
        );
    }

    #[test]
    fn an_exempt_category_is_never_unbound_and_unbound_bindings_are_skipped() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Movement);
        purge.apply(Action::ResetCategory, Category::Gameplay);
        let bindings = vec![
            binding("", "key.attack", "key.mouse.left", "key.mouse.left"),
            binding("", "key.jump", UNBOUND_KEY, "key.keyboard.space"),
        ];
        let plan = purge.unbind_plan(&bindings);
        assert!(
            plan.is_empty(),
            "exempt gameplay and the already-unbound jump must be skipped: {plan:?}"
        );
    }

    #[test]
    fn non_vanilla_plan_unbinds_mod_and_horizon_bindings_not_vanilla() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeNonVanilla, Category::Misc);
        let bindings = vec![
            binding("", "key.attack", "key.mouse.left", "key.mouse.left"),
            binding("", "key.emote", "key.keyboard.b", "key.keyboard.b"),
            binding("demo", "sort", "key.keyboard.r", "key.keyboard.r"),
        ];
        let plan = purge.unbind_plan(&bindings);
        assert_eq!(
            plan,
            vec![unbind("", "key.emote"), unbind("demo", "sort")],
            "vanilla key.attack must stay bound under a non-vanilla purge"
        );
    }

    #[test]
    fn binding_category_uses_the_real_vanilla_ids() {
        assert_eq!(binding_category("", "key.pickItem"), Category::Gameplay);
        assert_eq!(binding_category("", "key.swapOffhand"), Category::Inventory);
        assert_eq!(binding_category("", "key.hotbar.1"), Category::Inventory);
        assert_eq!(binding_category("", "key.jump"), Category::Movement);
        assert_eq!(binding_category("demo", "jump"), Category::Misc);
        assert_eq!(Category::of("key.pickItem"), Category::Gameplay);
        assert_eq!(Category::of("key.swapOffhand"), Category::Inventory);
    }

    #[test]
    fn vanilla_binding_ids_cover_the_mappings_table() {
        assert_eq!(VANILLA_BINDING_IDS.len(), 63);
        assert!(is_vanilla_binding("", "key.attack"));
        assert!(is_vanilla_binding("", "key.pickItem"));
        assert!(is_vanilla_binding("", "key.otherPlayers"));
        assert!(is_vanilla_binding("", "key.repeatRecipeOrTrade"));
        assert!(!is_vanilla_binding("", "key.emote"));
        assert!(!is_vanilla_binding("demo", "sort"));
    }

    #[test]
    fn the_ee172b7_renamed_and_new_vanilla_ids_classify_and_purge() {
        // pin ee172b7 MAPPINGS: key.socialInteractions was renamed to
        // key.otherPlayers (multiplayer) and key.repeatRecipeOrTrade was added
        // (inventory). The old spelling stays accepted as a compatibility
        // alias for the classifier, while the vanilla table carries the pin's
        // exact 63 ids.
        assert_eq!(Category::of("key.otherPlayers"), Category::Multiplayer);
        assert_eq!(
            binding_category("", "key.otherPlayers"),
            Category::Multiplayer
        );
        assert_eq!(
            Category::of("key.socialInteractions"),
            Category::Multiplayer
        );
        assert_eq!(Category::of("key.repeatRecipeOrTrade"), Category::Inventory);
        assert_eq!(
            binding_category("", "key.repeatRecipeOrTrade"),
            Category::Inventory
        );
        let mut mp = Purge::new();
        mp.apply(Action::PurgeCategory, Category::Multiplayer);
        let bindings = vec![
            binding("", "key.otherPlayers", "key.keyboard.p", "key.keyboard.p"),
            binding("", "key.attack", "key.mouse.left", "key.mouse.left"),
        ];
        assert_eq!(
            mp.unbind_plan(&bindings),
            vec![unbind("", "key.otherPlayers")]
        );
        let mut inv = Purge::new();
        inv.apply(Action::PurgeCategory, Category::Inventory);
        let bindings = vec![
            binding(
                "",
                "key.repeatRecipeOrTrade",
                "key.keyboard.r",
                "key.keyboard.r",
            ),
            binding("", "key.attack", "key.mouse.left", "key.mouse.left"),
        ];
        assert_eq!(
            inv.unbind_plan(&bindings),
            vec![unbind("", "key.repeatRecipeOrTrade")]
        );
        let mut nv = Purge::new();
        nv.apply(Action::PurgeNonVanilla, Category::Misc);
        assert!(!nv.blocks("key.otherPlayers"));
        assert!(!nv.blocks("key.repeatRecipeOrTrade"));
    }

    #[test]
    fn a_restored_purge_state_still_plans_the_real_unbind() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeAll, Category::Movement);
        let back = Purge::from_config(&purge.to_config()).expect("parses");
        let plan = back.unbind_plan(&sample());
        assert!(
            plan.contains(&unbind("", "key.attack")),
            "the re-apply on load must plan key.attack: {plan:?}"
        );
    }

    #[test]
    fn plan_for_routes_purge_actions_to_unbind_and_reset_to_defaults() {
        let mut purge = Purge::new();
        purge.apply(Action::ResetCategory, Category::Gameplay);
        let bindings = vec![binding("", "key.attack", UNBOUND_KEY, "key.mouse.left")];
        assert!(
            purge
                .plan_for(Action::PurgeAll, Category::Gameplay, &bindings)
                .is_empty()
        );
        let plan = purge.plan_for(Action::ResetCategory, Category::Gameplay, &bindings);
        assert_eq!(
            plan,
            vec![Rebind {
                owner: String::new(),
                id: "key.attack".to_owned(),
                key: "key.mouse.left".to_owned(),
                modifiers: 0,
            }]
        );
    }
}

// ---- Slice 0.1.5: real unbind through `set_keybind` (pin 11cd443) ----
//
// Gate (evidence `realunbind-slice-0.1.5/gate-set-keybind.log`): the SDK
// carries `ClientInputClientHost::set_keybind(owner, id, key, modifiers)`
// and `all_keybinds()` (`client_input.rs:52,58`). The engine accepts
// `key.keyboard.unknown` as a valid key explicitly
// (`client_input_reads.rs:181`, the same name vanilla's own unbound
// mappings default to), masks mod-owner modifiers to `0b0111`
// (1 shift, 2 ctrl, 4 alt; vanilla modifiers are always 0), and
// `set_keybind` itself saves the settings and syncs the live bindings
// (`client_input_reads.rs:65-67`), so the game — not this port — owns
// binding persistence. Reset is the same call with each registration's
// `default_key` / `default_modifiers` from the enumeration. The rules
// below decide, over an enumerated binding list, exactly which rebinds
// one action performs; the glue only executes them.

/// The key name that means "unbound" at this pin: the engine's validity
/// check special-cases it, and Controls displays it as "None".
pub const UNBOUND_KEY: &str = "key.keyboard.unknown";

/// The 63 vanilla mapping ids in the pin's `MAPPINGS` table
/// (`horizon-client-input/src/keybinds.rs:9-77` at `ee172b7`; key.socialInteractions
/// was renamed key.otherPlayers and key.repeatRecipeOrTrade was added), in table
/// order. A binding is vanilla exactly when its owner is empty and its id
/// is in this list; Horizon built-ins (`key.emote`, `key.fullbright`, the
/// sort/editor keys) and mod-owned bindings are not.
pub const VANILLA_BINDING_IDS: [&str; 63] = [
    "key.attack",
    "key.use",
    "key.forward",
    "key.left",
    "key.back",
    "key.right",
    "key.jump",
    "key.sneak",
    "key.sprint",
    "key.drop",
    "key.inventory",
    "key.chat",
    "key.playerlist",
    "key.pickItem",
    "key.command",
    "key.friends",
    "key.otherPlayers",
    "key.toggleGui",
    "key.toggleSpectatorShaderEffects",
    "key.screenshot",
    "key.togglePerspective",
    "key.smoothCamera",
    "key.fullscreen",
    "key.spectatorOutlines",
    "key.spectatorHotbar",
    "key.swapOffhand",
    "key.repeatRecipeOrTrade",
    "key.saveToolbarActivator",
    "key.loadToolbarActivator",
    "key.advancements",
    "key.quickActions",
    "key.debug.overlay",
    "key.debug.modifier",
    "key.hotbar.1",
    "key.hotbar.2",
    "key.hotbar.3",
    "key.hotbar.4",
    "key.hotbar.5",
    "key.hotbar.6",
    "key.hotbar.7",
    "key.hotbar.8",
    "key.hotbar.9",
    "key.debug.reloadChunk",
    "key.debug.showHitboxes",
    "key.debug.clearChat",
    "key.debug.crash",
    "key.debug.showChunkBorders",
    "key.debug.showAdvancedTooltips",
    "key.debug.copyRecreateCommand",
    "key.debug.spectate",
    "key.debug.switchGameMode",
    "key.debug.debugOptions",
    "key.debug.focusPause",
    "key.debug.dumpDynamicTextures",
    "key.debug.reloadResourcePacks",
    "key.debug.profiling",
    "key.debug.copyLocation",
    "key.debug.dumpVersion",
    "key.debug.profilingChart",
    "key.debug.fpsCharts",
    "key.debug.networkCharts",
    "key.debug.lightmapTexture",
    "key.debug.improvedTransparency",
];

/// Whether one enumerated binding is a vanilla Minecraft mapping: empty
/// owner (the `set_keybind` convention for Vanilla/Horizon ids) and an id
/// in the vanilla table.
pub fn is_vanilla_binding(owner: &str, id: &str) -> bool {
    owner.is_empty() && VANILLA_BINDING_IDS.contains(&id)
}

/// The Controls category one enumerated binding belongs to. Vanilla and
/// Horizon bindings classify by their id; a mod-owned binding has no
/// declared category the port can read, so it falls in `Misc` — the same
/// rule [`Category::of`] applies to a hook-reported mod mapping.
pub fn binding_category(owner: &str, id: &str) -> Category {
    if owner.is_empty() {
        Category::of(id)
    } else {
        Category::Misc
    }
}

/// One enumerated binding, copied out of the host's `all_keybinds()` so
/// the plan rules stay pure: who owns it, what it is bound to now, what
/// its registration default is, and the category it resolved to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BindingInput {
    /// Owner mod id (`""` for Vanilla/Horizon ids) — the `set_keybind` owner.
    pub owner: String,
    /// Binding id (`key.attack` for vanilla, the registration id for a mod).
    pub id: String,
    /// Currently bound key name.
    pub key: String,
    /// Currently held modifier bitmask (1 shift, 2 ctrl, 4 alt).
    pub modifiers: u32,
    /// The registration's default key name.
    pub default_key: String,
    /// The registration's default modifier bitmask.
    pub default_modifiers: u32,
    /// The category this binding resolved to ([`binding_category`]).
    pub category: Category,
}

/// The parsed representative-binding tokens appended to the status line:
/// one vanilla binding per category under proof, read from the enumerated
/// bindings by empty-owner id (a mod-owned binding with the same id never
/// wins), in the historic `attackkey`/`chatkey` order followed by the
/// creative/spectator/debug representatives of slice 0.1.7 and the
/// movement/inventory/misc representatives of slice 0.1.8 (`key.jump`,
/// `key.inventory`, `key.screenshot`; `key.attack` is gameplay, so
/// `attackkey` never covered movement). A binding the enumeration does
/// not carry reads `-`, never a guessed key.
pub fn status_key_tokens(bindings: &[BindingInput]) -> String {
    let key_of = |id: &str| {
        bindings
            .iter()
            .find(|binding| binding.owner.is_empty() && binding.id == id)
            .map(|binding| binding.key.as_str())
            .unwrap_or("-")
    };
    format!(
        " attackkey={} chatkey={} debugkey={} creativekey={} spectatorkey={} \
         jumpkey={} inventorykey={} screenshotkey={}",
        key_of("key.attack"),
        key_of("key.chat"),
        key_of("key.debug.overlay"),
        key_of("key.saveToolbarActivator"),
        key_of("key.spectatorHotbar"),
        key_of("key.jump"),
        key_of("key.inventory"),
        key_of("key.screenshot"),
    )
}

/// One `set_keybind(owner, id, key, modifiers)` call the glue must make.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Rebind {
    /// Owner mod id (`""` for Vanilla/Horizon ids).
    pub owner: String,
    /// Binding id.
    pub id: String,
    /// Key name to bind (the default on a reset, [`UNBOUND_KEY`] on a purge).
    pub key: String,
    /// Modifier bitmask to bind with.
    pub modifiers: u32,
}

impl Purge {
    /// The real unbinds this state calls for over the enumerated bindings:
    /// every binding the purge rule covers ([`Purge::blocks_binding`])
    /// that is not already unbound, rebound to [`UNBOUND_KEY`] with no
    /// modifiers. An exempt category is never unbound, exactly as the
    /// session guard never blocks it.
    pub fn unbind_plan(&self, bindings: &[BindingInput]) -> Vec<Rebind> {
        bindings
            .iter()
            .filter(|binding| {
                binding.key != UNBOUND_KEY
                    && self.blocks_binding(
                        binding.category,
                        is_vanilla_binding(&binding.owner, &binding.id),
                    )
            })
            .map(|binding| Rebind {
                owner: binding.owner.clone(),
                id: binding.id.clone(),
                key: UNBOUND_KEY.to_owned(),
                modifiers: 0,
            })
            .collect()
    }

    /// The rebinds that restore one category: every enumerated binding in
    /// `category` that no longer sits on its registration default goes
    /// back to `default_key` / `default_modifiers` — the reset route the
    /// engine itself uses when a mod binding returns to its default.
    pub fn reset_plan(&self, category: Category, bindings: &[BindingInput]) -> Vec<Rebind> {
        bindings
            .iter()
            .filter(|binding| {
                binding.category == category
                    && (binding.key != binding.default_key
                        || binding.modifiers != binding.default_modifiers)
            })
            .map(|binding| Rebind {
                owner: binding.owner.clone(),
                id: binding.id.clone(),
                key: binding.default_key.clone(),
                modifiers: binding.default_modifiers,
            })
            .collect()
    }

    /// The rebinds one jar action performs, given the state after
    /// [`Purge::apply`]: a purge unbinds everything the resulting state
    /// still covers; a reset restores its category's defaults.
    pub fn plan_for(
        &self,
        action: Action,
        category: Category,
        bindings: &[BindingInput],
    ) -> Vec<Rebind> {
        match action {
            Action::ResetCategory => self.reset_plan(category, bindings),
            Action::PurgeCategory | Action::PurgeAll | Action::PurgeNonVanilla => {
                self.unbind_plan(bindings)
            }
        }
    }
}

// ---- Slice 0.1.6: category completeness (multiplayer/creative/spectator/debug) ----

#[cfg(test)]
mod categories_tests {
    use super::*;

    fn binding(owner: &str, id: &str, key: &str, default_key: &str) -> BindingInput {
        BindingInput {
            owner: owner.to_owned(),
            id: id.to_owned(),
            key: key.to_owned(),
            modifiers: 0,
            default_key: default_key.to_owned(),
            default_modifiers: 0,
            category: binding_category(owner, id),
        }
    }

    fn unbind(owner: &str, id: &str) -> Rebind {
        Rebind {
            owner: owner.to_owned(),
            id: id.to_owned(),
            key: UNBOUND_KEY.to_owned(),
            modifiers: 0,
        }
    }

    #[test]
    fn category_words_cover_all_eight_controls_categories() {
        for (word, category) in [
            ("movement", Category::Movement),
            ("gameplay", Category::Gameplay),
            ("inventory", Category::Inventory),
            ("misc", Category::Misc),
            ("multiplayer", Category::Multiplayer),
            ("creative", Category::Creative),
            ("spectator", Category::Spectator),
            ("debug", Category::Debug),
        ] {
            assert_eq!(Category::parse(word), Some(category), "{word}");
            assert_eq!(category.as_str(), word);
        }
        assert_eq!(Category::ALL.len(), 8);
    }

    #[test]
    fn multiplayer_ids_classify_as_multiplayer_not_misc() {
        for id in [
            "key.chat",
            "key.playerlist",
            "key.command",
            "key.friends",
            "key.socialInteractions",
            "key.emote",
        ] {
            assert_eq!(Category::of(id), Category::Multiplayer, "{id}");
            assert_eq!(binding_category("", id), Category::Multiplayer, "{id}");
        }
    }

    #[test]
    fn creative_spectator_and_debug_ids_classify_to_their_own_category() {
        assert_eq!(Category::of("key.saveToolbarActivator"), Category::Creative);
        assert_eq!(Category::of("key.loadToolbarActivator"), Category::Creative);
        assert_eq!(Category::of("key.spectatorOutlines"), Category::Spectator);
        assert_eq!(Category::of("key.spectatorHotbar"), Category::Spectator);
        for id in [
            "key.debug.overlay",
            "key.debug.modifier",
            "key.debug.crash",
            "key.debug.fpsCharts",
            "key.debug.improvedTransparency",
        ] {
            assert_eq!(Category::of(id), Category::Debug, "{id}");
        }
    }

    #[test]
    fn misc_is_narrowed_to_the_pins_misc_bindings() {
        for id in [
            "key.toggleGui",
            "key.toggleSpectatorShaderEffects",
            "key.screenshot",
            "key.togglePerspective",
            "key.advancements",
            "key.quickActions",
            "key.fullbright",
        ] {
            assert_eq!(Category::of(id), Category::Misc, "{id}");
        }
        assert_eq!(
            Category::of("key.toggleSpectatorShaderEffects"),
            Category::Misc,
            "the pin table puts the spectator shader toggle in misc, not spectator"
        );
        assert_eq!(Category::of("some.mod.binding"), Category::Misc);
        assert_eq!(binding_category("demo", "chat"), Category::Misc);
    }

    #[test]
    fn multiplayer_purge_unbinds_chat_only_attack_and_movement_stay_bound() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeCategory, Category::Multiplayer);
        assert!(purge.blocks("key.chat"));
        assert!(!purge.blocks("key.attack"));
        assert!(!purge.blocks("key.forward"));
        assert!(!purge.blocks("key.toggleGui"));
        let bindings = vec![
            binding("", "key.attack", "key.mouse.left", "key.mouse.left"),
            binding("", "key.chat", "key.keyboard.t", "key.keyboard.t"),
            binding("", "key.forward", "key.keyboard.w", "key.keyboard.w"),
            binding("", "key.emote", "key.keyboard.b", "key.keyboard.b"),
        ];
        assert_eq!(
            purge.unbind_plan(&bindings),
            vec![unbind("", "key.chat"), unbind("", "key.emote")]
        );
    }

    #[test]
    fn creative_spectator_and_debug_purges_unbind_only_their_category() {
        let bindings = vec![
            binding(
                "",
                "key.saveToolbarActivator",
                "key.keyboard.c",
                "key.keyboard.c",
            ),
            binding(
                "",
                "key.spectatorHotbar",
                "key.mouse.middle",
                "key.mouse.middle",
            ),
            binding(
                "",
                "key.debug.overlay",
                "key.keyboard.f3",
                "key.keyboard.f3",
            ),
            binding("", "key.chat", "key.keyboard.t", "key.keyboard.t"),
        ];
        for (category, id) in [
            (Category::Creative, "key.saveToolbarActivator"),
            (Category::Spectator, "key.spectatorHotbar"),
            (Category::Debug, "key.debug.overlay"),
        ] {
            let mut purge = Purge::new();
            purge.apply(Action::PurgeCategory, category);
            assert_eq!(
                purge.unbind_plan(&bindings),
                vec![unbind("", id)],
                "{category:?} must unbind only its own bindings"
            );
            assert!(purge.blocks(id), "{category:?} must block {id}");
            assert!(!purge.blocks("key.chat"), "{category:?} leaked into chat");
        }
    }

    #[test]
    fn misc_purge_no_longer_swallows_the_folded_categories() {
        let mut purge = Purge::new();
        purge.apply(Action::PurgeCategory, Category::Misc);
        assert!(purge.blocks("key.toggleGui"));
        assert!(!purge.blocks("key.chat"));
        assert!(!purge.blocks("key.saveToolbarActivator"));
        assert!(!purge.blocks("key.spectatorHotbar"));
        assert!(!purge.blocks("key.debug.overlay"));
        let bindings = vec![
            binding("", "key.toggleGui", "key.keyboard.f1", "key.keyboard.f1"),
            binding("", "key.chat", "key.keyboard.t", "key.keyboard.t"),
            binding(
                "",
                "key.debug.overlay",
                "key.keyboard.f3",
                "key.keyboard.f3",
            ),
        ];
        assert_eq!(
            purge.unbind_plan(&bindings),
            vec![unbind("", "key.toggleGui")]
        );
    }

    #[test]
    fn reset_multiplayer_restores_the_chat_default() {
        let bindings = vec![
            binding("", "key.chat", UNBOUND_KEY, "key.keyboard.t"),
            binding("", "key.attack", UNBOUND_KEY, "key.mouse.left"),
        ];
        let purge = Purge::new();
        assert_eq!(
            purge.reset_plan(Category::Multiplayer, &bindings),
            vec![Rebind {
                owner: String::new(),
                id: "key.chat".to_owned(),
                key: "key.keyboard.t".to_owned(),
                modifiers: 0,
            }]
        );
    }

    #[test]
    fn selecting_a_new_category_widget_does_not_purge() {
        for (word, category) in [
            ("multiplayer", Category::Multiplayer),
            ("creative", Category::Creative),
            ("spectator", Category::Spectator),
            ("debug", Category::Debug),
        ] {
            let mut purge = Purge::new();
            assert!(purge.select_category_widget(word), "{word}");
            assert_eq!(purge.category(), category);
            let line = purge.status_line();
            assert!(line.contains("purged=-"), "{line}");
            assert!(line.contains(&format!("category={word}")), "{line}");
        }
    }

    #[test]
    fn a_legacy_misc_purge_expands_to_the_categories_it_covered() {
        let legacy = "# KeybindsPurger state, written by the mod. Delete it to start fresh.\n\
                      all = false\npurged = [\"misc\"]\nnon_vanilla = false\nexempt = []\ncategory = \"misc\"\n";
        let purge = Purge::from_config(legacy).expect("a 0.1.5 state must parse");
        assert_eq!(purge.category(), Category::Misc);
        for id in [
            "key.toggleGui",
            "key.chat",
            "key.saveToolbarActivator",
            "key.spectatorHotbar",
            "key.debug.overlay",
        ] {
            assert!(purge.blocks(id), "legacy misc must still cover {id}");
        }
        assert!(!purge.blocks("key.attack"));
        // The migrated state writes the schema marker and the literal
        // expanded set, so a second read cannot expand it again.
        let text = purge.to_config();
        assert!(text.contains("category_schema = 2"), "{text}");
        assert!(text.contains("\"multiplayer\""), "{text}");
        let back = Purge::from_config(&text).expect("the migrated state must parse");
        assert_eq!(back, purge);
    }

    #[test]
    fn a_legacy_misc_exemption_expands_and_stays_exempt() {
        let legacy = "all = true\npurged = []\nnon_vanilla = false\nexempt = [\"misc\"]\ncategory = \"movement\"\n";
        let purge = Purge::from_config(legacy).expect("a 0.1.5 state must parse");
        assert!(!purge.blocks("key.chat"), "legacy exempt misc covered chat");
        assert!(!purge.blocks("key.debug.overlay"));
        assert!(!purge.blocks("key.toggleGui"));
        assert!(
            purge.blocks("key.attack"),
            "purge-all must still cover gameplay"
        );
    }

    #[test]
    fn a_schema2_misc_purge_reads_literally_without_expansion() {
        let text = "category_schema = 2\nall = false\npurged = [\"misc\"]\nnon_vanilla = false\nexempt = []\ncategory = \"misc\"\n";
        let purge = Purge::from_config(text).expect("a schema-2 state must parse");
        assert!(purge.blocks("key.toggleGui"));
        assert!(
            !purge.blocks("key.chat"),
            "schema-2 misc must not swallow chat"
        );
        assert!(!purge.blocks("key.debug.overlay"));
    }

    #[test]
    fn a_legacy_state_without_misc_is_unchanged_by_migration() {
        let legacy = "all = false\npurged = [\"gameplay\"]\nnon_vanilla = false\nexempt = []\ncategory = \"gameplay\"\n";
        let purge = Purge::from_config(legacy).expect("a 0.1.5 state must parse");
        assert!(purge.blocks("key.attack"));
        assert!(!purge.blocks("key.chat"));
        assert_eq!(purge.category(), Category::Gameplay);
    }
}

// ---- Slice 0.1.7: parsed representative tokens for creative/spectator/debug ----

#[cfg(test)]
mod catpurge_token_tests {
    use super::*;

    fn binding(owner: &str, id: &str, key: &str) -> BindingInput {
        BindingInput {
            owner: owner.to_owned(),
            id: id.to_owned(),
            key: key.to_owned(),
            modifiers: 0,
            default_key: key.to_owned(),
            default_modifiers: 0,
            category: binding_category(owner, id),
        }
    }

    fn representatives() -> Vec<BindingInput> {
        vec![
            binding("", "key.attack", "key.mouse.left"),
            binding("", "key.chat", "key.keyboard.t"),
            binding("", "key.debug.overlay", "key.keyboard.f3"),
            binding("", "key.saveToolbarActivator", "key.keyboard.c"),
            binding("", "key.spectatorHotbar", "key.mouse.middle"),
            binding("", "key.jump", "key.keyboard.space"),
            binding("", "key.inventory", "key.keyboard.e"),
            binding("", "key.screenshot", "key.keyboard.f2"),
        ]
    }

    #[test]
    fn status_tokens_carry_the_pin_defaults_for_each_representative() {
        // Defaults from the pin table (`keybinds.rs` at 11cd443): debug
        // overlay F3 (line 44), creative toolbar activator C (40), spectator
        // hotbar middle mouse (38), jump space (16, movement), inventory E
        // (20), screenshot F2 (33, misc); `key.attack` is gameplay (10), so
        // `attackkey` never covered the movement leg. A mod-owned binding
        // with the same id must not win.
        let mut bindings = representatives();
        bindings.push(binding("demo", "key.debug.overlay", "key.keyboard.9"));
        assert_eq!(
            status_key_tokens(&bindings),
            " attackkey=key.mouse.left chatkey=key.keyboard.t \
             debugkey=key.keyboard.f3 creativekey=key.keyboard.c \
             spectatorkey=key.mouse.middle jumpkey=key.keyboard.space \
             inventorykey=key.keyboard.e screenshotkey=key.keyboard.f2"
        );
    }

    #[test]
    fn status_tokens_read_unknown_for_a_purged_representative() {
        let mut bindings = representatives();
        for binding in &mut bindings {
            if binding.id == "key.debug.overlay" {
                binding.key = UNBOUND_KEY.to_owned();
            }
        }
        let tokens = status_key_tokens(&bindings);
        assert!(tokens.contains("debugkey=key.keyboard.unknown"), "{tokens}");
        assert!(tokens.contains("attackkey=key.mouse.left"), "{tokens}");
        assert!(tokens.contains("chatkey=key.keyboard.t"), "{tokens}");
        assert!(tokens.contains("jumpkey=key.keyboard.space"), "{tokens}");
    }

    #[test]
    fn status_tokens_fall_back_to_dash_when_a_binding_is_absent() {
        assert_eq!(
            status_key_tokens(&[]),
            " attackkey=- chatkey=- debugkey=- creativekey=- spectatorkey=- \
             jumpkey=- inventorykey=- screenshotkey=-"
        );
    }

    #[test]
    fn movement_inventory_and_misc_purges_unbind_only_their_representative() {
        // Pin defaults: jump space (movement), inventory E, screenshot F2
        // (misc). Fullbright is not a representative: its pin default is
        // already `key.keyboard.unknown` (`keybinds.rs:89`).
        let bindings = representatives();
        for (category, id) in [
            (Category::Movement, "key.jump"),
            (Category::Inventory, "key.inventory"),
            (Category::Misc, "key.screenshot"),
        ] {
            let mut purge = Purge::new();
            purge.apply(Action::PurgeCategory, category);
            let plan = purge.unbind_plan(&bindings);
            assert_eq!(
                plan,
                vec![Rebind {
                    owner: String::new(),
                    id: id.to_owned(),
                    key: UNBOUND_KEY.to_owned(),
                    modifiers: 0,
                }],
                "{category:?} must unbind only {id}"
            );
            assert!(purge.blocks(id), "{category:?} must block {id}");
            assert!(
                !purge.blocks("key.attack"),
                "{category:?} leaked into attack"
            );
            assert!(!purge.blocks("key.chat"), "{category:?} leaked into chat");
            assert!(
                !purge.blocks("key.debug.overlay"),
                "{category:?} leaked into debug"
            );
        }
    }
}
