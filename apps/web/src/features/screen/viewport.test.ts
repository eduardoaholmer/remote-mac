import { describe, expect, it } from 'vitest'
import { fitView, settle, toggleZoom, zoomAt } from './viewport'

const video = { width: 2000, height: 1000 }
const box = { width: 400, height: 800 }

describe('enquadramento da tela do Mac', () => {
  it('começa inteira e centralizada', () => {
    expect(fitView(video, box)).toEqual({ scale: 0.2, x: 0, y: 300 })
  })

  it('mantém sob o dedo o mesmo ponto do Mac ao ampliar', () => {
    const before = settle({ scale: 1, x: -500, y: -100 }, video, box)
    const after = zoomAt(before, 1.2, 100, 400, video, box)
    expect((100 - after.x) / after.scale).toBeCloseTo((100 - before.x) / before.scale)
    expect((400 - after.y) / after.scale).toBeCloseTo((400 - before.y) / before.scale)
  })

  it('não deixa a imagem sair da tela nem encolher além do inteiro', () => {
    expect(settle({ scale: 1, x: 900, y: -900 }, video, box)).toEqual({ scale: 1, x: 0, y: -200 })
    expect(settle({ scale: 0.01, x: 0, y: 0 }, video, box).scale).toBe(0.2)
  })

  it('o toque duplo alterna entre leitura e tela inteira', () => {
    const fit = fitView(video, box)
    const reading = toggleZoom(fit, 200, 400, video, box)
    expect(reading.scale).toBe(0.64)
    expect(toggleZoom(reading, 10, 10, video, box)).toEqual(fit)
  })
})
