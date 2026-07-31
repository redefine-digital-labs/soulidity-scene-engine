# Architecture

## 1. 信任边界

Scene Engine 提供通用安全骨架；外部模板包负责具体玩法。

```text
Soulidity SoulState
  current_owner + ownership_epoch
              │
              ▼
Scene Engine ──────────────── frozen SceneVersion
  Profile / Run / Escrow       rule package + template type
  Reserve / Receipt / Outcome  limits + hashes + namespace
              │
              ▼
External Template Package
  private witness T
  wallet-facing facade
  deterministic rule table
```

后端和 Indexer 没有结果签名权限；对象和事件足以重建一局。模板私有 witness
阻止外部调用者绕开规则参数，但模板源码本身仍需审计。

## 2. Scene 供给与暂停

`SceneRegistry` 保存版本发现索引和 Soul→Profile 唯一映射。`SceneRoot` 是稳定
Scene 身份；`SceneVersion` freeze 后固定：

- witness original package、Template ID 和规则版本；
- Manifest/内容哈希、最低 Runtime/视觉等级；
- 回合、超时、事件、伤害、物品和 Injury 上限；
- Entry Fee、最大损失/奖励、Outcome Schema、namespace 和预留 bps。

Registry、Scene 与 Template pause 都是 entry gate，只阻止发布或新 Run。已存在
Run 改用 `assert_template_identity`，忽略后来发生的 pause；Creator 不能在玩家
Escrow 或 draw 后用暂停卡住 settle。

创建 Run 时 Engine 强制 `min_runtime_version <= runtime::VERSION`，并要求
Avatar `visual_mode >= min_visual_level`。`max_events` 是模板配置，模板发布前必须
模拟自己的最短可完成路径，确保所有固定事件能够容纳。

## 3. Soul 连续性

`SoulPlayProfile` 由 Registry 保证每个 Soul ID 最多一个，并保存：

- 创建/最近使用 ownership epoch；
- 完成、失败、中止和 committed abandonment 次数；
- 唯一 `active_run_id`；
- 最近 Receipt/Outcome 与当前 Injury ID；
- 硬上限的全局“总历练”展示分。

Profile 没有历史向量；历史由 frozen Receipt/Outcome 与事件承载。`new_solo_run`
原子占用 active slot，Finalize/Timeout/ownership abort 必须匹配该 Run 后清除。
这阻止同一 Soul 并发覆盖 Injury、latest Outcome 或计数。

Ownership epoch 改变后旧 Owner 不能行动。ownership abort 不写
AcceptedOutcome、属性、伤病或 failed counter，但会写 factual Receipt、
`aborted_runs/latest_receipt_id` 并清 active slot。

`attribute_score` 是 permissionless Scene 都可影响的展示聚合，不是跨 Scene
权限或经济真值。可信养成按 `AcceptedOutcome.namespace` 流水聚合；P1 再提供
有界 namespace ledger。

## 4. Run、版本与经济对象固定

每局是独立共享 `SoloRun`。创建时固定：

- Scene Root/Version/Rule Package/Template ID；
- Soul/Profile/Owner/ownership epoch；
- 唯一 RewardVault ID 与 Treasury ID；
- OutcomePolicy 与 RunAvatarSnapshot；
- 回合、超时、事件、伤害上限；
- Escrow、`abandon_loss`、永久 `has_committed_draw`；
- 从 RewardVault 取出的 `max_reward` reserve。

后续模板调用必须提供固定 SceneVersion/TemplateCap；Finalize 和两个 abort 还必须
提供精确 Profile、Vault、Treasury object ID，仅同 Scene Root 不足。

Profile active slot 与 Reward reserve 同时解决两种并发风险：同一 Soul 不能并发
写 Profile；同一 Vault 的多个 Soul Run 不能超卖未来奖励。

## 5. 随机与 keeper

`resolve_random_turn` 的固定顺序：

1. 校验 Owner/Epoch、版本/cap identity、phase、deadline；
2. 校验阈值、伤害、资源、事件容量和算术；
3. 在 draw 前锁定 threshold、`hp_if_failure`、`resource_if_success`，并计算完整
   settlement deadline、记录交易 digest；
4. 创建 `RandomGenerator`，只抽一次 `1..=100`；
5. 进入无 assertion、动态查找、对象创建或外部回调的固定收尾；
6. 只写 roll、digest、永久 committed 标记、刷新 deadline 与固定事件/phase；
7. 下一笔交易调用 `settle_committed_random_result<T>`，从锁定参数和 roll
   一次性更新 HP/resource、清空 spec 并发出 `RandomResolved`。

