module soulidity_scene_engine::registry;

use std::type_name;
use sui::event;
use sui::table::{Self as table, Table};

const VERSION: u64 = 1;
const MAX_HASH_BYTES: u64 = 64;
const MAX_TEXT_BYTES: u64 = 128;
const MAX_TURNS: u64 = 64;
const MAX_EVENTS: u64 = 256;
const MAX_TURN_TIMEOUT_MS: u64 = 604_800_000;
const MAX_ITEMS: u8 = 4;
const MAX_INJURIES: u8 = 1;
const MAX_BPS: u16 = 10_000;

const ERegistryPaused: u64 = 0;
const ERegistryAdminMismatch: u64 = 1;
const ESceneAdminMismatch: u64 = 2;
const EScenePaused: u64 = 3;
const EInvalidVersion: u64 = 4;
const EInvalidLimits: u64 = 6;
const EInvalidHash: u64 = 7;
const EInvalidText: u64 = 8;
const EInvalidFees: u64 = 9;
const EVersionNotRegistered: u64 = 10;
const ETemplateCapMismatch: u64 = 11;
const ETemplatePaused: u64 = 12;
const EProfileAlreadyExists: u64 = 13;
const EProfileMissing: u64 = 14;

public struct REGISTRY has drop {}

public struct SceneRegistry has key, store {
    id: UID,
    version: u64,
    admin: address,
    paused_new_runs: bool,
    scene_count: u64,
    version_count: u64,
    versions: Table<ID, bool>,
    profiles: Table<ID, ID>,
}

public struct RegistryAdminCap has key, store {
    id: UID,
    registry_id: ID,
}

public struct SceneRoot has key, store {
    id: UID,
    registry_id: ID,
    creator: address,
    treasury_recipient: address,
    latest_version: u64,
    latest_version_id: Option<ID>,
    paused: bool,
}

public struct SceneAdminCap has key, store {
    id: UID,
    scene_root_id: ID,
}

/// Generic capability binding a SceneVersion to an external template witness.
/// Every rules-changing runtime API also consumes a witness value `T`.
/// Since only the defining template module can construct `T`, a shared cap
/// cannot be used to bypass that module's frozen rules.
public struct SceneTemplateCap<phantom T: drop> has key, store {
    id: UID,
    scene_root_id: ID,
    scene_version_id: ID,
    rule_package: address,
    template_id: ID,
    paused: bool,
}

public struct VersionConfig has drop, store {
    template_id: ID,
    rules_version: u64,
    manifest_id: ID,
    content_hash: vector<u8>,
    min_runtime_version: u64,
    min_visual_level: u8,
    max_turns: u64,
    turn_timeout_ms: u64,
    entry_fee: u64,
    max_loss: u64,
    max_reward_per_run: u64,
    max_events: u64,
    max_items: u8,
    max_injuries: u8,
    max_damage_per_turn: u64,
    outcome_schema: vector<u8>,
    namespace: vector<u8>,
    creator_bps: u16,
    protocol_bps: u16,
    vault_bps: u16,
    visibility: u8,
}

/// Immutable once created: there are deliberately no mutation functions.
/// Production publication freezes the object.
public struct SceneVersion has key, store {
    id: UID,
    scene_root_id: ID,
    version: u64,
    rule_package: address,
    template_type: vector<u8>,
    template_id: ID,
    rules_version: u64,
    manifest_id: ID,
    content_hash: vector<u8>,
    min_runtime_version: u64,
    min_visual_level: u8,
    max_turns: u64,
    turn_timeout_ms: u64,
    entry_fee: u64,
    max_loss: u64,
    max_reward_per_run: u64,
    max_events: u64,
    max_items: u8,
    max_injuries: u8,
    max_damage_per_turn: u64,
    outcome_schema: vector<u8>,
    namespace: vector<u8>,
    creator_bps: u16,
    protocol_bps: u16,
    vault_bps: u16,
    visibility: u8,
}

public struct RegistryCreated has copy, drop {
    registry_id: ID,
    admin: address,
}

public struct RegistryPauseChanged has copy, drop {
    registry_id: ID,
    paused: bool,
}

public struct SceneCreated has copy, drop {
    registry_id: ID,
    scene_root_id: ID,
    creator: address,
    treasury_recipient: address,
}

public struct ScenePauseChanged has copy, drop {
    scene_root_id: ID,
    paused: bool,
}

public struct SceneVersionPublished has copy, drop {
    scene_root_id: ID,
    scene_version_id: ID,
    version: u64,
    rule_package: address,
    template_id: ID,
    rules_version: u64,
}

