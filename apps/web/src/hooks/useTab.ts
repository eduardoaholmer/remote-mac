import { useCallback, useSyncExternalStore } from 'react'

export const TABS = ['inicio', 'tela', 'trackpad', 'teclado', 'terminal', 'ajustes'] as const
/** Telas abertas a partir do Início, sem lugar na barra. */
const PAGES = ['som', 'apps', 'arquivos'] as const
export type Tab = (typeof TABS)[number]
export type Page = (typeof PAGES)[number]
export type Place = Tab | Page

const readPlace = (): Place => {
  const hash = window.location.hash.slice(1)
  return [...TABS, ...PAGES].find((place) => place === hash) ?? 'inicio'
}

const subscribe = (onChange: () => void) => {
  window.addEventListener('hashchange', onChange)
  return () => window.removeEventListener('hashchange', onChange)
}

/**
 * Tela atual guardada na URL. Usa replaceState para não criar histórico: com histórico,
 * o gesto de voltar do iOS trocaria de tela no meio de um movimento no trackpad.
 */
export function useTab(): [Place, (place: Place) => void] {
  const place = useSyncExternalStore(subscribe, readPlace)
  const setPlace = useCallback((next: Place) => {
    window.history.replaceState(null, '', `#${next}`)
    window.dispatchEvent(new HashChangeEvent('hashchange'))
  }, [])
  return [place, setPlace]
}
