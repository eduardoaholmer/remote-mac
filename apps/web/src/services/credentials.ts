export interface Credentials {
  deviceId: string
  token: string
  macName: string
  lastConnectedAt: number | null
}

const KEY = 'remote-mac.credentials'

const isCredentials = (value: unknown): value is Credentials => {
  if (typeof value !== 'object' || value === null) return false
  const v = value as Record<string, unknown>
  return (
    typeof v.deviceId === 'string' &&
    typeof v.token === 'string' &&
    typeof v.macName === 'string' &&
    (v.lastConnectedAt === null || typeof v.lastConnectedAt === 'number')
  )
}

export const credentialsStore = {
  load(): Credentials | null {
    try {
      const value: unknown = JSON.parse(localStorage.getItem(KEY) ?? 'null')
      return isCredentials(value) ? value : null
    } catch {
      return null
    }
  },
  save(credentials: Credentials | null): void {
    if (credentials) localStorage.setItem(KEY, JSON.stringify(credentials))
    else localStorage.removeItem(KEY)
  },
}
