import type { TerminalEnd } from '@remote-mac/protocol'
import { AArrowDown, AArrowUp } from 'lucide-react'
import { lazy, Suspense, useCallback, useState } from 'react'
import { ScreenHeader } from '@/components/ScreenHeader'
import { ControlCard } from '@/features/control/ControlCard'
import { useKeyboardInset } from '@/hooks/useKeyboardInset'
import { usePageVisible } from '@/hooks/usePageVisible'
import { remote } from '@/services/remote'
import { selectTerminalAccess, useConnection } from '@/stores/connection'
import { useSettings } from '@/stores/settings'

/** O emulador é a maior parte do app. Só é carregado por quem abre esta aba. */
const TerminalView = lazy(() => import('./TerminalView').then((module) => ({ default: module.TerminalView })))

const FONT = { min: 9, max: 18 }
const END_TEXT: Record<TerminalEnd, string> = {
  exited: 'O shell terminou.',
  closed: 'Terminal encerrado.',
  idle: 'Encerrado após 30 minutos sem uso.',
  moved: 'O terminal foi aberto em outra janela deste aparelho.',
}

export function TerminalScreen() {
  const access = useConnection(selectTerminalAccess)
  const fontSize = useSettings((s) => s.terminalFontSize)
  const setFontSize = useSettings((s) => s.setTerminalFontSize)
  const isVisible = usePageVisible()
  const keyboardInset = useKeyboardInset()
  const [hasOpened, setHasOpened] = useState(false)
  const [isTyping, setIsTyping] = useState(false)
  const [isClosing, setIsClosing] = useState(false)
  const [message, setMessage] = useState<string | null>(null)

  // Uma queda não apaga a tela. Bloquear, sim: o que está nela pode ser sigiloso.
  if (access === 'ready' && !hasOpened) setHasOpened(true)
  if (access !== 'ready' && access !== 'waiting' && hasOpened) {
    setHasOpened(false)
    setMessage(null)
    setIsClosing(false)
    setIsTyping(false)
  }
  const isOpen = hasOpened && message === null

  const finish = useCallback((text: string) => {
    setMessage(text)
    setIsClosing(false)
    setIsTyping(false)
  }, [])
  const onEnded = useCallback((reason: TerminalEnd) => finish(END_TEXT[reason]), [finish])

  const toolStyle = 'pressable grid h-9 min-w-9 place-items-center rounded-full bg-surface px-2 disabled:text-muted'

  return (
    <div
      className="flex min-h-0 flex-1 flex-col"
      // O teclado do iOS cobre a página: o terminal encolhe para caber no que sobra.
      style={isTyping && keyboardInset > 0 ? { marginBottom: `max(0px, ${keyboardInset}px - var(--tab-bar))` } : undefined}
    >
      <div className={isTyping ? 'short:hidden' : ''}>
        <ScreenHeader title="Terminal">
          {isOpen ? (
            <div className="flex items-center gap-1.5">
              <button
                type="button"
                aria-label="Diminuir letra"
                disabled={fontSize <= FONT.min}
                onMouseDown={(event) => event.preventDefault()}
                onClick={() => setFontSize(fontSize - 1)}
                className={toolStyle}
              >
                <AArrowDown size={18} strokeWidth={1.75} aria-hidden />
              </button>
              <button
                type="button"
                aria-label="Aumentar letra"
                disabled={fontSize >= FONT.max}
                onMouseDown={(event) => event.preventDefault()}
                onClick={() => setFontSize(fontSize + 1)}
                className={toolStyle}
              >
                <AArrowUp size={18} strokeWidth={1.75} aria-hidden />
              </button>
              <button
                type="button"
                disabled={access !== 'ready'}
                onMouseDown={(event) => event.preventDefault()}
                onClick={() => setIsClosing((open) => !open)}
                className={`${toolStyle} px-3.5 text-[13px] font-medium`}
              >
                Encerrar
              </button>
            </div>
          ) : undefined}
        </ScreenHeader>
      </div>

      {isOpen && isClosing && (
        <div className="flex shrink-0 items-center gap-2 px-5 pt-2">
          <p className="flex-1 text-[14px] leading-snug text-muted">O que estiver rodando será interrompido.</p>
          <button type="button" onClick={() => setIsClosing(false)} className="pressable h-9 rounded-full bg-surface px-3.5 text-[13px] font-medium">
            Manter
          </button>
          <button type="button" onClick={() => remote.closeTerminal()} className="pressable h-9 rounded-full bg-danger px-3.5 text-[13px] font-semibold text-bg">
            Encerrar tudo
          </button>
        </div>
      )}
      {isOpen && access === 'waiting' && (
        <p role="status" className="px-5 pt-2 text-[14px] text-warn">Sem conexão. O que estava rodando continua no Mac.</p>
      )}

      {isOpen ? (
        <Suspense fallback={<p className="grid flex-1 place-items-center text-[15px] text-muted">Abrindo o terminal</p>}>
          <TerminalView
            isLive={access === 'ready' && isVisible}
            fontSize={fontSize}
            isTyping={isTyping}
            onTypingChange={setIsTyping}
            onEnded={onEnded}
            onProblem={finish}
          />
        </Suspense>
      ) : (
        <div className="space-y-2 px-4 pt-2">
          {!message && <ControlCard />}
          <p role="status" className="px-1 text-[14px] leading-snug text-muted">
            {message ?? (access === 'waiting' ? 'Sem conexão com o Mac.' : access)}
          </p>
          {message && (
            <button
              type="button"
              onClick={() => setMessage(null)}
              className="pressable h-12 w-full rounded-xl bg-raised text-[16px] font-semibold"
            >
              Abrir de novo
            </button>
          )}
        </div>
      )}
    </div>
  )
}
