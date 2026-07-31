import { parseEngineEvent, parseMoveObjectFields } from './parse.js'
import type {
  AcceptedOutcomeFields,
  ParsedEngineEvent,
  RewardVaultFields,
  RunReceiptFields,
  SceneTreasuryFields,
  SceneVersionFields,
  SoloRunFields,
  SoulPlayProfileFields,
  SuiEventLike,
} from './types.js'

/**
 * Deliberately structural: callers may adapt JSON-RPC, gRPC, GraphQL or an
 * indexer without pulling a deprecated client class into the SDK surface.
 */
export interface MoveObjectReadClient {
  getObject(input: {
    id: string
    options: { showContent: true; showType: true }
  }): Promise<{
    data?: { content?: unknown } | null
    error?: { code: string } | null
  }>
}

export interface EventCursor {
  txDigest: string
  eventSeq: string
}

/**
 * Compatibility interface for providers exposing suix_queryEvents semantics.
 * New gRPC/GraphQL clients can satisfy it through a tiny adapter; object reads
 * do not depend on this legacy event surface.
 */
export interface EventQueryClient {
  queryEvents(input: {
    query: { MoveEventModule: { package: string; module: string } }
    cursor: EventCursor | null
    limit: number
    order: 'ascending' | 'descending'
  }): Promise<{
    data: SuiEventLike[]
    nextCursor: EventCursor | null
    hasNextPage: boolean
  }>
}

async function fetchFields<T extends object>(
  client: MoveObjectReadClient,
  objectId: string,
  typeSuffix: string,
): Promise<T> {
  const response = await client.getObject({
    id: objectId,
    options: { showContent: true, showType: true },
  })
  if (response.error) {
    throw new Error(`Unable to fetch ${objectId}: ${response.error.code}`)
  }
  return parseMoveObjectFields<T>(response.data?.content, typeSuffix)
}

export function fetchSceneVersion(client: MoveObjectReadClient, objectId: string) {
  return fetchFields<SceneVersionFields>(client, objectId, '::registry::SceneVersion')
}

export function fetchProfile(client: MoveObjectReadClient, objectId: string) {
  return fetchFields<SoulPlayProfileFields>(client, objectId, '::runtime::SoulPlayProfile')
}

export function fetchRun(client: MoveObjectReadClient, objectId: string) {
  return fetchFields<SoloRunFields>(client, objectId, '::runtime::SoloRun')
}

export function fetchRewardVault(client: MoveObjectReadClient, objectId: string) {
  return fetchFields<RewardVaultFields>(client, objectId, '::runtime::RewardVault')
}

export function fetchSceneTreasury(client: MoveObjectReadClient, objectId: string) {
  return fetchFields<SceneTreasuryFields>(client, objectId, '::runtime::SceneTreasury')
}

export function fetchReceipt(client: MoveObjectReadClient, objectId: string) {
  return fetchFields<RunReceiptFields>(client, objectId, '::runtime::RunReceipt')
}

export function fetchOutcome(client: MoveObjectReadClient, objectId: string) {
  return fetchFields<AcceptedOutcomeFields>(client, objectId, '::runtime::AcceptedOutcome')
}

export async function queryEngineEvents(params: {
  client: EventQueryClient
  packageId: string
  cursor?: EventCursor | null
  limit?: number
}): Promise<{ data: ParsedEngineEvent[]; nextCursor: EventCursor | null; hasNextPage: boolean }> {
  const page = await params.client.queryEvents({
    query: { MoveEventModule: { package: params.packageId, module: 'runtime' } },
    cursor: params.cursor ?? null,
    limit: params.limit ?? 50,
    order: 'ascending',
  })
  const data = page.data
    .map((event) => parseEngineEvent(event, params.packageId))
    .filter((event): event is ParsedEngineEvent => event !== null)
  return {
    data,
    nextCursor: page.nextCursor,
    hasNextPage: page.hasNextPage,
  }
}
