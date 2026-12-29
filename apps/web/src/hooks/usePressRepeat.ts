import { useCallback, useEffect, useRef, type MouseEvent, type PointerEvent } from 'react'

const REPEAT_DELAY_MS = 420
const REPEAT_INTERVAL_MS = 70

/** Dispara ao tocar e, se `repeat`, continua enquanto a tecla estiver segurada. */
export function usePressRepeat(onPress: () => void, repeat: boolean) {
  const timer = useRef<number | undefined>(undefined)
  const latest = useRef(onPress)
  useEffect(() => {
    latest.current = onPress
  }, [onPress])

  const stop = useCallback(() => {
    window.clearTimeout(timer.current)
    timer.current = undefined
  }, [])
  useEffect(() => stop, [stop])

  return {
    onPointerDown: (event: PointerEvent) => {
      if (event.button !== 0) return
      latest.current()
      if (!repeat) return
      const tick = () => {
        latest.current()
        timer.current = window.setTimeout(tick, REPEAT_INTERVAL_MS)
      }
      stop()
      timer.current = window.setTimeout(tick, REPEAT_DELAY_MS)
    },
    onPointerUp: stop,
    onPointerCancel: stop,
    onPointerLeave: stop,
    // Mantém o foco no campo de texto, para o teclado do iOS não fechar.
    onMouseDown: (event: MouseEvent) => event.preventDefault(),
    onContextMenu: (event: MouseEvent) => event.preventDefault(),
    // detail === 0: acionado por teclado físico ou leitor de tela, sem pointerdown.
    onClick: (event: MouseEvent) => {
      if (event.detail === 0) latest.current()
    },
  }
}
