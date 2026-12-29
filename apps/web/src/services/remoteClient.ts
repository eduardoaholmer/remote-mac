import {
  MAX_TEXT_LENGTH,
  MODIFIERS,
  decodeFileChunk,
  decodeServerMessage,
  decodeTerminalOutput,
  decodeVideoPacket,
  encodeClientMessage,
  type ClientMessage,
  type ControlState,
  type Envelope,
  type ErrorCode,
  type MediaKey,
  type Modifier,
  type RunningApps,
  type ScreenQuality,
  type ScreenStats,
  type ServerMessage,
  type SoundState,
  type SystemStatus,
  type TerminalEnd,
  type TerminalSize,
  type VideoFormat,
  type VideoPacket,
} from '@remote-mac/protocol'
import type { Credentials } from './credentials'
import { describePasskeyError, type Passkeys } from './passkeys'

export type LinkStatus = 'disconnected' | 'connecting' | 'connected' | 'reconnecting' | 'error'

export interface ClientSnapshot {
  link: LinkStatus
  problem: string | null
  credentials: Credentials | null
  system: SystemStatus | null
  capabilities: string[]
  /** null enquanto o Mac não informa, inclusive logo após enviar uma resposta. */
  control: ControlState | null
  /** O Face ID está na tela. */
  confirming: boolean
  controlProblem: string | null
}

/** Quem mostra a tela do Mac. Os quadros não passam pelo estado: são muitos por segundo. */
export interface ScreenViewer {
  onFormat: (format: VideoFormat) => void
  onPacket: (packet: VideoPacket) => void
  onStats: (stats: ScreenStats) => void
  onProblem: (message: string) => void
}

/** Quem mostra o terminal. */
export interface TerminalViewer {
  /** O que vier depois substitui o que está na tela. Os primeiros `historyBytes` são o histórico. */
  onOpened: (historyBytes: number) => void
  onOutput: (data: Uint8Array<ArrayBuffer>) => void
  onEnded: (reason: TerminalEnd) => void
  onProblem: (message: string) => void
}

/** Um arquivo a caminho. `file` falha com um `RequestError` se a conexão cair. */
export interface Download {
  file: Promise<File>
  cancel: () => void
}

/** `message` já está pronta para mostrar. */
export class RequestError extends Error {}

type Answer<T extends ServerMessage['type']> = Extract<ServerMessage, { type: T }>['payload']

interface PendingRequest {
  expects: ServerMessage['type']
  resolve: (payload: ServerMessage['payload']) => void
  reject: (error: RequestError) => void
  timer: number
}

interface Transfer {
  requestId: string
  id: number | null
  name: string
  type: string
  size: number
  received: number
  unconfirmed: number
  parts: Uint8Array<ArrayBuffer>[]
  onProgress: (fraction: number) => void
  resolve: (file: File) => void
  reject: (error: RequestError) => void
}

export interface ClientDeps {
  url: string
  deviceName: string
  loadCredentials: () => Credentials | null
  saveCredentials: (credentials: Credentials | null) => void
  createProof: (token: string, nonce: string) => Promise<string>
  passkeys: Passkeys
  onChange: (snapshot: ClientSnapshot) => void
}

export const TIMING = {
  handshake: 8000,
  heartbeat: 5000,
  pong: 4000,
  /** O Mac pode estar mostrando um aviso de permissão ou esperando um aplicativo fechar. */
  request: 30_000,
  retryBase: 500,
  retryMax: 10_000,
  /** Falhas seguidas até trocar "reconectando" por erro. As tentativas continuam. */
  failuresBeforeError: 4,
} as const

/** Acima disto a rede está atrasada: acumular deltas é melhor que enfileirar movimentos velhos. */
const MAX_BUFFERED_BYTES = 2048
const MAX_DELTA = 4000
/** Confirmar cada pedaço passaria do limite de mensagens do Mac numa rede rápida. Menos que a janela dele, de 512 KB. */
const CONFIRM_BYTES = 256 * 1024
const LOST = 'A conexão com o Mac caiu.'
const UNREACHABLE = 'Não consegui falar com o Mac. Veja se ele está ligado e se o Tailscale está ativo nos dois.'

type Goal = { kind: 'session' } | { kind: 'pair'; code: string }

