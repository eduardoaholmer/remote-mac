import type { AppInfo, RunningApps } from '@remote-mac/protocol'
import { Search, X } from 'lucide-react'
import { useEffect, useMemo, useState } from 'react'
import { AccessGate } from '@/components/AccessGate'
import { Section } from '@/components/List'
import { ScreenHeader } from '@/components/ScreenHeader'
import { usePageVisible } from '@/hooks/usePageVisible'
import { remote } from '@/services/remote'
import { selectAppsAccess, useConnection } from '@/stores/connection'
import { AppIcon } from './AppIcon'
import { matches } from './search'

/** O Mac não deixa encerrar o Finder. */
const FINDER = 'com.apple.finder'
const byName = (a: AppInfo, b: AppInfo) => a.name.localeCompare(b.name, 'pt-BR')
const describe = (error: unknown) => (error instanceof Error ? error.message : 'Não deu certo. Tente de novo.')

export function AppsScreen({ onBack }: { onBack: () => void }) {
  const access = useConnection(selectAppsAccess)
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <ScreenHeader title="Aplicativos" onBack={onBack} />
      <AccessGate access={access}>
        <AppList isLive={access === 'ready'} />
      </AccessGate>
    </div>
  )
}

function AppList({ isLive }: { isLive: boolean }) {
  const isVisible = usePageVisible()
  const [running, setRunning] = useState<RunningApps | null>(null)
  const [installed, setInstalled] = useState<AppInfo[] | null>(null)
  const [query, setQuery] = useState('')
  const [closing, setClosing] = useState<string | null>(null)
  const [busy, setBusy] = useState<string | null>(null)
  const [problem, setProblem] = useState<string | null>(null)

  useEffect(() => (isLive && isVisible ? remote.watchApps(setRunning) : undefined), [isLive, isVisible])
  useEffect(() => {
    if (!isLive || installed) return
    let isActive = true
    remote.request({ type: 'apps.list', payload: {} }, 'apps.installed').then(
      ({ apps }) => isActive && setInstalled(apps.toSorted(byName)),
      (error: unknown) => isActive && setProblem(describe(error)),
    )
    return () => {
      isActive = false
    }
  }, [isLive, installed])

  const open = useMemo(() => (running?.apps ?? []).toSorted(byName), [running])
  const others = useMemo(() => {
    const openIds = new Set(open.map(({ id }) => id))
    return (installed ?? []).filter(({ id }) => !openIds.has(id))
  }, [installed, open])
  const shownOpen = open.filter(({ name }) => matches(name, query))
  const shownOthers = others.filter(({ name }) => matches(name, query))

  const run = async (type: 'apps.open' | 'apps.quit', id: string) => {
    setProblem(null)
    setClosing(null)
    setBusy(id)
    try {
      await remote.request({ type, payload: { id } }, 'done')
    } catch (error) {
      setProblem(describe(error))
    }
    setBusy(null)
  }

  return (
    <div className="flex-1 space-y-7 overflow-y-auto overscroll-contain px-5 pt-3 pb-8">
      <label className="flex h-11 items-center gap-2.5 rounded-xl bg-surface px-3.5">
        <Search size={18} className="shrink-0 text-muted" aria-hidden />
        <input
          type="search"
          aria-label="Buscar aplicativo"
          placeholder="Buscar"
          value={query}
          autoCapitalize="none"
          autoCorrect="off"
          onChange={(event) => setQuery(event.target.value)}
          className="min-w-0 flex-1 appearance-none bg-transparent text-[16px] outline-none placeholder:text-muted"
        />
      </label>
      {problem && (
        <p role="alert" className="px-1 text-[14px] leading-snug text-danger">
          {problem}
        </p>
      )}

      {shownOpen.length > 0 && (
        <Section title="Abertos">
          {shownOpen.map(({ id, name }) => (
            <div key={id}>
              <div className="flex items-center">
                <AppButton id={id} name={name} note={busy === id ? 'Aguarde' : id === running?.activeId ? 'Na frente' : undefined} disabled={!isLive} onClick={() => void run('apps.open', id)} />
                {id !== FINDER && (
                  <button
                    type="button"
                    aria-label={`Fechar ${name}`}
                    aria-expanded={closing === id}
                    disabled={!isLive || busy === id}
                    onClick={() => setClosing(closing === id ? null : id)}
                    className="pressable grid size-14 shrink-0 place-items-center text-muted"
                  >
                    <X size={20} aria-hidden />
                  </button>
                )}
              </div>
              {closing === id && (
                <div className="flex items-center gap-2 px-4 pb-3">
                  <p className="flex-1 text-[14px] text-muted">Fechar {name}?</p>
                  <button type="button" onClick={() => setClosing(null)} className="pressable h-11 rounded-xl bg-raised px-4 text-[14px] font-medium">
                    Manter
                  </button>
                  <button type="button" onClick={() => void run('apps.quit', id)} className="pressable h-11 rounded-xl bg-danger px-4 text-[14px] font-semibold text-bg">
                    Fechar
                  </button>
                </div>
              )}
            </div>
          ))}
        </Section>
      )}

      {shownOthers.length > 0 && (
        <Section title="Todos">
          {shownOthers.map(({ id, name }) => (
            <AppButton key={id} id={id} name={name} note={busy === id ? 'Abrindo' : undefined} disabled={!isLive} onClick={() => void run('apps.open', id)} />
          ))}
        </Section>
      )}

      {!installed && !problem && <p className="text-center text-[15px] text-muted">Lendo os aplicativos</p>}
      {installed && shownOpen.length + shownOthers.length === 0 && (
        <p className="text-center text-[15px] text-muted">Nenhum aplicativo com esse nome.</p>
      )}
    </div>
  )
}

interface AppButtonProps {
  id: string
  name: string
  note: string | undefined
  disabled: boolean
  onClick: () => void
}

function AppButton({ id, name, note, disabled, onClick }: AppButtonProps) {
  return (
    <button
      type="button"
      disabled={disabled}
      onClick={onClick}
      className="flex min-h-14 w-full min-w-0 flex-1 items-center gap-3 px-4 text-left text-[15px] active:bg-raised"
    >
      <AppIcon id={id} />
      <span className="min-w-0 flex-1 truncate">{name}</span>
      {note && <span className="shrink-0 text-[14px] text-muted">{note}</span>}
    </button>
  )
}
