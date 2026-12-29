export type ConnectionStatus =
  | 'disconnected'
  | 'connecting'
  | 'connected'
  | 'reconnecting'
  | 'error'
  | 'permission-required'

export type StatusTone = 'idle' | 'busy' | 'ok' | 'error' | 'warn'

export interface StatusInfo {
  label: string
  description: string
  tone: StatusTone
}

export const STATUS_INFO: Record<ConnectionStatus, StatusInfo> = {
  disconnected: {
    label: 'Desconectado',
    description: 'Nenhum Mac conectado a este iPhone.',
    tone: 'idle',
  },
  connecting: {
    label: 'Conectando',
    description: 'Procurando o Mac na rede.',
    tone: 'busy',
  },
  connected: {
    label: 'Conectado',
    description: 'Pronto para receber comandos.',
    tone: 'ok',
  },
  reconnecting: {
    label: 'Reconectando',
    description: 'A conexão caiu. Tentando de novo.',
    tone: 'busy',
  },
  error: {
    label: 'Erro',
    description: 'O Mac recusou a conexão ou não respondeu.',
    tone: 'error',
  },
  'permission-required': {
    label: 'Permissão necessária',
    description: 'No Mac, libere a permissão do Remote Mac para mover o cursor.',
    tone: 'warn',
  },
}