export class RemoteClient {
  private state: ClientSnapshot
  private socket: WebSocket | null = null
  private goal: Goal | null = null
  private failures = 0
  private wasConnected = false
  private retryTimer: number | undefined
  private deadline: number | undefined
  private heartbeat: number | undefined
  private isAwaitingPong = false
  private frame: number | undefined
  private pendingMove = { x: 0, y: 0 }
  private pendingScroll = { x: 0, y: 0 }
  private pendingPoint: { x: number; y: number } | null = null
  /** Retoma o controle após uma queda. Só na memória: fechar o app pede o Face ID de novo. */
  private grant: string | null = null
  private viewer: ScreenViewer | null = null
  private terminal: TerminalViewer | null = null
  private onSound: ((state: SoundState) => void) | null = null
  private onApps: ((running: RunningApps) => void) | null = null
  private pendingVolume: number | null = null
  private readonly requests = new Map<string, PendingRequest>()
  private transfer: Transfer | null = null

  constructor(private readonly deps: ClientDeps) {
    this.state = {
      link: 'disconnected',
      problem: null,
      credentials: deps.loadCredentials(),
      system: null,
      capabilities: [],
      control: null,
      confirming: false,
      controlProblem: null,
    }
    deps.onChange(this.state)
  }

  /** Conecta se já houver pareamento. */
  connect(): void {
    if (!this.state.credentials) return
    this.failures = 0
    this.wasConnected = false
    this.open({ kind: 'session' })
  }

  pair(code: string): void {
    this.open({ kind: 'pair', code })
  }

  /** O app voltou ao primeiro plano. O iOS derruba a conexão em segundo plano sem avisar. */
  resume(): void {
    if (!this.state.credentials || this.goal?.kind === 'pair') return
    if (this.state.link === 'connected') this.ping()
    else if (this.state.link !== 'connecting') this.open({ kind: 'session' })
  }

  /** Apaga o pareamento deste lado. */
  forget(problem: string | null = null): void {
    this.close()
    this.goal = null
    this.grant = null
    this.deps.saveCredentials(null)
    this.update({ link: problem ? 'error' : 'disconnected', problem, credentials: null, system: null, capabilities: [] })
  }

  /** Cadastra ou confirma o Face ID. Precisa partir de um toque: o iOS exige. */
  async confirmIdentity(): Promise<void> {
    const { control, credentials, confirming } = this.state
    const { socket } = this
    if (confirming || !socket || !credentials || !control) return
    if (control.state !== 'enrolling' && control.state !== 'locked') return
    this.update({ confirming: true, controlProblem: null })
    let answer: ClientMessage
    try {
      answer =
        control.state === 'enrolling'
          ? {
              type: 'control.enroll',
              payload: await this.deps.passkeys.create({
                challenge: control.challenge,
                deviceId: credentials.deviceId,
                macName: credentials.macName,
              }),
            }
          : { type: 'control.unlock', payload: await this.deps.passkeys.confirm(control) }
    } catch (error) {
      this.update({ confirming: false, controlProblem: describePasskeyError(error) })
      return
    }
    // O desafio pertence à conexão que o enviou.
    if (this.socket !== socket) {
      this.update({ confirming: false, controlProblem: 'A conexão caiu durante o Face ID. Tente de novo.' })
      return
    }
    this.send(answer)
    this.update({ confirming: false, control: null })
  }

  lock(): void {
    this.send({ type: 'control.lock', payload: {} })
  }

  /** Junta os deltas de um quadro numa só mensagem. */
  moveMouse(dx: number, dy: number): void {
    this.accumulate(this.pendingMove, dx, dy)
  }

  /** Leva o cursor a um ponto da tela transmitida, de 0 a 1 em cada eixo. Só o último importa. */
  pointMouse(x: number, y: number): void {
    if (!this.controls) return
    this.pendingPoint = { x, y }
    this.frame ??= requestAnimationFrame(this.flushPending)
  }

  scroll(dx: number, dy: number): void {
    this.accumulate(this.pendingScroll, dx, dy)
  }

  click(button: 'left' | 'right', count: 1 | 2): void {
    this.act({ type: 'input.mouse.click', payload: { button, count } })
  }

