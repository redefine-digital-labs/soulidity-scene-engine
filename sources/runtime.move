module infinite_flow_engine::runtime;

use soulidity::soul::{Self as soul, SoulState};
use infinite_flow_engine::registry::{
    Self as registry,
    SceneAdminCap,
    SceneRegistry,
    SceneRoot,
    SceneTemplateCap,
    SceneVersion,
};
use sui::balance::{Self as balance, Balance};
use sui::clock::{Self as clock, Clock};
use sui::coin::{Self as coin, Coin};
use sui::event;
use sui::hash;
use sui::random::{Self as random, Random, RandomGenerator};
use sui::sui::SUI;

const VERSION: u64 = 1;
const MAX_BLOB_BYTES: u64 = 256;
const MAX_SUMMARY_BYTES: u64 = 96;
const MAX_HP: u64 = 100;
const MAX_RESOURCE: u64 = 1_000;
const MAX_ATTRIBUTE_SCORE: u64 = 1_000_000_000;
const MAX_INJURY_DURATION_MS: u64 = 604_800_000;
const RANDOM_NONE: u8 = 0;
const RANDOM_NATIVE_SUI: u8 = 1;

const PHASE_LOBBY: u8 = 0;
const PHASE_LOCKED: u8 = 1;
const PHASE_CHOOSE_ROUTE: u8 = 2;
const PHASE_SUBMIT_ACTIONS: u8 = 3;
const PHASE_RESOLVE_TURN: u8 = 4;
const PHASE_ENCOUNTER_RESULT: u8 = 5;
const PHASE_CONTINUE_OR_RETREAT: u8 = 6;
const PHASE_FINALIZED: u8 = 7;
const PHASE_ABORTED: u8 = 8;

const FINAL_STATE_SUCCESS: u8 = 0;
const FINAL_STATE_RETREATED: u8 = 1;
const FINAL_STATE_DEFEAT: u8 = 2;
const FINAL_STATE_TIMEOUT: u8 = 3;
const FINAL_STATE_OWNERSHIP_CHANGED: u8 = 4;

const ABORT_REASON_TIMEOUT: u8 = 1;
const ABORT_REASON_OWNERSHIP_CHANGED: u8 = 2;

const ENotSoulOwner: u64 = 100;
const ESoulMismatch: u64 = 101;
const EOwnershipEpochChanged: u64 = 102;
const EProfileMismatch: u64 = 103;
const EInvalidPolicy: u64 = 104;
const EInvalidSnapshot: u64 = 105;
const EWrongPhase: u64 = 106;
const EAlreadyFinalized: u64 = 107;
const EDeadlinePassed: u64 = 108;
const EDeadlineNotPassed: u64 = 109;
const EEventLimit: u64 = 110;
const ESummaryTooLarge: u64 = 111;
const EInvalidAction: u64 = 112;
const EInvalidRandomBounds: u64 = 113;
const EInvalidDamage: u64 = 114;
const EMaxTurns: u64 = 115;
const EOutcomePolicyExceeded: u64 = 116;
const EVaultMismatch: u64 = 117;
const EVaultUnderfunded: u64 = 118;
const ETreasuryMismatch: u64 = 119;
const EEscrowUnderfunded: u64 = 120;
const EOwnershipUnchanged: u64 = 121;
const EInvalidFinalState: u64 = 122;
const EInjuryMismatch: u64 = 123;
const EInjuryNotRecovered: u64 = 124;
const EProfileAlreadyInjured: u64 = 125;
const EVersionMismatch: u64 = 126;
const ERandomNotResolved: u64 = 127;
const ERandomMustCommitFirst: u64 = 128;
const EProfileHasActiveRun: u64 = 129;
const EActiveRunMismatch: u64 = 130;
const ERandomAlreadySettled: u64 = 131;
const ERandomSettlementPending: u64 = 132;

public struct SoulPlayProfile has key, store {
    id: UID,
    version: u64,
    soul_id: ID,
    created_ownership_epoch: u64,
    last_ownership_epoch: u64,
    season: u64,
    completed_runs: u64,
    failed_runs: u64,
    aborted_runs: u64,
    committed_abandons: u64,
    attribute_score: u64,
    active_run_id: Option<ID>,
    latest_receipt_id: Option<ID>,
    latest_outcome_id: Option<ID>,
    active_injury_id: Option<ID>,
}

public struct OutcomePolicy has drop, store {
    namespace: vector<u8>,
    max_attribute_gain: u64,
    max_attribute_loss: u64,
    max_asset_loss: u64,
    abandon_loss: u64,
    max_reward: u64,
    max_injury_severity: u8,
    allow_shared_memory: bool,
    public_summary: bool,
}

public struct RunAvatarSnapshot has drop, store {
    run_id: ID,
    soul_id: ID,
    owner_at_entry: address,
    ownership_epoch: u64,
    visual_mode: u8,
    image_ref: vector<u8>,
    maker_id: Option<ID>,
    maker_version_id: Option<ID>,
    manifest_id: Option<ID>,
    recipe_hash: vector<u8>,
    projection_hash: vector<u8>,
    visual_use_grant_id: Option<ID>,
    loadout_hash: vector<u8>,
}

/// Rule inputs and both possible state values are frozen before native
/// randomness is requested. Tx A never branches on the generated roll.
public struct LockedRandomSpec has drop, store {
    success_threshold: u64,
    hp_if_failure: u64,
    resource_if_success: u64,
}

public struct SoloRun has key, store {
    id: UID,
    version: u64,
    scene_root_id: ID,
    scene_version_id: ID,
    rule_package: address,
    template_id: ID,
    profile_id: ID,
    reward_vault_id: ID,
    treasury_id: ID,
    soul_id: ID,
    owner_at_entry: address,
    ownership_epoch: u64,
    escrow_provider: address,
    phase: u8,
    turn: u64,
    created_at_ms: u64,
    deadline_ms: u64,
    turn_timeout_ms: u64,
    max_turns: u64,
    max_events: u64,
    max_damage_per_turn: u64,
    event_count: u64,
    action_digest: vector<u8>,
    route: Option<u8>,
    pending_action: Option<u8>,
    last_roll: Option<u64>,
    random_tx_digest: Option<vector<u8>>,
    locked_random_spec: Option<LockedRandomSpec>,
    has_committed_draw: bool,
    hp: u64,
    resource: u64,
    escrow: Balance<SUI>,
    reward_reserve: Balance<SUI>,
    abandon_loss: u64,
    policy: OutcomePolicy,
    avatar: RunAvatarSnapshot,
    finalized: bool,
}

public struct RewardVault has key, store {
    id: UID,
    version: u64,
    scene_root_id: ID,
    balance: Balance<SUI>,
    funded_total: u64,
    paid_total: u64,
    reserved_total: u64,
}

public struct SceneTreasury has key, store {
    id: UID,
    version: u64,
    scene_root_id: ID,
    balance: Balance<SUI>,
    entry_fees_total: u64,
    losses_total: u64,
}

public struct RunReceipt has key, store {
    id: UID,
    version: u64,
    run_id: ID,
    scene_root_id: ID,
    scene_version_id: ID,
    rule_package: address,
    template_id: ID,
    soul_id: ID,
    player: address,
    ownership_epoch: u64,
    started_at_ms: u64,
    ended_at_ms: u64,
    finalized_at_ms: u64,
    turns: u64,
    action_digest: vector<u8>,
    final_state: u8,
    reward_amount: u64,
    loss_amount: u64,
    outcome_id: Option<ID>,
    item_id: Option<ID>,
    injury_id: Option<ID>,
    random_method: u8,
    had_committed_draw: bool,
    abort_reason: u8,
    timed_out: bool,
    ownership_changed: bool,
}

public struct AcceptedOutcome has key, store {
    id: UID,
    version: u64,
    soul_id: ID,
    receipt_id: ID,
    scene_version_id: ID,
    outcome_schema: vector<u8>,
    namespace: vector<u8>,
    attribute_gain: u64,
    attribute_loss: u64,
    reward_amount: u64,
    asset_loss: u64,
    item_id: Option<ID>,
    injury_id: Option<ID>,
    relation_contribution: u64,
    revocable: bool,
    public_summary: bool,
    narrative_code: u16,
    outcome_digest: vector<u8>,
}

public struct GameItem has key, store {
    id: UID,
    version: u64,
    template: u64,
    template_version: u64,
    source_scene_version_id: ID,
    source_receipt_id: ID,
    soul_id: ID,
    durability: u16,
    bound_to_soul: bool,
    trade_policy: u8,
    loss_policy: u8,
}

public struct Injury has key, store {
    id: UID,
    version: u64,
    soul_id: ID,
    template: u8,
    severity: u8,
    source_receipt_id: ID,
    effective_at_ms: u64,
    recover_at_ms: u64,
    treatment_code: u8,
    affected_template_id: ID,
}

public struct OutcomeDelta has drop, store {
    final_state: u8,
    attribute_gain: u64,
    attribute_loss: u64,
    reward_amount: u64,
    asset_loss: u64,
    item_template: u64,
    item_durability: u16,
    item_bound: bool,
    injury_template: u8,
    injury_severity: u8,
    injury_recover_at_ms: u64,
    relation_contribution: u64,
    narrative_code: u16,
    outcome_digest: vector<u8>,
}

public struct ProfileCreated has copy, drop {
    profile_id: ID,
    soul_id: ID,
    ownership_epoch: u64,
}

