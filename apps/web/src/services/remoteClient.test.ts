import type { ControlState, ServerMessage } from '@remote-mac/protocol'
import { afterEach, beforeEach, describe, expect, it, vi, type Mock } from 'vitest'
import type { Credentials } from './credentials'
import type { Passkeys } from './passkeys'
import { RemoteClient, TIMING, type ClientSnapshot } from './remoteClient'

class FakeSocket {
  static readonly OPEN = 1
  static all: FakeSocket[] = []
  static get last() {
    const socket = FakeSocket.all.at(-1)
    if (!socket) throw new Error('nenhum socket aberto')
    return socket
  }
  readyState = 1
  bufferedAmount = 0
  sent: { type: string; payload: Record<string, unknown> }[] = []
  onmessage: ((event: { data: string | ArrayBuffer }) => void) | null = null
  onclose: (() => void) | null = null
  constructor() {
    FakeSocket.all.push(this)
  }
  send(raw: string) {
    this.sent.push(JSON.parse(raw) as (typeof this.sent)[number])
  }
  close() {
    this.readyState = 3
  }
  drop() {
    this.readyState = 3
    this.onclose?.()
  }
  async say(message: ServerMessage) {
    this.onmessage?.({ data: JSON.stringify({ version: 1, requestId: 's', ...message }) })
    await vi.advanceTimersByTimeAsync(0)
  }
  types() {
    return this.sent.map((m) => m.type)
  }
}

const saved: Credentials = { deviceId: 'd1', token: 't1', macName: 'Mac', lastConnectedAt: null }
let stored: Credentials | null
let state: ClientSnapshot
let client: RemoteClient
let passkeys: { create: Mock<Passkeys['create']>; confirm: Mock<Passkeys['confirm']> }

const create = () =>
  new RemoteClient({
    url: 'ws://teste/ws',
    deviceName: 'iPhone',
    loadCredentials: () => stored,
    saveCredentials: (c) => (stored = c),
    createProof: (token, nonce) => Promise.resolve(`${token}+${nonce}`),
    passkeys,
    onChange: (snapshot) => (state = snapshot),
  })

const accept = () =>
  FakeSocket.last.say({ type: 'auth.accepted', payload: { macName: 'Mac do Edu', capabilities: ['input.mouse'] } })
const logIn = async () => {
  client.connect()
  await FakeSocket.last.say({ type: 'auth.challenge', payload: { nonce: 'n' } })
  await accept()
}