public struct TemplatePauseChanged has copy, drop {
    scene_version_id: ID,
    paused: bool,
}

fun init(otw: REGISTRY, ctx: &mut TxContext) {
    let admin = ctx.sender();
    let registry = SceneRegistry {
        id: object::new(ctx),
        version: VERSION,
        admin,
        paused_new_runs: false,
        scene_count: 0,
        version_count: 0,
        versions: table::new(ctx),
        profiles: table::new(ctx),
    };
    let registry_id = object::id(&registry);
    let cap = RegistryAdminCap {
        id: object::new(ctx),
        registry_id,
    };
    transfer::share_object(registry);
    transfer::public_transfer(cap, admin);
    event::emit(RegistryCreated { registry_id, admin });
    let _ = otw;
}

public fun protocol_version(): u64 {
    VERSION
}

public fun new_version_config(
    template_id: ID,
    rules_version: u64,
    manifest_id: ID,
    content_hash: vector<u8>,
    min_runtime_version: u64,
    min_visual_level: u8,
    max_turns: u64,
    turn_timeout_ms: u64,
    entry_fee: u64,
    max_loss: u64,
    max_reward_per_run: u64,
    max_events: u64,
    max_items: u8,
    max_injuries: u8,
    max_damage_per_turn: u64,
    outcome_schema: vector<u8>,
    namespace: vector<u8>,
    creator_bps: u16,
    protocol_bps: u16,
    vault_bps: u16,
    visibility: u8,
): VersionConfig {
    assert!(content_hash.length() > 0 && content_hash.length() <= MAX_HASH_BYTES, EInvalidHash);
    assert!(
        outcome_schema.length() > 0 && outcome_schema.length() <= MAX_TEXT_BYTES,
        EInvalidText,
    );
    assert!(namespace.length() > 0 && namespace.length() <= MAX_TEXT_BYTES, EInvalidText);
    assert!(
        max_turns > 0
            && max_turns <= MAX_TURNS
            && turn_timeout_ms > 0
            && turn_timeout_ms <= MAX_TURN_TIMEOUT_MS
            && max_events > 0
            && max_events <= MAX_EVENTS
            && max_items <= MAX_ITEMS
            && max_injuries <= MAX_INJURIES
            && max_damage_per_turn > 0,
        EInvalidLimits,
    );
    assert!(
        (creator_bps as u64) + (protocol_bps as u64) + (vault_bps as u64) == (MAX_BPS as u64),
        EInvalidFees,
    );
    VersionConfig {
        template_id,
        rules_version,
        manifest_id,
        content_hash,
        min_runtime_version,
        min_visual_level,
        max_turns,
        turn_timeout_ms,
        entry_fee,
        max_loss,
        max_reward_per_run,
        max_events,
        max_items,
        max_injuries,
        max_damage_per_turn,
        outcome_schema,
        namespace,
        creator_bps,
        protocol_bps,
        vault_bps,
        visibility,
    }
}

/// Permissionless Scene creation. Registry governance can pause new supply,
/// but cannot mutate an existing version.
public fun new_scene(
    registry: &mut SceneRegistry,
    treasury_recipient: address,
    ctx: &mut TxContext,
): (SceneRoot, SceneAdminCap) {
    assert!(!registry.paused_new_runs, ERegistryPaused);
    let creator = ctx.sender();
    let root = SceneRoot {
        id: object::new(ctx),
        registry_id: object::id(registry),
        creator,
        treasury_recipient,
        latest_version: 0,
        latest_version_id: option::none(),
        paused: false,
    };
    let scene_root_id = object::id(&root);
    let cap = SceneAdminCap {
        id: object::new(ctx),
        scene_root_id,
    };
    registry.scene_count = registry.scene_count + 1;
    event::emit(SceneCreated {
        registry_id: object::id(registry),
        scene_root_id,
        creator,
        treasury_recipient,
    });
    (root, cap)
}

/// Wallet-callable facade that creates the shared SceneRoot and transfers its
/// admin capability atomically.
#[allow(lint(share_owned), lint(self_transfer))]
public fun create_scene(
    registry: &mut SceneRegistry,
    treasury_recipient: address,
    ctx: &mut TxContext,
) {
    let (root, cap) = new_scene(registry, treasury_recipient, ctx);
    transfer::public_share_object(root);
    transfer::public_transfer(cap, ctx.sender());
}