public struct EconomyCreated has copy, drop {
    scene_root_id: ID,
    vault_id: ID,
    treasury_id: ID,
}

public struct VaultFunded has copy, drop {
    vault_id: ID,
    amount: u64,
    funded_total: u64,
    available_balance: u64,
    reserved_total: u64,
}

public struct RewardReserved has copy, drop {
    vault_id: ID,
    run_id: ID,
    amount: u64,
    reserved_total: u64,
}

public struct RewardReservationReleased has copy, drop {
    vault_id: ID,
    run_id: ID,
    reserved_amount: u64,
    reward_paid: u64,
    reserved_total: u64,
}

public struct TreasuryWithdrawn has copy, drop {
    treasury_id: ID,
    scene_root_id: ID,
    recipient: address,
    amount: u64,
}

public struct RunCreated has copy, drop {
    run_id: ID,
    scene_root_id: ID,
    scene_version_id: ID,
    profile_id: ID,
    reward_vault_id: ID,
    treasury_id: ID,
    soul_id: ID,
    player: address,
    ownership_epoch: u64,
    deadline_ms: u64,
    reward_reserved: u64,
    abandon_loss: u64,
}

public struct RunPhaseChanged has copy, drop {
    run_id: ID,
    previous_phase: u8,
    phase: u8,
    turn: u64,
    deadline_ms: u64,
}

public struct RunActionRecorded has copy, drop {
    run_id: ID,
    turn: u64,
    event_count: u64,
    code: u8,
    digest: vector<u8>,
}

public struct RandomResolved has copy, drop {
    run_id: ID,
    turn: u64,
    roll: u64,
    success: bool,
    hp: u64,
    resource: u64,
}

public struct RandomCommitted has copy, drop {
    run_id: ID,
    turn: u64,
    roll: u64,
}

public struct RunFinalized has copy, drop {
    run_id: ID,
    receipt_id: ID,
    outcome_id: Option<ID>,
    final_state: u8,
    reward_amount: u64,
    loss_amount: u64,
}

public struct RunAborted has copy, drop {
    run_id: ID,
    receipt_id: ID,
    reason: u8,
    loss_amount: u64,
}

public struct InjuryRecovered has copy, drop {
    injury_id: ID,
    profile_id: ID,
    soul_id: ID,
}

public fun new_outcome_policy(
    namespace: vector<u8>,
    max_attribute_gain: u64,
    max_attribute_loss: u64,
    max_asset_loss: u64,
    abandon_loss: u64,
    max_reward: u64,
    max_injury_severity: u8,
    allow_shared_memory: bool,
    public_summary: bool,
): OutcomePolicy {
    assert!(namespace.length() > 0 && namespace.length() <= MAX_SUMMARY_BYTES, EInvalidPolicy);
    assert!(abandon_loss <= max_asset_loss, EInvalidPolicy);
    OutcomePolicy {
        namespace,
        max_attribute_gain,
        max_attribute_loss,
        max_asset_loss,
        abandon_loss,
        max_reward,
        max_injury_severity,
        allow_shared_memory,
        public_summary,
    }
}

public fun new_avatar_snapshot(
    soul_id: ID,
    owner_at_entry: address,
    ownership_epoch: u64,
    visual_mode: u8,
    image_ref: vector<u8>,
    maker_id: Option<ID>,
    maker_version_id: Option<ID>,
    manifest_id: Option<ID>,
    recipe_hash: vector<u8>,
    projection_hash: vector<u8>,
    visual_use_grant_id: Option<ID>,
    loadout_hash: vector<u8>,
): RunAvatarSnapshot {
    assert!(
        image_ref.length() <= MAX_BLOB_BYTES
            && recipe_hash.length() <= MAX_SUMMARY_BYTES
            && projection_hash.length() <= MAX_SUMMARY_BYTES
            && loadout_hash.length() <= MAX_SUMMARY_BYTES,
        EInvalidSnapshot,
    );
    RunAvatarSnapshot {
        run_id: object::id_from_address(@0x0),
        soul_id,
        owner_at_entry,
        ownership_epoch,
        visual_mode,
        image_ref,
        maker_id,
        maker_version_id,
        manifest_id,
        recipe_hash,
        projection_hash,
        visual_use_grant_id,
        loadout_hash,
    }
}

public fun new_outcome_delta(
    final_state: u8,
    attribute_gain: u64,
    attribute_loss: u64,
    reward_amount: u64,
    asset_loss: u64,
    item_template: u64,
    item_durability: u16,
    item_bound: bool,
    injury_template: u8,
    injury_severity: u8,
    injury_recover_at_ms: u64,
    relation_contribution: u64,
    narrative_code: u16,
    outcome_digest: vector<u8>,
): OutcomeDelta {
    assert!(
        final_state == FINAL_STATE_SUCCESS
            || final_state == FINAL_STATE_RETREATED
            || final_state == FINAL_STATE_DEFEAT,
        EInvalidFinalState,
    );
    assert!(outcome_digest.length() <= MAX_SUMMARY_BYTES, ESummaryTooLarge);
    OutcomeDelta {
        final_state,
        attribute_gain,
        attribute_loss,
        reward_amount,
        asset_loss,
        item_template,
        item_durability,
        item_bound,
        injury_template,
        injury_severity,
        injury_recover_at_ms,
        relation_contribution,
        narrative_code,
        outcome_digest,
    }
}

#[allow(lint(share_owned))]
public fun create_profile(
    registry_obj: &mut SceneRegistry,
    state: &SoulState,
    ctx: &mut TxContext,
) {
    let profile = new_profile(registry_obj, state, ctx);
    transfer::public_share_object(profile);
}

public(package) fun new_profile(
    registry_obj: &mut SceneRegistry,
    state: &SoulState,
    ctx: &mut TxContext,
): SoulPlayProfile {
    let owner = soul::current_owner(state);
    assert!(ctx.sender() == owner, ENotSoulOwner);
    new_profile_from_values(
        registry_obj,
        soul::soul_id(state),
        soul::ownership_epoch(state),
        ctx,
    )
}

fun new_profile_from_values(
    registry_obj: &mut SceneRegistry,
    soul_id: ID,
    ownership_epoch: u64,
    ctx: &mut TxContext,
): SoulPlayProfile {
    let profile = SoulPlayProfile {
        id: object::new(ctx),
        version: VERSION,
        soul_id,
        created_ownership_epoch: ownership_epoch,
        last_ownership_epoch: ownership_epoch,
        season: 0,
        completed_runs: 0,
        failed_runs: 0,
        aborted_runs: 0,
        committed_abandons: 0,
        attribute_score: 0,
        active_run_id: option::none(),
        latest_receipt_id: option::none(),
        latest_outcome_id: option::none(),
        active_injury_id: option::none(),
    };
    let profile_id = object::id(&profile);
    registry::register_profile(registry_obj, soul_id, profile_id);
    event::emit(ProfileCreated {
        profile_id,
        soul_id,
        ownership_epoch,
    });
    profile
}

public fun new_economy(
    root: &SceneRoot,
    admin_cap: &SceneAdminCap,
    ctx: &mut TxContext,
): (RewardVault, SceneTreasury) {
    assert!(registry::scene_root_id(root) == scene_admin_root(admin_cap), ETreasuryMismatch);
    assert!(ctx.sender() == registry::scene_creator(root), ETreasuryMismatch);
    let root_id = registry::scene_root_id(root);
    let vault = RewardVault {
        id: object::new(ctx),
        version: VERSION,
        scene_root_id: root_id,
        balance: balance::zero(),
        funded_total: 0,
        paid_total: 0,
        reserved_total: 0,
    };
    let treasury = SceneTreasury {
        id: object::new(ctx),
        version: VERSION,
        scene_root_id: root_id,
        balance: balance::zero(),
        entry_fees_total: 0,
        losses_total: 0,
    };
    event::emit(EconomyCreated {
        scene_root_id: root_id,
        vault_id: object::id(&vault),
        treasury_id: object::id(&treasury),
    });
    (vault, treasury)
}

/// Wallet-callable facade: creates and shares both economy objects atomically.
public fun create_economy(
    root: &SceneRoot,
    admin_cap: &SceneAdminCap,
    ctx: &mut TxContext,
) {
    let (vault, treasury) = new_economy(root, admin_cap, ctx);
    transfer::public_share_object(vault);
    transfer::public_share_object(treasury);
}

/// The SceneAdminCap root ID is intentionally exposed through this adapter
/// rather than making its fields public.
fun scene_admin_root(_cap: &SceneAdminCap): ID {
    registry::scene_admin_root_id(_cap)
}

/// Must be called in the same PTB that created `vault`; Sui rejects sharing
/// an object that was previously address-owned.
#[allow(lint(share_owned))]
public fun share_vault(vault: RewardVault) {
    transfer::public_share_object(vault)
}

/// Must be called in the same PTB that created `treasury`.
#[allow(lint(share_owned))]
public fun share_treasury(treasury: SceneTreasury) {
    transfer::public_share_object(treasury)
}

public fun fund_vault(vault: &mut RewardVault, payment: Coin<SUI>) {
    let amount = payment.value();
    vault.balance.join(payment.into_balance());
    vault.funded_total = vault.funded_total + amount;
    event::emit(VaultFunded {
        vault_id: object::id(vault),
        amount,
        funded_total: vault.funded_total,
        available_balance: vault.balance.value(),
        reserved_total: vault.reserved_total,
    });
}

