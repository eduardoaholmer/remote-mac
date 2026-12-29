import { fromBase64Url, toBase64Url } from './base64url'

/** Fala com o Face ID pelo WebAuthn. Aqui nada é decidido: quem confere as respostas é o Mac. */
export interface Passkeys {
  create: (input: { challenge: string; deviceId: string; macName: string }) => Promise<{
    clientData: string
    attestation: string
  }>
  confirm: (input: { challenge: string; credentialId: string }) => Promise<{
    clientData: string
    authenticatorData: string
    signature: string
  }>
}

export const passkeys: Passkeys = {
  async create({ challenge, deviceId, macName }) {
    const credential = (await navigator.credentials.create({
      publicKey: {
        rp: { id: window.location.hostname, name: 'Remote Mac' },
        // O mesmo id faz um novo cadastro substituir a passkey anterior no iPhone.
        user: { id: new TextEncoder().encode(deviceId), name: macName, displayName: macName },
        challenge: fromBase64Url(challenge),
        pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
        authenticatorSelection: {
          authenticatorAttachment: 'platform',
          residentKey: 'required',
          userVerification: 'required',
        },
        attestation: 'none',
      },
    })) as PublicKeyCredential
    const response = credential.response as AuthenticatorAttestationResponse
    return { clientData: toBase64Url(response.clientDataJSON), attestation: toBase64Url(response.attestationObject) }
  },

  async confirm({ challenge, credentialId }) {
    const credential = (await navigator.credentials.get({
      publicKey: {
        rpId: window.location.hostname,
        challenge: fromBase64Url(challenge),
        allowCredentials: [{ type: 'public-key', id: fromBase64Url(credentialId), transports: ['internal'] }],
        userVerification: 'required',
      },
    })) as PublicKeyCredential
    const response = credential.response as AuthenticatorAssertionResponse
    return {
      clientData: toBase64Url(response.clientDataJSON),
      authenticatorData: toBase64Url(response.authenticatorData),
      signature: toBase64Url(response.signature),
    }
  },
}

/** Mantém o nome técnico nos casos inesperados: é o que permite descobrir a causa. */
export function describePasskeyError(error: unknown): string {
  // DOMException nem sempre conta como Error, então vale o formato.
  const { name = 'Erro', message = '' } = (error ?? {}) as Partial<Error>
  if (name === 'NotAllowedError') return 'O Face ID foi cancelado ou não respondeu. Tente de novo.'
  if (!('credentials' in navigator)) return 'Este navegador não oferece Face ID para páginas.'
  return `O Face ID falhou. ${name}: ${message}`
}
