# Soulidity Scene Engine

Soulidity Scene Engine 是一个独立的 Sui Move P0 游戏协议包。它把 Scene
版本、Soul 连续身份、Solo Run、Sui 原生随机、资产得失和不可改写的
Receipt/Outcome 组合为一条全链上垂直切片。

它不是“把胜负上传链”的后端验证器。规则包在链上推进 Run，随机由
`0x8::random::Random` 产生。每次状态迁移和资产变更各自原子；随机先在一笔
交易中锁定，下一笔交易先确定性应用已提交结果，再开放后续结算。第三方可以只
读取对象和事件重建一局游戏。

## 当前完成范围

- `SceneRegistry`、`SceneRoot`、不可变 `SceneVersion`；
- `SceneAdminCap` 与泛型 `SceneTemplateCap<T>`；
- 每个 Soul 唯一 Profile，且每个 Profile 同时最多一个 active Run；
- Solo Run 完整状态机和确定性超时/所有权变更中止；
- 有界、无随机后可控 Abort 的 Sui Random 路径；
- 精确绑定的 RewardVault/Treasury、入场奖励预留、Run Escrow 与弃局罚金；
- draw 后无需 Owner 签名的 deterministic keeper 推进/结算；
- 冻结的 `RunReceipt` / `AcceptedOutcome`；
- 不可变 Soul-bound badge、可转移 unbound item、不可变且可恢复的 Injury 凭证；
- 完整事件、只读 getter、错误码和 Move 不变量测试；
- 最小 TypeScript SDK：对象类型、事件解析、查询和 PTB builder；
- `mock_template` 跨模块组合测试，证明游戏无需修改引擎源码。

## 仓库结构

```text
sources/
  registry.move          Scene 供给、版本冻结、模板能力
  runtime.move           Profile、Run、随机、经济、结算
  mock_template.move     测试专用的独立模板 facade
  runtime_tests.move     状态机与合约不变量
sdk/
  src/                   TS 查询、事件与 PTB helper
vendor/soulidity/        可复现的完整 Soulidity Move 源快照
scripts/                 immutable publish + effects 验证
release/                 发布 manifest schema 与依赖治理记录
ARCHITECTURE.md
SECURITY.md
ERRORS.md
DEPLOYMENT.md
```

## 本地验证

Soulidity 已完整 vendored，不依赖相邻工作区：

```toml
soulidity = { local = "vendor/soulidity" }
```

运行：

```bash
sui move build --warnings-are-errors
sui move test --statistics
cd sdk
npm ci
npm test
npm run typecheck
```

发布前还应运行 `./scripts/publish-immutable.sh` 的只读 preview。

## 外部游戏包如何接入

每个模板在自己的包中定义一个不可由外部构造的零字段 witness：

```move
module my_game::expedition;

use soulidity_scene_engine::registry::{SceneTemplateCap, SceneVersion};
use soulidity_scene_engine::runtime::{Self as runtime, SoloRun};

public struct EXPEDITION has drop {}

public fun lock(
    cap: &SceneTemplateCap<EXPEDITION>,
    version: &SceneVersion,
    run: &mut SoloRun,
    state: &soulidity::soul::SoulState,
    clock: &sui::clock::Clock,
    ctx: &TxContext,
) {
    runtime::lock_run(EXPEDITION {}, cap, version, run, state, clock, ctx)
}
```

模板 facade 在包内冻结命中率、伤害、掉落和 Outcome 参数。玩家只能调用
facade；即使 `SceneTemplateCap<EXPEDITION>` 是共享对象，也无法在包外构造
`EXPEDITION {}` 去绕开规则。

完整组合面包括：

- `registry::publish_version[_shared]<T>`；
- `runtime::new_solo_run<T>`；
- `lock_run`、`begin_route_choice`、`choose_route`、`submit_action`；
- `resolve_random_turn`、`settle_committed_random_result`、
  `open_continue_or_retreat`、`continue_run`；
- `committed_random_result`（只允许 Tx B 已应用结果后读取）；
- `record_template_event`、`finalize_run`；
- keeper 专用 `record/open/continue/finalize_committed_*`；
- 无需模板许可的 `abort_after_timeout`、`abort_for_ownership_change`。

测试模块 [mock_template.move](sources/mock_template.move) 展示了完整 facade。

`new_solo_run` 必须同时传 `&mut SoulPlayProfile`、精确的
`&mut RewardVault` 和 `&mut SceneTreasury`。它原子占用 Profile 的
`active_run_id`、在 Vault 中预留 `policy.max_reward`，并把三者 ID 固定进 Run。
同一 Profile 不能并发开局，同一 Vault 也不能超卖未来奖励。

## 可直接钱包调用的 Engine facade

以下公共函数可以直接放入 PTB：

- `registry::create_scene`
- `runtime::create_profile`
- `runtime::create_economy`
- `runtime::fund_vault`
- `runtime::withdraw_treasury`
- `runtime::abort_after_timeout`
- `runtime::abort_for_ownership_change`
- `runtime::recover_injury`

规则推进必须调用具体游戏包的 facade，因为模板 witness 必须由规则模块构造。
两个 abort 入口也必须传 Run 固定的 Profile/Vault/Treasury；替换同 Scene 的另一
对象同样失败。

## 创建与分享必须在同一 PTB

Sui 只允许“刚创建的对象”转成 shared object。底层返回式 API
`new_scene`、`publish_version`、`new_economy`、`new_solo_run` 是为了让模板在同一
PTB 继续组合；调用方必须在同一 PTB 执行对应的 `share_*`/`freeze_version`，
不能先转到地址、下一笔交易再 share。