/// Withdraws collected entry fees/losses only to the immutable recipient
/// recorded on SceneRoot. Possessing a mismatched cap, root or treasury is
/// insufficient.
public fun withdraw_treasury(
    root: &SceneRoot,
    admin_cap: &SceneAdminCap,
    treasury: &mut SceneTreasury,
    amount: u64,
    ctx: &mut TxContext,
) {
    let root_id = registry::scene_root_id(root);
    assert!(scene_admin_root(admin_cap) == root_id, ETreasuryMismatch);
    assert!(treasury.scene_root_id == root_id, ETreasuryMismatch);
    assert!(ctx.sender() == registry::scene_creator(root), ETreasuryMismatch);
    assert!(treasury.balance.value() >= amount, EEscrowUnderfunded);
    if (amount > 0) {
        let withdrawal = treasury.balance.split(amount);
        let payment = coin::from_balance(withdrawal, ctx);
        let recipient = registry::scene_treasury_recipient(root);
        transfer::public_transfer(payment, recipient);
        event::emit(TreasuryWithdrawn {
            treasury_id: object::id(treasury),
            scene_root_id: root_id,
            recipient,
            amount,
        });
    };
}

public fun new_solo_run<T: drop>(
    witness: T,
    template_cap: &SceneTemplateCap<T>,
    registry_obj: &SceneRegistry,
    root: &SceneRoot,
    version: &SceneVersion,
    profile: &mut SoulPlayProfile,
    state: &SoulState,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    payment: Coin<SUI>,
    policy: OutcomePolicy,
    avatar: RunAvatarSnapshot,
    clock_obj: &Clock,
    ctx: &mut TxContext,
): SoloRun {
    let owner = soul::current_owner(state);
    let epoch = soul::ownership_epoch(state);
    let soul_id = soul::soul_id(state);
    assert!(ctx.sender() == owner, ENotSoulOwner);
    assert!(profile.soul_id == soul_id, EProfileMismatch);
    registry::assert_profile_registered(registry_obj, soul_id, object::id(profile));
    registry::assert_new_run_allowed(registry_obj, root, version, template_cap);
    let _ = witness;
    new_solo_run_from_values(
        template_cap,
        version,
        profile,
        owner,
        epoch,
        soul_id,
        vault,
        treasury,
        payment,
        policy,
        avatar,
        clock::timestamp_ms(clock_obj),
        ctx,
    )
}

fun new_solo_run_from_values<T: drop>(
    template_cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    profile: &mut SoulPlayProfile,
    owner: address,
    epoch: u64,
    soul_id: ID,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    payment: Coin<SUI>,
    policy: OutcomePolicy,
    mut avatar: RunAvatarSnapshot,
    now_ms: u64,
    ctx: &mut TxContext,
): SoloRun {
    registry::assert_template_cap(template_cap, version);
    assert!(profile.soul_id == soul_id, EProfileMismatch);
    assert!(
        avatar.soul_id == soul_id
            && avatar.owner_at_entry == owner
            && avatar.ownership_epoch == epoch
            && avatar.visual_mode >= registry::version_min_visual_level(version),
        EInvalidSnapshot,
    );
    assert!(registry::version_min_runtime(version) <= VERSION, EVersionMismatch);
    assert!(profile.active_run_id.is_none(), EProfileHasActiveRun);
    assert!(
        policy.namespace == *registry::version_namespace(version)
            && policy.max_asset_loss <= registry::version_max_loss(version)
            && policy.abandon_loss <= policy.max_asset_loss
            && policy.max_reward <= registry::version_max_reward(version)
            && policy.max_injury_severity <= 1,
        EInvalidPolicy,
    );
    assert!(
        vault.scene_root_id == registry::version_scene_root_id(version),
        EVaultMismatch,
    );
    assert!(
        treasury.scene_root_id == registry::version_scene_root_id(version),
        ETreasuryMismatch,
    );
    let total = payment.value();
    let entry_fee = registry::version_entry_fee(version);
    assert!(total >= entry_fee, EEscrowUnderfunded);
    assert!(total - entry_fee >= policy.max_asset_loss, EEscrowUnderfunded);
    assert!(vault.balance.value() >= policy.max_reward, EVaultUnderfunded);

    let id = object::new(ctx);
    let run_id = object::uid_to_inner(&id);
    let vault_id = object::id(vault);
    let treasury_id = object::id(treasury);
    let reward_reserved = policy.max_reward;
    let abandon_loss = policy.abandon_loss;

    let mut escrow = payment.into_balance();
    if (entry_fee > 0) {
        let fee = escrow.split(entry_fee);
        treasury.balance.join(fee);
        treasury.entry_fees_total = treasury.entry_fees_total + entry_fee;
    };
    let reward_reserve = vault.balance.split(reward_reserved);
    vault.reserved_total = vault.reserved_total + reward_reserved;
    profile.active_run_id = option::some(run_id);

    avatar.run_id = run_id;
    let deadline_ms = now_ms + registry::version_turn_timeout_ms(version);
    let empty = vector[];
    let run = SoloRun {
        id,
        version: VERSION,
        scene_root_id: registry::version_scene_root_id(version),
        scene_version_id: registry::version_id(version),
        rule_package: registry::version_rule_package(version),
        template_id: registry::version_template_id(version),
        profile_id: object::id(profile),
        reward_vault_id: vault_id,
        treasury_id,
        soul_id,
        owner_at_entry: owner,
        ownership_epoch: epoch,
        escrow_provider: owner,
        phase: PHASE_LOBBY,
        turn: 0,
        created_at_ms: now_ms,
        deadline_ms,
        turn_timeout_ms: registry::version_turn_timeout_ms(version),
        max_turns: registry::version_max_turns(version),
        max_events: registry::version_max_events(version),
        max_damage_per_turn: registry::version_max_damage_per_turn(version),
        event_count: 0,
        action_digest: hash::blake2b256(&empty),
        route: option::none(),
        pending_action: option::none(),
        last_roll: option::none(),
        random_tx_digest: option::none(),
        locked_random_spec: option::none(),
        has_committed_draw: false,
        hp: MAX_HP,
        resource: 0,
        escrow,
        reward_reserve,
        abandon_loss,
        policy,
        avatar,
        finalized: false,
    };
    event::emit(RunCreated {
        run_id,
        scene_root_id: run.scene_root_id,
        scene_version_id: run.scene_version_id,
        profile_id: run.profile_id,
        reward_vault_id: vault_id,
        treasury_id,
        soul_id,
        player: owner,
        ownership_epoch: epoch,
        deadline_ms,
        reward_reserved,
        abandon_loss,
    });
    event::emit(RewardReserved {
        vault_id,
        run_id,
        amount: reward_reserved,
        reserved_total: vault.reserved_total,
    });
    run
}

/// Must be called in the same PTB that created `run`.
#[allow(lint(share_owned))]
public fun share_run(run: SoloRun) {
    transfer::public_share_object(run)
}

public fun lock_run<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul(run, state, ctx);
    lock_core(cap, version, run, clock::timestamp_ms(clock_obj));
}

public fun begin_route_choice<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul(run, state, ctx);
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, clock::timestamp_ms(clock_obj));
    transition(run, PHASE_LOCKED, PHASE_CHOOSE_ROUTE);
}

public fun choose_route<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    route: u8,
    summary: vector<u8>,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert!(route <= 7, EInvalidAction);
    assert_live_soul(run, state, ctx);
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, clock::timestamp_ms(clock_obj));
    assert!(run.phase == PHASE_CHOOSE_ROUTE, EWrongPhase);
    run.route = option::some(route);
    record_event(run, 1, summary);
    transition(run, PHASE_CHOOSE_ROUTE, PHASE_SUBMIT_ACTIONS);
}

public fun submit_action<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    action: u8,
    summary: vector<u8>,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert!(action <= 15, EInvalidAction);
    assert_live_soul(run, state, ctx);
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, clock::timestamp_ms(clock_obj));
    assert!(run.phase == PHASE_SUBMIT_ACTIONS, EWrongPhase);
    run.pending_action = option::some(action);
    record_event(run, 2, summary);
    transition(run, PHASE_SUBMIT_ACTIONS, PHASE_RESOLVE_TURN);
}

/// Tx A of the native-randomness protocol. Rule inputs and both possible state
/// values are locked before generator creation. After the draw this function
/// performs only outcome-neutral, fixed-shape writes/events; hp/resource and
/// success are resolved by `settle_committed_random_result` in Tx B.
#[allow(lint(public_random))]
public fun resolve_random_turn<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    random_obj: &Random,
    success_threshold: u64,
    failure_damage: u64,
    success_resource: u64,
    clock_obj: &Clock,
    ctx: &mut TxContext,
) {
    let _ = witness;
    assert_live_soul(run, state, ctx);
    assert_cap_and_version(cap, version, run);
    let draw_now_ms = clock::timestamp_ms(clock_obj);
    let settlement_deadline_ms =
        prepare_random_turn(run, success_threshold, failure_damage, success_resource, draw_now_ms);

    // Snapshot the current transaction before the draw. Settlement APIs reject
    // this digest, forcing the random result to commit before it can be read.
    let draw_tx_digest = *ctx.digest();
    // No abort-prone, player-controlled calls are allowed below this line.
    let mut generator = random::new_generator(random_obj, ctx);
    let roll = generator.generate_u64_in_range(1, 100);
    commit_roll(run, roll, draw_tx_digest, settlement_deadline_ms);
}