public fun publish_version<T: drop>(
    _witness: T,
    registry: &mut SceneRegistry,
    root: &mut SceneRoot,
    admin_cap: &SceneAdminCap,
    config: VersionConfig,
    ctx: &mut TxContext,
): (SceneVersion, SceneTemplateCap<T>) {
    assert!(!registry.paused_new_runs, ERegistryPaused);
    assert!(!root.paused, EScenePaused);
    assert!(root.registry_id == object::id(registry), ERegistryAdminMismatch);
    assert!(admin_cap.scene_root_id == object::id(root), ESceneAdminMismatch);
    assert!(ctx.sender() == root.creator, ESceneAdminMismatch);

    let rule_package = type_name::original_id<T>();
    let template_type = type_name::with_original_ids<T>().into_string().into_bytes();
    let VersionConfig {
        template_id,
        rules_version,
        manifest_id,
        content_hash,
        min_runtime_version,
        min_visual_level,
        max_turns,
        turn_timeout_ms,
        entry_fee,
        max_loss,
        max_reward_per_run,
        max_events,
        max_items,
        max_injuries,
        max_damage_per_turn,
        outcome_schema,
        namespace,
        creator_bps,
        protocol_bps,
        vault_bps,
        visibility,
    } = config;
    let version_number = root.latest_version + 1;
    let version = SceneVersion {
        id: object::new(ctx),
        scene_root_id: object::id(root),
        version: version_number,
        rule_package,
        template_type,
        template_id,
        rules_version,
        manifest_id,
        content_hash,
        min_runtime_version,
        min_visual_level,
        max_turns,
        turn_timeout_ms,
        entry_fee,
        max_loss,
        max_reward_per_run,
        max_events,
        max_items,
        max_injuries,
        max_damage_per_turn,
        outcome_schema,
        namespace,
        creator_bps,
        protocol_bps,
        vault_bps,
        visibility,
    };
    let scene_version_id = object::id(&version);
    let template_cap = SceneTemplateCap<T> {
        id: object::new(ctx),
        scene_root_id: object::id(root),
        scene_version_id,
        rule_package,
        template_id,
        paused: false,
    };
    root.latest_version = version_number;
    root.latest_version_id = option::some(scene_version_id);
    registry.versions.add(scene_version_id, true);
    registry.version_count = registry.version_count + 1;
    event::emit(SceneVersionPublished {
        scene_root_id: object::id(root),
        scene_version_id,
        version: version_number,
        rule_package,
        template_id,
        rules_version,
    });
    (version, template_cap)
}

/// Atomic publication facade for external template modules. The template
/// wrapper constructs `T`, calls this function, and neither object can be
/// accidentally left address-owned between transactions.
#[allow(lint(share_owned))]
public fun publish_version_shared<T: drop>(
    witness: T,
    registry: &mut SceneRegistry,
    root: &mut SceneRoot,
    admin_cap: &SceneAdminCap,
    config: VersionConfig,
    ctx: &mut TxContext,
) {
    let (version, template_cap) =
        publish_version(witness, registry, root, admin_cap, config, ctx);
    transfer::public_freeze_object(version);
    transfer::public_share_object(template_cap);
}

public fun freeze_version(version: SceneVersion) {
    transfer::public_freeze_object(version)
}

/// Must be called in the same PTB that created `cap`.
#[allow(lint(share_owned))]
public fun share_template_cap<T: drop>(cap: SceneTemplateCap<T>) {
    transfer::public_share_object(cap)
}

/// Must be called in the same PTB that created `root`.
#[allow(lint(share_owned))]
public fun share_scene(root: SceneRoot) {
    transfer::public_share_object(root)
}

public fun share_admin_cap(cap: SceneAdminCap, recipient: address) {
    transfer::public_transfer(cap, recipient)
}

public fun set_registry_paused(
    registry: &mut SceneRegistry,
    cap: &RegistryAdminCap,
    paused: bool,
    ctx: &TxContext,
) {
    assert!(cap.registry_id == object::id(registry), ERegistryAdminMismatch);
    assert!(ctx.sender() == registry.admin, ERegistryAdminMismatch);
    registry.paused_new_runs = paused;
    event::emit(RegistryPauseChanged {
        registry_id: object::id(registry),
        paused,
    });
}

public fun set_scene_paused(
    root: &mut SceneRoot,
    cap: &SceneAdminCap,
    paused: bool,
    ctx: &TxContext,
) {
    assert!(cap.scene_root_id == object::id(root), ESceneAdminMismatch);
    assert!(ctx.sender() == root.creator, ESceneAdminMismatch);
    root.paused = paused;
    event::emit(ScenePauseChanged {
        scene_root_id: object::id(root),
        paused,
    });
}

