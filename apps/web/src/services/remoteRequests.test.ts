import type { ServerMessage } from '@remote-mac/protocol'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { RemoteClient, TIMING } from './remoteClient'

interface Sent {
  type: string
  requestId: string
  payload: Record<string, unknown>
}

class FakeSocket {
  static readonly OPEN = 1
  static last: FakeSocket
  readyState = 1
  bufferedAmount = 0
  sent: Sent[] = []
  onmessage: ((event: { data: string | ArrayBuffer }) => void) | null = null
  onclose: (() => void) | null = null
  constructor() {
    FakeSocket.last = this
  }
  send(raw: string) {
    this.sent.push(JSON.parse(raw) as Sent)
  }
  close() {
    this.readyState = 3
  }
  say(message: ServerMessage, requestId = 's') {
    this.onmessage?.({ data: JSON.stringify({ version: 1, requestId, ...message }) })
  }
  chunk(id: number, bytes: number[]) {
    this.onmessage?.({ data: Uint8Array.from([3, 0, 0, 0, id, ...bytes]).buffer })
  }
  get latest() {
    const message = this.sent.at(-1)
    if (!message) throw new Error('nada enviado')
    return message
  }
}

let client: RemoteClient
beforeEach(() => {
  vi.useFakeTimers()
  vi.stubGlobal('WebSocket', FakeSocket)
  client = new RemoteClient({
    url: 'ws://teste/ws',
    deviceName: 'iPhone',
    loadCredentials: () => ({ deviceId: 'd', token: 't', macName: 'Mac', lastConnectedAt: null }),
    saveCredentials: () => undefined,
    createProof: () => Promise.resolve('p'),
    passkeys: { create: vi.fn(), confirm: vi.fn() },
    onChange: () => undefined,
  })
  client.connect()
  FakeSocket.last.say({ type: 'auth.accepted', payload: { macName: 'Mac', capabilities: [] } })
  FakeSocket.last.say({ type: 'control.state', payload: { state: 'unlocked', grant: 'g' } })
})
afterEach(() => {
  client.dispose()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

it('entrega cada resposta a quem pediu, mesmo fora de ordem', async () => {
  const first = client.request({ type: 'apps.icon', payload: { id: 'a' } }, 'apps.icon')
  const firstId = FakeSocket.last.latest.requestId
  const second = client.request({ type: 'apps.icon', payload: { id: 'b' } }, 'apps.icon')
  FakeSocket.last.say({ type: 'apps.icon', payload: { png: 'B' } }, FakeSocket.last.latest.requestId)
  FakeSocket.last.say({ type: 'apps.icon', payload: { png: 'A' } }, firstId)
  await expect(first).resolves.toEqual({ png: 'A' })
  await expect(second).resolves.toEqual({ png: 'B' })
})

it('um pedido falha com o motivo do Mac, com a queda ou com a demora', async () => {
  const quit = () => client.request({ type: 'apps.quit', payload: { id: 'a' } }, 'done')
  const refused = expect(quit()).rejects.toThrow('Não fechou.')
  FakeSocket.last.say({ type: 'error', payload: { code: 'app_still_open', message: 'Não fechou.' } }, FakeSocket.last.latest.requestId)
  await refused

  const late = expect(quit()).rejects.toThrow('demorou')
  for (let waited = 0; waited < TIMING.request; waited += 1000) {
    await vi.advanceTimersByTimeAsync(1000)
    FakeSocket.last.say({ type: 'heartbeat.pong', payload: {} })
  }
  await late

  const dropped = expect(quit()).rejects.toThrow('caiu')
  FakeSocket.last.onclose?.()
  await dropped
  await expect(quit()).rejects.toThrow('caiu')
})

it('junta os pedaços do arquivo', async () => {
  const progress = vi.fn()
  const { file } = client.download('documents', 'a.txt', progress)
  const { requestId } = FakeSocket.last.latest
  FakeSocket.last.say({ type: 'files.opened', payload: { id: 7, name: 'a.txt', size: 4, type: 'text/plain' } }, requestId)
  FakeSocket.last.chunk(6, [1, 1])
  FakeSocket.last.chunk(7, [111, 108])
  expect(progress).toHaveBeenCalledWith(0.5)
  FakeSocket.last.chunk(7, [97, 33])
  const result = await file
  expect([result.name, result.size, result.type]).toEqual(['a.txt', 4, 'text/plain'])
})

it('confirma em blocos, para caber no limite de mensagens do Mac', () => {
  const size = 100 * 1024 * 1024
  void client.download('documents', 'a.bin', () => undefined).file.catch(() => undefined)
  FakeSocket.last.say({ type: 'files.opened', payload: { id: 1, name: 'a.bin', size, type: 'x/y' } }, FakeSocket.last.latest.requestId)
  const chunk = new Array<number>(64 * 1024).fill(0)
  for (let sent = 0; sent < 40; sent += 1) FakeSocket.last.chunk(1, chunk)
  const confirmed = FakeSocket.last.sent.filter(({ type }) => type === 'files.received')
  expect(confirmed.map(({ payload }) => payload.bytes)).toEqual(new Array(10).fill(256 * 1024))
})

it('dados chegando mantêm a conexão viva numa rede lenta', async () => {
  await vi.advanceTimersByTimeAsync(TIMING.heartbeat)
  for (let turn = 0; turn < 4; turn += 1) {
    await vi.advanceTimersByTimeAsync(TIMING.pong - 100)
    FakeSocket.last.chunk(1, [1])
  }
  const { last } = FakeSocket
  expect(last.readyState).toBe(1)
  await vi.advanceTimersByTimeAsync(TIMING.heartbeat + TIMING.pong)
  expect(last.readyState).toBe(3)
})

it('um arquivo vazio também chega', async () => {
  const { file } = client.download('documents', 'vazio.txt', () => undefined)
  FakeSocket.last.say({ type: 'files.opened', payload: { id: 1, name: 'vazio.txt', size: 0, type: 'text/plain' } }, FakeSocket.last.latest.requestId)
  expect((await file).size).toBe(0)
})

it('cancelar avisa o Mac e ignora o que ainda chegar', async () => {
  const { file, cancel } = client.download('documents', 'a.bin', () => undefined)
  const failed = expect(file).rejects.toThrow('Cancelado.')
  FakeSocket.last.say({ type: 'files.opened', payload: { id: 1, name: 'a.bin', size: 4, type: 'x/y' } }, FakeSocket.last.latest.requestId)
  cancel()
  await failed
  expect(FakeSocket.last.latest.type).toBe('files.cancel')
  const count = FakeSocket.last.sent.length
  FakeSocket.last.chunk(1, [1, 2])
  expect(FakeSocket.last.sent).toHaveLength(count)
})

it('arrastar o volume envia só o último valor de cada quadro', async () => {
  client.setVolume(0.2)
  client.setVolume(0.3)
  client.setVolume(0.4)
  await vi.advanceTimersByTimeAsync(20)
  expect(FakeSocket.last.sent.filter(({ type }) => type === 'sound.volume').map(({ payload }) => payload)).toEqual([{ level: 0.4 }])
})