/// Tx B of the native-randomness protocol. Anyone may submit this deterministic
/// settlement for the defining template after the draw transaction commits.
/// Live Soul identity/epoch, template identity, deadline and one-shot state are
/// still enforced. The same draw always produces the same state transition.
public fun settle_committed_random_result<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
): (u64, u64, u64) {
    let _ = witness;
    assert_live_soul_identity(run, state);
    assert_cap_and_version(cap, version, run);
    settle_random_core(run, clock::timestamp_ms(clock_obj), ctx)
}

public fun open_continue_or_retreat<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul(run, state, ctx);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    assert_active_before_deadline(run, clock::timestamp_ms(clock_obj));
    transition(run, PHASE_ENCOUNTER_RESULT, PHASE_CONTINUE_OR_RETREAT);
}

/// Keeper path after a committed draw. Any sender may advance deterministic
/// settlement, but the Soul identity, owner and ownership epoch must still
/// match the Run snapshot.
public fun open_committed_continue_or_retreat<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul_identity(run, state);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    assert_active_before_deadline(run, clock::timestamp_ms(clock_obj));
    transition(run, PHASE_ENCOUNTER_RESULT, PHASE_CONTINUE_OR_RETREAT);
}

public fun continue_run<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul(run, state, ctx);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    let now_ms = clock::timestamp_ms(clock_obj);
    continue_core(run, now_ms);
}

/// Deterministic keeper continuation after a committed roll. Route and action
/// selection in the new turn remain owner-only.
public fun continue_committed_run<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul_identity(run, state);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    continue_core(run, clock::timestamp_ms(clock_obj));
}

/// Bounded template-specific digest input. This records facts for replay but
/// stores no unbounded event vector on the Run.
public fun record_template_event<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    code: u8,
    summary: vector<u8>,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul(run, state, ctx);
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, clock::timestamp_ms(clock_obj));
    record_event(run, code, summary);
}

/// Keeper-safe template event path. It is unavailable until the random result
/// has committed in an earlier transaction.
public fun record_committed_template_event<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    code: u8,
    summary: vector<u8>,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_soul_identity(run, state);
    assert_cap_and_version(cap, version, run);
    record_committed_template_event_core(
        run,
        code,
        summary,
        clock::timestamp_ms(clock_obj),
        ctx,
    );
}

public fun finalize_run<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    state: &SoulState,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    clock_obj: &Clock,
    ctx: &mut TxContext,
) {
    let _ = witness;
    assert_live_soul(run, state, ctx);
    finalize_core(
        cap,
        version,
        run,
        profile,
        soul::current_owner(state),
        soul::ownership_epoch(state),
        vault,
        treasury,
        delta,
        clock::timestamp_ms(clock_obj),
        ctx,
    );
}

/// Keeper finalization after a committed draw. The defining template still
/// supplies the private witness and deterministic OutcomeDelta; this function
/// skips only the sender-equals-owner check.
public fun finalize_committed_run<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    state: &SoulState,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    clock_obj: &Clock,
    ctx: &mut TxContext,
) {
    let _ = witness;
    assert_live_soul_identity(run, state);
    finalize_core(
        cap,
        version,
        run,
        profile,
        soul::current_owner(state),
        soul::ownership_epoch(state),
        vault,
        treasury,
        delta,
        clock::timestamp_ms(clock_obj),
        ctx,
    );
}

/// Public deterministic escape hatch: a template cannot trap a Run after the
/// Soul changes hands. It creates an immutable aborted Receipt and no Outcome.
public fun abort_for_ownership_change(
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    state: &SoulState,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    clock_obj: &Clock,
    ctx: &mut TxContext,
) {
    assert!(soul::soul_id(state) == run.soul_id, ESoulMismatch);
    let changed = soul::ownership_epoch(state) != run.ownership_epoch
        || soul::current_owner(state) != run.owner_at_entry;
    assert!(changed, EOwnershipUnchanged);
    abort_core(
        run,
        profile,
        vault,
        treasury,
        FINAL_STATE_OWNERSHIP_CHANGED,
        ABORT_REASON_OWNERSHIP_CHANGED,
        clock::timestamp_ms(clock_obj),
        ctx,
    );
}

/// Public deterministic timeout exit. Anyone may call it after the deadline.
/// Before any committed draw escrow is fully refunded; afterwards the
/// entry-approved abandonment loss is paid to the bound treasury.
public fun abort_after_timeout(
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    clock_obj: &Clock,
    ctx: &mut TxContext,
) {
    let now_ms = clock::timestamp_ms(clock_obj);
    assert!(now_ms > run.deadline_ms, EDeadlineNotPassed);
    abort_core(
        run,
        profile,
        vault,
        treasury,
        FINAL_STATE_TIMEOUT,
        ABORT_REASON_TIMEOUT,
        now_ms,
        ctx,
    );
}

public fun recover_injury(
    profile: &mut SoulPlayProfile,
    injury: &Injury,
    state: &SoulState,
    clock_obj: &Clock,
    ctx: &TxContext,
) {
    assert!(ctx.sender() == soul::current_owner(state), ENotSoulOwner);
    recover_injury_core(
        profile,
        injury,
        soul::soul_id(state),
        clock::timestamp_ms(clock_obj),
    );
}

fun recover_injury_core(
    profile: &mut SoulPlayProfile,
    injury: &Injury,
    current_soul_id: ID,
    now_ms: u64,
) {
    let injury_id = object::id(injury);
    assert!(
        current_soul_id == profile.soul_id
            && injury.soul_id == profile.soul_id
            && profile.active_injury_id.is_some()
            && *profile.active_injury_id.borrow() == injury_id,
        EInjuryMismatch,
    );
    assert!(now_ms >= injury.recover_at_ms, EInjuryNotRecovered);
    profile.active_injury_id = option::none();
    event::emit(InjuryRecovered {
        injury_id,
        profile_id: object::id(profile),
        soul_id: profile.soul_id,
    });
}

fun lock_core<T: drop>(
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    now_ms: u64,
) {
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, now_ms);
    transition(run, PHASE_LOBBY, PHASE_LOCKED);
}

fun continue_core(run: &mut SoloRun, now_ms: u64) {
    assert_active_before_deadline(run, now_ms);
    assert!(run.phase == PHASE_CONTINUE_OR_RETREAT, EWrongPhase);
    assert!(run.locked_random_spec.is_none(), ERandomSettlementPending);
    assert!(run.turn + 1 < run.max_turns, EMaxTurns);
    run.turn = run.turn + 1;
    run.route = option::none();
    run.pending_action = option::none();
    run.last_roll = option::none();
    run.random_tx_digest = option::none();
    // has_committed_draw is intentionally permanent: abandoning any later
    // turn still carries the entry-approved abandonment loss.
    run.deadline_ms = now_ms + run.turn_timeout_ms;
    transition(run, PHASE_CONTINUE_OR_RETREAT, PHASE_CHOOSE_ROUTE);
}

fun prepare_random_turn(
    run: &mut SoloRun,
    success_threshold: u64,
    failure_damage: u64,
    success_resource: u64,
    now_ms: u64,
): u64 {
    assert_active_before_deadline(run, now_ms);
    assert!(run.phase == PHASE_RESOLVE_TURN, EWrongPhase);
    assert!(success_threshold >= 1 && success_threshold <= 100, EInvalidRandomBounds);
    assert!(failure_damage <= run.max_damage_per_turn && failure_damage <= MAX_HP, EInvalidDamage);
    assert!(success_resource <= MAX_RESOURCE - run.resource, EInvalidAction);
    // The fixed post-draw event must already fit. Validate before generator
    // creation so a caller cannot discard an unfavorable draw by exhausting
    // the bounded digest/event budget.
    assert!(run.event_count < run.max_events, EEventLimit);
    let settlement_deadline_ms = now_ms + run.turn_timeout_ms;
    let hp_if_failure = if (failure_damage >= run.hp) {
        0
    } else {
        run.hp - failure_damage
    };
    let resource_if_success = run.resource + success_resource;
    run.locked_random_spec = option::some(LockedRandomSpec {
        success_threshold,
        hp_if_failure,
        resource_if_success,
    });
    settlement_deadline_ms
}

/// Outcome-neutral post-generator tail. Do not add roll-dependent branching,
/// arithmetic, dynamic lookup, object creation or external calls here.
fun commit_roll(
    run: &mut SoloRun,
    roll: u64,
    draw_tx_digest: vector<u8>,
    settlement_deadline_ms: u64,
) {
    run.last_roll = option::some(roll);
    run.random_tx_digest = option::some(draw_tx_digest);
    run.has_committed_draw = true;
    // The draw may land at the end of the old window. Grant a full,
    // deterministic settlement window without any post-random assertion.
    run.deadline_ms = settlement_deadline_ms;
    // Post-draw path: no assertion, dynamic lookup, object creation or
    // external callback. All bounds and phase checks happened before draw.
    let payload = b"native-random";
    record_event_after_random(run, 3, payload);
    transition_after_random(run, PHASE_ENCOUNTER_RESULT);
    event::emit(RandomCommitted {
        run_id: object::id(run),
        turn: run.turn,
        roll,
    });
}

