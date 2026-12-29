/** Contrato entre a PWA e o agente. A versão Swift fica em apps/mac-agent/Sources/AgentCore/Protocol. */
export const PROTOCOL_VERSION = 1

export type Capability = 'input.mouse' | 'input.keyboard' | 'screen.view' | 'terminal.shell' | 'system.sound' | 'system.apps' | 'files.read'

export const MODIFIERS = ['control', 'option', 'shift', 'command'] as const
export type Modifier = (typeof MODIFIERS)[number]

/** Limite do agente para um texto, em unidades UTF-16. */
export const MAX_TEXT_LENGTH = 2000

/** Em caracteres. O agente aceita de 10 a 500 colunas e de 3 a 300 linhas. */
export interface TerminalSize {
  columns: number
  rows: number
}

/** `moved`: o mesmo aparelho abriu o terminal em outra conexão, e o shell continua lá. */
export const TERMINAL_ENDS = ['exited', 'closed', 'idle', 'moved'] as const
export type TerminalEnd = (typeof TERMINAL_ENDS)[number]

export const SCREEN_QUALITIES = ['light', 'balanced', 'sharp'] as const
export type ScreenQuality = (typeof SCREEN_QUALITIES)[number]

/** O que o decodificador precisa. `description` é o registro avcC, em base64url. */
export interface VideoFormat {
  codec: string
  description: string
  width: number
  height: number
  /** Largura da tela do Mac em pontos, a unidade da rolagem. */
  displayWidth: number
}

export interface ScreenStats {
  framesPerSecond: number
  kilobitsPerSecond: number
  /** Da captura até o Mac saber que o quadro apareceu. */
  delayMs: number
  worstDelayMs: number
}

export interface SystemStatus {
  macName: string
  /** null em Macs sem bateria. */
  battery: { level: number; charging: boolean } | null
  wifi: 'connected' | 'disconnected' | 'off' | 'unavailable'
  uptimeSeconds: number
  permissions: { accessibility: boolean; screenRecording: boolean }
}

/** O que falta não está disponível neste Mac ou nesta saída de som. */
export interface SoundState {
  /** De 0 a 1. */
  volume?: number
  isMuted?: boolean
  output?: string
  /** Só Música e Spotify avisam o que tocam, e só a partir da próxima mudança. */
  media?: { app: string; title: string; artist?: string; isPlaying: boolean }
}

export const MEDIA_KEYS = ['previous', 'playPause', 'next'] as const
export type MediaKey = (typeof MEDIA_KEYS)[number]

export type SystemAction = 'brightnessUp' | 'brightnessDown' | 'lock' | 'sleep'

export interface AppInfo {
  id: string
  name: string
}

export interface RunningApps {
  apps: AppInfo[]
  activeId?: string
}

export interface FileEntry {
  name: string
  /** `package`: pasta que o Mac mostra como um arquivo só, como um aplicativo. Não dá para enviar. */
  kind: 'folder' | 'file' | 'package'
  size: number
  /** Segundos desde 1970. */
  modified: number
  /** Está só no iCloud: o Mac precisa baixar antes de enviar. */
  inCloud: boolean
}

export interface FileListing {
  entries: FileEntry[]
  isPartial: boolean
}

/** Situação do controle. Os desafios valem para uma conexão e uma tentativa. */
export type ControlState =
  | { state: 'unconfigured' }
  | { state: 'enrolling'; challenge: string }
  | { state: 'locked'; challenge: string; credentialId: string }
  | { state: 'unlocked'; grant: string }

