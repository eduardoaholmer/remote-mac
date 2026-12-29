import { fromBase64Url } from './base64url'

const CONTEXT = new TextEncoder().encode('remote-mac/v1/auth:')

/** Prova que este aparelho tem o token, sem enviá-lo. Exige HTTPS ou localhost. */
export async function createProof(token: string, nonce: string): Promise<string> {
  const key = await crypto.subtle.importKey('raw', fromBase64Url(token), { name: 'HMAC', hash: 'SHA-256' }, false, [
    'sign',
  ])
  const challenge = fromBase64Url(nonce)
  const data = new Uint8Array(CONTEXT.length + challenge.length)
  data.set(CONTEXT)
  data.set(challenge, CONTEXT.length)
  const signature = await crypto.subtle.sign('HMAC', key, data)
  return [...new Uint8Array(signature)].map((byte) => byte.toString(16).padStart(2, '0')).join('')
}
