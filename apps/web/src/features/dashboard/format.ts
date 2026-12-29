import type { SystemStatus } from '@remote-mac/protocol'

export const NO_DATA = 'Sem dados'

export function formatBattery(system: SystemStatus | null): string {
  if (!system) return NO_DATA
  if (!system.battery) return 'Sem bateria'
  return `${system.battery.level}%${system.battery.charging ? ', carregando' : ''}`
}

const WIFI: Record<SystemStatus['wifi'], string> = {
  connected: 'Conectado',
  disconnected: 'Sem rede',
  off: 'Desligado',
  unavailable: 'Indisponível',
}
export const formatWifi = (system: SystemStatus | null): string => (system ? WIFI[system.wifi] : NO_DATA)

export function formatUptime(system: SystemStatus | null): string {
  if (!system) return NO_DATA
  const minutes = Math.floor(system.uptimeSeconds / 60)
  const hours = Math.floor(minutes / 60)
  const days = Math.floor(hours / 24)
  if (days > 0) return `${days} d ${hours % 24} h`
  return hours > 0 ? `${hours} h ${minutes % 60} min` : `${minutes} min`
}

export const formatPermission = (granted: boolean | undefined): string =>
  granted === undefined ? 'Não verificada' : granted ? 'Liberada' : 'Pendente'

export function formatLastConnection(at: number | null | undefined, now: number): string {
  if (!at) return 'Nunca'
  const sameDay = new Date(at).toDateString() === new Date(now).toDateString()
  return new Date(at).toLocaleString('pt-BR', {
    ...(sameDay ? {} : { day: '2-digit', month: '2-digit' }),
    hour: '2-digit',
    minute: '2-digit',
  })
}
