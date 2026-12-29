import { useConnection } from '@/stores/connection'
import { credentialsStore } from './credentials'
import { passkeys } from './passkeys'
import { createProof } from './proof'
import { RemoteClient } from './remoteClient'
import { resolveSocketUrl } from './socketUrl'

const describeDevice = () => (/iPad/.test(navigator.userAgent) ? 'iPad' : /iPhone/.test(navigator.userAgent) ? 'iPhone' : 'Navegador')

export const remote = new RemoteClient({
  url: resolveSocketUrl(window.location),
  deviceName: describeDevice(),
  loadCredentials: () => credentialsStore.load(),
  saveCredentials: (credentials) => credentialsStore.save(credentials),
  createProof,
  passkeys,
  onChange: (snapshot) => useConnection.setState(snapshot),
})

export function startRemote(): void {
  remote.connect()
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') remote.resume()
  })
  window.addEventListener('online', () => remote.resume())
}
