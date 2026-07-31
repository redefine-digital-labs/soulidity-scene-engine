# Move Abort Codes

Abort code 必须与 module 一起解释；不同 module 的数字空间独立。

## `registry`

| Code | Constant | 含义 |
| ---: | --- | --- |
| 0 | `ERegistryPaused` | Registry 已暂停新 Scene/Run |
| 1 | `ERegistryAdminMismatch` | Registry、Root 或 Admin 不匹配 |
| 2 | `ESceneAdminMismatch` | SceneAdminCap/Creator 不匹配 |
| 3 | `EScenePaused` | Scene 已暂停 |
| 4 | `EInvalidVersion` | SceneVersion 不属于该 Root |
| 6 | `EInvalidLimits` | 回合、超时、事件或对象上限无效 |
| 7 | `EInvalidHash` | 内容哈希为空或超长 |
| 8 | `EInvalidText` | Schema/namespace 为空或超长 |
| 9 | `EInvalidFees` | 三段 bps 之和不等于 10,000 |
| 10 | `EVersionNotRegistered` | SceneVersion 未在 Registry 登记 |
| 11 | `ETemplateCapMismatch` | 泛型模板能力、版本或包不匹配 |
| 12 | `ETemplatePaused` | 模板版本已暂停 |
| 13 | `EProfileAlreadyExists` | Soul 已有 Profile |
| 14 | `EProfileMissing` | Soul/Profile 映射缺失或不匹配 |

Code 5 保留，P0 不使用。

## `runtime`

| Code | Constant | 含义 |
| ---: | --- | --- |
| 100 | `ENotSoulOwner` | Sender 不是实时 Soul Owner |
| 101 | `ESoulMismatch` | SoulState 与 Run 的 Soul ID 不同 |
| 102 | `EOwnershipEpochChanged` | ownership epoch 已变化 |
| 103 | `EProfileMismatch` | Profile 与 Soul/Run 不匹配 |
| 104 | `EInvalidPolicy` | Policy 越过版本上限、namespace 不同，或 abandon loss 大于 max asset loss |
| 105 | `EInvalidSnapshot` | Avatar 与 Soul/Owner/Epoch 不同、字段超长或低于 visual level |
| 106 | `EWrongPhase` | 当前状态不允许该动作 |
| 107 | `EAlreadyFinalized` | Run 已 Finalize/Abort |
| 108 | `EDeadlinePassed` | 动作或结算已过期 |
| 109 | `EDeadlineNotPassed` | 尚未到超时退出时间 |
| 110 | `EEventLimit` | rolling event 容量已满 |
| 111 | `ESummaryTooLarge` | 摘要/Outcome digest 超长 |
| 112 | `EInvalidAction` | route/action/resource 参数无效 |
| 113 | `EInvalidRandomBounds` | 随机阈值不在 1–100 |
| 114 | `EInvalidDamage` | 伤害超过版本/系统硬上限 |
| 115 | `EMaxTurns` | 已达最大回合 |
| 116 | `EOutcomePolicyExceeded` | Outcome、展示分硬上限或 Injury duration 超限 |
| 117 | `EVaultMismatch` | RewardVault 不是 Run 入场时固定的唯一 Vault |
| 118 | `EVaultUnderfunded` | Vault 无法预留 max reward 或 reserve 不变量失配 |
| 119 | `ETreasuryMismatch` | Treasury 不是 Run 固定对象，或 Root/Admin/Creator 不匹配 |
| 120 | `EEscrowUnderfunded` | Payment/Escrow/Treasury 可用余额不足 |
| 121 | `EOwnershipUnchanged` | 所有权未改变，不能走 ownership abort |
| 122 | `EInvalidFinalState` | Final state 不是 Success/Retreat/Defeat |
| 123 | `EInjuryMismatch` | Injury 与 Profile/Soul 不匹配 |
| 124 | `EInjuryNotRecovered` | 尚未达到恢复时间 |
| 125 | `EProfileAlreadyInjured` | P0 Profile 已有活动 Injury |
| 126 | `EVersionMismatch` | Run 内固定版本/包/模板被替换 |
| 127 | `ERandomNotResolved` | 尚未锁定随机结果 |
| 128 | `ERandomMustCommitFirst` | draw 与读取/结算发生在同一交易 |
| 129 | `EProfileHasActiveRun` | Profile 已有 active Run，不能并发开局 |
| 130 | `EActiveRunMismatch` | Profile active slot 不是当前 Finalize/Abort 的 Run |
| 131 | `ERandomAlreadySettled` | committed random 已被 Tx B 应用，禁止二次结算 |
| 132 | `ERandomSettlementPending` | 必须先完成 Tx B deterministic settlement |
