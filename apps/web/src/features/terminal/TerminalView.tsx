import '@xterm/xterm/css/xterm.css'
import type { TerminalEnd } from '@remote-mac/protocol'
import { FitAddon } from '@xterm/addon-fit'
import { Terminal } from '@xterm/xterm'
import { Keyboard } from 'lucide-react'
import { useCallback, useEffect, useRef, useState } from 'react'
import { KeyButton } from '@/features/keyboard/KeyButton'
import { remote } from '@/services/remote'
import { connectField } from './terminalField'
import { controlCharacter, encodeHardwareKey, encodeKey, type TerminalKey } from './terminalKeys'
import { TerminalScroll } from './terminalScroll'

const THEME = {
  background: '#08090b', foreground: '#f5f5f5', cursor: '#d4ff24', cursorAccent: '#08090b',
  black: '#1d2025', red: '#f0716a', green: '#5fc98a', yellow: '#e5b454',
  blue: '#7aa7f7', magenta: '#c99af0', cyan: '#66c7d4', white: '#d5d7dc',
  brightBlack: '#6f747e', brightRed: '#ff8f88', brightGreen: '#7fe0a6', brightYellow: '#f5cb78',
  brightBlue: '#9dbffb', brightMagenta: '#dcb8f7', brightCyan: '#8bdde8', brightWhite: '#ffffff',
}
/** Confirma aos poucos, para não mandar uma mensagem a cada linha. */
const CONFIRM_EVERY = 16 * 1024

const ARROWS: { key: TerminalKey; label: string; symbol: string }[] = [
  { key: 'left', label: 'Seta para a esquerda', symbol: '←' },
  { key: 'up', label: 'Seta para cima', symbol: '↑' },
  { key: 'down', label: 'Seta para baixo', symbol: '↓' },
  { key: 'right', label: 'Seta para a direita', symbol: '→' },
]
const SYMBOLS = [
  { text: '~', label: 'Til' },
  { text: '|', label: 'Barra vertical' },
  { text: '/', label: 'Barra' },
]

interface TerminalViewProps {
  /** Há conexão e o controle está liberado. Sem isso, mostra o que já estava na tela. */
  isLive: boolean
  fontSize: number
  isTyping: boolean
  onTypingChange: (isTyping: boolean) => void
  onEnded: (reason: TerminalEnd) => void
  onProblem: (message: string) => void
}