public fun set_template_paused<T: drop>(
    root: &SceneRoot,
    admin_cap: &SceneAdminCap,
    template_cap: &mut SceneTemplateCap<T>,
    paused: bool,
    ctx: &TxContext,
) {
    assert!(admin_cap.scene_root_id == object::id(root), ESceneAdminMismatch);
    assert!(template_cap.scene_root_id == object::id(root), ETemplateCapMismatch);
    assert!(ctx.sender() == root.creator, ESceneAdminMismatch);
    template_cap.paused = paused;
    event::emit(TemplatePauseChanged {
        scene_version_id: template_cap.scene_version_id,
        paused,
    });
}

public fun assert_new_run_allowed<T: drop>(
    registry: &SceneRegistry,
    root: &SceneRoot,
    version: &SceneVersion,
    cap: &SceneTemplateCap<T>,
) {
    assert!(!registry.paused_new_runs, ERegistryPaused);
    assert!(!root.paused, EScenePaused);
    assert!(root.registry_id == object::id(registry), ERegistryAdminMismatch);
    assert!(version.scene_root_id == object::id(root), EInvalidVersion);
    assert!(registry.versions.contains(object::id(version)), EVersionNotRegistered);
    assert_template_cap(cap, version);
}

/// Entry gate for creating a new Run. A paused template accepts no new Runs.
public fun assert_template_cap<T: drop>(cap: &SceneTemplateCap<T>, version: &SceneVersion) {
    assert!(!cap.paused, ETemplatePaused);
    assert_template_identity(cap, version);
}

/// Stable identity check for a Run that already exists. A creator may pause
/// new entries, but cannot use a later pause to trap an active player after
/// escrow or a random result has committed.
public fun assert_template_identity<T: drop>(
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
) {
    assert!(
        cap.scene_version_id == object::id(version)
            && cap.scene_root_id == version.scene_root_id
            && cap.rule_package == version.rule_package
            && cap.template_id == version.template_id
            && type_name::original_id<T>() == version.rule_package,
        ETemplateCapMismatch,
    );
}

public(package) fun register_profile(
    registry: &mut SceneRegistry,
    soul_id: ID,
    profile_id: ID,
) {
    assert!(!registry.profiles.contains(soul_id), EProfileAlreadyExists);
    registry.profiles.add(soul_id, profile_id);
}

public fun assert_profile_registered(registry: &SceneRegistry, soul_id: ID, profile_id: ID) {
    assert!(registry.profiles.contains(soul_id), EProfileMissing);
    assert!(*registry.profiles.borrow(soul_id) == profile_id, EProfileMissing);
}

// -- Stable getters used by indexers and external game packages --

