// @vitest-environment node
import { decodeServerMessage, encodeClientMessage, type ClientMessage } from '@remote-mac/protocol'
import auth from '@remote-mac/protocol/fixtures/auth.json'
import client from '@remote-mac/protocol/fixtures/client.json'
import server from '@remote-mac/protocol/fixtures/server.json'
import { expect, it } from 'vitest'
import { createProof } from './proof'
import { resolveSocketUrl } from './socketUrl'

it('entende todas as mensagens que o agente envia', () => {
  for (const message of server.valid) expect(decodeServerMessage(JSON.stringify(message))).toEqual(message)
})

it('produz as mensagens que o agente aceita', () => {
  for (const { type, payload, requestId, version } of client.valid) {
    const encoded = encodeClientMessage({ type, payload } as ClientMessage, requestId)
    expect(JSON.parse(encoded)).toEqual({ version, type, requestId, payload })
  }
})

it.each([
  'nada',
  '[]',
  '{"version":2,"type":"heartbeat.pong","requestId":"r","payload":{}}',
  '{"version":1,"type":"futuro","requestId":"r","payload":{}}',
  '{"version":1,"type":"toString","requestId":"r","payload":{}}',
  '{"version":1,"type":"auth.challenge","requestId":"r","payload":{}}',
])('ignora o que não reconhece: %s', (raw) => {
  expect(decodeServerMessage(raw)).toBeNull()
})

it('calcula a mesma prova que o agente', async () => {
  expect(await createProof(auth.token, auth.nonce)).toBe(auth.proof)
})

it.each([
  ['https://mac.rede.ts.net/#trackpad', 'wss://mac.rede.ts.net/ws'],
  ['http://127.0.0.1:8765/', 'ws://127.0.0.1:8766/'],
  ['http://localhost:5173/', 'ws://localhost:5173/ws'],
])('%s conecta em %s', (page, socket) => {
  expect(resolveSocketUrl(new URL(page))).toBe(socket)
})