export function TerminalView({ isLive, fontSize, isTyping, onTypingChange, onEnded, onProblem }: TerminalViewProps) {
  const surfaceRef = useRef<HTMLDivElement>(null)
  const hostRef = useRef<HTMLDivElement>(null)
  const fieldRef = useRef<HTMLTextAreaElement>(null)
  const terminalRef = useRef<Terminal | null>(null)
  const fitRef = useRef<(() => void) | null>(null)
  const isReplaying = useRef(false)
  const ctrlRef = useRef(false)
  const [ctrl, setCtrl] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)

  const holdCtrl = useCallback((held: boolean) => {
    ctrlRef.current = held
    setCtrl(held)
  }, [])

  const type = useCallback((text: string) => {
    terminalRef.current?.scrollToBottom()
    remote.typeInTerminal(text)
  }, [])

  const press = (key: TerminalKey) => {
    type(encodeKey(key, { ctrl: ctrlRef.current, application: terminalRef.current?.modes.applicationCursorKeysMode }))
    holdCtrl(false)
  }

  useEffect(() => {
    const surface = surfaceRef.current
    const field = fieldRef.current
    if (!surface || !field || !hostRef.current) return
    const terminal = new Terminal({
      theme: THEME,
      fontFamily: 'ui-monospace, "SF Mono", Menlo, monospace',
      lineHeight: 1.15,
      scrollback: 5000,
      cursorBlink: false,
      cursorInactiveStyle: 'block',
      overviewRuler: { width: 4 },
    })
    const fit = new FitAddon()
    terminal.loadAddon(fit)
    terminal.open(hostRef.current)
    terminalRef.current = terminal
    const refit = () => {
      // O tamanho da tela aberta no Mac segue este, em onResize.
      const size = fit.proposeDimensions()
      if (size && size.cols >= 10 && size.rows >= 3) terminal.resize(size.cols, size.rows)
    }
    fitRef.current = refit

    // Respostas do próprio emulador e textos colados. Ao repetir o histórico, as perguntas
    // são antigas, e respondê-las digitaria lixo no shell.
    const answers = terminal.onData((data) => {
      if (!isReplaying.current) remote.typeInTerminal(data)
    })
    const resized = terminal.onResize(({ cols, rows }) => remote.resizeTerminal({ columns: cols, rows }))
    const disconnectField = connectField(field, {
      onText: (text) => {
        const control = ctrlRef.current ? controlCharacter(text) : null
        holdCtrl(false)
        type(control ?? text)
      },
      onPaste: (text) => terminal.paste(text),
    })
    const keyDown = (event: KeyboardEvent) => {
      if (event.isComposing) return
      const sequence = encodeHardwareKey(event, terminal.modes.applicationCursorKeysMode)
      if (sequence === null) return
      event.preventDefault()
      type(sequence)
    }
    field.addEventListener('keydown', keyDown)

    const scroll = new TerminalScroll(
      () => surface.clientHeight / terminal.rows,
      (lines) => {
        if (terminal.buffer.active.type === 'normal') return terminal.scrollLines(lines)
        // Programas de tela cheia rolam por conta própria: com a roda do mouse ou com as setas.
        const { mouseTrackingMode, applicationCursorKeysMode: application } = terminal.modes
        const step = mouseTrackingMode === 'none'
          ? encodeKey(lines < 0 ? 'up' : 'down', { application })
          : `\u001b[<${lines < 0 ? 64 : 65};1;1M`
        remote.typeInTerminal(step.repeat(Math.min(Math.abs(lines), 20)))
      },
    )
    const down = (event: PointerEvent) => {
      surface.setPointerCapture(event.pointerId)
      scroll.down(event.clientY, event.timeStamp)
    }
    const move = (event: PointerEvent) => scroll.move(event.clientY, event.timeStamp)
    const up = (event: PointerEvent) => scroll.up(event.timeStamp)
    const cancel = () => scroll.stop()
    const wheel = (event: WheelEvent) => {
      scroll.down(event.deltaY, 0)
      scroll.move(0, 1)
      scroll.stop()
    }
    surface.addEventListener('pointerdown', down)
    surface.addEventListener('pointermove', move)
    surface.addEventListener('pointerup', up)
    surface.addEventListener('pointercancel', cancel)
    surface.addEventListener('wheel', wheel, { passive: true })
    const observer = new ResizeObserver(refit)
    observer.observe(surface)
    return () => {
      scroll.stop()
      observer.disconnect()
      surface.removeEventListener('pointerdown', down)
      surface.removeEventListener('pointermove', move)
      surface.removeEventListener('pointerup', up)
      surface.removeEventListener('pointercancel', cancel)
      surface.removeEventListener('wheel', wheel)
      field.removeEventListener('keydown', keyDown)
      disconnectField()
      answers.dispose()
      resized.dispose()
      terminal.dispose()
      terminalRef.current = null
      fitRef.current = null
    }
  }, [holdCtrl, type])

  useEffect(() => {
    if (!terminalRef.current) return
    terminalRef.current.options.fontSize = fontSize
    fitRef.current?.()
  }, [fontSize])

  useEffect(() => {
    const terminal = terminalRef.current
    if (!isLive || !terminal) return
    let history = 0
    let shown = 0
    let isCurrent = true
    const leave = remote.openTerminal(
      { columns: terminal.cols, rows: terminal.rows },
      {
        onOpened: (historyBytes) => {
          terminal.reset()
          history = historyBytes
        },
        onOutput: (data) => {
          const isHistory = history > 0
          if (isHistory) {
            history -= data.byteLength
            isReplaying.current = true
          }
          terminal.write(data, () => {
            if (isHistory) isReplaying.current = false
            shown += data.byteLength
            if (!isCurrent || shown < CONFIRM_EVERY) return
            remote.confirmTerminal(shown)
            shown = 0
          })
        },
        onEnded,
        onProblem,
      },
    )
    return () => {
      isCurrent = false
      leave()
    }
  }, [isLive, onEnded, onProblem])

  useEffect(() => {
    if (!notice) return
    const timer = window.setTimeout(() => setNotice(null), 2200)
    return () => window.clearTimeout(timer)
  }, [notice])

  const paste = async () => {
    try {
      const text = await navigator.clipboard.readText()
      if (text) terminalRef.current?.paste(text)
      else setNotice('Nada para colar')
    } catch {
      setNotice('O iPhone não liberou a área de transferência')
    }
  }

  const copy = async () => {
    const terminal = terminalRef.current
    if (!terminal) return
    const { active } = terminal.buffer
    let text = ''
    for (let row = 0; row < terminal.rows; row++) {
      const line = active.getLine(active.viewportY + row)
      if (!line) break
      // Uma linha longa ocupa várias da tela, mas é uma só.
      text += `${row > 0 && !line.isWrapped ? '\n' : ''}${line.translateToString(true)}`
    }
    try {
      await navigator.clipboard.writeText(text.trimEnd())
      setNotice('Texto da tela copiado')
    } catch {
      setNotice('O iPhone não deixou copiar')
    }
  }

  const keyStyle = 'h-10! min-w-0 text-[15px]!'
  const actionStyle = 'pressable h-10 min-w-0 rounded-xl bg-surface text-[13px] active:bg-raised'

  return (
    <>
      <div
        ref={surfaceRef}
        className={`touch-surface relative mx-2 mt-2 min-h-0 flex-1 overflow-hidden transition-opacity short:mt-0 ${isLive ? '' : 'opacity-40'}`}
        onClick={() => fieldRef.current?.focus({ preventScroll: true })}
      >
        {/* No alto, para o iOS não empurrar a página ao abrir o teclado. */}
        <textarea
          ref={fieldRef}
          aria-label="Digitar no terminal"
          autoCapitalize="off"
          autoCorrect="off"
          autoComplete="off"
          spellCheck={false}
          onFocus={() => onTypingChange(true)}
          onBlur={() => onTypingChange(false)}
          className="absolute top-0 left-0 size-px resize-none opacity-0 text-[16px]"
        />
        <div ref={hostRef} className="pointer-events-none absolute inset-0" />
        {notice && (
          <p role="status" className="absolute inset-x-0 bottom-2 mx-auto w-fit rounded-full bg-raised px-4 py-2 text-[13px]">
            {notice}
          </p>
        )}
      </div>

      <div className="grid shrink-0 grid-cols-7 gap-1.5 px-2 py-2 short:grid-cols-14 short:py-1">
        <KeyButton label="Esc" onPress={() => press('escape')} className={keyStyle}>esc</KeyButton>
        <KeyButton label="Tab" onPress={() => press('tab')} className={keyStyle}>tab</KeyButton>
        <button
          type="button"
          aria-pressed={ctrl}
          onMouseDown={(event) => event.preventDefault()}
          onClick={() => holdCtrl(!ctrl)}
          className={`pressable h-10 min-w-0 rounded-xl text-[15px] ${ctrl ? 'bg-accent text-bg' : 'bg-surface'}`}
        >
          ctrl
        </button>
        <KeyButton label="Interromper, Ctrl C" onPress={() => type('\u0003')} className={keyStyle}>^C</KeyButton>
        {SYMBOLS.map(({ text, label }) => (
          <KeyButton key={text} label={label} onPress={() => type(text)} className={keyStyle}>{text}</KeyButton>
        ))}
        {ARROWS.map(({ key, label, symbol }) => (
          <KeyButton key={key} label={label} repeat onPress={() => press(key)} className={keyStyle}>{symbol}</KeyButton>
        ))}
        <button type="button" onMouseDown={(event) => event.preventDefault()} onClick={() => void copy()} className={actionStyle}>
          Copiar
        </button>
        <button type="button" onMouseDown={(event) => event.preventDefault()} onClick={() => void paste()} className={actionStyle}>
          Colar
        </button>
        <button
          type="button"
          aria-label="Teclado do iPhone"
          aria-pressed={isTyping}
          onMouseDown={(event) => event.preventDefault()}
          onClick={() => (isTyping ? fieldRef.current?.blur() : fieldRef.current?.focus({ preventScroll: true }))}
          className={`pressable grid h-10 min-w-0 place-items-center rounded-xl ${isTyping ? 'bg-accent text-bg' : 'bg-surface'}`}
        >
          <Keyboard size={20} strokeWidth={1.75} aria-hidden />
        </button>
      </div>
    </>
  )
}
