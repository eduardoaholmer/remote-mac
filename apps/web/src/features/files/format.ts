const UNITS = ['bytes', 'KB', 'MB', 'GB', 'TB']

/** Em potências de 1000, como o Finder. */
export function formatSize(bytes: number): string {
  let value = bytes
  let unit = 0
  while (value >= 999.5 && unit < UNITS.length - 1) {
    value /= 1000
    unit += 1
  }
  const digits = unit > 1 && value < 100 ? 1 : 0
  return `${value.toLocaleString('pt-BR', { maximumFractionDigits: digits })} ${UNITS[unit]}`
}

export const formatDate = (seconds: number): string =>
  new Date(seconds * 1000).toLocaleDateString('pt-BR', { day: 'numeric', month: 'short', year: 'numeric' })

export type Preview = 'image' | 'video' | 'audio' | 'text'

const TEXT_TYPES = /^text\/|[/+](json|xml|yaml|x-yaml|javascript|x-sh|toml)$/
const TEXT_NAMES = /\.(md|txt|log|csv|json|ya?ml|toml|ts|tsx|js|jsx|py|swift|sh|zsh|css|html|sql|rs|go|java|kt|c|h|cpp|rb|php)$/i
const MAX_TEXT_BYTES = 1_000_000

/** Como mostrar dentro do app, ou null quando só dá para salvar ou mandar para outro. */
export function previewOf({ name, type, size }: { name: string; type: string; size: number }): Preview | null {
  if (type.startsWith('image/')) return 'image'
  // A extensão .ts é também a de um formato de vídeo: o nome decide antes.
  if ((TEXT_NAMES.test(name) || TEXT_TYPES.test(type)) && size <= MAX_TEXT_BYTES) return 'text'
  if (TEXT_NAMES.test(name)) return null
  if (type.startsWith('video/')) return 'video'
  if (type.startsWith('audio/')) return 'audio'
  return null
}
