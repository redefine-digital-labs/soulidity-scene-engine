#[test_only]
module soulidity_scene_engine::runtime_tests;

use soulidity_scene_engine::mock_template::{Self as mock, MOCK_TEMPLATE};
use soulidity_scene_engine::registry::{
    Self as registry,
    RegistryAdminCap,
    SceneAdminCap,
    SceneRegistry,
    SceneRoot,
    SceneTemplateCap,
    SceneVersion,
};
use soulidity_scene_engine::runtime::{
    Self as runtime,
    RewardVault,
    SceneTreasury,
    SoloRun,
    SoulPlayProfile,
};
use sui::coin;
use sui::sui::SUI;
use sui::tx_context;

const OWNER: address = @0xA11CE;
const OTHER: address = @0xB0B;
const SOUL_ID_ADDR: address = @0x501;
const TEMPLATE_ID_ADDR: address = @0x701;
const MANIFEST_ID_ADDR: address = @0x702;

fun new_context(sender: address, hint: u64): TxContext {
    tx_context::new_from_hint(sender, hint, 0, 0, 0)
}

fun config_with_timeout(
    max_events: u64,
    entry_fee: u64,
    turn_timeout_ms: u64,
): registry::VersionConfig {
    registry::new_version_config(
        object::id_from_address(TEMPLATE_ID_ADDR),
        1,
        object::id_from_address(MANIFEST_ID_ADDR),
        b"content-hash-v1",
        1,
        0,
        8,
        turn_timeout_ms,
        entry_fee,
        20,
        100,
        max_events,
        1,
        1,
        25,
        b"soulidity.outcome.v1",
        b"scene:test:1:stats",
        7_000,
        1_000,
        2_000,
        0,
    )
}

fun config(max_events: u64, entry_fee: u64): registry::VersionConfig {
    config_with_timeout(max_events, entry_fee, 1_000)
}

fun policy(max_reward: u64, abandon_loss: u64): runtime::OutcomePolicy {
    runtime::new_outcome_policy(
        b"scene:test:1:stats",
        10,
        5,
        10,
        abandon_loss,
        max_reward,
        1,
        false,
        true,
    )
}

fun avatar(soul_id: ID, owner: address, epoch: u64): runtime::RunAvatarSnapshot {
    runtime::new_avatar_snapshot(
        soul_id,
        owner,
        epoch,
        0,
        b"walrus://avatar",
        option::none(),
        option::none(),
        option::none(),
        b"recipe-hash",
        b"projection-hash",
        option::none(),
        b"loadout-hash",
    )
}

fun fixture(
    max_events: u64,
    entry_fee: u64,
    ctx: &mut TxContext,
): (
    SceneRegistry,
    RegistryAdminCap,
    SceneRoot,
    SceneAdminCap,
    SceneVersion,
    SceneTemplateCap<MOCK_TEMPLATE>,
    SoulPlayProfile,
    RewardVault,
    SceneTreasury,
    SoloRun,
) {
    let soul_id = object::id_from_address(SOUL_ID_ADDR);
    let (mut registry_obj, registry_cap) =
        registry::new_registry_for_testing(OWNER, ctx);
    let (mut root, scene_admin) = registry::new_scene(&mut registry_obj, OWNER, ctx);
    let (version, template_cap) =
        mock::publish(&mut registry_obj, &mut root, &scene_admin, config(max_events, entry_fee), ctx);
    let mut profile =
        runtime::new_profile_for_testing(&mut registry_obj, soul_id, OWNER, 7, ctx);
    let (mut vault, mut treasury) =
        runtime::new_economy_for_testing(registry::scene_root_id(&root), ctx);
    runtime::fund_vault(&mut vault, coin::mint_for_testing<SUI>(1_000, ctx));
    let policy = policy(100, 4);
    let avatar = avatar(soul_id, OWNER, 7);
    let payment = coin::mint_for_testing<SUI>(entry_fee + 10, ctx);
    let run = mock::new_run_for_testing(
        &template_cap,
        &version,
        &mut profile,
        OWNER,
        7,
        soul_id,
        &mut vault,
        &mut treasury,
        payment,
        policy,
        avatar,
        10,
        ctx,
    );
    (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        template_cap,
        profile,
        vault,
        treasury,
        run,
    )
}

