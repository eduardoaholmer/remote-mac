import { selectStatus, useConnection } from '@/stores/connection'
import { STATUS_INFO, type StatusTone } from '@/types/connection'

const DOT: Record<StatusTone, string> = {
  idle: 'bg-muted',
  busy: 'bg-ink animate-breathe',
  ok: 'bg-ok',
  error: 'bg-danger',
  warn: 'bg-warn',
}

export function StatusPill() {
  const { label, tone } = STATUS_INFO[useConnection(selectStatus)]
  return (
    <p role="status" className="flex h-8 items-center gap-2 rounded-full bg-surface px-3 text-[13px] text-ink">
      <span className={`size-2 rounded-full ${DOT[tone]}`} aria-hidden />
      {label}
    </p>
  )
}
