import { SCREEN_QUALITIES, type ScreenQuality, type ScreenStats } from '@remote-mac/protocol'
import { Keyboard, Maximize, ZoomIn } from 'lucide-react'
import { useEffect, useRef, useState, type PointerEvent } from 'react'
import { ScreenHeader } from '@/components/ScreenHeader'
import { ControlCard } from '@/features/control/ControlCard'
import { KeyButton } from '@/features/keyboard/KeyButton'
import { SPECIAL_KEYS, type SpecialKey } from '@/features/keyboard/keys'
import { TextComposer } from '@/features/keyboard/TextComposer'
import { useKeyboardInset } from '@/hooks/useKeyboardInset'
import { usePageVisible } from '@/hooks/usePageVisible'
import { remote } from '@/services/remote'
import {
  selectBlockedReason,
  selectControlsKeyboard,
  selectControlsMouse,
  selectScreenBlock,
  useConnection,
} from '@/stores/connection'
import { useSettings } from '@/stores/settings'
import { ScreenCanvas } from './screenCanvas'
import { ScreenGestures, type ScreenGesture } from './screenGestures'
import { canPlayScreen, ScreenPlayer } from './screenPlayer'

const QUALITY_LABEL: Record<ScreenQuality, string> = { light: 'Leve', balanced: 'Média', sharp: 'Nítida' }
const PANEL_KEYS: SpecialKey[] = ['escape', 'tab', 'left', 'up', 'down', 'right', 'backspace', 'return']
const REPEATS = new Set<SpecialKey>(['left', 'up', 'down', 'right', 'backspace'])
const SLOW_MS = 250

const mouseReason = selectBlockedReason('input.mouse', 'Mouse')
const keyboardReason = selectBlockedReason('input.keyboard', 'Teclado')

interface Mark {
  id: number
  x: number
  y: number
  held: boolean
}