export type ClientMessage =
  | { type: 'pair.request'; payload: { code: string; deviceName: string } }
  | { type: 'auth.response'; payload: { deviceId: string; proof: string; grant?: string } }
  | { type: 'heartbeat.ping'; payload: Record<string, never> }
  | { type: 'system.status.get'; payload: Record<string, never> }
  | { type: 'control.enroll'; payload: { clientData: string; attestation: string } }
  | { type: 'control.unlock'; payload: { clientData: string; authenticatorData: string; signature: string } }
  | { type: 'control.lock'; payload: Record<string, never> }
  | { type: 'input.mouse.move'; payload: { deltaX: number; deltaY: number } }
  /** Ponto da tela transmitida, de 0 a 1 em cada eixo. */
  | { type: 'input.mouse.point'; payload: { x: number; y: number } }
  | { type: 'input.mouse.scroll'; payload: { deltaX: number; deltaY: number } }
  | { type: 'input.mouse.click'; payload: { button: 'left' | 'right'; count: 1 | 2 } }
  | { type: 'input.mouse.drag'; payload: { phase: 'start' | 'end' } }
  | { type: 'input.keyboard.text'; payload: { text: string } }
  /** `key` é um caractere ou o nome de uma tecla especial, como `return` ou `up`. */
  | { type: 'input.keyboard.key'; payload: { key: string; modifiers: Modifier[] } }
  | { type: 'screen.start'; payload: { quality: ScreenQuality } }
  | { type: 'screen.shown'; payload: { sequence: number } }
  | { type: 'screen.stop'; payload: Record<string, never> }
  /** Abre um shell ou volta ao que já estava aberto. */
  | { type: 'terminal.open'; payload: TerminalSize }
  | { type: 'terminal.resize'; payload: TerminalSize }
  | { type: 'terminal.input'; payload: { text: string } }
  /** Bytes de saída já mostrados. */
  | { type: 'terminal.shown'; payload: { bytes: number } }
  /** Deixa de receber a saída. O shell continua. */
  | { type: 'terminal.leave'; payload: Record<string, never> }
  | { type: 'terminal.close'; payload: Record<string, never> }
  /** Com `active`, o Mac avisa a cada mudança. */
  | { type: 'sound.watch'; payload: { active: boolean } }
  | { type: 'sound.volume'; payload: { level: number } }
  | { type: 'sound.mute'; payload: { muted: boolean } }
  | { type: 'sound.media'; payload: { key: MediaKey } }
  | { type: 'apps.watch'; payload: { active: boolean } }
  | { type: 'apps.list'; payload: Record<string, never> }
  | { type: 'apps.icon' | 'apps.open' | 'apps.quit'; payload: { id: string } }
  | { type: 'files.folders'; payload: Record<string, never> }
  /** `path` é relativo à pasta liberada, com `/` entre os nomes. Vazio é a própria pasta. */
  | { type: 'files.list' | 'files.open'; payload: { folder: string; path: string } }
  | { type: 'files.received'; payload: { id: number; bytes: number } }
  | { type: 'files.cancel'; payload: Record<string, never> }
  | { type: 'system.act'; payload: { action: SystemAction } }

export const ERROR_CODES = [
  'invalid_message',
  'unsupported_version',
  'unknown_type',
  'not_authenticated',
  'auth_failed',
  'pairing_unavailable',
  'pairing_code_invalid',
  'rate_limited',
  'permission_denied',
  'accessibility_required',
  'control_locked',
  'control_denied',
  'key_unavailable',
  'screen_recording_required',
  'screen_unavailable',
  'terminal_unavailable',
  'app_unavailable',
  'app_still_open',
  'folder_denied',
  'file_unavailable',
  'file_too_large',
  'action_failed',
  'revoked',
] as const
export type ErrorCode = (typeof ERROR_CODES)[number]

