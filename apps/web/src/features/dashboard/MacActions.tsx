import type { SystemAction } from '@remote-mac/protocol'
import { Lock, Minus, Moon, Plus, Sun } from 'lucide-react'
import { useState } from 'react'
import { Section } from '@/components/List'
import { remote } from '@/services/remote'
import { selectControlsKeyboard, useConnection } from '@/stores/connection'

const stepStyle = 'pressable grid size-11 place-items-center rounded-xl bg-raised'
const rowStyle = 'flex min-h-13 w-full items-center gap-3 px-4 text-left text-[15px] active:bg-raised'

/** Só aparece quando funciona: conectado, liberado e com a permissão de teclado. */
export function MacActions() {
  const isReady = useConnection(selectControlsKeyboard)
  const [isAsking, setIsAsking] = useState(false)
  const [message, setMessage] = useState<{ text: string; isProblem: boolean } | null>(null)
  if (!isReady) return null

  const act = async (action: SystemAction, success?: string) => {
    setMessage(null)
    setIsAsking(false)
    try {
      await remote.request({ type: 'system.act', payload: { action } }, 'done')
      if (success) setMessage({ text: success, isProblem: false })
    } catch (error) {
      setMessage({ text: error instanceof Error ? error.message : 'Não deu certo. Tente de novo.', isProblem: true })
    }
  }

  return (
    <div>
      <Section title="Ações">
        <div className="flex min-h-14 items-center gap-3 px-4 py-1.5 text-[15px]">
          <Sun size={18} strokeWidth={1.75} className="shrink-0 text-muted" aria-hidden />
          <span className="flex-1">Brilho da tela</span>
          <button type="button" aria-label="Diminuir o brilho" onClick={() => void act('brightnessDown')} className={stepStyle}>
            <Minus size={18} aria-hidden />
          </button>
          <button type="button" aria-label="Aumentar o brilho" onClick={() => void act('brightnessUp')} className={stepStyle}>
            <Plus size={18} aria-hidden />
          </button>
        </div>
        <button type="button" onClick={() => void act('lock', 'Tela do Mac bloqueada.')} className={rowStyle}>
          <Lock size={18} strokeWidth={1.75} className="shrink-0 text-muted" aria-hidden />
          Bloquear a tela do Mac
        </button>
        <div>
          <button type="button" aria-expanded={isAsking} onClick={() => setIsAsking(!isAsking)} className={rowStyle}>
            <Moon size={18} strokeWidth={1.75} className="shrink-0 text-muted" aria-hidden />
            Suspender o Mac
          </button>
          {isAsking && (
            <div className="px-4 pb-4">
              <p className="text-[14px] leading-snug text-muted">
                O iPhone não consegue acordar o Mac. Para voltar a usá-lo, alguém precisa mexer nele.
              </p>
              <div className="mt-3 flex gap-2">
                <button type="button" onClick={() => setIsAsking(false)} className="pressable h-11 flex-1 rounded-xl bg-raised text-[15px] font-medium">
                  Manter ligado
                </button>
                <button
                  type="button"
                  onClick={() => void act('sleep', 'O Mac vai dormir.')}
                  className="pressable h-11 flex-1 rounded-xl bg-danger text-[15px] font-semibold text-bg"
                >
                  Suspender
                </button>
              </div>
            </div>
          )}
        </div>
      </Section>
      {message && (
        <p role="status" className={`mt-2 px-1 text-[13px] leading-snug ${message.isProblem ? 'text-danger' : 'text-muted'}`}>
          {message.text}
        </p>
      )}
    </div>
  )
}