不需要中间对象时，优先使用原子 facade：

- `registry::create_scene`
- `registry::publish_version_shared`
- `runtime::create_economy`
- `runtime::create_profile`

## P0 经济边界

`entry_fee`、损失和奖励已原子结算。入场时从唯一 RewardVault 把
`max_reward` 转入 Run reserve，Finalize 只从 reserve 付款并把未用部分退回；
Timeout/ownership abort 退回全部 reserve。因此并发 Run 不会让后结算赢家遇到
Vault 超卖。

Policy 显式冻结 `abandon_loss <= max_asset_loss`：

- 首次 draw 前 timeout/ownership abort：Escrow 全退；
- 任意 draw 已提交后 abort：`abandon_loss` 进入固定 Treasury，其余退给
  `escrow_provider`；
- Receipt/Event 记录真实 loss、是否已有 committed draw 与 abort reason。

Treasury 只能由匹配的
`SceneAdminCap` 发起，并且只能提现到 `SceneRoot.treasury_recipient`。
RewardVault 没有管理员提款路径，避免已承诺奖励被抽走。

`creator_bps / protocol_bps / vault_bps` 当前是 **SceneVersion 中冻结的预留承诺
字段**，P0 尚未执行三方自动拆分。官方 Scene 在自动拆分模块上线前应配置
`entry_fee = 0`，不要对外宣称已经完成协议级分账。

## 状态机

```text
Lobby
  -> Locked
  -> ChooseRoute
  -> SubmitActions
  -> ResolveTurn
  -> EncounterResult
  -> ContinueOrRetreat
       -> ChooseRoute (下一轮)
       -> Finalized

任意未结算阶段
  -> Aborted (超时 / ownership epoch 改变)
```

每一步都同时校验 Soul ID、实时 Owner、进入时 ownership epoch、模板能力、
固定 SceneVersion、阶段和 deadline。

Pause 只阻止新 Run。已创建 Run 使用 template identity 校验，Creator 不能在玩家
Escrow/draw 后暂停模板并阻断 settle。draw 已提交后，任何 keeper 都能调用模板的
deterministic committed facade；它只跳过 `sender == owner`，不会跳过 Soul
ID/实时 Owner/epoch、版本、deadline、Profile 或经济对象校验。Route、Action 和
draw 本身始终是 Owner-only。

Random 必须分成两个钱包交易：

```text
Tx A: resolve_random_turn（draw-and-lock，作为最后一次规则调用）
Tx B: settle_committed_random_result → committed_random_result → open / finalize
```

Engine 在 generator 前锁定 threshold、失败 HP 和成功 resource。Tx A draw 后不
判断 success，也不修改 HP/resource，只写 roll、digest、committed flag、deadline
与固定事件/phase。Tx B 先校验 digest 不同，再一次性应用锁定结果；重试只能得到
同一结果，二次应用和未结算 continue/finalize 都会中止。draw 在旧 deadline 前
成功后会刷新完整 `turn_timeout_ms` 窗口。具体模板的 resolve facade 仍必须在
调用 Engine 后立即返回，不得继续使用 `Random` 或执行可能失败的逻辑。

## P0 养成、物品和 Injury 语义

`Profile.attribute_score` 是硬上限 1,000,000,000 的“总历练展示值”，不是可信
跨 Scene 等级。Permissionless Scene 可以影响它，因此不得用它做跨 Scene
权限、奖励或经济门槛；可信养成事实必须按 `AcceptedOutcome.namespace` 聚合。

P0 的 bound `GameItem` 会 freeze，表示按 `soul_id + source_receipt_id +
source_scene_version_id` 验证的不可变 badge；它不依赖钱包持有。Unbound item
才转给地址。`durability` 是发行快照，P0 没有可变装备库存。

Injury 同样 freeze 为永久事实；Profile 只保存当前活动 Injury ID。恢复函数借用
`&Injury` 而不销毁它，因此 Soul 转手后的新 Owner 仍可在到期后解除状态。单次
Injury 与 Version timeout 均最长 7 天。

## 发布说明

Fully On-chain 正式版本必须在同一 PTB `publish` 并调用
`0x2::package::make_immutable` 消耗新 UpgradeCap。`original_id` 固定不代表代码
冻结。只有真实 PTB `--dry-run` effects、上游 `verify-source --verify-deps`、发布者
UpgradeCap inventory 与依赖治理 attestation 全部验证通过后，才允许创建
SceneVersion；`--preview` 只展示命令，不是 VM 执行证据。详见
[DEPLOYMENT.md](DEPLOYMENT.md)。

截至 2026-07-31，真实 governance observation 仍为 `reviewed: false`，且 mainnet
publish dry-run 存在 `VMVerificationOrDeserializationError` blocker；
`vendor/soulidity/SOURCE_REVISION` 仍是 local snapshot 而非准确上游 Git commit，也
没有绑定目标链上包的成功 source-verification artifact。源码可以进入代码审查/版本
控制，但在这些 blocker 关闭、三份 release-specific evidence 门禁通过前不得执行
immutable 链上发布。

此版本尚未经过第三方安全审计，不应在未经审计和限额的情况下承载高价值资产。
部署前请阅读 [SECURITY.md](SECURITY.md)；钱包和 Indexer 可用
[ERRORS.md](ERRORS.md) 映射 Move abort。
