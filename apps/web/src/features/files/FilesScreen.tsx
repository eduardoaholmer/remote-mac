import type { AppInfo, FileEntry, FileListing } from '@remote-mac/protocol'
import { ChevronRight, Cloud, File as FileIcon, Folder, Package } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { AccessGate } from '@/components/AccessGate'
import { ScreenHeader } from '@/components/ScreenHeader'
import { remote } from '@/services/remote'
import type { Download } from '@/services/remoteClient'
import { selectFilesAccess, useConnection } from '@/stores/connection'
import { FileViewer, type OpenedFile } from './FileViewer'
import { formatDate, formatSize } from './format'

interface Location {
  folder: AppInfo
  path: string[]
}

const describe = (error: unknown) => (error instanceof Error ? error.message : 'Não deu certo. Tente de novo.')

export function FilesScreen({ onBack }: { onBack: () => void }) {
  const access = useConnection(selectFilesAccess)
  const [location, setLocation] = useState<Location | null>(null)
  const [opened, setOpened] = useState<OpenedFile | null>(null)
  useEffect(() => (opened ? () => URL.revokeObjectURL(opened.url) : undefined), [opened])

  // Bloqueou ou perdeu a permissão: nada do Mac continua na tela.
  if (access !== 'ready' && access !== 'waiting' && (location || opened)) {
    setLocation(null)
    setOpened(null)
  }

  const goBack = () => {
    if (opened) setOpened(null)
    else if (!location) onBack()
    else setLocation(location.path.length > 0 ? { ...location, path: location.path.slice(0, -1) } : null)
  }
  const title = opened?.file.name ?? location?.path.at(-1) ?? location?.folder.name ?? 'Arquivos'

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <ScreenHeader title={title} onBack={goBack} />
      <AccessGate access={access}>
        {opened && <FileViewer {...opened} />}
        {!opened && !location && <Folders isLive={access === 'ready'} onOpen={(folder) => setLocation({ folder, path: [] })} />}
        {!opened && location && (
          <Entries
            key={[location.folder.id, ...location.path].join('/')}
            isLive={access === 'ready'}
            location={location}
            onEnter={(name) => setLocation({ ...location, path: [...location.path, name] })}
            onFile={(file) => setOpened({ file, url: URL.createObjectURL(file) })}
          />
        )}
      </AccessGate>
    </div>
  )
}

const rowStyle = 'flex min-h-14 w-full items-center gap-3 px-4 py-2 text-left text-[15px] active:bg-raised disabled:text-muted'
const listStyle = 'divide-y divide-line overflow-hidden rounded-2xl bg-surface'

function Notice({ text, onRetry }: { text: string; onRetry?: () => void }) {
  return (
    <div className="grid flex-1 place-content-center justify-items-center gap-4 px-8 text-center">
      <p role="status" className="text-[15px] leading-snug text-muted">
        {text}
      </p>
      {onRetry && (
        <button type="button" onClick={onRetry} className="pressable h-11 rounded-xl bg-raised px-5 text-[15px] font-medium">
          Tentar de novo
        </button>
      )}
    </div>
  )
}

/** Busca ao abrir, ao voltar a conexão e a cada nova tentativa. */
function useAnswer<T>(isLive: boolean, load: () => Promise<T>) {
  const [answer, setAnswer] = useState<T | null>(null)
  const [problem, setProblem] = useState<string | null>(null)
  const [attempt, setAttempt] = useState(0)
  const latest = useRef(load)
  useEffect(() => {
    latest.current = load
  })
  useEffect(() => {
    if (!isLive) return
    let isActive = true
    latest.current().then(
      (value) => {
        if (!isActive) return
        setAnswer(value)
        setProblem(null)
      },
      (error: unknown) => isActive && setProblem(describe(error)),
    )
    return () => {
      isActive = false
    }
  }, [isLive, attempt])
  const retry = () => {
    setProblem(null)
    setAttempt((count) => count + 1)
  }
  return { answer, problem, retry }
}

function Folders({ isLive, onOpen }: { isLive: boolean; onOpen: (folder: AppInfo) => void }) {
  const { answer, problem, retry } = useAnswer(isLive, () => remote.request({ type: 'files.folders', payload: {} }, 'files.folders'))
  if (problem) return <Notice text={problem} onRetry={retry} />
  if (!answer) return <Notice text="Lendo as pastas" />
  if (answer.folders.length === 0) return <Notice text="Nenhuma pasta liberada. No Mac, escolha quais mostrar no menu do Remote Mac." />
  return (
    <div className="flex-1 overflow-y-auto overscroll-contain px-5 pt-3 pb-8">
      <div className={listStyle}>
        {answer.folders.map((folder) => (
          <button key={folder.id} type="button" disabled={!isLive} onClick={() => onOpen(folder)} className={rowStyle}>
            <Folder size={22} strokeWidth={1.75} className="shrink-0" aria-hidden />
            <span className="min-w-0 flex-1 truncate">{folder.name}</span>
            <ChevronRight size={18} className="shrink-0 text-muted" aria-hidden />
          </button>
        ))}
      </div>
      <p className="mt-2 px-1 text-[13px] leading-snug text-muted">
        Só para ver e copiar. Você escolhe estas pastas no menu do Remote Mac, no Mac.
      </p>
    </div>
  )
}