export function ScreenScreen() {
  const block = useConnection(selectScreenBlock)
  const controlsMouse = useConnection(selectControlsMouse)
  const controlsKeyboard = useConnection(selectControlsKeyboard)
  const mouseBlock = useConnection(mouseReason)
  const keyboardBlock = useConnection(keyboardReason)
  const quality = useSettings((s) => s.screenQuality)
  const setQuality = useSettings((s) => s.setScreenQuality)
  const isVisible = usePageVisible()
  const keyboardInset = useKeyboardInset()
  const surfaceRef = useRef<HTMLDivElement>(null)
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const gestures = useRef<ScreenGestures | null>(null)
  const display = useRef<ScreenCanvas | null>(null)
  /** Largura da tela do Mac em pontos, para a rolagem acompanhar o dedo. */
  const macWidth = useRef(0)
  const lastPoint = useRef<{ x: number; y: number } | null>(null)
  const markId = useRef(0)
  const [stats, setStats] = useState<ScreenStats | null>(null)
  const [hasImage, setHasImage] = useState(false)
  const [isFit, setIsFit] = useState(true)
  const [isTyping, setIsTyping] = useState(false)
  const [mark, setMark] = useState<Mark | null>(null)
  const [problem, setProblem] = useState<string | null>(null)
  const [attempt, setAttempt] = useState(0)
  const supported = canPlayScreen()
  const isOpen = block === null && supported && isVisible

  useEffect(() => {
    const surface = surfaceRef.current
    if (!isOpen || !surface || !canvasRef.current) return
    const view = new ScreenCanvas(canvasRef.current, setIsFit)

    /** Leva o cursor ao ponto tocado. Fora da imagem não faz nada. */
    const point = (x: number, y: number): boolean => {
      const target = view.locate(x, y)
      if (!target) return false
      lastPoint.current = target
      remote.pointMouse(target.x, target.y)
      return true
    }
    let dragging = false
    const handle = (gesture: ScreenGesture) => {
      if (gesture.type === 'pan') return view.pan(gesture.dx, gesture.dy)
      if (gesture.type === 'zoom') return view.zoom(gesture.factor, gesture.x, gesture.y, gesture.dx, gesture.dy)
      if (!selectControlsMouse(useConnection.getState())) return
      const { x, y } = gesture
      switch (gesture.type) {
        case 'hold':
          if (view.locate(x, y)) setMark({ id: markId.current++, x, y, held: true })
          return
        case 'click':
          if (!point(x, y)) return
          setMark({ id: markId.current++, x, y, held: false })
          return remote.click(gesture.button, gesture.count)
        case 'scroll': {
          if (!point(x, y)) return
          const ratio = macWidth.current / view.shownWidth
          return remote.scroll(gesture.dx * ratio, gesture.dy * ratio)
        }
        case 'drag':
          if (gesture.phase === 'start') {
            dragging = point(x, y)
            if (dragging) remote.drag('start')
            return
          }
          if (!dragging) return
          point(x, y)
          if (gesture.phase === 'end') {
            dragging = false
            remote.drag('end')
          }
      }
    }
    const pad = new ScreenGestures(handle)
    display.current = view
    gestures.current = pad

    const observer = new ResizeObserver(([entry]) => {
      if (entry) view.resize(entry.contentRect)
    })
    observer.observe(surface)
    // touch-action não basta no iOS: sem isto surgem lupa, seleção e voltar pela borda.
    const prevent = (event: TouchEvent) => {
      if (event.cancelable) event.preventDefault()
    }
    surface.addEventListener('touchstart', prevent, { passive: false })
    surface.addEventListener('touchmove', prevent, { passive: false })
    const release = () => pad.reset()
    window.addEventListener('blur', release)
    return () => {
      pad.reset()
      observer.disconnect()
      surface.removeEventListener('touchstart', prevent)
      surface.removeEventListener('touchmove', prevent)
      window.removeEventListener('blur', release)
      view.destroy()
      display.current = null
      gestures.current = null
      setHasImage(false)
      setStats(null)
      setIsFit(true)
      setMark(null)
    }
  }, [isOpen])

  useEffect(() => {
    if (!isOpen) return
    const player = new ScreenPlayer({
      onImage: (image) => {
        if (!display.current) return image.close()
        display.current.show(image)
        setHasImage(true)
      },
      onShown: (sequence) => remote.confirmFrame(sequence),
      onFailure: () => setProblem('O iPhone não conseguiu mostrar o vídeo.'),
    })
    const stop = remote.watchScreen(quality, {
      onFormat: (format) => {
        macWidth.current = format.displayWidth
        player.configure(format)
      },
      onPacket: (packet) => player.push(packet),
      onStats: setStats,
      onProblem: setProblem,
    })
    return () => {
      stop()
      player.close()
      setProblem(null)
    }
  }, [isOpen, quality, attempt])

  // Sem isto o iPhone apaga a tela, porque assistir não conta como toque.
  useEffect(() => {
    if (!isOpen || !('wakeLock' in navigator)) return
    const lock = navigator.wakeLock.request('screen').catch(() => null)
    return () => void lock.then((held) => held?.release())
  }, [isOpen])

  const at = (event: PointerEvent<HTMLDivElement>) => {
    const box = event.currentTarget.getBoundingClientRect()
    return [event.clientX - box.left, event.clientY - box.top] as const
  }

  const toolStyle = 'pressable grid size-11 place-items-center rounded-xl'

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <ScreenHeader title="Tela">
        <div role="radiogroup" aria-label="Qualidade" className="flex rounded-full bg-surface p-1">
          {SCREEN_QUALITIES.map((option) => (
            <button
              key={option}
              type="button"
              role="radio"
              aria-checked={option === quality}
              onClick={() => setQuality(option)}
              className={`pressable h-9 rounded-full px-3.5 text-[13px] font-medium ${option === quality ? 'bg-raised text-ink' : 'text-muted'}`}
            >
              {QUALITY_LABEL[option]}
            </button>
          ))}
        </div>
      </ScreenHeader>

      {!isOpen || problem ? (
        <div className="space-y-2 px-4 pt-2">
          {!problem && <ControlCard />}
          <p role="status" className="px-1 text-[14px] leading-snug text-muted">
            {problem ?? block ?? 'Este iPhone não reproduz a tela do Mac. Atualize o iOS.'}
          </p>
          {problem && (
            <button
              type="button"
              onClick={() => {
                setProblem(null)
                setAttempt((n) => n + 1)
              }}
              className="pressable h-12 w-full rounded-xl bg-raised text-[16px] font-semibold"
            >
              Tentar de novo
            </button>
          )}
        </div>
      ) : null}

      {isOpen && (
        <div
          className={`flex min-h-0 flex-1 flex-col ${problem ? 'invisible' : ''}`}
          // O teclado do iOS cobre a página: a imagem encolhe para caber no que sobra.
          style={isTyping && keyboardInset > 0 ? { marginBottom: `max(0px, ${keyboardInset}px - var(--tab-bar))` } : undefined}
        >
          {/* No alto, para o iOS não empurrar a página ao abrir o teclado. */}
          {isTyping && (
            <div className="shrink-0 space-y-2 px-3 pt-2">
              {controlsKeyboard ? (
                <>
                  <TextComposer enabled autoFocus onKey={(key) => remote.pressKey(key)} />
                  <div className="grid grid-cols-8 gap-1.5 short:hidden">
                    {PANEL_KEYS.map((key) => (
                      <KeyButton
                        key={key}
                        label={SPECIAL_KEYS[key].label}
                        repeat={REPEATS.has(key)}
                        onPress={() => remote.pressKey(key)}
                        className={key === 'escape' ? 'text-[14px]' : ''}
                      >
                        {SPECIAL_KEYS[key].symbol}
                      </KeyButton>
                    ))}
                  </div>
                </>
              ) : (
                <p className="px-1 text-[14px] leading-snug text-muted">{keyboardBlock}</p>
              )}
            </div>
          )}

          <div
            ref={surfaceRef}
            role="application"
            aria-label="Tela do Mac"
            className="touch-surface relative mt-2 min-h-0 flex-1 overflow-hidden short:mt-0"
            onPointerDown={(event) => {
              if (event.pointerType === 'mouse' && event.button !== 0) return
              event.currentTarget.setPointerCapture(event.pointerId)
              gestures.current?.down(event.pointerId, ...at(event), event.timeStamp)
            }}
            onPointerMove={(event) => gestures.current?.move(event.pointerId, ...at(event))}
            onPointerUp={(event) => gestures.current?.up(event.pointerId, event.timeStamp)}
            onPointerCancel={(event) => gestures.current?.cancel(event.pointerId)}
            onContextMenu={(event) => event.preventDefault()}
          >
            <canvas ref={canvasRef} className="absolute inset-0 size-full" aria-hidden />
            {mark && (
              <span
                key={mark.id}
                aria-hidden
                className={`pointer-events-none absolute rounded-full border-2 border-accent ${mark.held ? '-mt-9 -ml-9 size-18 animate-ripple-held' : '-mt-5 -ml-5 size-10 animate-ripple'}`}
                style={{ left: mark.x, top: mark.y }}
              />
            )}
            {!hasImage && (
              <p className="absolute inset-0 grid place-items-center text-[15px] text-muted">Abrindo a tela do Mac</p>
            )}
          </div>

          <div className="flex shrink-0 items-center gap-2 px-3 py-1.5 short:py-0.5">
            <button
              type="button"
              aria-label={isFit ? 'Ampliar para ler' : 'Ver a tela inteira'}
              disabled={!hasImage}
              onClick={() => display.current?.toggle(lastPoint.current)}
              className={`${toolStyle} bg-surface disabled:text-muted`}
            >
              {isFit ? <ZoomIn size={20} strokeWidth={1.75} /> : <Maximize size={20} strokeWidth={1.75} />}
            </button>
            <p className="min-w-0 flex-1 text-center text-[13px] leading-snug text-muted tabular-nums">
              {!controlsMouse
                ? `Só para ver. ${mouseBlock}`
                : !stats
                  ? 'Toque para clicar. Dois dedos rolam.'
                  : stats.delayMs > SLOW_MS
                    ? `Rede lenta, ${stats.delayMs} ms`
                    : `${stats.delayMs} ms`}
            </p>
            <button
              type="button"
              aria-label="Digitar no Mac"
              aria-pressed={isTyping}
              onClick={() => setIsTyping((open) => !open)}
              className={`${toolStyle} ${isTyping ? 'bg-accent text-bg' : 'bg-surface'}`}
            >
              <Keyboard size={20} strokeWidth={1.75} />
            </button>
          </div>
        </div>
      )}
    </div>
  )
}