export type ServerMessage =
  | { type: 'auth.challenge'; payload: { nonce: string } }
  | { type: 'pair.accepted'; payload: { deviceId: string; token: string } }
  | { type: 'auth.accepted'; payload: { macName: string; capabilities: string[] } }
  | { type: 'system.status'; payload: SystemStatus }
  | { type: 'control.state'; payload: ControlState }
  | { type: 'device.capabilities'; payload: { capabilities: string[] } }
  | { type: 'screen.format'; payload: VideoFormat }
  | { type: 'screen.stats'; payload: ScreenStats }
  /** Os primeiros `historyBytes` de saída são o que já tinha aparecido antes. */
  | { type: 'terminal.opened'; payload: { resumed: boolean; historyBytes: number } }
  | { type: 'terminal.ended'; payload: { reason: TerminalEnd } }
  | { type: 'sound.state'; payload: SoundState }
  | { type: 'apps.running'; payload: RunningApps }
  | { type: 'apps.installed'; payload: { apps: AppInfo[] } }
  /** PNG em base64. */
  | { type: 'apps.icon'; payload: { png: string } }
  | { type: 'files.folders'; payload: { folders: AppInfo[] } }
  | { type: 'files.entries'; payload: FileListing }
  /** Os pedaços vêm em seguida, em mensagens binárias, até somar `size`. */
  | { type: 'files.opened'; payload: { id: number; name: string; size: number; type: string } }
  /** O pedido com este `requestId` foi cumprido. */
  | { type: 'done'; payload: Record<string, never> }
  | { type: 'heartbeat.pong'; payload: Record<string, never> }
  | { type: 'error'; payload: { code: ErrorCode; message: string } }

export type Envelope<M> = M & { version: number; requestId: string }

export const encodeClientMessage = (message: ClientMessage, requestId: string): string =>
  JSON.stringify({ version: PROTOCOL_VERSION, type: message.type, requestId, payload: message.payload })

type Dict = Record<string, unknown>
const isDict = (v: unknown): v is Dict => typeof v === 'object' && v !== null && !Array.isArray(v)
const isText = (v: unknown): v is string => typeof v === 'string' && v.length > 0
const isBool = (v: unknown): v is boolean => typeof v === 'boolean'
const isNumber = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v)

const isBattery = (v: unknown) =>
  v === null || (isDict(v) && isNumber(v.level) && v.level >= 0 && v.level <= 100 && isBool(v.charging))

const isTextList = (v: unknown) => Array.isArray(v) && v.every((item) => typeof item === 'string')

const isOptional = (v: unknown, check: (v: unknown) => boolean) => v === undefined || check(v)
const isList = (v: unknown, check: (item: Dict) => boolean) => Array.isArray(v) && v.every((item) => isDict(item) && check(item))
const isNamed = (v: Dict) => isText(v.id) && isText(v.name)

