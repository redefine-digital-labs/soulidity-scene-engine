#[test_only]
module soulidity_scene_engine::mock_template;

//! A deliberately separate module that proves the P0 ABI is composable.
//! Real game packages define their own zero-field witness and expose the same
//! wallet-facing facade without changing the engine.

use soulidity::soul::SoulState;
use soulidity_scene_engine::registry::{
    SceneAdminCap,
    SceneRegistry,
    SceneRoot,
    SceneTemplateCap,
    SceneVersion,
    VersionConfig,
};
use soulidity_scene_engine::runtime::{
    OutcomeDelta,
    OutcomePolicy,
    RewardVault,
    RunAvatarSnapshot,
    SceneTreasury,
    SoloRun,
    SoulPlayProfile,
};
use sui::clock::Clock;
use sui::coin::Coin;
use sui::random::Random;
use sui::sui::SUI;

public struct MOCK_TEMPLATE has drop {}

public fun publish(
    registry_obj: &mut SceneRegistry,
    root: &mut SceneRoot,
    admin_cap: &SceneAdminCap,
    config: VersionConfig,
    ctx: &mut TxContext,
): (SceneVersion, SceneTemplateCap<MOCK_TEMPLATE>) {
    soulidity_scene_engine::registry::publish_version(
        MOCK_TEMPLATE {},
        registry_obj,
        root,
        admin_cap,
        config,
        ctx,
    )
}

public fun publish_shared(
    registry_obj: &mut SceneRegistry,
    root: &mut SceneRoot,
    admin_cap: &SceneAdminCap,
    config: VersionConfig,
    ctx: &mut TxContext,
) {
    soulidity_scene_engine::registry::publish_version_shared(
        MOCK_TEMPLATE {},
        registry_obj,
        root,
        admin_cap,
        config,
        ctx,
    )
}

public fun new_run(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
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
    clock: &Clock,
    ctx: &mut TxContext,
): SoloRun {
    soulidity_scene_engine::runtime::new_solo_run(
        MOCK_TEMPLATE {},
        cap,
        registry_obj,
        root,
        version,
        profile,
        state,
        vault,
        treasury,
        payment,
        policy,
        avatar,
        clock,
        ctx,
    )
}

public fun lock(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::lock_run(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        clock,
        ctx,
    )
}

public fun begin(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::begin_route_choice(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        clock,
        ctx,
    )
}

public fun choose(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    route: u8,
    summary: vector<u8>,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::choose_route(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        route,
        summary,
        clock,
        ctx,
    )
}

public fun submit(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    action: u8,
    summary: vector<u8>,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::submit_action(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        action,
        summary,
        clock,
        ctx,
    )
}

#[allow(lint(public_random))]
public fun resolve(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    random: &Random,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    // Mock rule table: 60% success, 12 HP loss, +1 resource.
    soulidity_scene_engine::runtime::resolve_random_turn(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        random,
        60,
        12,
        1,
        clock,
        ctx,
    )
}

public fun open_continue(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::open_continue_or_retreat(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        clock,
        ctx,
    )
}

public fun open_committed(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::open_committed_continue_or_retreat(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        clock,
        ctx,
    )
}

public fun settle_committed(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock: &Clock,
    ctx: &TxContext,
): (u64, u64, u64) {
    soulidity_scene_engine::runtime::settle_committed_random_result(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        clock,
        ctx,
    )
}

public fun committed_result(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &SoloRun,
    ctx: &TxContext,
): (u64, u64, u64) {
    soulidity_scene_engine::runtime::committed_random_result(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        ctx,
    )
}

public fun continue_run(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::continue_run(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        clock,
        ctx,
    )
}

public fun continue_committed(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::continue_committed_run(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        clock,
        ctx,
    )
}

public fun record_committed(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &SoulState,
    code: u8,
    summary: vector<u8>,
    clock: &Clock,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::record_committed_template_event(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        state,
        code,
        summary,
        clock,
        ctx,
    )
}

public fun finalize(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    state: &SoulState,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    soulidity_scene_engine::runtime::finalize_run(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        profile,
        state,
        vault,
        treasury,
        delta,
        clock,
        ctx,
    )
}

public fun finalize_committed(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    state: &SoulState,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    soulidity_scene_engine::runtime::finalize_committed_run(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        profile,
        state,
        vault,
        treasury,
        delta,
        clock,
        ctx,
    )
}

// Test-only raw-Soul wrappers. They still require this module's private
// witness, proving a shared SceneTemplateCap alone cannot drive the runtime.

public fun new_run_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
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
    soulidity_scene_engine::runtime::new_solo_run_for_testing(
        MOCK_TEMPLATE {},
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

public fun lock_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
) {
    soulidity_scene_engine::runtime::lock_run_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        now_ms,
    )
}

public fun begin_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
) {
    soulidity_scene_engine::runtime::begin_route_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        now_ms,
    )
}

public fun choose_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    route: u8,
    now_ms: u64,
) {
    soulidity_scene_engine::runtime::choose_route_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        route,
        now_ms,
    )
}

public fun submit_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    action: u8,
    now_ms: u64,
) {
    soulidity_scene_engine::runtime::submit_action_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        action,
        now_ms,
    )
}

public fun resolve_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
) {
    soulidity_scene_engine::runtime::resolve_seeded_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        60,
        12,
        1,
        now_ms,
    )
}

public fun resolve_roll_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    roll: u64,
    now_ms: u64,
) {
    soulidity_scene_engine::runtime::resolve_roll_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        60,
        12,
        1,
        roll,
        now_ms,
    )
}

public fun settle_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
): (u64, u64, u64) {
    soulidity_scene_engine::runtime::settle_committed_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        now_ms,
        ctx,
    )
}

public fun record_committed_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    code: u8,
    summary: vector<u8>,
    now_ms: u64,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::record_committed_template_event_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        code,
        summary,
        now_ms,
        ctx,
    )
}

public fun open_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::open_continue_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        now_ms,
        ctx,
    )
}

public fun open_committed_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::open_committed_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        now_ms,
        ctx,
    )
}

public fun continue_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::continue_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        owner,
        now_ms,
        ctx,
    )
}

public fun continue_committed_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    owner: address,
    epoch: u64,
    now_ms: u64,
    ctx: &TxContext,
) {
    soulidity_scene_engine::runtime::continue_committed_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        owner,
        epoch,
        now_ms,
        ctx,
    )
}

public fun finalize_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    owner: address,
    epoch: u64,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    soulidity_scene_engine::runtime::finalize_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        profile,
        owner,
        epoch,
        vault,
        treasury,
        delta,
        now_ms,
        ctx,
    )
}

public fun finalize_committed_for_testing(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
    profile: &mut SoulPlayProfile,
    owner: address,
    epoch: u64,
    vault: &mut RewardVault,
    treasury: &mut SceneTreasury,
    delta: OutcomeDelta,
    now_ms: u64,
    ctx: &mut TxContext,
) {
    soulidity_scene_engine::runtime::finalize_committed_for_testing(
        MOCK_TEMPLATE {},
        cap,
        version,
        run,
        profile,
        owner,
        epoch,
        vault,
        treasury,
        delta,
        now_ms,
        ctx,
    )
}