fun settle_random_core(
    run: &mut SoloRun,
    now_ms: u64,
    ctx: &TxContext,
): (u64, u64, u64) {
    // Digest inequality is the first result-dependent gate: Tx A can neither
    // read nor apply its own roll.
    assert_random_committed(run, ctx);
    assert_active_before_deadline(run, now_ms);
    assert!(run.phase == PHASE_ENCOUNTER_RESULT, EWrongPhase);
    assert!(run.locked_random_spec.is_some(), ERandomAlreadySettled);

    let LockedRandomSpec {
        success_threshold,
        hp_if_failure,
        resource_if_success,
    } = option::extract(&mut run.locked_random_spec);
    let roll = *run.last_roll.borrow();
    let success = roll <= success_threshold;
    if (success) {
        run.resource = resource_if_success;
    } else {
        run.hp = hp_if_failure;
    };
    event::emit(RandomResolved {
        run_id: object::id(run),
        turn: run.turn,
        roll,
        success,
        hp: run.hp,
        resource: run.resource,
    });
    (roll, run.hp, run.resource)
}

fun record_committed_template_event_core(
    run: &mut SoloRun,
    code: u8,
    summary: vector<u8>,
    now_ms: u64,
    ctx: &TxContext,
) {
    assert_random_settled(run, ctx);
    assert_active_before_deadline(run, now_ms);
    assert!(
        run.phase == PHASE_ENCOUNTER_RESULT
            || run.phase == PHASE_CONTINUE_OR_RETREAT,
        EWrongPhase,
    );
    record_event(run, code, summary);
}

fun finalize_core<T: drop>(
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    current_owner: address,
    current_epoch: u64,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    assert_cap_and_version(cap, version, run);
    assert!(!run.finalized, EAlreadyFinalized);
    assert_random_settled(run, ctx);
    assert!(now_ms <= run.deadline_ms, EDeadlinePassed);
    assert!(
        run.phase == PHASE_ENCOUNTER_RESULT || run.phase == PHASE_CONTINUE_OR_RETREAT,
        EWrongPhase,
    );
    assert!(
        current_owner == run.owner_at_entry && current_epoch == run.ownership_epoch,
        EOwnershipEpochChanged,
    );
    assert!(object::id(profile) == run.profile_id && profile.soul_id == run.soul_id, EProfileMismatch);
    assert_profile_active_run(profile, run);
    assert_bound_economy(run, vault, treasury);
    assert!(
        delta.attribute_gain <= run.policy.max_attribute_gain
            && delta.attribute_loss <= run.policy.max_attribute_loss
            && delta.asset_loss <= run.policy.max_asset_loss
            && delta.reward_amount <= run.policy.max_reward
            && delta.injury_severity <= run.policy.max_injury_severity
            && delta.reward_amount <= registry::version_max_reward(version)
            && delta.asset_loss <= registry::version_max_loss(version)
            && (delta.item_template == 0 || registry::version_max_items(version) >= 1)
            && (delta.injury_severity == 0 || registry::version_max_injuries(version) >= 1),
        EOutcomePolicyExceeded,
    );
    assert!(profile.attribute_score >= delta.attribute_loss, EOutcomePolicyExceeded);
    let score_after_loss = profile.attribute_score - delta.attribute_loss;
    assert!(
        delta.attribute_gain <= MAX_ATTRIBUTE_SCORE - score_after_loss,
        EOutcomePolicyExceeded,
    );
    assert!(
        run.reward_reserve.value() == run.policy.max_reward
            && run.reward_reserve.value() >= delta.reward_amount
            && vault.reserved_total >= run.reward_reserve.value(),
        EVaultUnderfunded,
    );
    assert!(run.escrow.value() >= delta.asset_loss, EEscrowUnderfunded);
    if (delta.injury_severity > 0) {
        assert!(profile.active_injury_id.is_none(), EProfileAlreadyInjured);
        assert!(delta.injury_recover_at_ms > now_ms, EOutcomePolicyExceeded);
        assert!(
            delta.injury_recover_at_ms - now_ms <= MAX_INJURY_DURATION_MS,
            EOutcomePolicyExceeded,
        );
    };

    let receipt_uid = object::new(ctx);
    let receipt_id = object::uid_to_inner(&receipt_uid);
    let outcome_uid = object::new(ctx);
    let outcome_id = object::uid_to_inner(&outcome_uid);

    let mut item_id = option::none();
    if (delta.item_template > 0) {
        let item = GameItem {
            id: object::new(ctx),
            version: VERSION,
            template: delta.item_template,
            template_version: registry::version_rules_version(version),
            source_scene_version_id: run.scene_version_id,
            source_receipt_id: receipt_id,
            soul_id: run.soul_id,
            durability: delta.item_durability,
            bound_to_soul: delta.item_bound,
            trade_policy: if (delta.item_bound) { 0 } else { 1 },
            loss_policy: 1,
        };
        item_id = option::some(object::id(&item));
        if (delta.item_bound) {
            // P0 bound items are immutable Soul-bound badges. They are
            // referenced by soul_id/source receipt, never by address custody.
            transfer::public_freeze_object(item);
        } else {
            transfer::public_transfer(item, run.owner_at_entry);
        };
    };

    let mut injury_id = option::none();
    if (delta.injury_severity > 0) {
        let injury = Injury {
            id: object::new(ctx),
            version: VERSION,
            soul_id: run.soul_id,
            template: delta.injury_template,
            severity: delta.injury_severity,
            source_receipt_id: receipt_id,
            effective_at_ms: now_ms,
            recover_at_ms: delta.injury_recover_at_ms,
            treatment_code: 0,
            affected_template_id: run.template_id,
        };
        let created_injury_id = object::id(&injury);
        injury_id = option::some(created_injury_id);
        profile.active_injury_id = option::some(created_injury_id);
        // Injury is a permanent immutable fact, not an address-owned control
        // object. A later Soul owner can reference it to clear the Profile.
        transfer::public_freeze_object(injury);
    };

    if (delta.asset_loss > 0) {
        let loss = run.escrow.split(delta.asset_loss);
        treasury.balance.join(loss);
        treasury.losses_total = treasury.losses_total + delta.asset_loss;
    };
    refund_escrow(run, ctx);
    settle_reward_reservation(run, vault, delta.reward_amount, ctx);

    profile.attribute_score = score_after_loss + delta.attribute_gain;
    profile.last_ownership_epoch = current_epoch;
    if (delta.final_state == FINAL_STATE_SUCCESS || delta.final_state == FINAL_STATE_RETREATED) {
        profile.completed_runs = profile.completed_runs + 1;
    } else {
        profile.failed_runs = profile.failed_runs + 1;
    };
    profile.latest_receipt_id = option::some(receipt_id);
    profile.latest_outcome_id = option::some(outcome_id);
    profile.active_run_id = option::none();

    run.finalized = true;
    let previous_phase = run.phase;
    run.phase = PHASE_FINALIZED;

    let outcome_schema_ref = registry::version_outcome_schema(version);
    let outcome_schema = *outcome_schema_ref;
    let outcome = AcceptedOutcome {
        id: outcome_uid,
        version: VERSION,
        soul_id: run.soul_id,
        receipt_id,
        scene_version_id: run.scene_version_id,
        outcome_schema,
        namespace: copy run.policy.namespace,
        attribute_gain: delta.attribute_gain,
        attribute_loss: delta.attribute_loss,
        reward_amount: delta.reward_amount,
        asset_loss: delta.asset_loss,
        item_id,
        injury_id,
        relation_contribution: delta.relation_contribution,
        revocable: false,
        public_summary: run.policy.public_summary,
        narrative_code: delta.narrative_code,
        outcome_digest: delta.outcome_digest,
    };
    let receipt = RunReceipt {
        id: receipt_uid,
        version: VERSION,
        run_id: object::id(run),
        scene_root_id: run.scene_root_id,
        scene_version_id: run.scene_version_id,
        rule_package: run.rule_package,
        template_id: run.template_id,
        soul_id: run.soul_id,
        player: run.owner_at_entry,
        ownership_epoch: run.ownership_epoch,
        started_at_ms: run.created_at_ms,
        ended_at_ms: now_ms,
        finalized_at_ms: now_ms,
        turns: run.turn + 1,
        action_digest: copy run.action_digest,
        final_state: delta.final_state,
        reward_amount: delta.reward_amount,
        loss_amount: delta.asset_loss,
        outcome_id: option::some(outcome_id),
        item_id,
        injury_id,
        random_method: RANDOM_NATIVE_SUI,
        had_committed_draw: true,
        abort_reason: 0,
        timed_out: false,
        ownership_changed: false,
    };
    transfer::public_freeze_object(outcome);
    transfer::public_freeze_object(receipt);
    event::emit(RunPhaseChanged {
        run_id: object::id(run),
        previous_phase,
        phase: PHASE_FINALIZED,
        turn: run.turn,
        deadline_ms: run.deadline_ms,
    });
    event::emit(RunFinalized {
        run_id: object::id(run),
        receipt_id,
        outcome_id: option::some(outcome_id),
        final_state: delta.final_state,
        reward_amount: delta.reward_amount,
        loss_amount: delta.asset_loss,
    });
}

