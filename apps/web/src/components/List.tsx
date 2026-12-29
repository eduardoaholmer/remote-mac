import type { LucideIcon } from 'lucide-react'
import type { ReactNode } from 'react'

export function Section({ title, note, children }: { title: string; note?: ReactNode; children: ReactNode }) {
  return (
    <section>
      <h2 className="mb-2 px-1 text-[15px] font-semibold">{title}</h2>
      <div className="divide-y divide-line overflow-hidden rounded-2xl bg-surface">{children}</div>
      {note && <p className="mt-2 px-1 text-[13px] leading-snug text-muted">{note}</p>}
    </section>
  )
}

export function Row({ icon: Icon, label, value }: { icon?: LucideIcon; label: string; value: ReactNode }) {
  return (
    <div className="flex min-h-12 items-center gap-3 px-4 py-2.5 text-[15px]">
      {Icon && <Icon size={18} strokeWidth={1.75} className="shrink-0 text-muted" aria-hidden />}
      <span className="flex-1">{label}</span>
      <span className="text-right text-muted">{value}</span>
    </div>
  )
}