事件容量或 deadline 算术因此在 draw 前失败，不会形成看到坏结果后回滚重抽的
通道。标准交互：

```text
Tx A: draw-and-lock（模板 facade 的最后一个规则调用）
Tx B: deterministic one-shot settle + read/record/open/continue/finalize
```

Tx B settle 与其后的 committed API 均可由 keeper 发起，只省略
`sender == owner_at_entry`，仍验证实时 Soul ID/Owner/epoch、模板/版本、phase
与 deadline。未 settle 不能 open、continue 或 finalize，已 settle 不能二次应用。
Route/action 与 draw 始终是 Owner-only。

跨包仍需审计：模板 facade 在 Engine 返回后仍持有 `&Random`。合格的 draw facade
必须立即返回，PTB 不得追加依赖随机结果的可失败调用。

## 6. Finalize 与 Abort

模板在 committed draw 后构造 `OutcomeDelta`；Engine 以 Entry Policy 和
SceneVersion 双重限幅。

```text
RewardVault --max_reward reserve--> Run
Run Escrow --asset loss/abandon loss--> exact SceneTreasury
Run Escrow --rest--> escrow_provider
Run Reward Reserve --reward--> owner_at_entry
Run Reward Reserve --unused/abort--> exact RewardVault

Finalize:
  SoloRun.finalized = true
  + clear Profile.active_run_id
  + frozen RunReceipt
  + frozen AcceptedOutcome
  + optional frozen Soul-bound badge / address-owned unbound item
  + optional frozen recoverable Injury fact
```

draw 前 abort 全退 Escrow；任意 draw 一旦提交，`has_committed_draw` 永久为真，
后续 timeout/ownership abort 扣 entry-approved `abandon_loss`，其余退回。
Reward reserve 在所有 abort 中全退 Vault。Receipt 固定
`had_committed_draw/random_method/abort_reason/loss_amount`。

交易原子性与 `finalized` 检查保证一个 Run 不能二次付款或产生第二份 Receipt。
Abort Event/Receipt 是外部游戏 reconciler 的事实源：游戏包若另存 lifecycle，
必须监听并同步 Engine 的 permissionless abort。

## 7. 物品、Injury 与记忆

- `action_digest` 是固定大小滚动承诺；
- frozen `RunReceipt` 是整局凭证；
- frozen `AcceptedOutcome` 是 namespace 化 Soul 结果；
- bound `GameItem` freeze 为 Soul-bound badge，按 Soul/source receipt/version
  校验，不按 sender custody；
- unbound Item 才转给地址；
- Injury freeze 为永久事实，恢复只清 Profile pointer，不消费凭证。

Soul 转手后的新 Owner 可以借用原 Injury，在 `recover_at_ms` 后恢复。单次 Injury
最长 7 天。P0 没有可变耐久、装备库存或 SoulInventory；`durability` 只是发行
快照。

Narrative Markdown 由 Soul Owner/授权代理在上层写入；Engine 不获得通用写权限。

## 8. 视觉

视觉像素不逐像素上链。SceneVersion 固定 Manifest/内容哈希，
RunAvatarSnapshot 固定图像引用、Maker、Recipe、Projection、授权与 Loadout
哈希。视觉资源失效时，Runtime 仍可按链上状态用基础棋子重放。

## 9. 发布与依赖治理

Fully On-chain release 必须在一个 PTB 中 publish，并把返回 UpgradeCap 传给
`0x2::package::make_immutable`。只有同一 PTB 的真实 `--dry-run` 与最终 effects、
发布者 UpgradeCap inventory、以及上游包的独立 `verify-source --verify-deps` 都
通过后，才允许创建 SceneVersion。`--preview` 与 Original ID 本身都不证明实现
不可升级或可被当前 VM 接受。

`vendor/soulidity` 固定可复现编译输入，但链上 Soulidity mainnet/testnet 包当前
仍有 address-owned compatible-policy UpgradeCap。Engine 自身 immutable 不会冻结
依赖函数实现，因此每次 release 都必须附带并复核 dependency attestation；其中
必须绑定准确上游 Git commit、vendored tree hash、目标链上 package 和新鲜 source
verification artifact。当前 local snapshot provenance 会使发布门禁失败关闭。