public fun registry_id(self: &SceneRegistry): ID { object::id(self) }
public fun registry_paused(self: &SceneRegistry): bool { self.paused_new_runs }
public fun registry_scene_count(self: &SceneRegistry): u64 { self.scene_count }
public fun registry_version_count(self: &SceneRegistry): u64 { self.version_count }
public fun scene_root_id(self: &SceneRoot): ID { object::id(self) }
public fun scene_admin_root_id(self: &SceneAdminCap): ID { self.scene_root_id }
public fun scene_creator(self: &SceneRoot): address { self.creator }
public fun scene_treasury_recipient(self: &SceneRoot): address { self.treasury_recipient }
public fun scene_latest_version(self: &SceneRoot): u64 { self.latest_version }
public fun scene_latest_version_id(self: &SceneRoot): &Option<ID> { &self.latest_version_id }
public fun scene_paused(self: &SceneRoot): bool { self.paused }
public fun version_id(self: &SceneVersion): ID { object::id(self) }
public fun version_scene_root_id(self: &SceneVersion): ID { self.scene_root_id }
public fun version_number(self: &SceneVersion): u64 { self.version }
public fun version_rule_package(self: &SceneVersion): address { self.rule_package }
public fun version_template_type(self: &SceneVersion): &vector<u8> { &self.template_type }
public fun version_template_id(self: &SceneVersion): ID { self.template_id }
public fun version_rules_version(self: &SceneVersion): u64 { self.rules_version }
public fun version_manifest_id(self: &SceneVersion): ID { self.manifest_id }
public fun version_content_hash(self: &SceneVersion): &vector<u8> { &self.content_hash }
public fun version_min_runtime(self: &SceneVersion): u64 { self.min_runtime_version }
public fun version_min_visual_level(self: &SceneVersion): u8 { self.min_visual_level }
public fun version_max_turns(self: &SceneVersion): u64 { self.max_turns }
public fun version_turn_timeout_ms(self: &SceneVersion): u64 { self.turn_timeout_ms }
public fun version_entry_fee(self: &SceneVersion): u64 { self.entry_fee }
public fun version_max_loss(self: &SceneVersion): u64 { self.max_loss }
public fun version_max_reward(self: &SceneVersion): u64 { self.max_reward_per_run }
public fun version_max_events(self: &SceneVersion): u64 { self.max_events }
public fun version_max_items(self: &SceneVersion): u8 { self.max_items }
public fun version_max_injuries(self: &SceneVersion): u8 { self.max_injuries }
public fun version_max_damage_per_turn(self: &SceneVersion): u64 { self.max_damage_per_turn }
public fun version_outcome_schema(self: &SceneVersion): &vector<u8> { &self.outcome_schema }
public fun version_namespace(self: &SceneVersion): &vector<u8> { &self.namespace }
public fun version_creator_bps(self: &SceneVersion): u16 { self.creator_bps }
public fun version_protocol_bps(self: &SceneVersion): u16 { self.protocol_bps }
public fun version_vault_bps(self: &SceneVersion): u16 { self.vault_bps }
public fun version_visibility(self: &SceneVersion): u8 { self.visibility }
public fun template_scene_version_id<T: drop>(self: &SceneTemplateCap<T>): ID { self.scene_version_id }
public fun template_scene_root_id<T: drop>(self: &SceneTemplateCap<T>): ID { self.scene_root_id }
public fun template_rule_package<T: drop>(self: &SceneTemplateCap<T>): address { self.rule_package }
public fun template_id<T: drop>(self: &SceneTemplateCap<T>): ID { self.template_id }
public fun template_paused<T: drop>(self: &SceneTemplateCap<T>): bool { self.paused }

#[test_only]
public fun new_registry_for_testing(admin: address, ctx: &mut TxContext): (SceneRegistry, RegistryAdminCap) {
    let registry = SceneRegistry {
        id: object::new(ctx),
        version: VERSION,
        admin,
        paused_new_runs: false,
        scene_count: 0,
        version_count: 0,
        versions: table::new(ctx),
        profiles: table::new(ctx),
    };
    let cap = RegistryAdminCap {
        id: object::new(ctx),
        registry_id: object::id(&registry),
    };
    (registry, cap)
}

#[test_only]
public fun destroy_registry_for_testing(registry: SceneRegistry) {
    let SceneRegistry {
        id,
        version: _,
        admin: _,
        paused_new_runs: _,
        scene_count: _,
        version_count: _,
        versions,
        profiles,
    } = registry;
    table::drop(versions);
    table::drop(profiles);
    id.delete();
}

#[test_only]
public fun destroy_registry_cap_for_testing(cap: RegistryAdminCap) {
    let RegistryAdminCap { id, registry_id: _ } = cap;
    id.delete();
}

#[test_only]
public fun destroy_scene_for_testing(root: SceneRoot) {
    let SceneRoot {
        id,
        registry_id: _,
        creator: _,
        treasury_recipient: _,
        latest_version: _,
        latest_version_id: _,
        paused: _,
    } = root;
    id.delete();
}

#[test_only]
public fun destroy_scene_admin_for_testing(cap: SceneAdminCap) {
    let SceneAdminCap { id, scene_root_id: _ } = cap;
    id.delete();
}

#[test_only]
public fun destroy_version_for_testing(version: SceneVersion) {
    let SceneVersion {
        id,
        scene_root_id: _,
        version: _,
        rule_package: _,
        template_type: _,
        template_id: _,
        rules_version: _,
        manifest_id: _,
        content_hash: _,
        min_runtime_version: _,
        min_visual_level: _,
        max_turns: _,
        turn_timeout_ms: _,
        entry_fee: _,
        max_loss: _,
        max_reward_per_run: _,
        max_events: _,
        max_items: _,
        max_injuries: _,
        max_damage_per_turn: _,
        outcome_schema: _,
        namespace: _,
        creator_bps: _,
        protocol_bps: _,
        vault_bps: _,
        visibility: _,
    } = version;
    id.delete();
}

#[test_only]
public fun destroy_template_cap_for_testing<T: drop>(cap: SceneTemplateCap<T>) {
    let SceneTemplateCap<T> {
        id,
        scene_root_id: _,
        scene_version_id: _,
        rule_package: _,
        template_id: _,
        paused: _,
    } = cap;
    id.delete();
}
