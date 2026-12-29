import { MODIFIERS, type Modifier } from '@remote-mac/protocol'
import { useRef, useState } from 'react'
import { ScreenHeader } from '@/components/ScreenHeader'
import { ControlCard } from '@/features/control/ControlCard'
import { remote } from '@/services/remote'
import { selectBlockedReason, selectControlsKeyboard, useConnection } from '@/stores/connection'
import { KeyButton } from './KeyButton'
import {
  activeModifiers,
  cycleModifier,
  describeCombo,
  MODIFIER_INFO,
  NO_MODIFIERS,
  releaseOnce,
  SHORTCUTS,
  SPECIAL_KEYS,
  type ModifierState,
  type SpecialKey,
} from './keys'
import { TextComposer } from './TextComposer'

const TAPE_SIZE = 12

const MODIFIER_STYLE: Record<ModifierState, string> = {
  off: 'bg-surface text-ink',
  once: 'bg-raised text-accent',
  locked: 'bg-accent text-bg',
}
const MODIFIER_HINT: Record<ModifierState, string> = {
  off: 'desligado',
  once: 'vale para a próxima tecla',
  locked: 'travado',
}

interface TapeEntry {
  id: number
  label: string
}

const blockedReason = selectBlockedReason('input.keyboard', 'Teclado')

export function KeyboardScreen() {
  const [modifiers, setModifiers] = useState(NO_MODIFIERS)
  // Mostra que algo foi enviado, nunca o texto: pode ser uma senha.
  const [tape, setTape] = useState<TapeEntry[]>([])
  const nextId = useRef(0)

  const enabled = useConnection(selectControlsKeyboard)
  const reason = useConnection(blockedReason)
  const held = activeModifiers(modifiers)

  const record = (label: string) => {
    const entry = { label, id: nextId.current++ }
    setTape((entries) => [entry, ...entries].slice(0, TAPE_SIZE))
  }

  const pressKey = (key: string, extra: Modifier[] = []) => {
    const modifiers = MODIFIERS.filter((m) => held.includes(m) || extra.includes(m))
    if (!remote.pressKey(key, modifiers)) return
    // Com ⇧ ou sozinho, um caractere pode ser parte de uma senha.
    const isText = key.length === 1 && modifiers.every((m) => m === 'shift')
    record(isText ? 'Texto' : describeCombo(key, modifiers).join(' '))
    setModifiers(releaseOnce)
  }

  const special = (key: SpecialKey, className?: string, repeat = false) => (
    <KeyButton
      label={SPECIAL_KEYS[key].label}
      onPress={() => pressKey(key)}
      repeat={repeat}
      {...(className ? { className } : {})}
    >
      {SPECIAL_KEYS[key].symbol}
    </KeyButton>
  )

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <ScreenHeader title="Teclado" />
      {!enabled && (
        <div className="space-y-2 px-4 pt-1 pb-2">
          <ControlCard />
          <p className="px-1 text-[13px] text-muted">{reason} Nada é digitado no Mac.</p>
        </div>
      )}
      <div className="flex-1 space-y-4 overflow-y-auto overscroll-contain px-4 pt-2 pb-6">
        <TextComposer enabled={enabled} held={held} onKey={pressKey} onSent={() => record('Texto')} />

        <section aria-label="Enviado ao Mac" className="px-1">
          <div className="flex min-h-8 items-center justify-between gap-3 text-[13px] text-muted">
            <p>Enviado ao Mac</p>
            {tape.length > 0 && (
              <button type="button" onClick={() => setTape([])} className="pressable -my-2 min-h-11 px-1 text-ink">
                Limpar
              </button>
            )}
          </div>
          <ol className="flex h-9 items-center gap-1.5 overflow-hidden mask-r-from-80%" aria-live="polite">
            {tape.map((entry) => (
              <li
                key={entry.id}
                className="animate-enter max-w-44 shrink-0 truncate rounded-lg border border-line px-2.5 py-1 text-[14px] first:border-accent/60"
              >
                {entry.label}
              </li>
            ))}
          </ol>
        </section>

        <div className="space-y-2">
          <div className="grid grid-cols-4 gap-2" role="group" aria-label="Modificadores">
            {MODIFIERS.map((modifier) => {
              const state = modifiers[modifier]
              const { symbol, label } = MODIFIER_INFO[modifier]
              return (
                <button
                  key={modifier}
                  type="button"
                  aria-pressed={state !== 'off'}
                  aria-label={`${label}, ${MODIFIER_HINT[state]}`}
                  onMouseDown={(event) => event.preventDefault()}
                  onClick={() => setModifiers((map) => cycleModifier(map, modifier))}
                  className={`pressable flex h-15 flex-col items-center justify-center rounded-xl ${MODIFIER_STYLE[state]}`}
                >
                  <span className="text-[19px] leading-6">{symbol}</span>
                  <span className="text-[12px]">{label}</span>
                </button>
              )
            })}
          </div>

          <div className="grid grid-cols-4 gap-2">
            {special('escape', 'text-[15px]')}
            {special('tab')}
            {special('delete', '', true)}
            {special('backspace', '', true)}
            {special('space', 'col-span-2 text-[15px]')}
            {special('return', 'col-span-2')}
          </div>

          <div className="grid grid-cols-3 gap-2 pt-1">
            {special('up', 'col-start-2', true)}
            {special('left', 'col-start-1', true)}
            {special('down', '', true)}
            {special('right', '', true)}
          </div>
        </div>

        <section>
          <h2 className="mb-2 px-1 text-[15px] font-semibold">Atalhos</h2>
          <div className="grid grid-cols-2 gap-2">
            {SHORTCUTS.map((shortcut) => (
              <button
                key={shortcut.label}
                type="button"
                onMouseDown={(event) => event.preventDefault()}
                onClick={() => pressKey(shortcut.key, shortcut.modifiers)}
                className="pressable flex h-12 items-center justify-between rounded-xl bg-surface px-3.5 text-[14px] active:bg-raised"
              >
                {shortcut.label}
                <span className="text-muted">{describeCombo(shortcut.key, shortcut.modifiers).join(' ')}</span>
              </button>
            ))}
          </div>
        </section>
      </div>
    </div>
  )
}