fun advance_to_resolve_turn(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
) {
    mock::lock_for_testing(cap, version, run, OWNER, 7, 11);
    assert!(runtime::run_phase(run) == runtime::phase_locked());
    mock::begin_for_testing(cap, version, run, OWNER, 7, 12);
    assert!(runtime::run_phase(run) == runtime::phase_choose_route());
    mock::choose_for_testing(cap, version, run, OWNER, 7, 2, 13);
    assert!(runtime::run_phase(run) == runtime::phase_submit_actions());
    mock::submit_for_testing(cap, version, run, OWNER, 7, 3, 14);
    assert!(runtime::run_phase(run) == runtime::phase_resolve_turn());
}

fun advance_to_committed_draw(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
) {
    advance_to_resolve_turn(cap, version, run);
    mock::resolve_for_testing(cap, version, run, OWNER, 7, 15);
    assert!(runtime::run_phase(run) == runtime::phase_encounter_result());
    assert!(runtime::run_random_settlement_pending(run));
}

fun advance_to_encounter(
    cap: &SceneTemplateCap<MOCK_TEMPLATE>,
    version: &SceneVersion,
    run: &mut SoloRun,
) {
    advance_to_committed_draw(cap, version, run);
    let settle_ctx = new_context(OWNER, 98);
    let (_roll, _hp, _resource) =
        mock::settle_for_testing(cap, version, run, OWNER, 7, 16, &settle_ctx);
    assert!(!runtime::run_random_settlement_pending(run));
}

fun success_delta(now_ms: u64): runtime::OutcomeDelta {
    runtime::new_outcome_delta(
        runtime::final_state_success(),
        2,
        0,
        25,
        5,
        7,
        100,
        true,
        1,
        1,
        now_ms + 1_000,
        0,
        42,
        b"victory-digest",
    )
}

fun transfer_fixture(
    registry_obj: SceneRegistry,
    registry_cap: RegistryAdminCap,
    root: SceneRoot,
    scene_admin: SceneAdminCap,
    version: SceneVersion,
    template_cap: SceneTemplateCap<MOCK_TEMPLATE>,
    profile: SoulPlayProfile,
    vault: RewardVault,
    treasury: SceneTreasury,
    run: SoloRun,
) {
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(version, OWNER);
    transfer::public_transfer(template_cap, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    transfer::public_transfer(run, OWNER);
}

#[test]
fun cross_module_template_completes_solo_run() {
    let mut ctx = new_context(OWNER, 1);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        template_cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    let pinned_version = runtime::run_scene_version_id(&run);
    advance_to_encounter(&template_cap, &version, &mut run);
    let result_ctx = new_context(OWNER, 99);
    let (roll, hp, resource) =
        mock::committed_result(&template_cap, &version, &run, &result_ctx);
    assert!(roll >= 1 && roll <= 100);
    assert!(hp <= 100);
    assert!(resource <= 1);
    mock::open_for_testing(
        &template_cap,
        &version,
        &mut run,
        OWNER,
        7,
        16,
        &result_ctx,
    );
    assert!(runtime::run_phase(&run) == runtime::phase_continue_or_retreat());
    assert!(runtime::run_scene_version_id(&run) == pinned_version);
    mock::finalize_for_testing(
        &template_cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        success_delta(17),
        17,
        &mut ctx,
    );
    assert!(runtime::run_finalized(&run));
    assert!(runtime::run_phase(&run) == runtime::phase_finalized());
    assert!(runtime::run_escrow(&run) == 0);
    assert!(runtime::profile_completed(&profile) == 1);
    assert!(runtime::profile_attribute_score(&profile) == 2);
    assert!(runtime::profile_active_run(&profile).is_none());
    assert!(runtime::profile_latest_receipt(&profile).is_some());
    assert!(runtime::profile_active_injury(&profile).is_some());
    assert!(runtime::vault_balance(&vault) == 975);
    assert!(runtime::vault_paid_total(&vault) == 25);
    assert!(runtime::vault_reserved_total(&vault) == 0);
    assert!(
        runtime::vault_balance(&vault)
            + runtime::vault_paid_total(&vault)
            + runtime::vault_reserved_total(&vault)
            == runtime::vault_funded_total(&vault),
    );
    assert!(runtime::treasury_losses(&treasury) == 5);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        template_cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
#[expected_failure(abort_code = 107, location = soulidity_scene_engine::runtime)]
fun run_cannot_finalize_twice() {
    let mut ctx = new_context(OWNER, 2);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    advance_to_encounter(&cap, &version, &mut run);
    mock::finalize_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        success_delta(17),
        17,
        &mut ctx,
    );
    mock::finalize_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        success_delta(18),
        18,
        &mut ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 110, location = soulidity_scene_engine::runtime)]