  drag(phase: 'start' | 'end'): void {
    this.act({ type: 'input.mouse.drag', payload: { phase } })
  }

  /** Devolve false se o texto não foi enviado, para a tela não o descartar. */
  typeText(text: string): boolean {
    return this.act({ type: 'input.keyboard.text', payload: { text } })
  }

  pressKey(key: string, modifiers: readonly Modifier[] = []): boolean {
    const ordered = MODIFIERS.filter((modifier) => modifiers.includes(modifier))
    return this.act({ type: 'input.keyboard.key', payload: { key, modifiers: ordered } })
  }

  /** Pede a tela ao Mac. Devolve a função que encerra. */
  watchScreen(quality: ScreenQuality, viewer: ScreenViewer): () => void {
    this.viewer = viewer
    this.send({ type: 'screen.start', payload: { quality } })
    return () => {
      if (this.viewer !== viewer) return
      this.viewer = null
      this.send({ type: 'screen.stop', payload: {} })
    }
  }

  /** Sem esta confirmação o Mac para de enviar: é o que impede o atraso de acumular. */
  confirmFrame(sequence: number): void {
    this.send({ type: 'screen.shown', payload: { sequence } })
  }

  /** Abre o terminal ou volta ao que já estava aberto. A função devolvida só para de olhar. */
  openTerminal(size: TerminalSize, viewer: TerminalViewer): () => void {
    this.terminal = viewer
    this.send({ type: 'terminal.open', payload: size })
    return () => {
      if (this.terminal !== viewer) return
      this.terminal = null
      this.send({ type: 'terminal.leave', payload: {} })
    }
  }

  /** Texto e teclas de controle, como o terminal os entende. */
  typeInTerminal(text: string): void {
    if (!this.controls || !this.terminal) return
    for (let start = 0; start < text.length; ) {
      let end = Math.min(start + MAX_TEXT_LENGTH, text.length)
      // Um emoji ocupa duas unidades e não pode ser cortado ao meio.
      if (end < text.length && /[\uD800-\uDBFF]/.test(text.charAt(end - 1))) end -= 1
      this.send({ type: 'terminal.input', payload: { text: text.slice(start, end) } })
      start = end
    }
  }

  resizeTerminal(size: TerminalSize): void {
    if (this.terminal) this.send({ type: 'terminal.resize', payload: size })
  }

  /** Sem esta confirmação o Mac segura o comando: numa rede ruim, o Ctrl+C não chegaria a tempo. */
  confirmTerminal(bytes: number): void {
    if (this.terminal) this.send({ type: 'terminal.shown', payload: { bytes } })
  }

  /** Encerra o shell e o que estiver rodando nele. */
  closeTerminal(): void {
    this.send({ type: 'terminal.close', payload: {} })
  }

  /** Acompanha o som do Mac. Devolve a função que para. */
  watchSound(onSound: (state: SoundState) => void): () => void {
    this.onSound = onSound
    this.send({ type: 'sound.watch', payload: { active: true } })
    return () => {
      if (this.onSound !== onSound) return
      this.onSound = null
      this.send({ type: 'sound.watch', payload: { active: false } })
    }
  }

  /** De 0 a 1. Arrastar gera muitos valores: só o último de cada quadro vai. */
  setVolume(level: number): void {
    if (!this.controls) return
    this.pendingVolume = level
    this.frame ??= requestAnimationFrame(this.flushPending)
  }

  setMuted(muted: boolean): void {
    this.act({ type: 'sound.mute', payload: { muted } })
  }

  pressMedia(key: MediaKey): void {
    this.act({ type: 'sound.media', payload: { key } })
  }

  /** Acompanha os aplicativos abertos. Devolve a função que para. */
  watchApps(onApps: (running: RunningApps) => void): () => void {
    this.onApps = onApps
    this.send({ type: 'apps.watch', payload: { active: true } })
    return () => {
      if (this.onApps !== onApps) return
      this.onApps = null
      this.send({ type: 'apps.watch', payload: { active: false } })
    }
  }

