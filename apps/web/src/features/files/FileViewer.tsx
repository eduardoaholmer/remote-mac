import { Share } from 'lucide-react'
import { useEffect, useState } from 'react'
import { formatSize, previewOf } from './format'

/** Já está no iPhone, só na memória. `url` vale até sair da tela. */
export interface OpenedFile {
  file: File
  url: string
}

export function FileViewer({ file, url }: OpenedFile) {
  const [text, setText] = useState<string | null>(null)
  const [cannotShow, setCannotShow] = useState(false)
  const [problem, setProblem] = useState<string | null>(null)
  const preview = cannotShow ? null : previewOf(file)

  useEffect(() => {
    if (preview !== 'text') return
    let isActive = true
    void file.text().then((content) => isActive && setText(content))
    return () => {
      isActive = false
    }
  }, [file, preview])

  const canShare = typeof navigator.canShare === 'function' && navigator.canShare({ files: [file] })
  const share = async () => {
    setProblem(null)
    try {
      await navigator.share({ files: [file] })
    } catch (error) {
      // Fechar a folha de compartilhamento também cai aqui.
      if (!(error instanceof DOMException && error.name === 'AbortError')) setProblem('O iPhone não aceitou compartilhar este arquivo.')
    }
  }

  const actionStyle = 'pressable flex h-12 w-full items-center justify-center gap-2 rounded-xl bg-accent text-[16px] font-semibold text-bg'
  const giveUp = () => setCannotShow(true)

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="flex min-h-0 flex-1 flex-col overflow-auto overscroll-contain px-5 pt-3">
        {preview === 'image' && <img src={url} alt={file.name} onError={giveUp} className="m-auto max-w-full rounded-lg" />}
        {preview === 'video' && <video src={url} controls playsInline onError={giveUp} className="m-auto max-h-full max-w-full rounded-lg" />}
        {preview === 'audio' && <audio src={url} controls onError={giveUp} className="m-auto w-full" />}
        {preview === 'text' && <pre className="font-mono text-[13px] leading-relaxed whitespace-pre-wrap wrap-anywhere select-text">{text}</pre>}
        {!preview && (
          <p className="m-auto max-w-72 text-center text-[15px] leading-snug text-muted">
            Este tipo não abre aqui dentro. Toque no botão abaixo para salvar no iPhone ou abrir em outro app.
          </p>
        )}
      </div>
      <div className="shrink-0 px-5 pt-3 pb-4">
        <p className="mb-2 text-center text-[13px] text-muted">{formatSize(file.size)}</p>
        {problem && <p role="alert" className="mb-2 text-center text-[14px] text-danger">{problem}</p>}
        {canShare ? (
          <button type="button" onClick={() => void share()} className={actionStyle}>
            <Share size={18} aria-hidden />
            Salvar ou abrir em outro app
          </button>
        ) : (
          <a href={url} download={file.name} className={actionStyle}>
            Baixar
          </a>
        )}
      </div>
    </div>
  )
}
