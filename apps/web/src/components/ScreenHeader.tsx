import { ChevronLeft } from 'lucide-react'
import type { ReactNode } from 'react'
import { StatusPill } from './StatusPill'

interface Props {
  title: string
  onBack?: () => void
  children?: ReactNode
}

export function ScreenHeader({ title, onBack, children }: Props) {
  return (
    <header className="flex min-h-14 shrink-0 items-center justify-between gap-3 px-5 pt-2 short:min-h-11 short:pt-0">
      <div className="flex min-w-0 items-center">
        {onBack && (
          <button type="button" aria-label="Voltar" onClick={onBack} className="pressable -ml-3 grid size-11 shrink-0 place-items-center">
            <ChevronLeft size={26} strokeWidth={2} aria-hidden />
          </button>
        )}
        <h1 className="truncate text-[22px] font-semibold tracking-tight">{title}</h1>
      </div>
      {children ?? <StatusPill />}
    </header>
  )
}
