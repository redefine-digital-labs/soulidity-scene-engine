export const ENGINE_MODULES = {
  registry: 'registry',
  runtime: 'runtime',
} as const

export const RUN_PHASE = {
  LOBBY: 0,
  LOCKED: 1,
  CHOOSE_ROUTE: 2,
  SUBMIT_ACTIONS: 3,
  RESOLVE_TURN: 4,
  ENCOUNTER_RESULT: 5,
  CONTINUE_OR_RETREAT: 6,
  FINALIZED: 7,
  ABORTED: 8,
} as const

export type RunPhase = (typeof RUN_PHASE)[keyof typeof RUN_PHASE]

export const FINAL_STATE = {
  SUCCESS: 0,
  RETREATED: 1,
  DEFEAT: 2,
  TIMEOUT: 3,
  OWNERSHIP_CHANGED: 4,
} as const

export type FinalState = (typeof FINAL_STATE)[keyof typeof FINAL_STATE]

export const RANDOM_METHOD = {
  NONE: 0,
  SUI_NATIVE: 1,
} as const

export const ABORT_REASON = {
  NONE: 0,
  TIMEOUT: 1,
  OWNERSHIP_CHANGED: 2,
} as const

export const EVENT_NAMES = [
  'RegistryCreated',
  'RegistryPauseChanged',
  'SceneCreated',
  'ScenePauseChanged',
  'SceneVersionPublished',
  'TemplatePauseChanged',
  'ProfileCreated',
  'EconomyCreated',
  'VaultFunded',
  'RewardReserved',
  'RewardReservationReleased',
  'TreasuryWithdrawn',
  'RunCreated',
  'RunPhaseChanged',
  'RunActionRecorded',
  'RandomCommitted',
  'RandomResolved',
  'RunFinalized',
  'RunAborted',
  'InjuryRecovered',
] as const

export type EngineEventName = (typeof EVENT_NAMES)[number]
