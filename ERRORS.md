# Move Abort Codes

Interpret an abort code together with its module. Each module has an independent numeric space.

## `registry`

| Code | Constant | Meaning |
| ---: | --- | --- |
| 0 | `ERegistryPaused` | Registry blocks new Scenes or Runs |
| 1 | `ERegistryAdminMismatch` | Registry, Root, or administrator does not match |
| 2 | `ESceneAdminMismatch` | SceneAdminCap or creator does not match |
| 3 | `EScenePaused` | Scene is paused |
| 4 | `EInvalidVersion` | SceneVersion does not belong to the Root |
| 6 | `EInvalidLimits` | Turn, timeout, event, or object limits are invalid |
| 7 | `EInvalidHash` | Content hash is empty or too long |
| 8 | `EInvalidText` | Schema or namespace is empty or too long |
| 9 | `EInvalidFees` | The three basis-point fields do not total 10,000 |
| 10 | `EVersionNotRegistered` | SceneVersion is not registered |
| 11 | `ETemplateCapMismatch` | Generic template capability, version, or package does not match |
| 12 | `ETemplatePaused` | Template version is paused |
| 13 | `EProfileAlreadyExists` | The Soul already has a Profile |
| 14 | `EProfileMissing` | Soul-to-Profile mapping is absent or mismatched |

Code 5 is reserved and unused in P0.

## `runtime`

| Code | Constant | Meaning |
| ---: | --- | --- |
| 100 | `ENotSoulOwner` | Sender is not the live Soul owner |
| 101 | `ESoulMismatch` | SoulState Soul ID differs from the Run |
| 102 | `EOwnershipEpochChanged` | Ownership epoch changed after entry |
| 103 | `EProfileMismatch` | Profile does not match the Soul or Run |
| 104 | `EInvalidPolicy` | Policy exceeds version limits, uses another namespace, or has abandonment loss above maximum asset loss |
| 105 | `EInvalidSnapshot` | Avatar differs from Soul/owner/epoch, has oversized fields, or misses the visual-level requirement |
| 106 | `EWrongPhase` | Action is not allowed in the current phase |
| 107 | `EAlreadyFinalized` | Run already finalized or aborted |
| 108 | `EDeadlinePassed` | Action or settlement deadline has passed |
| 109 | `EDeadlineNotPassed` | Timeout exit is not available yet |
| 110 | `EEventLimit` | Rolling event capacity is full |
| 111 | `ESummaryTooLarge` | Summary or Outcome digest is too long |
| 112 | `EInvalidAction` | Route, action, or resource parameters are invalid |
| 113 | `EInvalidRandomBounds` | Random threshold is outside 1 through 100 |
| 114 | `EInvalidDamage` | Damage exceeds version or system limits |
| 115 | `EMaxTurns` | Maximum turn count reached |
| 116 | `EOutcomePolicyExceeded` | Outcome, display-score cap, or Injury duration exceeds policy |
| 117 | `EVaultMismatch` | RewardVault is not the exact Vault pinned at entry |
| 118 | `EVaultUnderfunded` | Vault cannot reserve the maximum reward or reserve accounting is inconsistent |
| 119 | `ETreasuryMismatch` | Treasury is not pinned by the Run, or its Root/admin/creator does not match |
| 120 | `EEscrowUnderfunded` | Payment, escrow, or Treasury balance is insufficient |
| 121 | `EOwnershipUnchanged` | Ownership has not changed, so ownership abort is invalid |
| 122 | `EInvalidFinalState` | Final state is not Success, Retreat, or Defeat |
| 123 | `EInjuryMismatch` | Injury does not match the Profile or Soul |
| 124 | `EInjuryNotRecovered` | Recovery time has not arrived |
| 125 | `EProfileAlreadyInjured` | P0 Profile already has an active Injury |
| 126 | `EVersionMismatch` | Pinned version, package, or template was replaced |
| 127 | `ERandomNotResolved` | No random result has been committed |
| 128 | `ERandomMustCommitFirst` | Draw and read/settlement occurred in the same transaction |
| 129 | `EProfileHasActiveRun` | Profile already has an active Run |
| 130 | `EActiveRunMismatch` | Profile active slot does not point to this Run |
| 131 | `ERandomAlreadySettled` | Transaction B already applied the committed result |
| 132 | `ERandomSettlementPending` | Deterministic transaction-B settlement must run first |