beforeEach(() => {
  vi.useFakeTimers()
  vi.stubGlobal('WebSocket', FakeSocket)
  FakeSocket.all = []
  stored = saved
  passkeys = {
    create: vi.fn<Passkeys['create']>().mockResolvedValue({ clientData: 'cd', attestation: 'at' }),
    confirm: vi.fn<Passkeys['confirm']>().mockResolvedValue({ clientData: 'cd', authenticatorData: 'ad', signature: 'sg' }),
  }
  client = create()
})
afterEach(() => {
  client.dispose()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

describe('autenticação', () => {
  it('sem pareamento, não abre conexão', () => {
    stored = null
    client = create()
    client.connect()
    expect(FakeSocket.all).toHaveLength(0)
    expect(state.link).toBe('disconnected')
  })

  it('responde ao desafio sem enviar o token puro', async () => {
    await logIn()
    expect(FakeSocket.last.sent[0]).toMatchObject({ type: 'auth.response', payload: { deviceId: 'd1', proof: 't1+n' } })
    expect(state).toMatchObject({ link: 'connected', capabilities: ['input.mouse'] })
    expect(stored?.macName).toBe('Mac do Edu')
  })

  it('pareia, guarda o token e já fica conectado', async () => {
    stored = null
    client = create()
    client.pair('123456')
    await FakeSocket.last.say({ type: 'auth.challenge', payload: { nonce: 'n' } })
    expect(FakeSocket.last.sent[0]).toMatchObject({ type: 'pair.request', payload: { code: '123456' } })
    await FakeSocket.last.say({ type: 'pair.accepted', payload: { deviceId: 'novo', token: 'segredo' } })
    await accept()
    expect(stored).toMatchObject({ deviceId: 'novo', token: 'segredo', macName: 'Mac do Edu' })
    expect(state.link).toBe('connected')
  })

  it('código errado mostra o motivo e não insiste', async () => {
    stored = null
    client = create()
    client.pair('123456')
    await FakeSocket.last.say({ type: 'error', payload: { code: 'pairing_code_invalid', message: 'Código incorreto.' } })
    await vi.advanceTimersByTimeAsync(60_000)
    expect(state).toMatchObject({ link: 'error', problem: 'Código incorreto.' })
    expect(FakeSocket.all).toHaveLength(1)
  })

  it.each(['revoked', 'auth_failed'] as const)('%s apaga o pareamento e não insiste', async (code) => {
    await logIn()
    await FakeSocket.last.say({ type: 'error', payload: { code, message: 'Removido.' } })
    await vi.advanceTimersByTimeAsync(60_000)
    expect(stored).toBeNull()
    expect(state).toMatchObject({ link: 'error', credentials: null })
    expect(FakeSocket.all).toHaveLength(1)
  })
})

describe('Face ID', () => {
  const locked = { state: 'locked', challenge: 'c1', credentialId: 'k' } as const
  const control = (payload: ControlState) => FakeSocket.last.say({ type: 'control.state', payload })

  it('cadastra só quando o Mac autoriza', async () => {
    await logIn()
    await control({ state: 'unconfigured' })
    await client.confirmIdentity()
    expect(passkeys.create).not.toHaveBeenCalled()
    await control({ state: 'enrolling', challenge: 'c0' })
    await client.confirmIdentity()
    expect(passkeys.create).toHaveBeenCalledWith({ challenge: 'c0', deviceId: 'd1', macName: 'Mac do Edu' })
    expect(FakeSocket.last.sent.at(-1)).toMatchObject({ type: 'control.enroll', payload: { attestation: 'at' } })
  })

  it('libera e retoma depois de uma queda, sem gravar a liberação', async () => {
    await logIn()
    await control(locked)
    await client.confirmIdentity()
    expect(FakeSocket.last.sent.at(-1)).toMatchObject({ type: 'control.unlock', payload: { signature: 'sg' } })
    expect(state.control).toBeNull()
    await control({ state: 'unlocked', grant: 'liberado' })
    expect(JSON.stringify(stored)).not.toContain('liberado')

    FakeSocket.last.drop()
    expect(state.control).toBeNull()
    await vi.advanceTimersByTimeAsync(TIMING.retryBase)
    await FakeSocket.last.say({ type: 'auth.challenge', payload: { nonce: 'n' } })
    expect(FakeSocket.last.sent[0]?.payload).toMatchObject({ grant: 'liberado' })
  })

  it('bloqueado pelo Mac, esquece a liberação', async () => {
    await logIn()
    await control({ state: 'unlocked', grant: 'liberado' })
    await control(locked)
    FakeSocket.last.drop()
    await vi.advanceTimersByTimeAsync(TIMING.retryBase)
    await FakeSocket.last.say({ type: 'auth.challenge', payload: { nonce: 'n' } })
    expect(FakeSocket.last.sent[0]?.payload).not.toHaveProperty('grant')
  })

  it('cancelar explica e permite tentar de novo', async () => {
    await logIn()
    await control(locked)
    passkeys.confirm.mockRejectedValueOnce(new DOMException('x', 'NotAllowedError'))
    const sent = FakeSocket.last.sent.length
    await client.confirmIdentity()
    expect(state).toMatchObject({ confirming: false, control: locked })
    expect(state.controlProblem).toContain('cancelado')
    expect(FakeSocket.last.sent).toHaveLength(sent)
  })

  it('não usa a resposta em outra conexão', async () => {
    await logIn()
    await control(locked)
    passkeys.confirm.mockImplementationOnce(() => {
      FakeSocket.last.drop()
      return Promise.resolve({ clientData: 'cd', authenticatorData: 'ad', signature: 'sg' })
    })
    await client.confirmIdentity()
    expect(FakeSocket.all.flatMap((s) => s.types())).not.toContain('control.unlock')
    expect(state.controlProblem).toContain('conexão caiu')
  })

  it('mostra quando o Mac recusa', async () => {
    await logIn()
    await FakeSocket.last.say({ type: 'error', payload: { code: 'control_denied', message: 'Recusado.' } })
    await control(locked)
    expect(state.controlProblem).toBe('Recusado.')
  })
})

describe('reconexão', () => {
  it('volta sozinha depois de uma queda', async () => {
    await logIn()
    FakeSocket.last.drop()
    expect(state.link).toBe('reconnecting')
    await vi.advanceTimersByTimeAsync(TIMING.retryBase)
    expect(FakeSocket.all).toHaveLength(2)
    await FakeSocket.last.say({ type: 'auth.challenge', payload: { nonce: 'n2' } })
    await accept()
    expect(state.link).toBe('connected')
  })

  it('depois de várias falhas mostra erro, mas segue tentando', async () => {
    client.connect()
    for (let i = 0; i < TIMING.failuresBeforeError; i++) {
      FakeSocket.last.drop()
      await vi.advanceTimersByTimeAsync(TIMING.retryMax)
    }
    expect(state.link).toBe('error')
    expect(state.problem).toContain('Tailscale')
    await FakeSocket.last.say({ type: 'auth.challenge', payload: { nonce: 'n' } })
    await accept()
    expect(state).toMatchObject({ link: 'connected', problem: null })
  })

  it('percebe conexão muda pelo heartbeat', async () => {
    await logIn()
    await vi.advanceTimersByTimeAsync(TIMING.heartbeat)
    expect(FakeSocket.last.types()).toContain('heartbeat.ping')
    await FakeSocket.last.say({ type: 'heartbeat.pong', payload: {} })
    await vi.advanceTimersByTimeAsync(TIMING.pong)
    expect(state.link).toBe('connected')
    await vi.advanceTimersByTimeAsync(TIMING.heartbeat)
    expect(state.link).toBe('reconnecting')
  })

  it('desiste do handshake que não termina', async () => {
    client.connect()
    await vi.advanceTimersByTimeAsync(TIMING.handshake + TIMING.retryBase)
    expect(FakeSocket.all).toHaveLength(2)
  })

  it('ao voltar para o app, tenta na hora em vez de esperar', async () => {
    await logIn()
    FakeSocket.last.drop()
    client.resume()
    expect(FakeSocket.all).toHaveLength(2)
    await vi.advanceTimersByTimeAsync(TIMING.retryBase)
    expect(FakeSocket.all).toHaveLength(2)
  })
})

describe('tela', () => {
  const viewer = () => ({ onFormat: vi.fn(), onPacket: vi.fn(), onStats: vi.fn(), onProblem: vi.fn() })

  it('entrega os quadros a quem assiste e confirma os mostrados', async () => {
    await logIn()
    const screen = viewer()
    const stop = client.watchScreen('sharp', screen)
    FakeSocket.last.onmessage?.({ data: new Uint8Array([1, 1, 0, 16, 0, 1, 9, 8]).buffer })
    expect(screen.onPacket).toHaveBeenCalledWith({ sequence: 1048577, isKey: true, data: new Uint8Array([9, 8]) })
    client.confirmFrame(1048577)
    stop()
    FakeSocket.last.onmessage?.({ data: new Uint8Array([1, 0, 0, 16, 0, 2, 9]).buffer })
    expect(screen.onPacket).toHaveBeenCalledTimes(1)
    expect(FakeSocket.last.types().slice(1)).toEqual(['screen.start', 'screen.shown', 'screen.stop'])
  })

  it('avisa quando o Mac interrompe', async () => {
    await logIn()
    const screen = viewer()
    client.watchScreen('light', screen)
    await FakeSocket.last.say({ type: 'error', payload: { code: 'screen_unavailable', message: 'Parou.' } })
    expect(screen.onProblem).toHaveBeenCalledWith('Parou.')
    expect(state.link).toBe('connected')
  })
})

describe('terminal', () => {
  const viewer = () => ({ onOpened: vi.fn(), onOutput: vi.fn(), onEnded: vi.fn(), onProblem: vi.fn() })
  const open = async () => {
    await logIn()
    await FakeSocket.last.say({ type: 'control.state', payload: { state: 'unlocked', grant: 'g' } })
    const terminal = viewer()
    return { terminal, leave: client.openTerminal({ columns: 54, rows: 30 }, terminal) }
  }

  it('entrega a saída a quem abriu, até sair', async () => {
    const { terminal, leave } = await open()
    await FakeSocket.last.say({ type: 'terminal.opened', payload: { resumed: true, historyBytes: 2 } })
    FakeSocket.last.onmessage?.({ data: new Uint8Array([2, 104, 105]).buffer })
    expect(terminal.onOpened).toHaveBeenCalledWith(2)
    expect(terminal.onOutput).toHaveBeenCalledWith(new Uint8Array([104, 105]))
    client.confirmTerminal(2)
    leave()
    FakeSocket.last.onmessage?.({ data: new Uint8Array([2, 104]).buffer })
    expect(terminal.onOutput).toHaveBeenCalledTimes(1)
    expect(FakeSocket.last.types().slice(1)).toEqual(['terminal.open', 'terminal.shown', 'terminal.leave'])
  })

  it('divide um texto longo sem cortar um emoji', async () => {
    await open()
    const text = `${'a'.repeat(1999)}🙂${'b'.repeat(10)}`
    client.typeInTerminal(text)
    const parts = FakeSocket.last.sent.filter((m) => m.type === 'terminal.input').map((m) => m.payload.text as string)
    expect(parts.map((part) => part.length)).toEqual([1999, 12])
    expect(parts.join('')).toBe(text)
  })

  it('não manda nada com o controle bloqueado', async () => {
    await open()
    await FakeSocket.last.say({ type: 'control.state', payload: { state: 'locked', challenge: 'c', credentialId: 'i' } })
    client.typeInTerminal('ls')
    expect(FakeSocket.last.types()).not.toContain('terminal.input')
  })
})

describe('mouse e teclado', () => {
  const logIn = async () => {
    client.connect()
    await FakeSocket.last.say({ type: 'auth.challenge', payload: { nonce: 'n' } })
    await accept()
    await FakeSocket.last.say({ type: 'control.state', payload: { state: 'unlocked', grant: 'g' } })
  }

  it('envia o movimento pendente antes do clique', async () => {
    await logIn()
    client.moveMouse(5, 0)
    client.click('left', 1)
    client.scroll(0, 3)
    client.drag('start')
    expect(FakeSocket.last.types().slice(1)).toEqual([
      'input.mouse.move',
      'input.mouse.click',
      'input.mouse.scroll',
      'input.mouse.drag',
    ])
  })

  it('leva o cursor ao último ponto tocado antes de clicar', async () => {
    await logIn()
    client.pointMouse(0.1, 0.1)
    client.pointMouse(0.5, 0.25)
    client.click('left', 1)
    expect(FakeSocket.last.sent.slice(1)).toMatchObject([
      { type: 'input.mouse.point', payload: { x: 0.5, y: 0.25 } },
      { type: 'input.mouse.click' },
    ])
  })

  it('bloqueado, nada é enviado nem guardado', async () => {
    await logIn()
    await FakeSocket.last.say({ type: 'control.state', payload: { state: 'locked', challenge: 'c', credentialId: 'k' } })
    client.moveMouse(5, 0)
    client.click('left', 1)
    expect(client.typeText('segredo')).toBe(false)
    expect(client.pressKey('return')).toBe(false)
    await vi.advanceTimersByTimeAsync(50)
    expect(FakeSocket.last.types()).toEqual(['auth.response'])
  })

  it('acompanha as permissões ligadas no Mac', async () => {
    await logIn()
    await FakeSocket.last.say({ type: 'device.capabilities', payload: { capabilities: ['input.keyboard'] } })
    expect(state.capabilities).toEqual(['input.keyboard'])
  })

  const moves = () => FakeSocket.last.sent.filter((m) => m.type === 'input.mouse.move').map((m) => m.payload)

  it('junta os deltas de um quadro numa mensagem', async () => {
    await logIn()
    client.moveMouse(1, 2)
    client.moveMouse(3, 4)
    await vi.advanceTimersByTimeAsync(20)
    expect(moves()).toEqual([{ deltaX: 4, deltaY: 6 }])
  })

  it('com a rede atrasada, acumula em vez de enfileirar', async () => {
    await logIn()
    FakeSocket.last.bufferedAmount = 5000
    client.moveMouse(1, 0)
    await vi.advanceTimersByTimeAsync(100)
    client.moveMouse(1, 0)
    expect(moves()).toEqual([])
    FakeSocket.last.bufferedAmount = 0
    await vi.advanceTimersByTimeAsync(20)
    expect(moves()).toEqual([{ deltaX: 2, deltaY: 0 }])
  })

  it('não guarda movimentos feitos sem conexão', async () => {
    client.moveMouse(50, 50)
    await logIn()
    await vi.advanceTimersByTimeAsync(50)
    expect(moves()).toEqual([])
  })
})
