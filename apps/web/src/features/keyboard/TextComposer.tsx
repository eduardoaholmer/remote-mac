import { MAX_TEXT_LENGTH, type Modifier } from '@remote-mac/protocol'
import { ArrowUp, Eye, EyeOff } from 'lucide-react'
import { useState, type ChangeEvent, type KeyboardEvent, type SubmitEvent } from 'react'
import { remote } from '@/services/remote'
import { MODIFIER_INFO } from './keys'

const NONE: Modifier[] = []

interface TextComposerProps {
  enabled: boolean
  /** Com um modificador ativo, a letra vira atalho em vez de texto. */
  held?: Modifier[]
  onKey: (key: string) => void
  onSent?: () => void
  autoFocus?: boolean
}

export function TextComposer({ enabled, held = NONE, onKey, onSent, autoFocus = false }: TextComposerProps) {
  const [draft, setDraft] = useState('')
  const [hidden, setHidden] = useState(false)

  const handleDraft = (event: ChangeEvent<HTMLInputElement>) => {
    const { value } = event.target
    const typed = [...value].at(-1)
    if (held.length > 0 && typed && value.length > draft.length) onKey(typed.toLowerCase())
    else setDraft(value)
  }

  const handleSubmit = (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault()
    if (!draft || !remote.typeText(draft)) return
    onSent?.()
    setDraft('')
  }

  /** Com o campo vazio, vale como Enter. O navegador não envia o formulário com o botão desativado. */
  const handleEnter = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key !== 'Enter' || draft || event.nativeEvent.isComposing) return
    event.preventDefault()
    onKey('return')
  }

  return (
    <form onSubmit={handleSubmit} className="flex items-center gap-1 rounded-2xl bg-surface p-1.5 pl-4">
      <input
        value={draft}
        onChange={handleDraft}
        onKeyDown={handleEnter}
        autoFocus={autoFocus}
        aria-label="Texto para o Mac"
        placeholder={
          held.length > 0 ? `Digite a tecla para ${held.map((m) => MODIFIER_INFO[m].symbol).join('')}` : 'Escreva um texto'
        }
        enterKeyHint="send"
        autoComplete="off"
        autoCorrect="off"
        autoCapitalize="none"
        spellCheck={false}
        maxLength={MAX_TEXT_LENGTH}
        className={`h-11 min-w-0 flex-1 bg-transparent text-[17px] outline-none placeholder:text-muted ${hidden && draft ? '[-webkit-text-security:disc]' : ''}`}
      />
      <button
        type="button"
        aria-label="Ocultar o que digito"
        aria-pressed={hidden}
        onMouseDown={(event) => event.preventDefault()}
        onClick={() => setHidden((value) => !value)}
        className="pressable grid size-11 shrink-0 place-items-center text-muted"
      >
        {hidden ? <EyeOff size={20} strokeWidth={1.75} /> : <Eye size={20} strokeWidth={1.75} />}
      </button>
      <button
        type="submit"
        aria-label="Enviar texto"
        disabled={!draft || !enabled}
        onMouseDown={(event) => event.preventDefault()}
        className="pressable grid size-11 shrink-0 place-items-center rounded-xl bg-accent text-bg disabled:bg-raised disabled:text-muted"
      >
        <ArrowUp size={20} strokeWidth={2.25} />
      </button>
    </form>
  )
}
