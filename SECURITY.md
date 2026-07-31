# Security

## 状态

P0 通过仓库内严格编译、Move 单元测试与 SDK 测试，但尚未经过独立第三方审计。
不要在未审计部署中放入高价值资产或配置高损失/奖励。

## 核心不变量

1. 每个 Soul 最多一个 Profile，每个 Profile 同时最多一个 active Run；
2. 一个 Run 只能 Finalize 或 Abort 一次；
3. Receipt/Outcome、Injury、bound Item 创建后 freeze；
4. SceneVersion/Rule Package/Template ID、Profile/Vault/Treasury ID 在 Run 固定；
5. 新 Run 原子预留 `max_reward`，并发 Run 不能超卖 Vault；
6. Finalize 从 reserve 付款、退未用余额；Abort 全退 reserve；
7. 资产损失只来自入场 Escrow；
8. draw 前 abort 不扣 Escrow；draw 后 abort 只扣批准的 `abandon_loss`；
9. Outcome 同时受 Entry Policy、SceneVersion、属性分硬上限和 7 天 Injury 上限约束；
10. ownership epoch 改变后旧 Owner 不能行动；
11. ownership abort 不写 Outcome/属性/伤病/failed，只写 factual Receipt；
12. pause 只拦新 Run，不能阻断 active Run；
13. draw 后 keeper 可推进 deterministic settle，但不能选择 route/action 或 draw；
14. 随机前完成所有可能 Abort 的输入、容量与算术校验；
15. Engine draw 后路径无结果分支、HP/resource 更新、assertion、动态查找、对象创建
    或外部回调；
16. draw digest 上链，同一交易不能读/应用结果；Tx B 一次性 settle 前不能
    open、continue 或 Finalize；
17. draw 刷新完整 settlement timeout，旧 deadline 前 1ms draw 不会立即被 slash；
18. Version timeout 与单次 Injury 均最长 7 天；
19. Treasury 提现要求 Creator + cap，并固定收款地址；
20. `create_profile` 原子创建并 share，外部不能先持有/包裹已登记 Profile。

完整回归位于 `sources/runtime_tests.move`，覆盖：

- 同交易随机读取/结算拒绝、二次结算拒绝；
- pre/post-draw timeout、ownership change 与罚金；
- keeper、pause-after-draw 与 near-deadline refresh；
- replacement version/vault/treasury；
- Profile 并发锁、Vault 并发预留与余额守恒；
- 7 天 timeout/Injury 和展示分上限；
- Soul 转手后恢复 immutable Injury。

## Reward reserve 与弃局罚金

Vault 的可用余额、`reserved_total`、`paid_total` 满足：

```text
available + outstanding reserve + paid = funded
```

正式 reconciler 应以 `RewardReserved`、`RewardReservationReleased` 和对象状态
核对。Finalize/Abort 必须提供 Run 记录的唯一 Vault/Treasury；同 Root 的替代
对象会失败。

`abandon_loss` 在入场时冻结且不超过 `max_asset_loss`。永久
`has_committed_draw` 防止玩家先看一轮结果、continue 清掉 roll 后无罚退出。
Receipt/Event 记录真实 loss。Timeout 的 committed abandonment 增加
`committed_abandons`；ownership change 不计玩家 abandonment。

## Capability、Pause 与 keeper

共享 `SceneTemplateCap<T>` 不是完整规则权限；所有模板路径还要求只有规则模块能
构造的 `T`。不要公开 witness constructor。

`assert_template_cap` 只用于发布/新 Run，并检查 pause。Active Run 使用
`assert_template_identity`，故管理员不能以 pause 勒索弃局罚金。

Keeper API 仅在 random 已提交且 tx digest 不同后开放，只省略 sender 检查。它仍
要求 live Soul owner/epoch 不变。模板的 keeper facade 必须固定 Outcome/事件参数，
不能把任意 delta 暴露给调用者。

## Random 审查要求

修改 `resolve_random_turn` 时必须保持验证屏障：

- generator 前验证输入、phase、deadline、事件容量和所有可能溢出的算术；
- generator 前写入锁定的 threshold、失败 HP 与成功 resource；
- settlement deadline 在 draw 前计算，draw 后仅赋值；
- draw 后禁止 success 分支、HP/resource 更新、模板回调、动态字段、对象创建和
  结果相关 Abort；
- draw 必须是模板 facade 最后一个规则调用；
- 下一笔交易才可一次性 settle；settle 前禁止读取/open/continue/finalize；
- 新分支必须有“Tx A 状态不变”“Tx B 一次性应用”“同交易/重试拒绝”测试。