fun abort_core(
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    final_state: u8,
    reason: u8,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    assert!(!run.finalized, EAlreadyFinalized);
    assert!(object::id(profile) == run.profile_id && profile.soul_id == run.soul_id, EProfileMismatch);
    assert_profile_active_run(profile, run);
    assert_bound_economy(run, vault, treasury);
    assert!(
        run.reward_reserve.value() == run.policy.max_reward
            && vault.reserved_total >= run.reward_reserve.value(),
        EVaultUnderfunded,
    );
    let loss_amount = if (run.has_committed_draw) {
        run.abandon_loss
    } else {
        0
    };
    assert!(run.escrow.value() >= loss_amount, EEscrowUnderfunded);
    let receipt = RunReceipt {
        id: object::new(ctx),
        version: VERSION,
        run_id: object::id(run),
        scene_root_id: run.scene_root_id,
        scene_version_id: run.scene_version_id,
        rule_package: run.rule_package,
        template_id: run.template_id,
        soul_id: run.soul_id,
        player: run.owner_at_entry,
        ownership_epoch: run.ownership_epoch,
        started_at_ms: run.created_at_ms,
        ended_at_ms: now_ms,
        finalized_at_ms: now_ms,
        turns: if (run.has_committed_draw) { run.turn + 1 } else { run.turn },
        action_digest: copy run.action_digest,
        final_state,
        reward_amount: 0,
        loss_amount,
        outcome_id: option::none(),
        item_id: option::none(),
        injury_id: option::none(),
        random_method: if (run.has_committed_draw) {
            RANDOM_NATIVE_SUI
        } else {
            RANDOM_NONE
        },
        had_committed_draw: run.has_committed_draw,
        abort_reason: reason,
        timed_out: reason == ABORT_REASON_TIMEOUT,
        ownership_changed: reason == ABORT_REASON_OWNERSHIP_CHANGED,
    };
    let receipt_id = object::id(&receipt);
    if (loss_amount > 0) {
        let loss = run.escrow.split(loss_amount);
        treasury.balance.join(loss);
        treasury.losses_total = treasury.losses_total + loss_amount;
    };
    refund_escrow(run, ctx);
    settle_reward_reservation(run, vault, 0, ctx);
    profile.aborted_runs = profile.aborted_runs + 1;
    if (reason == ABORT_REASON_TIMEOUT && run.has_committed_draw) {
        profile.committed_abandons = profile.committed_abandons + 1;
    };
    profile.latest_receipt_id = option::some(receipt_id);
    profile.active_run_id = option::none();
    // A committed-but-unsettled draw may time out or lose ownership. Its
    // precomputed branch values are no longer actionable after abort.
    run.locked_random_spec = option::none();
    let previous_phase = run.phase;
    run.phase = PHASE_ABORTED;
    run.finalized = true;
    transfer::public_freeze_object(receipt);
    event::emit(RunPhaseChanged {
        run_id: object::id(run),
        previous_phase,
        phase: PHASE_ABORTED,
        turn: run.turn,
        deadline_ms: run.deadline_ms,
    });
    event::emit(RunAborted {
        run_id: object::id(run),
        receipt_id,
        reason,
        loss_amount,
    });
}

fun settle_reward_reservation(
    run: &mut SoloRun,
    vault: &mut RewardVault,
    reward_amount: u64,
    ctx: &mut TxContext,
) {
    let reserved_amount = run.reward_reserve.value();
    if (reward_amount > 0) {
        let reward = run.reward_reserve.split(reward_amount);
        let reward_coin = coin::from_balance(reward, ctx);
        transfer::public_transfer(reward_coin, run.owner_at_entry);
        vault.paid_total = vault.paid_total + reward_amount;
    };
    let unused_amount = run.reward_reserve.value();
    if (unused_amount > 0) {
        vault.balance.join(run.reward_reserve.withdraw_all());
    };
    vault.reserved_total = vault.reserved_total - reserved_amount;
    event::emit(RewardReservationReleased {
        vault_id: object::id(vault),
        run_id: object::id(run),
        reserved_amount,
        reward_paid: reward_amount,
        reserved_total: vault.reserved_total,
    });
}

fun refund_escrow(run: &mut SoloRun, ctx: &mut TxContext) {
    let amount = run.escrow.value();
    if (amount > 0) {
        let refund = run.escrow.withdraw_all();
        let refund_coin = coin::from_balance(refund, ctx);
        transfer::public_transfer(refund_coin, run.escrow_provider);
    };
}

fun assert_live_soul(run: &SoloRun, state: &SoulState, ctx: &TxContext) {
    assert_live_soul_identity(run, state);
    assert!(ctx.sender() == run.owner_at_entry, ENotSoulOwner);
}

fun assert_live_soul_identity(run: &SoloRun, state: &SoulState) {
    assert!(soul::soul_id(state) == run.soul_id, ESoulMismatch);
    assert!(
        soul::ownership_epoch(state) == run.ownership_epoch,
        EOwnershipEpochChanged,
    );
    assert!(soul::current_owner(state) == run.owner_at_entry, ENotSoulOwner);
}

#[test_only]
fun assert_live_values(run: &SoloRun, owner: address, epoch: u64, sender: address) {
    assert_live_identity_values(run, owner, epoch);
    assert!(sender == run.owner_at_entry, ENotSoulOwner);
}

#[test_only]
fun assert_live_identity_values(run: &SoloRun, owner: address, epoch: u64) {
    assert!(epoch == run.ownership_epoch, EOwnershipEpochChanged);
    assert!(owner == run.owner_at_entry, ENotSoulOwner);
}

fun assert_profile_active_run(profile: &SoulPlayProfile, run: &SoloRun) {
    assert!(
        profile.active_run_id.is_some()
            && *profile.active_run_id.borrow() == object::id(run),
        EActiveRunMismatch,
    );
}

fun assert_bound_economy(
    run: &SoloRun,
    vault: &RewardVault,
    treasury: &SceneTreasury,
) {
    assert!(
        object::id(vault) == run.reward_vault_id
            && vault.scene_root_id == run.scene_root_id,
        EVaultMismatch,
    );
    assert!(
        object::id(treasury) == run.treasury_id
            && treasury.scene_root_id == run.scene_root_id,
        ETreasuryMismatch,
    );
}

fun assert_cap_and_version<T: drop>(
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &SoloRun,
) {
    registry::assert_template_identity(cap, version);
    assert!(
        run.scene_version_id == registry::version_id(version)
            && run.scene_root_id == registry::version_scene_root_id(version)
            && run.rule_package == registry::version_rule_package(version)
            && run.template_id == registry::version_template_id(version),
        EVersionMismatch,
    );
}

fun assert_active_before_deadline(run: &SoloRun, now_ms: u64) {
    assert!(!run.finalized, EAlreadyFinalized);
    assert!(now_ms <= run.deadline_ms, EDeadlinePassed);
}

/// Enforce a draw/settle transaction boundary. This blocks an external
/// template from reading a fresh roll, aborting the same transaction and
/// retrying until a favorable value appears.
fun assert_random_committed(run: &SoloRun, ctx: &TxContext) {
    assert!(run.last_roll.is_some() && run.random_tx_digest.is_some(), ERandomNotResolved);
    assert!(
        *run.random_tx_digest.borrow() != *ctx.digest(),
        ERandomMustCommitFirst,
    );
}

fun assert_random_settled(run: &SoloRun, ctx: &TxContext) {
    assert_random_committed(run, ctx);
    assert!(run.locked_random_spec.is_none(), ERandomSettlementPending);
}

fun transition(run: &mut SoloRun, expected: u8, next: u8) {
    assert!(run.phase == expected, EWrongPhase);
    let previous_phase = run.phase;
    run.phase = next;
    event::emit(RunPhaseChanged {
        run_id: object::id(run),
        previous_phase,
        phase: next,
        turn: run.turn,
        deadline_ms: run.deadline_ms,
    });
}

/// Assertion-free phase change used only after native randomness.
fun transition_after_random(run: &mut SoloRun, next: u8) {
    let previous_phase = run.phase;
    run.phase = next;
    event::emit(RunPhaseChanged {
        run_id: object::id(run),
        previous_phase,
        phase: next,
        turn: run.turn,
        deadline_ms: run.deadline_ms,
    });
}

fun record_event(run: &mut SoloRun, code: u8, summary: vector<u8>) {
    assert!(summary.length() <= MAX_SUMMARY_BYTES, ESummaryTooLarge);
    assert!(run.event_count < run.max_events, EEventLimit);
    let mut input = copy run.action_digest;
    input.push_back(code);
    input.append(summary);
    run.action_digest = hash::blake2b256(&input);
    run.event_count = run.event_count + 1;
    event::emit(RunActionRecorded {
        run_id: object::id(run),
        turn: run.turn,
        event_count: run.event_count,
        code,
        digest: copy run.action_digest,
    });
}

/// Assertion-free, fixed-size digest update used only after all random-path
/// capacity checks have succeeded.
fun record_event_after_random(run: &mut SoloRun, code: u8, summary: vector<u8>) {
    let mut input = copy run.action_digest;
    input.push_back(code);
    input.append(summary);
    run.action_digest = hash::blake2b256(&input);
    run.event_count = run.event_count + 1;
    event::emit(RunActionRecorded {
        run_id: object::id(run),
        turn: run.turn,
        event_count: run.event_count,
        code,
        digest: copy run.action_digest,
    });
}

// -- Stable getters --

