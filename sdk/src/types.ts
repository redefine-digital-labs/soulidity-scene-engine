import type { FinalState, RunPhase } from './constants.js'

export type ObjectId = string
export type MoveU64 = string

export interface SceneVersionFields {
  scene_root_id: ObjectId
  version: MoveU64
  rule_package: string
  template_type: number[]
  template_id: ObjectId
  rules_version: MoveU64
  manifest_id: ObjectId
  content_hash: number[]
  max_turns: MoveU64
  turn_timeout_ms: MoveU64
  entry_fee: MoveU64
  max_loss: MoveU64
  max_reward_per_run: MoveU64
  max_events: MoveU64
  max_items: number
  max_injuries: number
  max_damage_per_turn: MoveU64
  outcome_schema: number[]
  namespace: number[]
}

export interface SoulPlayProfileFields {
  soul_id: ObjectId
  created_ownership_epoch: MoveU64
  last_ownership_epoch: MoveU64
  season: MoveU64
  completed_runs: MoveU64
  failed_runs: MoveU64
  aborted_runs: MoveU64
  committed_abandons: MoveU64
  attribute_score: MoveU64
  active_run_id: { vec: ObjectId[] }
  latest_receipt_id: { vec: ObjectId[] }
  latest_outcome_id: { vec: ObjectId[] }
  active_injury_id: { vec: ObjectId[] }
}

export interface OutcomePolicyFields {
  namespace: number[]
  max_attribute_gain: MoveU64
  max_attribute_loss: MoveU64
  max_asset_loss: MoveU64
  abandon_loss: MoveU64
  max_reward: MoveU64
  max_injury_severity: number
  allow_shared_memory: boolean
  public_summary: boolean
}

export interface LockedRandomSpecFields {
  success_threshold: MoveU64
  hp_if_failure: MoveU64
  resource_if_success: MoveU64
}

export interface SoloRunFields {
  scene_root_id: ObjectId
  scene_version_id: ObjectId
  rule_package: string
  template_id: ObjectId
  profile_id: ObjectId
  reward_vault_id: ObjectId
  treasury_id: ObjectId
  soul_id: ObjectId
  owner_at_entry: string
  ownership_epoch: MoveU64
  phase: RunPhase
  turn: MoveU64
  created_at_ms: MoveU64
  deadline_ms: MoveU64
  event_count: MoveU64
  action_digest: number[]
  last_roll: { vec: MoveU64[] }
  random_tx_digest: { vec: number[][] }
  locked_random_spec: { vec: LockedRandomSpecFields[] }
  has_committed_draw: boolean
  hp: MoveU64
  resource: MoveU64
  escrow: unknown
  reward_reserve: unknown
  abandon_loss: MoveU64
  policy: OutcomePolicyFields
  finalized: boolean
}

export interface RewardVaultFields {
  scene_root_id: ObjectId
  balance: MoveU64
  funded_total: MoveU64
  paid_total: MoveU64
  reserved_total: MoveU64
}

export interface SceneTreasuryFields {
  scene_root_id: ObjectId
  balance: MoveU64
  entry_fees_total: MoveU64
  losses_total: MoveU64
}

export interface RunReceiptFields {
  run_id: ObjectId
  scene_root_id: ObjectId
  scene_version_id: ObjectId
  rule_package: string
  template_id: ObjectId
  soul_id: ObjectId
  player: string
  ownership_epoch: MoveU64
  action_digest: number[]
  final_state: FinalState
  reward_amount: MoveU64
  loss_amount: MoveU64
  random_method: number
  had_committed_draw: boolean
  abort_reason: number
  timed_out: boolean
  ownership_changed: boolean
}

export interface AcceptedOutcomeFields {
  soul_id: ObjectId
  receipt_id: ObjectId
  scene_version_id: ObjectId
  outcome_schema: number[]
  namespace: number[]
  attribute_gain: MoveU64
  attribute_loss: MoveU64
  reward_amount: MoveU64
  asset_loss: MoveU64
  relation_contribution: MoveU64
  public_summary: boolean
  narrative_code: number
  outcome_digest: number[]
}

export interface SuiMoveObjectLike {
  dataType: 'moveObject'
  type: string
  fields: Record<string, unknown>
}

export interface SuiEventLike {
  type: string
  parsedJson: unknown
  id?: { txDigest: string; eventSeq: string }
  timestampMs?: string | null
}

export interface ParsedEngineEvent<T = Record<string, unknown>> {
  packageId: string
  module: 'registry' | 'runtime'
  name: string
  fields: T
  txDigest?: string
  eventSeq?: string
  timestampMs?: string | null
}
