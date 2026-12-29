import {
  Accessibility,
  AppWindow,
  BatteryMedium,
  Clock,
  Folder,
  History,
  ScreenShare,
  Volume2,
  Wifi,
  type LucideIcon,
} from 'lucide-react'
import { Row, Section } from '@/components/List'
import { StatusPill } from '@/components/StatusPill'
import { useNow } from '@/hooks/useNow'
import type { Page } from '@/hooks/useTab'
import { ControlCard } from '@/features/control/ControlCard'
import { remote } from '@/services/remote'
import { selectStatus, useConnection } from '@/stores/connection'
import { STATUS_INFO } from '@/types/connection'
import { formatBattery, formatLastConnection, formatPermission, formatUptime, formatWifi } from './format'
import { MacActions } from './MacActions'
import { MacIllustration } from './MacIllustration'
import { PairingCard } from './PairingCard'

const PAGES: { label: string; page: Page; icon: LucideIcon }[] = [
  { label: 'Som', page: 'som', icon: Volume2 },
  { label: 'Aplicativos', page: 'apps', icon: AppWindow },
  { label: 'Arquivos', page: 'arquivos', icon: Folder },
]

export function DashboardScreen({ onNavigate }: { onNavigate: (page: Page) => void }) {
  const status = useConnection(selectStatus)
  const { credentials, system, problem, link } = useConnection()
  const now = useNow()

  return (
    <div className="flex-1 overflow-y-auto overscroll-contain px-5 pb-8">
      <div className="flex min-h-14 items-center justify-between pt-2">
        <p className="text-[15px] font-semibold tracking-tight">Remote Mac</p>
        <StatusPill />
      </div>

      <div className="flex flex-col items-center pt-5 pb-7 text-center">
        <MacIllustration status={status} />
        <h1 className="mt-5 max-w-full text-[30px] leading-tight font-semibold tracking-tight wrap-anywhere">
          {credentials?.macName ?? 'Seu Mac'}
        </h1>
        <p className="mt-1 text-[15px] text-muted">{problem ?? STATUS_INFO[status].description}</p>
        {credentials && link === 'error' && (
          <button
            type="button"
            onClick={() => remote.connect()}
            className="pressable mt-4 h-11 rounded-xl bg-raised px-5 text-[15px] font-medium"
          >
            Tentar agora
          </button>
        )}
      </div>

      {!credentials && (
        <div className="mb-7">
          <PairingCard />
        </div>
      )}

      <div className="mb-7 empty:hidden">
        <ControlCard />
      </div>

      <div className="grid grid-cols-3 gap-2.5">
        {PAGES.map(({ label, page, icon: Icon }) => (
          <button
            key={page}
            type="button"
            onClick={() => onNavigate(page)}
            className="pressable flex h-22 flex-col justify-between rounded-2xl bg-surface p-3.5 text-left text-[14px] font-medium active:bg-raised"
          >
            <Icon size={20} strokeWidth={1.75} aria-hidden />
            {label}
          </button>
        ))}
      </div>

      <div className="mt-7 space-y-7">
        <Section title="Informações do Mac" note={system && link !== 'connected' ? 'Dados da última conexão.' : undefined}>
          <Row icon={BatteryMedium} label="Bateria" value={formatBattery(system)} />
          <Row icon={Wifi} label="Wi-Fi" value={formatWifi(system)} />
          <Row icon={Clock} label="Tempo de atividade" value={formatUptime(system)} />
          <Row icon={History} label="Última conexão" value={formatLastConnection(credentials?.lastConnectedAt, now)} />
        </Section>

        <MacActions />

        <Section title="Permissões no Mac">
          <Row icon={Accessibility} label="Controlar o Mac" value={formatPermission(system?.permissions.accessibility)} />
          <Row icon={ScreenShare} label="Gravação de Tela" value={formatPermission(system?.permissions.screenRecording)} />
        </Section>
      </div>
    </div>
  )
}
