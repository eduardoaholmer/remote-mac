import type { ReactNode } from 'react'
import { usePressRepeat } from '@/hooks/usePressRepeat'

interface KeyButtonProps {
  label: string
  onPress: () => void
  repeat?: boolean
  className?: string
  children: ReactNode
}

export function KeyButton({ label, onPress, repeat = false, className = '', children }: KeyButtonProps) {
  const handlers = usePressRepeat(onPress, repeat)
  return (
    <button
      type="button"
      aria-label={label}
      {...handlers}
      className={`pressable grid h-12 place-items-center rounded-xl bg-surface text-[17px] active:bg-raised ${className}`}
    >
      {children}
    </button>
  )
}