  /** Um pedido que o Mac responde. Falha com um `RequestError`. */
  request<T extends ServerMessage['type']>(message: ClientMessage, expects: T): Promise<Answer<T>> {
    return new Promise((resolve, reject) => {
      const requestId = this.send(message)
      if (requestId === null) {
        reject(new RequestError(LOST))
        return
      }
      const timer = window.setTimeout(() => {
        this.requests.delete(requestId)
        reject(new RequestError('O Mac demorou para responder. Veja se há um aviso na tela dele.'))
      }, TIMING.request)
      this.requests.set(requestId, { expects, resolve: resolve as PendingRequest['resolve'], reject, timer })
    })
  }

  /** Traz um arquivo do Mac. Só um por vez: um pedido novo cancela o anterior. */
  download(folder: string, path: string, onProgress: (fraction: number) => void): Download {
    this.failTransfer('Cancelado.')
    let own: Transfer | null = null
    const file = new Promise<File>((resolve, reject) => {
      const requestId = this.send({ type: 'files.open', payload: { folder, path } })
      if (requestId === null) {
        reject(new RequestError(LOST))
        return
      }
      own = { requestId, id: null, name: '', type: '', size: 0, received: 0, unconfirmed: 0, parts: [], onProgress, resolve, reject }
      this.transfer = own
    })
    return {
      file,
      cancel: () => {
        if (!own || this.transfer !== own) return
        this.send({ type: 'files.cancel', payload: {} })
        this.failTransfer('Cancelado.')
      },
    }
  }

  dispose(): void {
    this.close()
    this.goal = null
  }

  private get controls(): boolean {
    return this.state.link === 'connected' && this.state.control?.state === 'unlocked'
  }

  private accumulate(total: { x: number; y: number }, dx: number, dy: number): void {
    if (!this.controls) return
    total.x += dx
    total.y += dy
    this.frame ??= requestAnimationFrame(this.flushPending)
  }

  /** O que está acumulado vai antes: o clique precisa cair onde o cursor parou. */
  private act(message: ClientMessage): boolean {
    if (!this.controls || this.socket?.readyState !== WebSocket.OPEN) return false
    this.sendPending()
    this.send(message)
    return true
  }

  private readonly flushPending = (): void => {
    this.frame = undefined
    if (!this.controls || !this.socket) return
    if (this.socket.bufferedAmount > MAX_BUFFERED_BYTES) {
      this.frame = requestAnimationFrame(this.flushPending)
      return
    }
    this.sendPending()
  }

  private sendPending(): void {
    const limit = (value: number) => Math.max(-MAX_DELTA, Math.min(MAX_DELTA, value))
    const { pendingMove: move, pendingScroll: scroll, pendingPoint: point, pendingVolume: volume } = this
    this.pendingMove = { x: 0, y: 0 }
    this.pendingScroll = { x: 0, y: 0 }
    this.pendingPoint = null
    this.pendingVolume = null
    if (volume !== null) this.send({ type: 'sound.volume', payload: { level: volume } })
    if (move.x !== 0 || move.y !== 0) {
      this.send({ type: 'input.mouse.move', payload: { deltaX: limit(move.x), deltaY: limit(move.y) } })
    }
    if (point) this.send({ type: 'input.mouse.point', payload: point })
    if (scroll.x !== 0 || scroll.y !== 0) {
      this.send({ type: 'input.mouse.scroll', payload: { deltaX: limit(scroll.x), deltaY: limit(scroll.y) } })
    }
  }

  private open(goal: Goal): void {
    this.close()
    this.goal = goal
    this.update({ link: this.wasConnected ? 'reconnecting' : 'connecting', problem: null })
    let socket: WebSocket
    try {
      socket = new WebSocket(this.deps.url)
    } catch {
      this.fail()
      return
    }
    socket.binaryType = 'arraybuffer'
    this.socket = socket
    this.deadline = window.setTimeout(() => this.fail(), TIMING.handshake)
    // Eventos de um socket já substituído são ignorados.
    socket.onmessage = (event: MessageEvent<unknown>) => {
      if (this.socket !== socket) return
      if (event.data instanceof ArrayBuffer) {
        // Numa rede lenta a resposta espera atrás destes dados: se eles chegam, a conexão está viva.
        if (this.isAwaitingPong) this.awaitPong()
        const packet = decodeVideoPacket(event.data)
        if (packet) this.viewer?.onPacket(packet)
        const output = decodeTerminalOutput(event.data)
        if (output) this.terminal?.onOutput(output)
        const chunk = decodeFileChunk(event.data)
        if (chunk) this.receiveChunk(chunk.id, chunk.data)
        return
      }
      if (typeof event.data !== 'string') return
      const message = decodeServerMessage(event.data)
      if (message && !this.settle(message)) void this.receive(message, socket)
    }
    socket.onclose = () => {
      if (this.socket === socket) this.fail()
    }
  }