fun random_capacity_fails_before_draw() {
    let mut ctx = new_context(OWNER, 3);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(2, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    mock::lock_for_testing(&cap, &version, &mut run, OWNER, 7, 11);
    mock::begin_for_testing(&cap, &version, &mut run, OWNER, 7, 12);
    mock::choose_for_testing(&cap, &version, &mut run, OWNER, 7, 2, 13);
    mock::submit_for_testing(&cap, &version, &mut run, OWNER, 7, 3, 14);
    assert!(runtime::run_event_count(&run) == 2);
    // resolve_seeded_for_testing performs this capacity assertion before
    // constructing its RandomGenerator.
    mock::resolve_for_testing(&cap, &version, &mut run, OWNER, 7, 15);
    abort 999
}

#[test]
fun draw_tx_commits_without_applying_outcome_and_tx_b_applies_once() {
    let mut ctx = new_context(OWNER, 33);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    advance_to_committed_draw(&cap, &version, &mut run);
    assert!(runtime::run_hp_for_testing(&run) == 100);
    assert!(runtime::run_resource_for_testing(&run) == 0);
    assert!(runtime::run_random_settlement_pending(&run));

    let keeper_ctx = new_context(OTHER, 330);
    let (roll, hp, resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &keeper_ctx);
    if (roll <= 60) {
        assert!(hp == 100 && resource == 1);
    } else {
        assert!(hp == 88 && resource == 0);
    };
    assert!(runtime::run_hp_for_testing(&run) == hp);
    assert!(runtime::run_resource_for_testing(&run) == resource);
    assert!(!runtime::run_random_settlement_pending(&run));
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
fun explicit_roll_test_adapter_covers_success_and_keeper_event() {
    let mut ctx = new_context(OWNER, 37);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    advance_to_resolve_turn(&cap, &version, &mut run);
    mock::resolve_roll_for_testing(&cap, &version, &mut run, OWNER, 7, 1, 15);
    assert!(runtime::run_hp_for_testing(&run) == 100);
    assert!(runtime::run_resource_for_testing(&run) == 0);

    let keeper_ctx = new_context(OTHER, 370);
    let (roll, hp, resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &keeper_ctx);
    assert!(roll == 1 && hp == 100 && resource == 1);
    let before_event = runtime::run_event_count(&run);
    mock::record_committed_for_testing(
        &cap,
        &version,
        &mut run,
        OWNER,
        7,
        9,
        b"keeper-event",
        16,
        &keeper_ctx,
    );
    assert!(runtime::run_event_count(&run) == before_event + 1);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
fun explicit_roll_test_adapter_covers_failure() {
    let mut ctx = new_context(OWNER, 38);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    advance_to_resolve_turn(&cap, &version, &mut run);
    mock::resolve_roll_for_testing(&cap, &version, &mut run, OWNER, 7, 100, 15);
    let settle_ctx = new_context(OWNER, 380);
    let (roll, hp, resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &settle_ctx);
    assert!(roll == 100 && hp == 88 && resource == 0);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
#[expected_failure(abort_code = 113, location = soulidity_scene_engine::runtime)]
fun explicit_roll_test_adapter_rejects_out_of_range_roll() {
    let mut ctx = new_context(OWNER, 39);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    advance_to_resolve_turn(&cap, &version, &mut run);
    mock::resolve_roll_for_testing(&cap, &version, &mut run, OWNER, 7, 0, 15);
    abort 999
}

#[test]
#[expected_failure(abort_code = 131, location = soulidity_scene_engine::runtime)]
fun committed_random_result_cannot_apply_twice() {
    let mut ctx = new_context(OWNER, 34);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    advance_to_committed_draw(&cap, &version, &mut run);
    let settle_ctx = new_context(OTHER, 340);
    let (_first_roll, _first_hp, _first_resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &settle_ctx);
    let (_retry_roll, _retry_hp, _retry_resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &settle_ctx);
    abort 999
}

#[test]
#[expected_failure(abort_code = 128, location = soulidity_scene_engine::runtime)]
fun random_settlement_rejects_draw_transaction() {
    let mut ctx = new_context(OWNER, 35);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    advance_to_committed_draw(&cap, &version, &mut run);
    runtime::set_random_tx_digest_for_testing(&mut run, *ctx.digest());
    let (_roll, _hp, _resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &ctx);
    abort 999
}

#[test]
#[expected_failure(abort_code = 132, location = soulidity_scene_engine::runtime)]
fun continue_rejects_unsettled_committed_draw() {
    let mut ctx = new_context(OWNER, 36);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    advance_to_committed_draw(&cap, &version, &mut run);
    let settle_ctx = new_context(OWNER, 360);
    mock::continue_for_testing(
        &cap,
        &version,
        &mut run,
        OWNER,
        7,
        16,
        &settle_ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 128, location = soulidity_scene_engine::runtime)]
fun random_result_unreadable_in_draw_transaction() {
    let mut ctx = new_context(OWNER, 14);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    advance_to_committed_draw(&cap, &version, &mut run);
    runtime::set_random_tx_digest_for_testing(&mut run, *ctx.digest());
    let (_roll, _hp, _resource) = mock::committed_result(&cap, &version, &run, &ctx);
    abort 999
}

#[test]
#[expected_failure(abort_code = 128, location = soulidity_scene_engine::runtime)]
fun finalize_rejects_draw_transaction() {
    let mut ctx = new_context(OWNER, 15);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    advance_to_committed_draw(&cap, &version, &mut run);
    runtime::set_random_tx_digest_for_testing(&mut run, *ctx.digest());
    mock::finalize_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        success_delta(17),
        17,
        &mut ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 102, location = soulidity_scene_engine::runtime)]
fun changed_epoch_cannot_act() {
    let mut ctx = new_context(OWNER, 4);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    mock::lock_for_testing(&cap, &version, &mut run, OWNER, 8, 11);
    abort 999
}

#[test]
#[expected_failure(abort_code = 126, location = soulidity_scene_engine::runtime)]
fun run_rejects_replacement_scene_version() {
    let mut ctx = new_context(OWNER, 12);
    let (
        mut registry_obj,
        registry_cap,
        mut root,
        scene_admin,
        version_one,
        cap_one,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    let (version_two, cap_two) =
        mock::publish(&mut registry_obj, &mut root, &scene_admin, config(16, 0), &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(version_one, OWNER);
    transfer::public_transfer(cap_one, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(treasury, OWNER);
    mock::lock_for_testing(&cap_two, &version_two, &mut run, OWNER, 7, 11);
    abort 999
}

#[test]
fun ownership_change_has_receipt_only_abort_path() {
    let mut ctx = new_context(OWNER, 5);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    advance_to_encounter(&cap, &version, &mut run);
    runtime::abort_owner_values_for_testing(
        &mut run,
        &mut profile,
        &mut vault,
        &mut treasury,
        OTHER,
        8,
        20,
        &mut ctx,
    );
    assert!(runtime::run_finalized(&run));
    assert!(runtime::run_phase(&run) == runtime::phase_aborted());
    assert!(runtime::run_escrow(&run) == 0);
    // Profile is intentionally unchanged: the ownership-change receipt is
    // history, not an AcceptedOutcome imposed on the new owner.
    assert!(runtime::profile_completed(&profile) == 0);
    assert!(runtime::profile_failed(&profile) == 0);
    assert!(runtime::profile_aborted(&profile) == 1);
    assert!(runtime::profile_committed_abandons(&profile) == 0);
    assert!(runtime::profile_active_run(&profile).is_none());
    assert!(runtime::treasury_losses(&treasury) == 4);
    assert!(runtime::vault_balance(&vault) == 1_000);
    assert!(runtime::vault_reserved_total(&vault) == 0);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
fun pre_draw_timeout_refunds_and_clears_profile() {
    let mut ctx = new_context(OWNER, 6);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    let deadline = runtime::run_deadline_ms(&run);
    runtime::abort_timeout_at_for_testing(
        &mut run,
        &mut profile,
        &mut vault,
        &mut treasury,
        deadline + 1,
        &mut ctx,
    );
    assert!(runtime::run_phase(&run) == runtime::phase_aborted());
    assert!(runtime::run_escrow(&run) == 0);
    assert!(runtime::treasury_losses(&treasury) == 0);
    assert!(runtime::vault_balance(&vault) == 1_000);
    assert!(runtime::vault_reserved_total(&vault) == 0);
    assert!(runtime::profile_aborted(&profile) == 1);
    assert!(runtime::profile_committed_abandons(&profile) == 0);
    assert!(runtime::profile_active_run(&profile).is_none());
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
#[expected_failure(abort_code = 116, location = soulidity_scene_engine::runtime)]
fun outcome_cannot_exceed_entry_policy() {
    let mut ctx = new_context(OWNER, 7);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    advance_to_encounter(&cap, &version, &mut run);
    let excessive = runtime::new_outcome_delta(
        runtime::final_state_success(),
        11,
        0,
        25,
        0,
        0,
        0,
        false,
        0,
        0,
        0,
        0,
        1,
        b"too-much-growth",
    );
    mock::finalize_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        excessive,
        17,
        &mut ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 13, location = soulidity_scene_engine::registry)]
fun one_profile_per_soul() {
    let mut ctx = new_context(OWNER, 8);
    let (mut registry_obj, registry_cap) =
        registry::new_registry_for_testing(OWNER, &mut ctx);
    transfer::public_transfer(registry_cap, OWNER);
    let soul_id = object::id_from_address(SOUL_ID_ADDR);
    let _first = runtime::new_profile_for_testing(&mut registry_obj, soul_id, OWNER, 0, &mut ctx);
    let _second = runtime::new_profile_for_testing(&mut registry_obj, soul_id, OWNER, 0, &mut ctx);
    abort 999
}

#[test]
#[expected_failure(abort_code = 119, location = soulidity_scene_engine::runtime)]
fun treasury_rejects_wrong_admin() {
    let mut ctx = new_context(OWNER, 9);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        mut treasury,
        run,
    ) = fixture(16, 5, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(version, OWNER);
    transfer::public_transfer(cap, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(run, OWNER);
    let mut other_ctx = new_context(OTHER, 10);
    runtime::withdraw_treasury(&root, &scene_admin, &mut treasury, 1, &mut other_ctx);
    abort 999
}

#[test]
#[expected_failure(abort_code = 120, location = soulidity_scene_engine::runtime)]
fun treasury_rejects_overdraw() {
    let mut ctx = new_context(OWNER, 11);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        mut treasury,
        run,
    ) = fixture(16, 5, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(version, OWNER);
    transfer::public_transfer(cap, OWNER);
    transfer::public_transfer(profile, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(run, OWNER);
    runtime::withdraw_treasury(&root, &scene_admin, &mut treasury, 6, &mut ctx);
    abort 999
}

#[test]
fun treasury_withdraws_only_to_frozen_recipient() {
    let mut ctx = new_context(OWNER, 13);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        mut treasury,
        run,
    ) = fixture(16, 5, &mut ctx);
    assert!(runtime::treasury_balance(&treasury) == 5);
    runtime::withdraw_treasury(&root, &scene_admin, &mut treasury, 5, &mut ctx);
    assert!(runtime::treasury_balance(&treasury) == 0);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
fun post_draw_timeout_charges_abandonment_and_releases_reserve() {
    let mut ctx = new_context(OWNER, 20);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    advance_to_encounter(&cap, &version, &mut run);
    let deadline = runtime::run_deadline_ms(&run);
    runtime::abort_timeout_at_for_testing(
        &mut run,
        &mut profile,
        &mut vault,
        &mut treasury,
        deadline + 1,
        &mut ctx,
    );
    assert!(runtime::run_has_committed_draw(&run));
    assert!(runtime::run_escrow(&run) == 0);
    assert!(runtime::run_reward_reserve(&run) == 0);
    assert!(runtime::treasury_losses(&treasury) == 4);
    assert!(runtime::vault_balance(&vault) == 1_000);
    assert!(runtime::vault_reserved_total(&vault) == 0);
    assert!(runtime::profile_aborted(&profile) == 1);
    assert!(runtime::profile_committed_abandons(&profile) == 1);
    assert!(runtime::profile_active_run(&profile).is_none());
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
#[expected_failure(abort_code = 129, location = soulidity_scene_engine::runtime)]
fun profile_rejects_concurrent_run() {
    let mut ctx = new_context(OWNER, 21);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(run, OWNER);
    let soul_id = object::id_from_address(SOUL_ID_ADDR);
    let _second = mock::new_run_for_testing(
        &cap,
        &version,
        &mut profile,
        OWNER,
        7,
        soul_id,
        &mut vault,
        &mut treasury,
        coin::mint_for_testing<SUI>(10, &mut ctx),
        policy(100, 4),
        avatar(soul_id, OWNER, 7),
        20,
        &mut ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 118, location = soulidity_scene_engine::runtime)]
fun concurrent_runs_cannot_oversell_reward_vault() {
    let mut ctx = new_context(OWNER, 22);
    let soul_one = object::id_from_address(SOUL_ID_ADDR);
    let soul_two = object::id_from_address(@0x502);
    let (mut registry_obj, registry_cap) =
        registry::new_registry_for_testing(OWNER, &mut ctx);
    let (mut root, scene_admin) = registry::new_scene(&mut registry_obj, OWNER, &mut ctx);
    let (version, cap) =
        mock::publish(&mut registry_obj, &mut root, &scene_admin, config(16, 0), &mut ctx);
    let mut profile_one =
        runtime::new_profile_for_testing(&mut registry_obj, soul_one, OWNER, 1, &mut ctx);
    let mut profile_two =
        runtime::new_profile_for_testing(&mut registry_obj, soul_two, OWNER, 1, &mut ctx);
    let (mut vault, mut treasury) =
        runtime::new_economy_for_testing(registry::scene_root_id(&root), &mut ctx);
    runtime::fund_vault(&mut vault, coin::mint_for_testing<SUI>(150, &mut ctx));
    let run_one = mock::new_run_for_testing(
        &cap,
        &version,
        &mut profile_one,
        OWNER,
        1,
        soul_one,
        &mut vault,
        &mut treasury,
        coin::mint_for_testing<SUI>(10, &mut ctx),
        policy(100, 4),
        avatar(soul_one, OWNER, 1),
        10,
        &mut ctx,
    );
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(run_one, OWNER);
    let _run_two = mock::new_run_for_testing(
        &cap,
        &version,
        &mut profile_two,
        OWNER,
        1,
        soul_two,
        &mut vault,
        &mut treasury,
        coin::mint_for_testing<SUI>(10, &mut ctx),
        policy(100, 4),
        avatar(soul_two, OWNER, 1),
        10,
        &mut ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 117, location = soulidity_scene_engine::runtime)]
fun finalize_rejects_replacement_vault() {
    let mut ctx = new_context(OWNER, 23);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    let (mut replacement_vault, replacement_treasury) =
        runtime::new_economy_for_testing(registry::scene_root_id(&root), &mut ctx);
    runtime::fund_vault(
        &mut replacement_vault,
        coin::mint_for_testing<SUI>(1_000, &mut ctx),
    );
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(vault, OWNER);
    transfer::public_transfer(replacement_treasury, OWNER);
    advance_to_encounter(&cap, &version, &mut run);
    mock::finalize_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut replacement_vault,
        &mut treasury,
        success_delta(17),
        17,
        &mut ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 119, location = soulidity_scene_engine::runtime)]
fun abort_rejects_replacement_treasury() {
    let mut ctx = new_context(OWNER, 24);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    let (replacement_vault, mut replacement_treasury) =
        runtime::new_economy_for_testing(registry::scene_root_id(&root), &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(version, OWNER);
    transfer::public_transfer(cap, OWNER);
    transfer::public_transfer(treasury, OWNER);
    transfer::public_transfer(replacement_vault, OWNER);
    let deadline = runtime::run_deadline_ms(&run);
    runtime::abort_timeout_at_for_testing(
        &mut run,
        &mut profile,
        &mut vault,
        &mut replacement_treasury,
        deadline + 1,
        &mut ctx,
    );
    abort 999
}

#[test]
fun non_owner_keeper_opens_and_finalizes_committed_draw() {
    let mut owner_ctx = new_context(OWNER, 25);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut owner_ctx);
    advance_to_committed_draw(&cap, &version, &mut run);
    let mut keeper_ctx = new_context(OTHER, 250);
    let (_roll, _hp, _resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &keeper_ctx);
    mock::open_committed_for_testing(
        &cap,
        &version,
        &mut run,
        OWNER,
        7,
        16,
        &keeper_ctx,
    );
    mock::finalize_committed_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        success_delta(17),
        17,
        &mut keeper_ctx,
    );
    assert!(runtime::run_finalized(&run));
    assert!(runtime::profile_active_run(&profile).is_none());
    assert!(runtime::vault_reserved_total(&vault) == 0);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
fun admin_pause_after_draw_cannot_trap_committed_run() {
    let mut owner_ctx = new_context(OWNER, 26);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        mut cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut owner_ctx);
    advance_to_committed_draw(&cap, &version, &mut run);
    registry::set_template_paused(&root, &scene_admin, &mut cap, true, &owner_ctx);
    let mut keeper_ctx = new_context(OTHER, 260);
    let (roll, _hp, _resource) =
        mock::settle_for_testing(&cap, &version, &mut run, OWNER, 7, 16, &keeper_ctx);
    assert!(roll >= 1 && roll <= 100);
    mock::open_committed_for_testing(
        &cap,
        &version,
        &mut run,
        OWNER,
        7,
        16,
        &keeper_ctx,
    );
    mock::finalize_committed_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        success_delta(17),
        17,
        &mut keeper_ctx,
    );
    assert!(runtime::run_finalized(&run));
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
fun near_deadline_draw_gets_full_settlement_window() {
    let mut ctx = new_context(OWNER, 27);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    let initial_deadline = runtime::run_deadline_ms(&run);
    mock::lock_for_testing(&cap, &version, &mut run, OWNER, 7, 11);
    mock::begin_for_testing(&cap, &version, &mut run, OWNER, 7, 12);
    mock::choose_for_testing(&cap, &version, &mut run, OWNER, 7, 2, 13);
    mock::submit_for_testing(&cap, &version, &mut run, OWNER, 7, 3, 14);
    mock::resolve_for_testing(
        &cap,
        &version,
        &mut run,
        OWNER,
        7,
        initial_deadline - 1,
    );
    assert!(runtime::run_deadline_ms(&run) == initial_deadline - 1 + 1_000);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
#[expected_failure(abort_code = 6, location = soulidity_scene_engine::registry)]
fun version_rejects_timeout_over_seven_days() {
    let _config = config_with_timeout(16, 0, 604_800_001);
    abort 999
}

#[test]
fun transferred_soul_owner_recovers_immutable_injury_receipt() {
    let mut ctx = new_context(OWNER, 28);
    let soul_id = object::id_from_address(SOUL_ID_ADDR);
    let (mut registry_obj, registry_cap) =
        registry::new_registry_for_testing(OWNER, &mut ctx);
    let mut profile =
        runtime::new_profile_for_testing(&mut registry_obj, soul_id, OWNER, 7, &mut ctx);
    let injury = runtime::new_injury_for_testing(&mut profile, soul_id, 100, &mut ctx);
    let injury_id_before = runtime::injury_source_receipt(&injury);
    runtime::recover_injury_values_for_testing(
        &mut profile,
        &injury,
        soul_id,
        OTHER,
        OTHER,
        100,
    );
    assert!(runtime::profile_active_injury(&profile).is_none());
    // Recovery clears the mutable Profile lock; the immutable factual
    // credential remains readable and is not consumed.
    assert!(runtime::injury_source_receipt(&injury) == injury_id_before);
    runtime::destroy_injury_for_testing(injury);
    runtime::destroy_profile_for_testing(profile);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
}

#[test]
#[expected_failure(abort_code = 116, location = soulidity_scene_engine::runtime)]
fun injury_duration_cannot_exceed_seven_days() {
    let mut ctx = new_context(OWNER, 29);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    advance_to_encounter(&cap, &version, &mut run);
    let excessive_injury = runtime::new_outcome_delta(
        runtime::final_state_defeat(),
        0,
        0,
        0,
        0,
        0,
        0,
        false,
        1,
        1,
        604_800_018,
        0,
        7,
        b"excessive-injury",
    );
    mock::finalize_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        excessive_injury,
        17,
        &mut ctx,
    );
    abort 999
}

#[test]
#[expected_failure(abort_code = 116, location = soulidity_scene_engine::runtime)]
fun display_attribute_score_has_hard_cap() {
    let mut ctx = new_context(OWNER, 30);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    runtime::set_attribute_score_for_testing(&mut profile, 999_999_999);
    advance_to_encounter(&cap, &version, &mut run);
    let overflow = runtime::new_outcome_delta(
        runtime::final_state_success(),
        2,
        0,
        0,
        0,
        0,
        0,
        false,
        0,
        0,
        0,
        0,
        8,
        b"score-cap",
    );
    mock::finalize_for_testing(
        &cap,
        &version,
        &mut run,
        &mut profile,
        OWNER,
        7,
        &mut vault,
        &mut treasury,
        overflow,
        17,
        &mut ctx,
    );
    abort 999
}

#[test]
fun keeper_continue_preserves_committed_abandonment_flag() {
    let mut owner_ctx = new_context(OWNER, 31);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        mut profile,
        mut vault,
        mut treasury,
        mut run,
    ) = fixture(16, 0, &mut owner_ctx);
    advance_to_encounter(&cap, &version, &mut run);
    let keeper_ctx = new_context(OTHER, 310);
    mock::open_committed_for_testing(
        &cap,
        &version,
        &mut run,
        OWNER,
        7,
        16,
        &keeper_ctx,
    );
    mock::continue_committed_for_testing(
        &cap,
        &version,
        &mut run,
        OWNER,
        7,
        17,
        &keeper_ctx,
    );
    assert!(runtime::run_phase(&run) == runtime::phase_choose_route());
    assert!(runtime::run_has_committed_draw(&run));
    let deadline = runtime::run_deadline_ms(&run);
    runtime::abort_timeout_at_for_testing(
        &mut run,
        &mut profile,
        &mut vault,
        &mut treasury,
        deadline + 1,
        &mut owner_ctx,
    );
    assert!(runtime::treasury_losses(&treasury) == 4);
    assert!(runtime::profile_committed_abandons(&profile) == 1);
    transfer_fixture(
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        cap,
        profile,
        vault,
        treasury,
        run,
    );
}

#[test]
#[expected_failure(abort_code = 12, location = soulidity_scene_engine::registry)]
fun template_pause_still_blocks_new_run_entry() {
    let mut ctx = new_context(OWNER, 32);
    let (
        registry_obj,
        registry_cap,
        root,
        scene_admin,
        version,
        mut cap,
        mut profile,
        mut vault,
        mut treasury,
        run,
    ) = fixture(16, 0, &mut ctx);
    registry::set_template_paused(&root, &scene_admin, &mut cap, true, &ctx);
    transfer::public_transfer(registry_obj, OWNER);
    transfer::public_transfer(registry_cap, OWNER);
    transfer::public_transfer(root, OWNER);
    transfer::public_transfer(scene_admin, OWNER);
    transfer::public_transfer(run, OWNER);
    let soul_id = object::id_from_address(SOUL_ID_ADDR);
    let _blocked = mock::new_run_for_testing(
        &cap,
        &version,
        &mut profile,
        OWNER,
        7,
        soul_id,
        &mut vault,
        &mut treasury,
        coin::mint_for_testing<SUI>(10, &mut ctx),
        policy(100, 4),
        avatar(soul_id, OWNER, 7),
        20,
        &mut ctx,
    );
    abort 999
}
