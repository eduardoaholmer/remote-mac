import { describe, expect, it, vi } from 'vitest'
import { connectField } from './terminalField'
import { controlCharacter, encodeHardwareKey, encodeKey } from './terminalKeys'
import { TerminalScroll } from './terminalScroll'

describe('teclas', () => {
  it('manda as setas no formato que o programa pediu', () => {
    expect(encodeKey('up')).toBe('\u001b[A')
    expect(encodeKey('up', { application: true })).toBe('\u001bOA')
    expect(encodeKey('left', { ctrl: true, application: true })).toBe('\u001b[1;5D')
    expect(encodeKey('pageDown')).toBe('\u001b[6~')
  })

  it.each([['c', '\u0003'], ['C', '\u0003'], ['[', '\u001b'], [' ', '\0'], ['é', null], ['1', null], ['ab', null]])(
    'ctrl com "%s"',
    (character, expected) => expect(controlCharacter(character)).toBe(expected),
  )

  it('deixa o texto e os atalhos do sistema para o campo', () => {
    const event = { key: 'a', ctrlKey: false, metaKey: false, altKey: false }
    expect(encodeHardwareKey(event, false)).toBeNull()
    expect(encodeHardwareKey({ ...event, key: 'Enter' }, false)).toBeNull()
    expect(encodeHardwareKey({ ...event, key: 'v', metaKey: true }, false)).toBeNull()
    expect(encodeHardwareKey({ ...event, key: 'd', ctrlKey: true }, false)).toBe('\u0004')
  })
})

describe('campo', () => {
  const setUp = () => {
    const field = document.createElement('textarea')
    const onText = vi.fn()
    const onPaste = vi.fn()
    connectField(field, { onText, onPaste })
    const edit = (inputType: string, data: string | null = null) => {
      const event = new InputEvent('beforeinput', { inputType, data, cancelable: true })
      field.dispatchEvent(event)
      return event
    }
    return { field, onText, onPaste, edit }
  }

  it('traduz cada edição e nunca guarda o que foi digitado', () => {
    const { field, onText, edit } = setUp()
    const before = field.value
    expect(edit('insertText', 'é').defaultPrevented).toBe(true)
    edit('insertLineBreak')
    edit('deleteContentBackward')
    expect(onText.mock.calls.flat()).toEqual(['é', '\r', '\u007f'])
    expect(field.value).toBe(before)
    expect(before).not.toBe('')
  })

  it('manda um acento composto uma vez só', () => {
    const { field, onText, edit } = setUp()
    field.dispatchEvent(new CompositionEvent('compositionstart'))
    edit('insertCompositionText', '´')
    edit('insertCompositionText', 'á')
    field.dispatchEvent(new CompositionEvent('compositionend', { data: 'á' }))
    expect(onText.mock.calls).toEqual([['á']])
  })

  it('separa o que foi colado', () => {
    const { onText, onPaste, edit } = setUp()
    edit('insertFromPaste', 'ls\npwd')
    expect(onPaste).toHaveBeenCalledWith('ls\npwd')
    expect(onText).not.toHaveBeenCalled()
  })
})

it('a rolagem acompanha o dedo e guarda as frações de linha', () => {
  const onLines = vi.fn()
  const scroll = new TerminalScroll(() => 10, onLines)
  scroll.down(100, 0)
  scroll.move(94, 10)
  scroll.move(88, 20)
  scroll.move(120, 30)
  expect(onLines.mock.calls.flat()).toEqual([1, -3])
  scroll.stop()
})
