export type TerminalKey =
  | 'escape' | 'tab' | 'up' | 'down' | 'left' | 'right' | 'home' | 'end' | 'pageUp' | 'pageDown' | 'delete'

const LETTER = { up: 'A', down: 'B', right: 'C', left: 'D', home: 'H', end: 'F' } as const
const NUMBER = { delete: 3, pageUp: 5, pageDown: 6 } as const
const ESC = '\u001b'

/** Sequência que o terminal espera. Editores e menus pedem as setas em outro formato, o "de aplicação". */
export function encodeKey(key: TerminalKey, { ctrl = false, application = false } = {}): string {
  if (key === 'escape') return ESC
  if (key === 'tab') return '\t'
  if (key in NUMBER) return `${ESC}[${NUMBER[key as keyof typeof NUMBER]}${ctrl ? ';5' : ''}~`
  const letter = LETTER[key as keyof typeof LETTER]
  if (ctrl) return `${ESC}[1;5${letter}`
  return `${ESC}${application ? 'O' : '['}${letter}`
}

/** Ctrl com um caractere, ou null se a combinação não existe. */
export function controlCharacter(character: string): string | null {
  if (character === ' ') return '\0'
  if (character === '?') return '\u007f'
  const code = character.toUpperCase().charCodeAt(0)
  return character.length === 1 && code >= 64 && code <= 95 ? String.fromCharCode(code & 31) : null
}

const HARDWARE: Record<string, TerminalKey> = {
  Escape: 'escape', Tab: 'tab', ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right',
  Home: 'home', End: 'end', PageUp: 'pageUp', PageDown: 'pageDown', Delete: 'delete',
}

/** Teclas de um teclado físico que não viram texto. As demais chegam pelo campo. */
export function encodeHardwareKey(
  event: Pick<KeyboardEvent, 'key' | 'ctrlKey' | 'metaKey' | 'altKey'>,
  application: boolean,
): string | null {
  if (event.metaKey) return null
  const key = HARDWARE[event.key]
  if (key) return encodeKey(key, { ctrl: event.ctrlKey, application })
  return event.ctrlKey && !event.altKey ? controlCharacter(event.key) : null
}
