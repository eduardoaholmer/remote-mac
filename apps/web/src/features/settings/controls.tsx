import { useId, type CSSProperties } from 'react'

interface SliderProps {
  label: string
  value: number
  min: number
  max: number
  step: number
  format: (value: number) => string
  onChange: (value: number) => void
}

export function Slider({ label, value, min, max, step, format, onChange }: SliderProps) {
  const id = useId()
  const fill = `${((value - min) / (max - min)) * 100}%`
  return (
    <div className="px-4 pt-3 pb-2">
      <div className="flex justify-between text-[15px]">
        <label htmlFor={id}>{label}</label>
        <span aria-hidden className="text-muted tabular-nums">
          {format(value)}
        </span>
      </div>
      <input
        id={id}
        type="range"
        min={min}
        max={max}
        step={step}
        value={value}
        aria-valuetext={format(value)}
        onChange={(event) => onChange(event.target.valueAsNumber)}
        style={{ '--fill': fill } as CSSProperties}
        className="range mt-1"
      />
    </div>
  )
}

interface ToggleProps {
  label: string
  checked: boolean
  onChange: (checked: boolean) => void
}

export function Toggle({ label, checked, onChange }: ToggleProps) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      onClick={() => onChange(!checked)}
      className="flex min-h-13 w-full items-center justify-between gap-4 px-4 text-left text-[15px]"
    >
      {label}
      <span
        aria-hidden
        className={`flex h-7.5 w-12.5 shrink-0 rounded-full p-0.75 transition-colors duration-200 ${checked ? 'bg-accent' : 'bg-white/15'}`}
      >
        <span
          className={`size-6 rounded-full transition-transform duration-200 ease-out-soft ${checked ? 'translate-x-5 bg-bg' : 'bg-ink'}`}
        />
      </span>
    </button>
  )
}
