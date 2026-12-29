import type { Capability } from '@remote-mac/protocol'
import { create } from 'zustand'
import type { ClientSnapshot } from '@/services/remoteClient'
import type { ConnectionStatus } from '@/types/connection'

/** Espelho do RemoteClient para a interface. Só ele escreve aqui. */
export const useConnection = create<ClientSnapshot>()(() => ({
  link: 'disconnected',
  problem: null,
  credentials: null,
  system: null,
  capabilities: [],
  control: null,
  confirming: false,
  controlProblem: null,
}))

export const selectStatus = ({ link, system }: ClientSnapshot): ConnectionStatus =>
  link === 'connected' && system?.permissions.accessibility === false ? 'permission-required' : link

const controls = (capability: Capability) => (state: ClientSnapshot) =>
  state.link === 'connected' &&
  state.capabilities.includes(capability) &&
  state.control?.state === 'unlocked' &&
  state.system?.permissions.accessibility === true

/** O que for feito aqui chega ao Mac agora? */
export const selectControlsMouse = controls('input.mouse')
export const selectControlsKeyboard = controls('input.keyboard')

/** O que impede de ver a tela do Mac, ou null se nada impede. */
export const selectScreenBlock = ({ link, control, capabilities, system }: ClientSnapshot): string | null => {
  if (link !== 'connected') return 'Sem conexão com o Mac.'
  if (!capabilities.includes('screen.view')) return 'Ligue Tela para este iPhone no menu do Remote Mac, no Mac.'
  if (!system?.permissions.screenRecording) return 'No Mac, libere Gravação de Tela pelo menu do Remote Mac.'
  if (control?.state !== 'unlocked') return 'A tela só aparece com o controle liberado.'
  return null
}

/**
 * `waiting`: a conexão caiu ou ainda não se sabe se o controle continua liberado.
 * Qualquer outro texto diz o que falta.
 */
export type Access = 'ready' | 'waiting' | (string & {})

const access =
  (capability: Capability, name: string) =>
  ({ link, control, capabilities }: ClientSnapshot): Access => {
    if (link !== 'connected') return 'waiting'
    if (!capabilities.includes(capability)) return `Ligue ${name} para este iPhone no menu do Remote Mac, no Mac.`
    if (!control) return 'waiting'
    return control.state === 'unlocked' ? 'ready' : `${name}: só com o controle liberado.`
  }

export const selectTerminalAccess = access('terminal.shell', 'Terminal')
export const selectSoundAccess = access('system.sound', 'Som')
export const selectAppsAccess = access('system.apps', 'Aplicativos')
export const selectFilesAccess = access('files.read', 'Arquivos')

/** Por que não chega, quando o cartão de Face ID não explica. */
export const selectBlockedReason =
  (capability: Capability, name: string) =>
  (state: ClientSnapshot): string => {
    if (state.link !== 'connected') return 'Sem conexão com o Mac.'
    if (state.control?.state !== 'unlocked') return 'Controle bloqueado.'
    if (!state.capabilities.includes(capability)) return `Ligue ${name} para este iPhone no menu do Remote Mac, no Mac.`
    return 'Falta liberar a permissão do Remote Mac no Mac.'
  }
