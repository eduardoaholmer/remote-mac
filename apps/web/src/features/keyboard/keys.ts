import { MODIFIERS, type Modifier } from '@remote-mac/protocol'

export const MODIFIER_INFO: Record<Modifier, { symbol: string; label: string }> = {
  control: { symbol: '⌃', label: 'Control' },
  option: { symbol: '⌥', label: 'Option' },
  shift: { symbol: '⇧', label: 'Shift' },
  command: { symbol: '⌘', label: 'Command' },
}

export const SPECIAL_KEYS = {
  escape: { symbol: 'esc', label: 'Escape' },
  tab: { symbol: '⇥', label: 'Tab' },
  space: { symbol: 'espaço', label: 'Espaço' },
  return: { symbol: '⏎', label: 'Enter' },
  backspace: { symbol: '⌫', label: 'Apagar' },
  delete: { symbol: '⌦', label: 'Delete' },
  up: { symbol: '↑', label: 'Seta para cima' },
  down: { symbol: '↓', label: 'Seta para baixo' },
  left: { symbol: '←', label: 'Seta para a esquerda' },
  right: { symbol: '→', label: 'Seta para a direita' },
} as const
export type SpecialKey = keyof typeof SPECIAL_KEYS

/** once: vale para a próxima tecla. locked: fica até ser desligado. */
export type ModifierState = 'off' | 'once' | 'locked'
export type ModifierMap = Record<Modifier, ModifierState>

export const NO_MODIFIERS: ModifierMap = {
  control: 'off',
  option: 'off',
  shift: 'off',
  command: 'off',
}

const NEXT_STATE: Record<ModifierState, ModifierState> = { off: 'once', once: 'locked', locked: 'off' }

export const cycleModifier = (map: ModifierMap, modifier: Modifier): ModifierMap => ({
  ...map,
  [modifier]: NEXT_STATE[map[modifier]],
})

export const activeModifiers = (map: ModifierMap): Modifier[] =>
  MODIFIERS.filter((modifier) => map[modifier] !== 'off')

export const releaseOnce = (map: ModifierMap): ModifierMap => {
  const next = { ...map }
  for (const modifier of MODIFIERS) if (next[modifier] === 'once') next[modifier] = 'off'
  return next
}

const isSpecialKey = (key: string): key is SpecialKey => Object.hasOwn(SPECIAL_KEYS, key)

export const keySymbol = (key: string): string =>
  isSpecialKey(key) ? SPECIAL_KEYS[key].symbol : key.toLocaleUpperCase('pt-BR')

/** Símbolos na ordem em que o macOS os mostra nos menus: ⌃⌥⇧⌘. */
export const describeCombo = (key: string, modifiers: readonly Modifier[]): string[] => [
  ...MODIFIERS.filter((m) => modifiers.includes(m)).map((m) => MODIFIER_INFO[m].symbol),
  keySymbol(key),
]

export interface Shortcut {
  label: string
  key: string
  modifiers: Modifier[]
}

export const SHORTCUTS: Shortcut[] = [
  { label: 'Copiar', key: 'c', modifiers: ['command'] },
  { label: 'Colar', key: 'v', modifiers: ['command'] },
  { label: 'Desfazer', key: 'z', modifiers: ['command'] },
  { label: 'Spotlight', key: 'space', modifiers: ['command'] },
  { label: 'Trocar app', key: 'tab', modifiers: ['command'] },
  { label: 'Fechar janela', key: 'w', modifiers: ['command'] },
  { label: 'Mission Control', key: 'up', modifiers: ['control'] },
  { label: 'Capturar área', key: '4', modifiers: ['shift', 'command'] },
]
