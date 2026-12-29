import { TabBar } from '@/components/TabBar'
import { AppsScreen } from '@/features/apps/AppsScreen'
import { DashboardScreen } from '@/features/dashboard/DashboardScreen'
import { FilesScreen } from '@/features/files/FilesScreen'
import { KeyboardScreen } from '@/features/keyboard/KeyboardScreen'
import { ScreenScreen } from '@/features/screen/ScreenScreen'
import { SettingsScreen } from '@/features/settings/SettingsScreen'
import { SoundScreen } from '@/features/sound/SoundScreen'
import { TerminalScreen } from '@/features/terminal/TerminalScreen'
import { TrackpadScreen } from '@/features/trackpad/TrackpadScreen'
import { useTab } from '@/hooks/useTab'

export function App() {
  const [place, setPlace] = useTab()
  const goHome = () => setPlace('inicio')
  return (
    <div className="flex h-full flex-col short:flex-row-reverse">
      <main className="flex min-h-0 min-w-0 flex-1 flex-col pt-[env(safe-area-inset-top)] short:pr-[env(safe-area-inset-right)]">
        <div key={place} className="animate-enter mx-auto flex min-h-0 w-full max-w-xl flex-1 flex-col short:max-w-none">
          {place === 'inicio' && <DashboardScreen onNavigate={setPlace} />}
          {place === 'tela' && <ScreenScreen />}
          {place === 'trackpad' && <TrackpadScreen />}
          {place === 'teclado' && <KeyboardScreen />}
          {place === 'terminal' && <TerminalScreen />}
          {place === 'ajustes' && <SettingsScreen />}
          {place === 'som' && <SoundScreen onBack={goHome} />}
          {place === 'apps' && <AppsScreen onBack={goHome} />}
          {place === 'arquivos' && <FilesScreen onBack={goHome} />}
        </div>
      </main>
      <TabBar current={place} onSelect={setPlace} />
    </div>
  )
}
