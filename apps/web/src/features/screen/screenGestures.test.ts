import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { HOLD_MS, ScreenGestures, type ScreenGesture } from './screenGestures'

let seen: ScreenGesture[]
let pad: ScreenGestures
beforeEach(() => {
  vi.useFakeTimers()
  seen = []
  pad = new ScreenGestures((gesture) => seen.push(gesture))
})
afterEach(() => vi.useRealTimers())

const tap = (x: number, y: number, t: number) => {
  pad.down(1, x, y, t)
  pad.up(1, t + 60)
}

describe('gestos sobre a tela do Mac', () => {
  it('toque duplo clica duas vezes no mesmo ponto', () => {
    tap(100, 100, 0)
    tap(108, 95, 200)
    tap(100, 100, 400)
    expect(seen).toEqual([
      { type: 'click', button: 'left', count: 1, x: 100, y: 100 },
      { type: 'click', button: 'left', count: 2, x: 100, y: 100 },
      { type: 'click', button: 'left', count: 1, x: 100, y: 100 },
    ])
  })

  it('um dedo desloca a imagem e não clica', () => {
    pad.down(1, 100, 100, 0)
    pad.move(1, 104, 100)
    pad.move(1, 120, 100)
    pad.move(1, 125, 103)
    pad.up(1, 100)
    expect(seen).toEqual([
      { type: 'pan', dx: 20, dy: 0 },
      { type: 'pan', dx: 5, dy: 3 },
    ])
  })

  it('segurar e soltar abre o clique direito', () => {
    pad.down(1, 50, 60, 0)
    vi.advanceTimersByTime(HOLD_MS)
    pad.up(1, 600)
    expect(seen.map((g) => g.type)).toEqual(['hold', 'click'])
    expect(seen[1]).toMatchObject({ button: 'right', x: 50, y: 60 })
  })

  it('segurar e deslizar arrasta a partir de onde o dedo segurou', () => {
    pad.down(1, 50, 60, 0)
    vi.advanceTimersByTime(HOLD_MS)
    pad.move(1, 80, 60)
    pad.up(1, 900)
    expect(seen.slice(1)).toEqual([
      { type: 'drag', phase: 'start', x: 50, y: 60 },
      { type: 'drag', phase: 'move', x: 80, y: 60 },
      { type: 'drag', phase: 'end', x: 80, y: 60 },
    ])
  })

  it('o arrasto termina se o iOS tomar o toque ou a tela sair de foco', () => {
    pad.down(1, 50, 60, 0)
    vi.advanceTimersByTime(HOLD_MS)
    pad.move(1, 80, 60)
    pad.reset()
    expect(seen.at(-1)).toEqual({ type: 'drag', phase: 'end', x: 80, y: 60 })
  })

  it('dois dedos: toque é clique direito, mesmo sentido rola, pinça amplia', () => {
    const pair = (moves: [number, number, number][]) => {
      seen = []
      pad.down(1, 100, 100, 0)
      pad.down(2, 200, 100, 10)
      for (const [id, x, y] of moves) pad.move(id, x, y)
      pad.up(1, 120)
      pad.up(2, 130)
      return new Set(seen.map((g) => g.type))
    }
    expect(pair([])).toEqual(new Set(['click']))
    expect(seen).toEqual([{ type: 'click', button: 'right', count: 1, x: 150, y: 100 }])
    expect(pair([[1, 100, 130], [2, 200, 130], [1, 100, 150], [2, 200, 150]])).toEqual(new Set(['scroll']))
    expect(pair([[1, 70, 100], [2, 230, 100], [1, 50, 100]])).toEqual(new Set(['zoom']))
  })
})