public fun profile_id(self: &SoulPlayProfile): ID { object::id(self) }
public fun profile_soul_id(self: &SoulPlayProfile): ID { self.soul_id }
public fun profile_created_epoch(self: &SoulPlayProfile): u64 { self.created_ownership_epoch }
public fun profile_last_epoch(self: &SoulPlayProfile): u64 { self.last_ownership_epoch }
public fun profile_season(self: &SoulPlayProfile): u64 { self.season }
public fun profile_completed(self: &SoulPlayProfile): u64 { self.completed_runs }
public fun profile_failed(self: &SoulPlayProfile): u64 { self.failed_runs }
public fun profile_aborted(self: &SoulPlayProfile): u64 { self.aborted_runs }
public fun profile_committed_abandons(self: &SoulPlayProfile): u64 { self.committed_abandons }
public fun profile_attribute_score(self: &SoulPlayProfile): u64 { self.attribute_score }
public fun profile_active_run(self: &SoulPlayProfile): &Option<ID> { &self.active_run_id }
public fun profile_latest_receipt(self: &SoulPlayProfile): &Option<ID> { &self.latest_receipt_id }
public fun profile_latest_outcome(self: &SoulPlayProfile): &Option<ID> { &self.latest_outcome_id }
public fun profile_active_injury(self: &SoulPlayProfile): &Option<ID> { &self.active_injury_id }
public fun run_id(self: &SoloRun): ID { object::id(self) }
public fun run_scene_root_id(self: &SoloRun): ID { self.scene_root_id }
public fun run_scene_version_id(self: &SoloRun): ID { self.scene_version_id }
public fun run_rule_package(self: &SoloRun): address { self.rule_package }
public fun run_template_id(self: &SoloRun): ID { self.template_id }
public fun run_profile_id(self: &SoloRun): ID { self.profile_id }
public fun run_reward_vault_id(self: &SoloRun): ID { self.reward_vault_id }
public fun run_treasury_id(self: &SoloRun): ID { self.treasury_id }
public fun run_soul_id(self: &SoloRun): ID { self.soul_id }
public fun run_owner_at_entry(self: &SoloRun): address { self.owner_at_entry }
public fun run_ownership_epoch(self: &SoloRun): u64 { self.ownership_epoch }
public fun run_phase(self: &SoloRun): u8 { self.phase }
public fun run_turn(self: &SoloRun): u64 { self.turn }
public fun run_created_at_ms(self: &SoloRun): u64 { self.created_at_ms }
public fun run_deadline_ms(self: &SoloRun): u64 { self.deadline_ms }
public fun run_event_count(self: &SoloRun): u64 { self.event_count }
public fun run_action_digest(self: &SoloRun): &vector<u8> { &self.action_digest }
public fun run_route(self: &SoloRun): &Option<u8> { &self.route }
public fun run_pending_action(self: &SoloRun): &Option<u8> { &self.pending_action }
public fun run_escrow(self: &SoloRun): u64 { self.escrow.value() }
public fun run_reward_reserve(self: &SoloRun): u64 { self.reward_reserve.value() }
public fun run_abandon_loss(self: &SoloRun): u64 { self.abandon_loss }
public fun run_has_committed_draw(self: &SoloRun): bool { self.has_committed_draw }
public fun run_random_settlement_pending(self: &SoloRun): bool {
    self.last_roll.is_some() && self.locked_random_spec.is_some()
}
public fun run_finalized(self: &SoloRun): bool { self.finalized }
public fun run_policy(self: &SoloRun): &OutcomePolicy { &self.policy }
public fun run_avatar(self: &SoloRun): &RunAvatarSnapshot { &self.avatar }

/// Read-only view after Tx B has applied the committed result exactly once.
/// Tx A and committed-but-unsettled Runs are both rejected.
public fun committed_random_result<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &SoloRun,
    ctx: &TxContext,
): (u64, u64, u64) {
    let _ = witness;
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    (*run.last_roll.borrow(), run.hp, run.resource)
}
public fun vault_id(self: &RewardVault): ID { object::id(self) }
public fun vault_scene_root_id(self: &RewardVault): ID { self.scene_root_id }
public fun vault_balance(self: &RewardVault): u64 { self.balance.value() }
public fun vault_funded_total(self: &RewardVault): u64 { self.funded_total }
public fun vault_paid_total(self: &RewardVault): u64 { self.paid_total }
public fun vault_reserved_total(self: &RewardVault): u64 { self.reserved_total }
public fun treasury_id(self: &SceneTreasury): ID { object::id(self) }
public fun treasury_scene_root_id(self: &SceneTreasury): ID { self.scene_root_id }
public fun treasury_balance(self: &SceneTreasury): u64 { self.balance.value() }
public fun treasury_entry_fees(self: &SceneTreasury): u64 { self.entry_fees_total }
public fun treasury_losses(self: &SceneTreasury): u64 { self.losses_total }
public fun receipt_run_id(self: &RunReceipt): ID { self.run_id }
public fun receipt_scene_version_id(self: &RunReceipt): ID { self.scene_version_id }
public fun receipt_soul_id(self: &RunReceipt): ID { self.soul_id }
public fun receipt_final_state(self: &RunReceipt): u8 { self.final_state }
public fun receipt_loss_amount(self: &RunReceipt): u64 { self.loss_amount }
public fun receipt_had_committed_draw(self: &RunReceipt): bool { self.had_committed_draw }
public fun receipt_abort_reason(self: &RunReceipt): u8 { self.abort_reason }
public fun receipt_outcome_id(self: &RunReceipt): &Option<ID> { &self.outcome_id }
public fun receipt_action_digest(self: &RunReceipt): &vector<u8> { &self.action_digest }
public fun outcome_soul_id(self: &AcceptedOutcome): ID { self.soul_id }
public fun outcome_receipt_id(self: &AcceptedOutcome): ID { self.receipt_id }
public fun outcome_namespace(self: &AcceptedOutcome): &vector<u8> { &self.namespace }
public fun outcome_narrative_code(self: &AcceptedOutcome): u16 { self.narrative_code }
public fun item_source_receipt(self: &GameItem): ID { self.source_receipt_id }
public fun item_soul_id(self: &GameItem): ID { self.soul_id }
public fun item_template(self: &GameItem): u64 { self.template }
public fun item_durability(self: &GameItem): u16 { self.durability }
public fun injury_source_receipt(self: &Injury): ID { self.source_receipt_id }
public fun injury_soul_id(self: &Injury): ID { self.soul_id }
public fun injury_severity(self: &Injury): u8 { self.severity }
public fun injury_recover_at(self: &Injury): u64 { self.recover_at_ms }

public fun phase_lobby(): u8 { PHASE_LOBBY }
public fun phase_locked(): u8 { PHASE_LOCKED }
public fun phase_choose_route(): u8 { PHASE_CHOOSE_ROUTE }
public fun phase_submit_actions(): u8 { PHASE_SUBMIT_ACTIONS }
public fun phase_resolve_turn(): u8 { PHASE_RESOLVE_TURN }
public fun phase_encounter_result(): u8 { PHASE_ENCOUNTER_RESULT }
public fun phase_continue_or_retreat(): u8 { PHASE_CONTINUE_OR_RETREAT }
public fun phase_finalized(): u8 { PHASE_FINALIZED }
public fun phase_aborted(): u8 { PHASE_ABORTED }
public fun final_state_success(): u8 { FINAL_STATE_SUCCESS }
public fun final_state_retreated(): u8 { FINAL_STATE_RETREATED }
public fun final_state_defeat(): u8 { FINAL_STATE_DEFEAT }
public fun final_state_timeout(): u8 { FINAL_STATE_TIMEOUT }
public fun final_state_ownership_changed(): u8 { FINAL_STATE_OWNERSHIP_CHANGED }
public fun random_method_none(): u8 { RANDOM_NONE }
public fun random_method_native_sui(): u8 { RANDOM_NATIVE_SUI }
public fun abort_reason_timeout(): u8 { ABORT_REASON_TIMEOUT }
public fun abort_reason_ownership_changed(): u8 { ABORT_REASON_OWNERSHIP_CHANGED }

// -- Test adapters: same invariant cores, raw Soul values only because the
// upstream Soul package intentionally exposes no test constructor cross-package. --

#[test_only]
public fun new_profile_for_testing(
    registry_obj: &mut SceneRegistry,
    soul_id: ID,
    owner: address,
    epoch: u64,
    ctx: &mut TxContext,
): SoulPlayProfile {
    assert!(ctx.sender() == owner, ENotSoulOwner);
    new_profile_from_values(registry_obj, soul_id, epoch, ctx)
}

#[test_only]
public fun new_economy_for_testing(
    scene_root_id: ID,
    ctx: &mut TxContext,
): (RewardVault, SceneTreasury) {
    (
        RewardVault {
            id: object::new(ctx),
            version: VERSION,
            scene_root_id,
            balance: balance::zero(),
            funded_total: 0,
            paid_total: 0,
            reserved_total: 0,
        },
        SceneTreasury {
            id: object::new(ctx),
            version: VERSION,
            scene_root_id,
            balance: balance::zero(),
            entry_fees_total: 0,
            losses_total: 0,
        },
    )
}

#[test_only]
public fun new_solo_run_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    profile: &mut SoulPlayProfile,
    owner: address,
    epoch: u64,
    soul_id: ID,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    payment: Coin<SUI>,
    policy: OutcomePolicy,
    avatar: RunAvatarSnapshot,
    now_ms: u64,
    ctx: &mut TxContext,
): SoloRun {
    let _ = witness;
    new_solo_run_from_values(
        cap,
        version,
        profile,
        owner,
        epoch,
        soul_id,
        vault,
        treasury,
        payment,
        policy,
        avatar,
        now_ms,
        ctx,
    )
}

#[test_only]
public fun lock_run_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    now_ms: u64,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    lock_core(cap, version, run, now_ms);
}

#[test_only]
public fun begin_route_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    now_ms: u64,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, now_ms);
    transition(run, PHASE_LOCKED, PHASE_CHOOSE_ROUTE);
}

#[test_only]
public fun choose_route_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    route: u8,
    now_ms: u64,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, now_ms);
    assert!(run.phase == PHASE_CHOOSE_ROUTE && route <= 7, EWrongPhase);
    run.route = option::some(route);
    record_event(run, 1, b"test-route");
    transition(run, PHASE_CHOOSE_ROUTE, PHASE_SUBMIT_ACTIONS);
}