Engine 只能证明自身内部。外部 facade 返回后仍持有 `&Random`，所以模板审计还要
确认不再抽随机、不追加可失败调用，钱包也不把 draw 与 settle 放在同一 PTB。

## Profile 与 namespace

`Profile.attribute_score` 只是上限 1,000,000,000 的总历练展示值。任何
permissionless Scene 都能在玩家签名后影响它，所以严禁将其用于：

- 跨 Scene 准入；
- 奖励或抵押价值；
- 经济折扣、治理权或稀有度证明。

可信养成读取相同 `AcceptedOutcome.namespace` 的链上流水。P1 将提供有界的
namespace ledger；在此之前不得把展示 scalar 描述为可信全局等级。

Profile `active_run_id` 使 permissionless Scene 最长可占用一个 timeout；协议因此
把 Version timeout 硬限制为 7 天。客户端应显著展示 deadline、max loss、
abandon loss 和 reserved reward。

## Item 与 Injury

Bound Item 是 immutable Soul-bound badge，不是“不可转移但地址持有”的 NFT。
规则必须按 `item.soul_id/source_receipt/source_scene_version` 验证。Unbound Item
才交给地址。P0 `durability` 不可变，不代表已实现装备库存。

Injury 也是 immutable 凭证；`recover_injury` 借用 `&Injury`，只清 Profile pointer。
凭证不会因 Soul 转手锁在旧钱包，也不会在恢复时销毁。

## Shared object 与 Profile 创建

`share_*` 只能在对象创建的同一 PTB 使用。优先调用原子 facade。
`runtime::new_profile` 是 package-only；钱包只能调用 `create_profile`，注册与 share
在同一交易完成，旧 Owner 无法登记后把 Profile 留在地址或 wrapper 中。

## 外部游戏 lifecycle

两个 Engine abort 是 permissionless，可能绕过游戏包自有的附加状态。游戏包不得
把独立 lifecycle 当唯一真值；必须：

- 从 Engine Run phase/finalized 读取；
- 消费 `RunAborted`/frozen Receipt 做 reconciliation；
- 允许幂等地清理游戏侧 session；
- 不因游戏侧状态未更新而冻结 Soul/Profile 或资产。

## 发布、UpgradeCap 与依赖

正式 release 只接受一个原子 PTB：

```text
publish package -> UpgradeCap
0x2::package::make_immutable(UpgradeCap)
```

Original ID 只固定类型身份，不会冻结代码。发布 effects 与发布者 owned object
inventory 必须证明没有新增 UpgradeCap，之后才能创建 SceneVersion。

执行前门禁还要求两份不同的、24 小时内的新鲜只读证据：同一原子 PTB 的
`--dry-run --json`（不是 `--preview`），以及 vendored Soulidity 对目标链上包的
`verify-source --verify-deps --json`。两份 artifact 都绑定 network、chain ID、
clean Engine commit 与 `Move.lock`；source verification 另绑定准确上游 Git commit、
vendor tree hash 和 package ID。当前 `SOURCE_REVISION` 是 local snapshot，故无法
满足正式发布条件。

Engine vendored Soulidity 源保证本地构建可复现，但截至 2026-07-31，记录的
mainnet/testnet Soulidity UpgradeCap 均仍是 address-owned compatible-policy。
因此 immutable Engine 仍信任上游 Soulidity governance。每次发布必须重新核验
依赖 ID、source、UpgradeCap 状态并签署 dependency attestation；执行脚本会在
链上写入前再次实时比对 UpgradeCap owner/policy/version/digest/package binding。

详见 `DEPLOYMENT.md` 与 `release/soulidity-dependency-governance.json`。

## 已知 P0 限制

- 只有 Solo；Party、Commit-Reveal、SceneSessionCap 未实现；
- 只有 SUI RewardVault；
- bps 仅冻结 metadata，尚未自动分账；
- 没有市场 Runtime Lock；
- rolling hash 不是 Merkle inclusion proof；
- 没有可变装备耐久/SoulInventory；
- namespace ledger、Anti-Sybil 和法律地区限制未实现；
- raw Soul test adapter 只存在于 `#[test_only]`，生产始终读取真实 SoulState。

## 报告问题

请提供受影响函数、对象前态、可复现 PTB、abort code，以及是否涉及资产、随机、
无法退出或 keeper 阻断。生产部署前应建立私密漏洞报告渠道。
