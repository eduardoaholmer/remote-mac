import { Row, Section } from '@/components/List'
import { ScreenHeader } from '@/components/ScreenHeader'
import { useInstallStatus, type OfflineStatus } from '@/hooks/useInstallStatus'
import { remote } from '@/services/remote'
import { useConnection } from '@/stores/connection'
import { useSettings } from '@/stores/settings'
import { Slider, Toggle } from './controls'

const OFFLINE_LABEL: Record<OfflineStatus, string> = {
  ready: 'Ativo',
  pending: 'Preparando',
  'needs-https': 'Precisa de HTTPS',
  unsupported: 'Indisponível',
}

const times = (value: number) => `${value.toLocaleString('pt-BR', { minimumFractionDigits: 1 })}×`
const percent = (value: number) => (value === 0 ? 'Desligada' : `${Math.round(value * 100)}%`)

export function SettingsScreen() {
  const trackpad = useSettings((s) => s.trackpad)
  const update = useSettings((s) => s.updateTrackpad)
  const reset = useSettings((s) => s.resetTrackpad)
  const credentials = useConnection((s) => s.credentials)
  const { installed, offline } = useInstallStatus()

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <ScreenHeader title="Ajustes" />
      <div className="flex-1 space-y-7 overflow-y-auto overscroll-contain px-5 pt-3 pb-8">
        <Section
          title="Seu Mac"
          note={
            credentials
              ? 'Esquecer apaga o acesso deste iPhone. Para bloqueá-lo também no Mac, remova-o no menu do Remote Mac.'
              : 'Pareie na aba Início.'
          }
        >
          <Row label="Pareado com" value={credentials?.macName ?? 'Nenhum'} />
          {credentials && (
            <button
              type="button"
              onClick={() => remote.forget()}
              className="min-h-13 w-full px-4 text-left text-[15px] text-danger active:bg-raised"
            >
              Esquecer este Mac
            </button>
          )}
        </Section>

        <Section title="Trackpad">
          <Slider
            label="Sensibilidade"
            value={trackpad.sensitivity}
            min={0.4}
            max={3}
            step={0.1}
            format={times}
            onChange={(sensitivity) => update({ sensitivity })}
          />
          <Slider
            label="Aceleração do cursor"
            value={trackpad.acceleration}
            min={0}
            max={1}
            step={0.05}
            format={percent}
            onChange={(acceleration) => update({ acceleration })}
          />
          <Slider
            label="Velocidade da rolagem"
            value={trackpad.scrollSpeed}
            min={0.2}
            max={3}
            step={0.1}
            format={times}
            onChange={(scrollSpeed) => update({ scrollSpeed })}
          />
          <Toggle
            label="Tocar para clicar"
            checked={trackpad.tapToClick}
            onChange={(tapToClick) => update({ tapToClick })}
          />
          <Toggle
            label="Rolagem natural"
            checked={trackpad.naturalScroll}
            onChange={(naturalScroll) => update({ naturalScroll })}
          />
          <button type="button" onClick={reset} className="min-h-13 w-full px-4 text-left text-[15px] active:bg-raised">
            Restaurar valores padrão
          </button>
        </Section>

        <Section
          title="Aplicativo"
          note={
            installed
              ? undefined
              : 'Para instalar, abra o menu Compartilhar do Safari e escolha Adicionar à Tela de Início.'
          }
        >
          <Row label="Instalado na Tela de Início" value={installed ? 'Sim' : 'Não'} />
          <Row label="Uso sem internet" value={OFFLINE_LABEL[offline]} />
          <Row label="Versão" value={__APP_VERSION__} />
        </Section>
      </div>
    </div>
  )
}