interface EntriesProps {
  isLive: boolean
  location: Location
  onEnter: (name: string) => void
  onFile: (file: File) => void
}

function Entries({ isLive, location, onEnter, onFile }: EntriesProps) {
  const pathTo = (name?: string) => [...location.path, ...(name === undefined ? [] : [name])].join('/')
  const { answer, problem, retry } = useAnswer<FileListing>(isLive, () =>
    remote.request({ type: 'files.list', payload: { folder: location.folder.id, path: pathTo() } }, 'files.entries'),
  )
  const [loading, setLoading] = useState<{ entry: FileEntry; fraction: number } | null>(null)
  const [failure, setFailure] = useState<string | null>(null)
  const download = useRef<Download | null>(null)
  useEffect(
    () => () => {
      download.current?.cancel()
      download.current = null
    },
    [],
  )

  const fetchFile = async (entry: FileEntry) => {
    setFailure(null)
    setLoading({ entry, fraction: 0 })
    const current = remote.download(location.folder.id, pathTo(entry.name), (fraction) => setLoading({ entry, fraction }))
    download.current = current
    try {
      const file = await current.file
      if (download.current === current) onFile(file)
    } catch (error) {
      // Cancelar troca ou limpa o pedido atual antes de falhar.
      if (download.current === current) setFailure(describe(error))
    }
    if (download.current === current) {
      download.current = null
      setLoading(null)
    }
  }
  const cancel = () => {
    const current = download.current
    download.current = null
    current?.cancel()
    setLoading(null)
  }

  if (problem && !answer) return <Notice text={problem} onRetry={retry} />
  if (!answer) return <Notice text="Lendo a pasta" />
  if (answer.entries.length === 0) return <Notice text="Esta pasta está vazia." />

  return (
    <>
      <div className="flex-1 overflow-y-auto overscroll-contain px-5 pt-3 pb-8">
        <div className={listStyle}>
          {answer.entries.map((entry) => (
            <EntryRow
              key={entry.name}
              entry={entry}
              disabled={!isLive || loading !== null || entry.kind === 'package'}
              onOpen={() => (entry.kind === 'folder' ? onEnter(entry.name) : void fetchFile(entry))}
            />
          ))}
        </div>
        {answer.isPartial && <p className="mt-2 px-1 text-[13px] text-muted">Mostrando os primeiros {answer.entries.length} itens.</p>}
      </div>
      {failure && (
        <p role="alert" className="shrink-0 border-t border-line px-5 py-3 text-[14px] leading-snug text-danger">
          {failure}
        </p>
      )}
      {loading && (
        <div className="shrink-0 border-t border-line px-5 py-3">
          <div className="flex items-center gap-3">
            <p role="status" className="min-w-0 flex-1 truncate text-[14px]">
              {loading.entry.inCloud && loading.fraction === 0 ? 'O Mac está baixando do iCloud' : `Trazendo ${loading.entry.name}`}
            </p>
            <button type="button" onClick={cancel} className="pressable h-11 shrink-0 rounded-xl bg-raised px-4 text-[14px] font-medium">
              Cancelar
            </button>
          </div>
          <div
            role="progressbar"
            aria-label="Progresso"
            aria-valuenow={Math.round(loading.fraction * 100)}
            className="mt-2.5 h-1 overflow-hidden rounded-full bg-raised"
          >
            <div className="h-full origin-left bg-accent" style={{ transform: `scaleX(${loading.fraction})` }} />
          </div>
        </div>
      )}
    </>
  )
}

function EntryRow({ entry, disabled, onOpen }: { entry: FileEntry; disabled: boolean; onOpen: () => void }) {
  const Icon = entry.kind === 'folder' ? Folder : entry.kind === 'package' ? Package : FileIcon
  return (
    <button type="button" disabled={disabled} onClick={onOpen} className={rowStyle}>
      <Icon size={22} strokeWidth={1.75} className={`shrink-0 ${entry.kind === 'folder' ? '' : 'text-muted'}`} aria-hidden />
      <span className="min-w-0 flex-1">
        <span className="block truncate">{entry.name}</span>
        {entry.kind === 'file' && (
          <span className="block text-[13px] text-muted">
            {formatSize(entry.size)}, {formatDate(entry.modified)}
          </span>
        )}
      </span>
      {entry.inCloud && <Cloud size={16} className="shrink-0 text-muted" aria-label="No iCloud" />}
      {entry.kind === 'folder' && <ChevronRight size={18} className="shrink-0 text-muted" aria-hidden />}
    </button>
  )
}
