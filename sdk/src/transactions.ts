import {
  Transaction,
  type TransactionArgument,
  type TransactionObjectArgument,
} from '@mysten/sui/transactions'

export interface EngineIds {
  packageId: string
  registryId: string
}

export function buildCreateSceneTx(params: {
  engine: EngineIds
  treasuryRecipient: string
}): Transaction {
  const tx = new Transaction()
  tx.moveCall({
    target: `${params.engine.packageId}::registry::create_scene`,
    arguments: [
      tx.object(params.engine.registryId),
      tx.pure.address(params.treasuryRecipient),
    ],
  })
  return tx
}

export function buildCreateProfileTx(params: {
  engine: EngineIds
  soulStateId: string
}): Transaction {
  const tx = new Transaction()
  tx.moveCall({
    target: `${params.engine.packageId}::runtime::create_profile`,
    arguments: [
      tx.object(params.engine.registryId),
      tx.object(params.soulStateId),
    ],
  })
  return tx
}

export function buildCreateEconomyTx(params: {
  packageId: string
  sceneRootId: string
  sceneAdminCapId: string
}): Transaction {
  const tx = new Transaction()
  tx.moveCall({
    target: `${params.packageId}::runtime::create_economy`,
    arguments: [
      tx.object(params.sceneRootId),
      tx.object(params.sceneAdminCapId),
    ],
  })
  return tx
}

export function buildFundVaultTx(params: {
  packageId: string
  vaultId: string
  amount: bigint
}): Transaction {
  if (params.amount <= 0n) throw new Error('amount must be positive')
  const tx = new Transaction()
  const [payment] = tx.splitCoins(tx.gas, [tx.pure.u64(params.amount)])
  if (!payment) throw new Error('Failed to create vault payment')
  tx.moveCall({
    target: `${params.packageId}::runtime::fund_vault`,
    arguments: [tx.object(params.vaultId), payment],
  })
  return tx
}

export function buildWithdrawTreasuryTx(params: {
  packageId: string
  sceneRootId: string
  sceneAdminCapId: string
  treasuryId: string
  amount: bigint
}): Transaction {
  if (params.amount <= 0n) throw new Error('amount must be positive')
  const tx = new Transaction()
  tx.moveCall({
    target: `${params.packageId}::runtime::withdraw_treasury`,
    arguments: [
      tx.object(params.sceneRootId),
      tx.object(params.sceneAdminCapId),
      tx.object(params.treasuryId),
      tx.pure.u64(params.amount),
    ],
  })
  return tx
}

export function buildAbortTimeoutTx(params: {
  packageId: string
  runId: string
  profileId: string
  vaultId: string
  treasuryId: string
  clockId?: string
}): Transaction {
  const tx = new Transaction()
  tx.moveCall({
    target: `${params.packageId}::runtime::abort_after_timeout`,
    arguments: [
      tx.object(params.runId),
      tx.object(params.profileId),
      tx.object(params.vaultId),
      tx.object(params.treasuryId),
      tx.object(params.clockId ?? '0x6'),
    ],
  })
  return tx
}

export function buildAbortOwnershipChangeTx(params: {
  packageId: string
  runId: string
  profileId: string
  soulStateId: string
  vaultId: string
  treasuryId: string
  clockId?: string
}): Transaction {
  const tx = new Transaction()
  tx.moveCall({
    target: `${params.packageId}::runtime::abort_for_ownership_change`,
    arguments: [
      tx.object(params.runId),
      tx.object(params.profileId),
      tx.object(params.soulStateId),
      tx.object(params.vaultId),
      tx.object(params.treasuryId),
      tx.object(params.clockId ?? '0x6'),
    ],
  })
  return tx
}

/**
 * Adds a call to an external template facade. Engine lifecycle functions
 * require a private witness, so clients call the game package—not runtime
 * directly. The facade creates its witness and supplies its frozen rule args.
 */
export function templateMoveCall(params: {
  tx: Transaction
  templatePackageId: string
  module: string
  function: string
  arguments: Array<TransactionArgument | TransactionObjectArgument>
  typeArguments?: string[]
}): ReturnType<Transaction['moveCall']> {
  return params.tx.moveCall({
    target: `${params.templatePackageId}::${params.module}::${params.function}`,
    arguments: params.arguments,
    typeArguments: params.typeArguments ?? [],
  })
}