  /** Entrega a resposta a quem a pediu. Devolve false se ninguém esperava por ela. */
  private settle(message: Envelope<ServerMessage>): boolean {
    const { requestId, type, payload } = message
    const { transfer } = this
    if (transfer?.requestId === requestId) {
      if (type === 'error') this.failTransfer(payload.message)
      if (type === 'files.opened') {
        Object.assign(transfer, payload)
        if (payload.size === 0) this.finishTransfer(transfer)
      }
      return true
    }
    const pending = this.requests.get(requestId)
    if (!pending || (type !== 'error' && type !== pending.expects)) return false
    this.requests.delete(requestId)
    window.clearTimeout(pending.timer)
    if (type === 'error') pending.reject(new RequestError(payload.message))
    else pending.resolve(payload)
    return true
  }

  private receiveChunk(id: number, data: Uint8Array<ArrayBuffer>): void {
    const { transfer } = this
    if (!transfer || transfer.id !== id) return
    transfer.parts.push(data)
    transfer.received += data.byteLength
    transfer.unconfirmed += data.byteLength
    if (transfer.unconfirmed >= CONFIRM_BYTES) {
      this.send({ type: 'files.received', payload: { id, bytes: transfer.unconfirmed } })
      transfer.unconfirmed = 0
    }
    if (transfer.received >= transfer.size) this.finishTransfer(transfer)
    else transfer.onProgress(transfer.received / transfer.size)
  }

  private finishTransfer(transfer: Transfer): void {
    this.transfer = null
    transfer.resolve(new File(transfer.parts, transfer.name, { type: transfer.type }))
  }

  private failTransfer(reason: string): void {
    const { transfer } = this
    this.transfer = null
    transfer?.reject(new RequestError(reason))
  }

  private async receive(message: ServerMessage, socket: WebSocket): Promise<void> {
    switch (message.type) {
      case 'auth.challenge': {
        if (this.goal?.kind === 'pair') {
          this.send({ type: 'pair.request', payload: { code: this.goal.code, deviceName: this.deps.deviceName } })
          return
        }
        const { credentials } = this.state
        if (!credentials) return
        const proof = await this.deps.createProof(credentials.token, message.payload.nonce)
        if (this.socket === socket) {
          const { deviceId } = credentials
          this.send({ type: 'auth.response', payload: { deviceId, proof, ...(this.grant && { grant: this.grant }) } })
        }
        return
      }
      case 'pair.accepted':
        this.goal = { kind: 'session' }
        this.remember({ ...message.payload, macName: 'Mac', lastConnectedAt: null })
        return
      case 'auth.accepted': {
        const { macName, capabilities } = message.payload
        window.clearTimeout(this.deadline)
        this.failures = 0
        this.wasConnected = true
        if (this.state.credentials) this.remember({ ...this.state.credentials, macName, lastConnectedAt: Date.now() })
        this.update({ link: 'connected', problem: null, capabilities })
        this.heartbeat = window.setInterval(() => this.ping(), TIMING.heartbeat)
        return
      }
      case 'system.status':
        this.update({ system: message.payload })
        return
      case 'control.state': {
        const control = message.payload
        this.grant = control.state === 'unlocked' ? control.grant : null
        this.update({ control, ...(control.state === 'unlocked' && { controlProblem: null }) })
        return
      }
      case 'device.capabilities':
        this.update({ capabilities: message.payload.capabilities })
        return
      case 'screen.format':
        this.viewer?.onFormat(message.payload)
        return
      case 'screen.stats':
        this.viewer?.onStats(message.payload)
        return
      case 'terminal.opened':
        this.terminal?.onOpened(message.payload.historyBytes)
        return
      case 'terminal.ended':
        this.terminal?.onEnded(message.payload.reason)
        return
      case 'sound.state':
        this.onSound?.(message.payload)
        return
      case 'apps.running':
        this.onApps?.(message.payload)
        return
      case 'heartbeat.pong':
        this.isAwaitingPong = false
        window.clearTimeout(this.deadline)
        return
      case 'error':
        this.handleError(message.payload.code, message.payload.message)
        return
      case 'apps.installed':
      case 'apps.icon':
      case 'files.folders':
      case 'files.entries':
      case 'files.opened':
      case 'done':
        // Resposta a um pedido que já desistiu de esperar.
        return
    }
  }

