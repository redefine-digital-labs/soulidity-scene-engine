import { EVENT_NAMES, type EngineEventName } from './constants.js'
import type {
  ParsedEngineEvent,
  SuiEventLike,
  SuiMoveObjectLike,
} from './types.js'

const EVENT_SET: ReadonlySet<string> = new Set(EVENT_NAMES)

export function utf8(bytes: readonly number[]): string {
  return new TextDecoder().decode(Uint8Array.from(bytes))
}

export function bytesToHex(bytes: readonly number[]): string {
  return `0x${bytes.map((byte) => byte.toString(16).padStart(2, '0')).join('')}`
}

export function parseMoveObjectFields<T extends object>(
  content: unknown,
  expectedTypeSuffix: string,
): T {
  if (!content || typeof content !== 'object') {
    throw new Error('Missing Move object content')
  }
  const candidate = content as Partial<SuiMoveObjectLike>
  if (
    candidate.dataType !== 'moveObject'
    || typeof candidate.type !== 'string'
    || !candidate.type.endsWith(expectedTypeSuffix)
    || !candidate.fields
    || typeof candidate.fields !== 'object'
  ) {
    throw new Error(`Expected Move object ending in ${expectedTypeSuffix}`)
  }
  return candidate.fields as T
}

export function parseEngineEvent(
  event: SuiEventLike,
  expectedPackageId?: string,
): ParsedEngineEvent | null {
  const parts = event.type.split('::')
  if (parts.length !== 3) return null
  const [packageId, module, name] = parts
  if (!packageId || (module !== 'registry' && module !== 'runtime') || !name) return null
  if (expectedPackageId && packageId.toLowerCase() !== expectedPackageId.toLowerCase()) return null
  if (!EVENT_SET.has(name)) return null
  if (!event.parsedJson || typeof event.parsedJson !== 'object') {
    throw new Error(`Engine event ${name} has no parsed JSON`)
  }
  return {
    packageId,
    module,
    name: name as EngineEventName,
    fields: event.parsedJson as Record<string, unknown>,
    ...(event.id?.txDigest ? { txDigest: event.id.txDigest } : {}),
    ...(event.id?.eventSeq ? { eventSeq: event.id.eventSeq } : {}),
    ...(event.timestampMs !== undefined ? { timestampMs: event.timestampMs } : {}),
  }
}
