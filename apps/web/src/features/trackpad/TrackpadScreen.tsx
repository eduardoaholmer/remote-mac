import { useEffect, useRef, useState, type PointerEvent } from 'react'
import { ScreenHeader } from '@/components/ScreenHeader'
import { ControlCard } from '@/features/control/ControlCard'
import { remote } from '@/services/remote'
import { selectBlockedReason, selectControlsMouse, useConnection } from '@/stores/connection'
import { useSettings } from '@/stores/settings'
import { describeIntent } from './describeIntent'
import { GestureRecognizer, type TrackpadIntent } from './gestureRecognizer'
import { SurfaceRenderer } from './surfaceRenderer'

const blockedReason = selectBlockedReason('input.mouse', 'Mouse')

function sendToMac(intent: TrackpadIntent): void {
  switch (intent.type) {
    case 'move':
      return remote.moveMouse(intent.dx, intent.dy)
    case 'scroll':
      return remote.scroll(intent.dx, intent.dy)
    case 'click':
      return remote.click(intent.button, intent.count)
    case 'drag':
      if (intent.phase === 'move') return remote.moveMouse(intent.dx, intent.dy)
      return remote.drag(intent.phase)
  }
}

export function TrackpadScreen() {
  const surfaceRef = useRef<HTMLDivElement>(null)
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const recognizer = useRef<GestureRecognizer | null>(null)
  const renderer = useRef<SurfaceRenderer | null>(null)
  const controlsMouse = useConnection(selectControlsMouse)
  const reason = useConnection(blockedReason)
  const [gesture, setGesture] = useState<string | null>(null)

  useEffect(() => {
    const surface = surfaceRef.current
    const canvas = canvasRef.current
    if (!surface || !canvas) return

    const view = new SurfaceRenderer(canvas)
    const pad = new GestureRecognizer(
      () => useSettings.getState().trackpad,
      (intent) => {
        view.apply(intent)
        setGesture(describeIntent(intent))
        sendToMac(intent)
      },
    )
    renderer.current = view
    recognizer.current = pad

    const observer = new ResizeObserver(([entry]) => {
      if (entry) view.resize(entry.contentRect.width, entry.contentRect.height)
    })
    observer.observe(surface)

    // touch-action não basta no iOS: sem isto surgem lupa, seleção e voltar pela borda.
    const block = (event: TouchEvent) => {
      if (event.cancelable) event.preventDefault()
    }
    surface.addEventListener('touchstart', block, { passive: false })
    surface.addEventListener('touchmove', block, { passive: false })

    const release = () => pad.reset()
    window.addEventListener('blur', release)
    document.addEventListener('visibilitychange', release)

    return () => {
      pad.reset()
      view.destroy()
      observer.disconnect()
      surface.removeEventListener('touchstart', block)
      surface.removeEventListener('touchmove', block)
      window.removeEventListener('blur', release)
      document.removeEventListener('visibilitychange', release)
    }
  }, [])

  useEffect(() => {
    renderer.current?.setCursorVisible(!controlsMouse)
  }, [controlsMouse])

  const locate = (event: PointerEvent<HTMLDivElement>) => {
    const box = event.currentTarget.getBoundingClientRect()
    return { x: event.clientX - box.left, y: event.clientY - box.top }
  }

  const handleDown = (event: PointerEvent<HTMLDivElement>) => {
    if (event.pointerType === 'mouse' && event.button !== 0) return
    event.currentTarget.setPointerCapture(event.pointerId)
    const { x, y } = locate(event)
    recognizer.current?.down(event.pointerId, x, y, event.timeStamp)
    renderer.current?.touch(event.pointerId, x, y)
  }

  const handleMove = (event: PointerEvent<HTMLDivElement>) => {
    if (!event.currentTarget.hasPointerCapture(event.pointerId)) return
    const { x, y } = locate(event)
    recognizer.current?.move(event.pointerId, x, y, event.timeStamp)
    renderer.current?.touch(event.pointerId, x, y)
  }

  const handleUp = (event: PointerEvent<HTMLDivElement>) => {
    recognizer.current?.up(event.pointerId, event.timeStamp)
    renderer.current?.release(event.pointerId)
  }

  const handleCancel = (event: PointerEvent<HTMLDivElement>) => {
    recognizer.current?.cancel(event.pointerId)
    renderer.current?.release(event.pointerId)
  }

  const buttonStyle =
    'touch-surface h-15 bg-surface text-[15px] font-medium transition-colors active:bg-raised short:h-11'

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <ScreenHeader title="Trackpad" />
      {!controlsMouse && (
        <div className="px-3 pt-1 pb-2 empty:hidden">
          <ControlCard />
        </div>
      )}
      <div className="flex min-h-0 flex-1 flex-col gap-0.5 px-3 pt-1 pb-3">
        <div
          ref={surfaceRef}
          role="application"
          aria-label="Superfície do trackpad"
          onPointerDown={handleDown}
          onPointerMove={handleMove}
          onPointerUp={handleUp}
          onPointerCancel={handleCancel}
          onContextMenu={(event) => event.preventDefault()}
          className="touch-surface relative min-h-0 flex-1 overflow-hidden rounded-t-3xl rounded-b-md bg-surface"
        >
          <canvas ref={canvasRef} className="absolute inset-0 size-full" aria-hidden />
          <div className="pointer-events-none absolute inset-x-0 bottom-0 bg-linear-to-t from-surface via-surface/85 to-transparent px-5 pt-10 pb-4 text-center">
            <p className="text-[15px] font-medium" aria-live="polite">
              {gesture ?? 'Deslize para mover o cursor'}
            </p>
            <p className="mt-0.5 text-[13px] text-muted">
              {controlsMouse
                ? 'Toque para clicar. Dois dedos rolam ou abrem o clique direito.'
                : `${reason} O cursor do Mac não está sendo controlado.`}
            </p>
          </div>
        </div>
        <div className="grid grid-cols-2 gap-0.5">
          <button
            type="button"
            className={`${buttonStyle} rounded-md rounded-bl-3xl`}
            onPointerDown={(event) => {
              event.currentTarget.setPointerCapture(event.pointerId)
              recognizer.current?.pressButton()
            }}
            onPointerUp={(event) => recognizer.current?.releaseButton(event.timeStamp)}
            onPointerCancel={() => recognizer.current?.reset()}
            onContextMenu={(event) => event.preventDefault()}
            onClick={(event) => {
              if (event.detail !== 0) return
              recognizer.current?.pressButton()
              recognizer.current?.releaseButton(event.timeStamp)
            }}
          >
            Clique
          </button>
          <button
            type="button"
            className={`${buttonStyle} rounded-md rounded-br-3xl`}
            onClick={() => recognizer.current?.rightClick()}
          >
            Clique direito
          </button>
        </div>
      </div>
    </div>
  )
}
