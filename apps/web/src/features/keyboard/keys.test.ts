import { describe, expect, it } from 'vitest'
import { activeModifiers, cycleModifier, describeCombo, NO_MODIFIERS, releaseOnce } from './keys'

describe('modificadores', () => {
  it('alternam entre próxima tecla, travado e desligado', () => {
    const once = cycleModifier(NO_MODIFIERS, 'command')
    const locked = cycleModifier(once, 'command')
    expect([once.command, locked.command, cycleModifier(locked, 'command').command]).toEqual([
      'once',
      'locked',
      'off',
    ])
  })

  it('depois de uma tecla, só os travados continuam', () => {
    const map = { ...NO_MODIFIERS, command: 'once', shift: 'locked' } as const
    expect(activeModifiers(releaseOnce(map))).toEqual(['shift'])
  })
})

describe('describeCombo', () => {
  it('usa a ordem do macOS, seja qual for a ordem de entrada', () => {
    expect(describeCombo('4', ['command', 'shift'])).toEqual(['⇧', '⌘', '4'])
    expect(describeCombo('tab', ['command'])).toEqual(['⌘', '⇥'])
    expect(describeCombo('c', ['command'])).toEqual(['⌘', 'C'])
  })
})