  private handleError(code: ErrorCode, message: string): void {
    switch (code) {
      case 'revoked':
      case 'auth_failed':
        // Tentar de novo não adianta: só um novo pareamento resolve.
        this.forget(`${message} Pareie de novo.`)
        return
      case 'pairing_code_invalid':
      case 'pairing_unavailable':
        this.close()
        this.goal = null
        this.update({ link: 'error', problem: message })
        return
      case 'unsupported_version':
        this.close()
        this.goal = null
        this.update({ link: 'error', problem: message })
        return
      case 'screen_recording_required':
      case 'screen_unavailable':
        this.viewer?.onProblem(message)
        return
      case 'terminal_unavailable':
        this.terminal?.onProblem(message)
        return
      case 'control_denied':
        this.update({ controlProblem: message })
        return
      default:
        // Os demais dizem respeito a uma mensagem isolada. A conexão continua.
        return
    }
  }

  private ping(): void {
    this.send({ type: 'heartbeat.ping', payload: {} })
    this.awaitPong()
  }

  private awaitPong(): void {
    this.isAwaitingPong = true
    window.clearTimeout(this.deadline)
    this.deadline = window.setTimeout(() => this.fail(), TIMING.pong)
  }

  private fail(): void {
    const pairing = this.goal?.kind === 'pair'
    this.close()
    if (pairing) {
      this.goal = null
      this.update({ link: 'error', problem: UNREACHABLE })
      return
    }
    this.failures += 1
    const givingUp = this.failures >= TIMING.failuresBeforeError
    this.update({
      link: givingUp ? 'error' : this.wasConnected ? 'reconnecting' : 'connecting',
      problem: givingUp ? UNREACHABLE : null,
    })
    const delay = Math.min(TIMING.retryBase * 2 ** (this.failures - 1), TIMING.retryMax)
    this.retryTimer = window.setTimeout(() => this.retry(), delay)
  }

  /** Como open(), mas sem piscar de "erro" para "reconectando" a cada tentativa. */
  private retry(): void {
    const { link, problem } = this.state
    this.open({ kind: 'session' })
    if (link === 'error') this.update({ link, problem })
  }

  private close(): void {
    window.clearTimeout(this.retryTimer)
    window.clearTimeout(this.deadline)
    window.clearInterval(this.heartbeat)
    this.isAwaitingPong = false
    if (this.frame !== undefined) cancelAnimationFrame(this.frame)
    this.frame = undefined
    this.pendingMove = { x: 0, y: 0 }
    this.pendingScroll = { x: 0, y: 0 }
    this.pendingPoint = null
    this.pendingVolume = null
    const { socket } = this
    this.socket = null
    socket?.close()
    this.failTransfer(LOST)
    for (const { reject, timer } of this.requests.values()) {
      window.clearTimeout(timer)
      reject(new RequestError(LOST))
    }
    this.requests.clear()
    if (this.state.control) this.update({ control: null })
  }

  /** Devolve o número do pedido, ou null se não havia conexão. */
  private send(message: ClientMessage): string | null {
    if (this.socket?.readyState !== WebSocket.OPEN) return null
    const requestId = createRequestId()
    this.socket.send(encodeClientMessage(message, requestId))
    return requestId
  }

  private remember(credentials: Credentials): void {
    this.deps.saveCredentials(credentials)
    this.update({ credentials })
  }

  private update(patch: Partial<ClientSnapshot>): void {
    this.state = { ...this.state, ...patch }
    this.deps.onChange(this.state)
  }
}

let counter = 0
/** Basta ser único na conexão. crypto.randomUUID não existe fora de HTTPS. */
const createRequestId = () => `c${++counter}`
