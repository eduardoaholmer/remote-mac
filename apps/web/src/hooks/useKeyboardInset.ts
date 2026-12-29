import { useSyncExternalStore } from 'react'

const subscribe = (onChange: () => void) => {
  const viewport = window.visualViewport
  viewport?.addEventListener('resize', onChange)
  return () => viewport?.removeEventListener('resize', onChange)
}

/** Altura coberta pelo teclado do iOS, que fica por cima da página sem mudar o tamanho dela. */
export const useKeyboardInset = (): number =>
  useSyncExternalStore(subscribe, () => {
    const viewport = window.visualViewport
    return viewport ? Math.max(0, Math.round(window.innerHeight - viewport.height)) : 0
  })