const PAYLOAD_CHECKS: Record<ServerMessage['type'], (p: Dict) => boolean> = {
  'auth.challenge': (p) => isText(p.nonce),
  'pair.accepted': (p) => isText(p.deviceId) && isText(p.token),
  'auth.accepted': (p) => isText(p.macName) && isTextList(p.capabilities),
  'device.capabilities': (p) => isTextList(p.capabilities),
  'system.status': (p) =>
    isText(p.macName) &&
    isBattery(p.battery) &&
    ['connected', 'disconnected', 'off', 'unavailable'].includes(p.wifi as string) &&
    isNumber(p.uptimeSeconds) &&
    isDict(p.permissions) &&
    isBool(p.permissions.accessibility) &&
    isBool(p.permissions.screenRecording),
  'control.state': (p) => {
    switch (p.state) {
      case 'unconfigured':
        return true
      case 'enrolling':
        return isText(p.challenge)
      case 'locked':
        return isText(p.challenge) && isText(p.credentialId)
      case 'unlocked':
        return isText(p.grant)
      default:
        return false
    }
  },
  'screen.format': (p) =>
    isText(p.codec) && isText(p.description) && isNumber(p.width) && isNumber(p.height) && isNumber(p.displayWidth),
  'screen.stats': (p) =>
    isNumber(p.framesPerSecond) && isNumber(p.kilobitsPerSecond) && isNumber(p.delayMs) && isNumber(p.worstDelayMs),
  'terminal.opened': (p) => isBool(p.resumed) && isNumber(p.historyBytes),
  'terminal.ended': (p) => TERMINAL_ENDS.includes(p.reason as TerminalEnd),
  'sound.state': (p) =>
    isOptional(p.volume, isNumber) &&
    isOptional(p.isMuted, isBool) &&
    isOptional(p.output, (v) => typeof v === 'string') &&
    isOptional(p.media, (v) => isDict(v) && isText(v.app) && isText(v.title) && isOptional(v.artist, isText) && isBool(v.isPlaying)),
  'apps.running': (p) => isList(p.apps, isNamed) && isOptional(p.activeId, isText),
  'apps.installed': (p) => isList(p.apps, isNamed),
  'apps.icon': (p) => isText(p.png),
  'files.folders': (p) => isList(p.folders, isNamed),
  'files.entries': (p) =>
    isBool(p.isPartial) &&
    isList(
      p.entries,
      (entry) =>
        isText(entry.name) &&
        ['folder', 'file', 'package'].includes(entry.kind as string) &&
        isNumber(entry.size) &&
        isNumber(entry.modified) &&
        isBool(entry.inCloud),
    ),
  'files.opened': (p) => isNumber(p.id) && isText(p.name) && isNumber(p.size) && isText(p.type),
  done: () => true,
  'heartbeat.pong': () => true,
  error: (p) => ERROR_CODES.includes(p.code as ErrorCode) && typeof p.message === 'string',
}

/** Devolve null para o que não reconhece: um agente mais novo pode enviar tipos que este app ignora. */
export function decodeServerMessage(raw: string): Envelope<ServerMessage> | null {
  let value: unknown
  try {
    value = JSON.parse(raw)
  } catch {
    return null
  }
  if (!isDict(value) || value.version !== PROTOCOL_VERSION) return null
  if (typeof value.requestId !== 'string' || typeof value.type !== 'string' || !isDict(value.payload)) return null
  if (!Object.hasOwn(PAYLOAD_CHECKS, value.type)) return null
  const check = PAYLOAD_CHECKS[value.type as ServerMessage['type']]
  return check(value.payload) ? (value as unknown as Envelope<ServerMessage>) : null
}

export interface VideoPacket {
  sequence: number
  isKey: boolean
  data: Uint8Array<ArrayBuffer>
}

const VIDEO_MARKER = 1
const VIDEO_HEADER = 6

/** Mensagem binária: tipo, quadro completo ou não, número do quadro (big-endian) e o H.264. */
export function decodeVideoPacket(raw: ArrayBuffer): VideoPacket | null {
  if (raw.byteLength <= VIDEO_HEADER) return null
  const header = new DataView(raw)
  if (header.getUint8(0) !== VIDEO_MARKER) return null
  return { isKey: header.getUint8(1) === 1, sequence: header.getUint32(2), data: new Uint8Array(raw, VIDEO_HEADER) }
}

const TERMINAL_MARKER = 2

/** Mensagem binária: tipo e os bytes que o shell escreveu. */
export function decodeTerminalOutput(raw: ArrayBuffer): Uint8Array<ArrayBuffer> | null {
  if (raw.byteLength < 2 || new DataView(raw).getUint8(0) !== TERMINAL_MARKER) return null
  return new Uint8Array(raw, 1)
}

const FILE_MARKER = 3
const FILE_HEADER = 5

/** Mensagem binária: tipo, número da transferência (big-endian) e um pedaço do arquivo. */
export function decodeFileChunk(raw: ArrayBuffer): { id: number; data: Uint8Array<ArrayBuffer> } | null {
  if (raw.byteLength <= FILE_HEADER) return null
  const header = new DataView(raw)
  if (header.getUint8(0) !== FILE_MARKER) return null
  return { id: header.getUint32(1), data: new Uint8Array(raw, FILE_HEADER) }
}
