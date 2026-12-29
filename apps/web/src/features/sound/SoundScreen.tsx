import type { SoundState } from '@remote-mac/protocol'
import { Pause, Play, SkipBack, SkipForward, Volume2, VolumeX } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { AccessGate } from '@/components/AccessGate'
import { ScreenHeader } from '@/components/ScreenHeader'
import { Slider } from '@/features/settings/controls'
import { usePageVisible } from '@/hooks/usePageVisible'
import { remote } from '@/services/remote'
import { selectSoundAccess, useConnection } from '@/stores/connection'

/** Depois de soltar o controle, ainda chegam respostas de valores antigos. */
const SETTLE_MS = 600
const percent = (value: number) => `${Math.round(value * 100)}%`

export function SoundScreen({ onBack }: { onBack: () => void }) {
  const access = useConnection(selectSoundAccess)
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <ScreenHeader title="Som" onBack={onBack} />
      <AccessGate access={access}>
        <SoundControls isLive={access === 'ready'} />
      </AccessGate>
    </div>
  )
}

function SoundControls({ isLive }: { isLive: boolean }) {
  const isVisible = usePageVisible()
  const canPressKeys = useConnection((s) => s.system?.permissions.accessibility === true)
  const [sound, setSound] = useState<SoundState | null>(null)
  const [draft, setDraft] = useState<number | null>(null)
  const settle = useRef<number | undefined>(undefined)

  useEffect(() => (isLive && isVisible ? remote.watchSound(setSound) : undefined), [isLive, isVisible])
  useEffect(() => () => window.clearTimeout(settle.current), [])

  if (!sound) return <p className="grid flex-1 place-items-center text-[15px] text-muted">Lendo o som do Mac</p>

  const { volume, isMuted, output, media } = sound
  const changeVolume = (level: number) => {
    setDraft(level)
    remote.setVolume(level)
    window.clearTimeout(settle.current)
    settle.current = window.setTimeout(() => setDraft(null), SETTLE_MS)
  }

  return (
    <div className="flex-1 space-y-4 overflow-y-auto overscroll-contain px-5 pt-3 pb-8">
      <section aria-label="Volume" className="rounded-2xl bg-surface pt-1 pb-3">
        {volume === undefined ? (
          <p className="px-4 pt-3 text-[15px] leading-snug text-muted">
            {output ?? 'Esta saída de som'} não deixa o Mac mudar o volume. Use o controle do próprio aparelho.
          </p>
        ) : (
          <Slider label="Volume" value={draft ?? volume} min={0} max={1} step={0.01} format={percent} onChange={changeVolume} />
        )}
        <div className="flex min-h-11 items-center justify-between gap-3 px-4 pt-1">
          <span className="min-w-0 truncate text-[14px] text-muted">{output}</span>
          {isMuted !== undefined && (
            <button
              type="button"
              aria-pressed={isMuted}
              disabled={!isLive}
              onClick={() => remote.setMuted(!isMuted)}
              className={`pressable flex h-11 shrink-0 items-center gap-2 rounded-xl px-4 text-[15px] font-medium ${isMuted ? 'bg-ink text-bg' : 'bg-raised'}`}
            >
              {isMuted ? <VolumeX size={18} aria-hidden /> : <Volume2 size={18} aria-hidden />}
              {isMuted ? 'Mudo' : 'Silenciar'}
            </button>
          )}
        </div>
      </section>

      <section aria-label="Música" className="rounded-2xl bg-surface p-4">
        {media ? (
          <div className="text-center">
            <p className="text-[17px] font-semibold wrap-anywhere">{media.title}</p>
            <p className="mt-0.5 text-[14px] text-muted wrap-anywhere">{[media.artist, media.app].filter(Boolean).join(', ')}</p>
          </div>
        ) : (
          <p className="text-center text-[14px] leading-snug text-muted">
            O nome da faixa aparece quando o Música ou o Spotify trocam de faixa. Outros apps não informam.
          </p>
        )}
        <div className="mt-4 flex items-center justify-center gap-5">
          <button type="button" aria-label="Faixa anterior" disabled={!isLive || !canPressKeys} onClick={() => remote.pressMedia('previous')} className="pressable grid size-14 place-items-center rounded-full bg-raised disabled:text-muted">
            <SkipBack size={22} fill="currentColor" aria-hidden />
          </button>
          <button type="button" aria-label="Tocar ou pausar" disabled={!isLive || !canPressKeys} onClick={() => remote.pressMedia('playPause')} className="pressable grid size-18 place-items-center rounded-full bg-accent text-bg disabled:bg-raised disabled:text-muted">
            <PlayPauseIcon isPlaying={media?.isPlaying} />
          </button>
          <button type="button" aria-label="Próxima faixa" disabled={!isLive || !canPressKeys} onClick={() => remote.pressMedia('next')} className="pressable grid size-14 place-items-center rounded-full bg-raised disabled:text-muted">
            <SkipForward size={22} fill="currentColor" aria-hidden />
          </button>
        </div>
        {!canPressKeys && (
          <p className="mt-3 text-center text-[14px] leading-snug text-warn">
            Para usar estes botões, libere o controle do Mac no menu do Remote Mac.
          </p>
        )}
      </section>
    </div>
  )
}

/** Sem saber se algo toca, mostra os dois: o Mac alterna. */
function PlayPauseIcon({ isPlaying }: { isPlaying: boolean | undefined }) {
  if (isPlaying === true) return <Pause size={28} fill="currentColor" aria-hidden />
  if (isPlaying === false) return <Play size={28} fill="currentColor" aria-hidden />
  return (
    <span className="flex" aria-hidden>
      <Play size={20} fill="currentColor" />
      <Pause size={20} fill="currentColor" />
    </span>
  )
}
