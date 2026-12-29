import { House, Keyboard, Monitor, MousePointer2, SlidersHorizontal, SquareTerminal, type LucideIcon } from 'lucide-react'
import { TABS, type Place, type Tab } from '@/hooks/useTab'

const TAB_INFO: Record<Tab, { label: string; icon: LucideIcon }> = {
  inicio: { label: 'Início', icon: House },
  tela: { label: 'Tela', icon: Monitor },
  trackpad: { label: 'Trackpad', icon: MousePointer2 },
  teclado: { label: 'Teclado', icon: Keyboard },
  terminal: { label: 'Terminal', icon: SquareTerminal },
  ajustes: { label: 'Ajustes', icon: SlidersHorizontal },
}

export function TabBar({ current, onSelect }: { current: Place; onSelect: (tab: Tab) => void }) {
  const currentTab = TABS.find((tab) => tab === current) ?? 'inicio'
  return (
    <nav
      aria-label="Principal"
      className="shrink-0 border-t border-line pb-[max(env(safe-area-inset-bottom),6px)] short:border-t-0 short:border-r short:pb-0 short:pl-[env(safe-area-inset-left)]"
    >
      <ul className="mx-auto flex max-w-xl px-2 short:h-full short:flex-col short:justify-center short:px-1">
        {TABS.map((tab) => {
          const { label, icon: Icon } = TAB_INFO[tab]
          const active = tab === currentTab
          return (
            <li key={tab} className="flex-1 short:flex-none">
              <button
                type="button"
                onClick={() => onSelect(tab)}
                aria-current={active ? 'page' : undefined}
                className={`pressable flex h-14 w-full short:h-13 flex-col items-center justify-center gap-1 text-[11px] font-medium short:w-18 ${
                  active ? 'text-ink' : 'text-muted'
                }`}
              >
                <Icon size={22} strokeWidth={active ? 2.25 : 1.75} aria-hidden />
                {label}
              </button>
            </li>
          )
        })}
      </ul>
    </nav>
  )
}