#[test_only]
public fun submit_action_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    action: u8,
    now_ms: u64,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    assert_cap_and_version(cap, version, run);
    assert_active_before_deadline(run, now_ms);
    assert!(run.phase == PHASE_SUBMIT_ACTIONS && action <= 15, EWrongPhase);
    run.pending_action = option::some(action);
    record_event(run, 2, b"test-action");
    transition(run, PHASE_SUBMIT_ACTIONS, PHASE_RESOLVE_TURN);
}

#[test_only]
public fun resolve_seeded_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    success_threshold: u64,
    failure_damage: u64,
    success_resource: u64,
    now_ms: u64,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    assert_cap_and_version(cap, version, run);
    let settlement_deadline_ms =
        prepare_random_turn(run, success_threshold, failure_damage, success_resource, now_ms);
    let mut generator = random::new_generator_from_seed_for_testing(b"infinite-flow-engine-test");
    let roll = generator.generate_u64_in_range(1, 100);
    commit_roll(run, roll, b"test-draw-transaction", settlement_deadline_ms);
}

/// Deterministic Tx A adapter for cross-package integration tests. It shares
/// production prevalidation, LockedRandomSpec construction and commit tail.
#[test_only]
public fun resolve_roll_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    success_threshold: u64,
    failure_damage: u64,
    success_resource: u64,
    roll: u64,
    now_ms: u64,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    assert_cap_and_version(cap, version, run);
    assert!(roll >= 1 && roll <= 100, EInvalidRandomBounds);
    let settlement_deadline_ms =
        prepare_random_turn(run, success_threshold, failure_damage, success_resource, now_ms);
    commit_roll(run, roll, b"test-draw-transaction", settlement_deadline_ms);
}

#[test_only]
public fun settle_committed_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
): (u64, u64, u64) {
    let _ = witness;
    assert_live_identity_values(run, owner, epoch);
    assert_cap_and_version(cap, version, run);
    settle_random_core(run, now_ms, ctx)
}

#[test_only]
public fun open_continue_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    now_ms: u64,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    assert_active_before_deadline(run, now_ms);
    transition(run, PHASE_ENCOUNTER_RESULT, PHASE_CONTINUE_OR_RETREAT);
}

#[test_only]
public fun open_committed_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_identity_values(run, owner, epoch);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    assert_active_before_deadline(run, now_ms);
    transition(run, PHASE_ENCOUNTER_RESULT, PHASE_CONTINUE_OR_RETREAT);
}

/// Keeper-capable raw identity adapter for cross-package committed event tests.
#[test_only]
public fun record_committed_template_event_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    code: u8,
    summary: vector<u8>,
    now_ms: u64,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_identity_values(run, owner, epoch);
    assert_cap_and_version(cap, version, run);
    record_committed_template_event_core(run, code, summary, now_ms, ctx);
}

#[test_only]
public fun continue_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    sender: address,
    now_ms: u64,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_values(run, owner, epoch, sender);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    continue_core(run, now_ms);
}

#[test_only]
public fun continue_committed_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
) {
    let _ = witness;
    assert_live_identity_values(run, owner, epoch);
    assert_cap_and_version(cap, version, run);
    assert_random_settled(run, ctx);
    continue_core(run, now_ms);
}

#[test_only]
public fun finalize_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    current_owner: address,
    current_epoch: u64,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    let _ = witness;
    assert_live_values(run, current_owner, current_epoch, ctx.sender());
    finalize_core(
        cap,
        version,
        run,
        profile,
        current_owner,
        current_epoch,
        vault,
        treasury,
        delta,
        now_ms,
        ctx,
    )
}

#[test_only]
public fun finalize_committed_for_testing<T: drop>(
    witness: T,
    cap: &SceneTemplateCap<T>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    current_owner: address,
    current_epoch: u64,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    let _ = witness;
    assert_live_identity_values(run, current_owner, current_epoch);
    finalize_core(
        cap,
        version,
        run,
        profile,
        current_owner,
        current_epoch,
        vault,
        treasury,
        delta,
        now_ms,
        ctx,
    )
}

#[test_only]
public fun abort_owner_values_for_testing(
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    current_owner: address,
    current_epoch: u64,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    let changed = current_owner != run.owner_at_entry || current_epoch != run.ownership_epoch;
    assert!(changed, EOwnershipUnchanged);
    abort_core(
        run,
        profile,
        vault,
        treasury,
        FINAL_STATE_OWNERSHIP_CHANGED,
        ABORT_REASON_OWNERSHIP_CHANGED,
        now_ms,
        ctx,
    )
}

#[test_only]
public fun abort_timeout_at_for_testing(
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    assert!(now_ms > run.deadline_ms, EDeadlineNotPassed);
    abort_core(
        run,
        profile,
        vault,
        treasury,
        FINAL_STATE_TIMEOUT,
        ABORT_REASON_TIMEOUT,
        now_ms,
        ctx,
    )
}

#[test_only]
public fun set_random_tx_digest_for_testing(run: &mut SoloRun, digest: vector<u8>) {
    assert!(run.last_roll.is_some(), ERandomNotResolved);
    run.random_tx_digest = option::some(digest);
}

#[test_only]
public fun run_hp_for_testing(run: &SoloRun): u64 { run.hp }

#[test_only]
public fun run_resource_for_testing(run: &SoloRun): u64 { run.resource }

#[test_only]
public fun set_attribute_score_for_testing(profile: &mut SoulPlayProfile, score: u64) {
    assert!(score <= MAX_ATTRIBUTE_SCORE, EOutcomePolicyExceeded);
    profile.attribute_score = score;
}

#[test_only]
public fun new_injury_for_testing(
    profile: &mut SoulPlayProfile,
    soul_id: ID,
    recover_at_ms: u64,
    ctx: &mut TxContext,
): Injury {
    assert!(profile.soul_id == soul_id, EProfileMismatch);
    assert!(profile.active_injury_id.is_none(), EProfileAlreadyInjured);
    let injury = Injury {
        id: object::new(ctx),
        version: VERSION,
        soul_id,
        template: 1,
        severity: 1,
        source_receipt_id: object::id_from_address(@0xF001),
        effective_at_ms: 1,
        recover_at_ms,
        treatment_code: 0,
        affected_template_id: object::id_from_address(@0xF002),
    };
    profile.active_injury_id = option::some(object::id(&injury));
    injury
}

#[test_only]
public fun recover_injury_values_for_testing(
    profile: &mut SoulPlayProfile,
    injury: &Injury,
    current_soul_id: ID,
    current_owner: address,
    sender: address,
    now_ms: u64,
) {
    assert!(sender == current_owner, ENotSoulOwner);
    recover_injury_core(profile, injury, current_soul_id, now_ms);
}

#[test_only]
public fun destroy_injury_for_testing(injury: Injury) {
    let Injury {
        id,
        version: _,
        soul_id: _,
        template: _,
        severity: _,
        source_receipt_id: _,
        effective_at_ms: _,
        recover_at_ms: _,
        treatment_code: _,
        affected_template_id: _,
    } = injury;
    id.delete();
}

#[test_only]
public fun destroy_profile_for_testing(profile: SoulPlayProfile) {
    let SoulPlayProfile {
        id,
        version: _,
        soul_id: _,
        created_ownership_epoch: _,
        last_ownership_epoch: _,
        season: _,
        completed_runs: _,
        failed_runs: _,
        aborted_runs: _,
        committed_abandons: _,
        attribute_score: _,
        active_run_id: _,
        latest_receipt_id: _,
        latest_outcome_id: _,
        active_injury_id: _,
    } = profile;
    id.delete();
}

#[test_only]
public fun destroy_run_for_testing(run: SoloRun) {
    let SoloRun {
        id,
        version: _,
        scene_root_id: _,
        scene_version_id: _,
        rule_package: _,
        template_id: _,
        profile_id: _,
        reward_vault_id: _,
        treasury_id: _,
        soul_id: _,
        owner_at_entry: _,
        ownership_epoch: _,
        escrow_provider: _,
        phase: _,
        turn: _,
        created_at_ms: _,
        deadline_ms: _,
        turn_timeout_ms: _,
        max_turns: _,
        max_events: _,
        max_damage_per_turn: _,
        event_count: _,
        action_digest: _,
        route: _,
        pending_action: _,
        last_roll: _,
        random_tx_digest: _,
        locked_random_spec: _,
        has_committed_draw: _,
        hp: _,
        resource: _,
        escrow,
        reward_reserve,
        abandon_loss: _,
        policy: _,
        avatar: _,
        finalized: _,
    } = run;
    balance::destroy_zero(escrow);
    balance::destroy_zero(reward_reserve);
    id.delete();
}

#[test_only]
public fun destroy_vault_for_testing(vault: RewardVault) {
    let RewardVault {
        id,
        version: _,
        scene_root_id: _,
        balance,
        funded_total: _,
        paid_total: _,
        reserved_total: _,
    } = vault;
    balance::destroy_zero(balance);
    id.delete();
}

#[test_only]
public fun destroy_treasury_for_testing(treasury: SceneTreasury) {
    let SceneTreasury {
        id,
        version: _,
        scene_root_id: _,
        balance,
        entry_fees_total: _,
        losses_total: _,
    } = treasury;
    balance::destroy_zero(balance);
    id.delete();
}
