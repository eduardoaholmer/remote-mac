/** Texto que nunca sai do campo: com ele vazio, o iOS não avisa quando se apaga. */
const FILLER = '\u200b\u200b'

export interface FieldEvents {
  onText: (text: string) => void
  onPaste: (text: string) => void
}

/**
 * Liga o teclado do iPhone ao terminal. O campo não guarda nada: cada edição vira o que um
 * terminal receberia de um teclado, e o eco vem do Mac.
 */
export function connectField(field: HTMLTextAreaElement, { onText, onPaste }: FieldEvents): () => void {
  let composing = false
  const reset = () => {
    field.value = FILLER
    field.setSelectionRange(FILLER.length, FILLER.length)
  }

  const beforeInput = (event: InputEvent) => {
    // Acentos compostos chegam prontos no fim.
    if (composing || event.inputType === 'insertCompositionText') return
    event.preventDefault()
    const text = event.data ?? event.dataTransfer?.getData('text/plain') ?? ''
    switch (event.inputType) {
      case 'insertLineBreak':
      case 'insertParagraph':
        return onText('\r')
      case 'deleteContentBackward':
        return onText('\u007f')
      case 'deleteWordBackward':
        return onText('\u0017')
      case 'deleteSoftLineBackward':
      case 'deleteHardLineBackward':
        return onText('\u0015')
      case 'insertFromPaste':
      case 'insertFromDrop':
        if (text) onPaste(text)
        return
      default:
        if (event.inputType.startsWith('insert') && text) onText(text)
    }
  }
  const compositionStart = () => {
    composing = true
  }
  const compositionEnd = (event: CompositionEvent) => {
    composing = false
    if (event.data) onText(event.data)
    // O navegador ainda vai escrever no campo depois deste evento.
    window.setTimeout(reset)
  }

  reset()
  field.addEventListener('beforeinput', beforeInput)
  field.addEventListener('compositionstart', compositionStart)
  field.addEventListener('compositionend', compositionEnd)
  field.addEventListener('focus', reset)
  return () => {
    field.removeEventListener('beforeinput', beforeInput)
    field.removeEventListener('compositionstart', compositionStart)
    field.removeEventListener('compositionend', compositionEnd)
    field.removeEventListener('focus', reset)
  }
}
