import { beforeEach, describe, expect, it } from 'vitest'
import { DEFAULT_TRACKPAD, type TrackpadSettings } from '@/stores/settings'
import { GestureRecognizer, type TrackpadIntent } from './gestureRecognizer'

let settings: TrackpadSettings
let intents: TrackpadIntent[]
let pad: GestureRecognizer

beforeEach(() => {
  settings = { ...DEFAULT_TRACKPAD, sensitivity: 1, acceleration: 0 }
  intents = []
  pad = new GestureRecognizer(() => settings, (intent) => intents.push(intent))
})

const tap = (t: number, x = 100, y = 100) => {
  pad.down(1, x, y, t)
  pad.up(1, t + 50)
}
const click = (button: 'left' | 'right', count: 1 | 2) => ({ type: 'click', button, count })
const drag = (phase: 'start' | 'move' | 'end', dx = 0, dy = 0) => ({ type: 'drag', phase, dx, dy })

describe('cliques', () => {
  it('um toque curto é clique esquerdo', () => {
    tap(0)
    expect(intents).toEqual([click('left', 1)])
  })

  it('dois toques próximos formam duplo clique, e o terceiro recomeça', () => {
    tap(0)
    tap(150)
    tap(300)
    expect(intents).toEqual([click('left', 1), click('left', 2), click('left', 1)])
  })

  it('toques distantes no tempo ou no espaço são cliques simples', () => {
    tap(0)
    tap(1000)
    tap(1150, 300, 300)
    expect(intents).toEqual([click('left', 1), click('left', 1), click('left', 1)])
  })

  it('toque com dois dedos é um único clique direito', () => {
    pad.down(1, 100, 100, 0)
    pad.down(2, 160, 100, 10)
    pad.up(1, 80)
    pad.up(2, 90)
    expect(intents).toEqual([click('right', 1)])
  })

  it('segurar parado não clica', () => {
    pad.down(1, 100, 100, 0)
    pad.up(1, 600)
    expect(intents).toEqual([])
  })

  it('respeita "tocar para clicar" desligado', () => {
    settings.tapToClick = false
    tap(0)
    expect(intents).toEqual([])
  })
})

describe('movimento', () => {
  it('ignora tremor abaixo da tolerância e depois segue o dedo', () => {
    pad.down(1, 0, 0, 0)
    pad.move(1, 3, 0, 10)
    expect(intents).toEqual([])
    pad.move(1, 10, 0, 20)
    pad.move(1, 15, -5, 30)
    expect(intents).toEqual([
      { type: 'move', dx: 7, dy: 0 },
      { type: 'move', dx: 5, dy: -5 },
    ])
  })

  it('permite ajuste fino depois que o tempo de toque passou', () => {
    pad.down(1, 0, 0, 0)
    pad.move(1, 1, 0, 400)
    expect(intents).toEqual([{ type: 'move', dx: 1, dy: 0 }])
  })

  it('aplica sensibilidade e aceleração', () => {
    settings.sensitivity = 2
    settings.acceleration = 1
    pad.down(1, 0, 0, 0)
    pad.move(1, 10, 0, 10)
    expect(intents).toEqual([{ type: 'move', dx: 40, dy: 0 }])
  })
})

describe('rolagem', () => {
  it('segue o ponto médio dos dois dedos e não move o cursor ao soltar um deles', () => {
    pad.down(1, 0, 0, 0)
    pad.down(2, 50, 0, 5)
    pad.move(1, 0, 20, 20)
    pad.move(2, 50, 20, 20)
    pad.up(2, 30)
    pad.move(1, 0, 60, 40)
    pad.up(1, 50)
    expect(intents).toEqual([
      { type: 'scroll', dx: 0, dy: 10 },
      { type: 'scroll', dx: 0, dy: 10 },
    ])
  })

  it('inverte a direção sem rolagem natural', () => {
    settings.naturalScroll = false
    pad.down(1, 0, 0, 0)
    pad.down(2, 50, 0, 5)
    pad.move(1, 0, 20, 20)
    expect(intents).toEqual([{ type: 'scroll', dx: 0, dy: -10 }])
  })

  it('três dedos não disparam nada', () => {
    pad.down(1, 0, 0, 0)
    pad.down(2, 50, 0, 5)
    pad.down(3, 90, 0, 8)
    pad.move(1, 0, 40, 20)
    for (const id of [1, 2, 3]) pad.up(id, 60)
    expect(intents).toEqual([])
  })
})

describe('arrastar', () => {
  it('tocar e, em seguida, deslizar arrasta', () => {
    tap(0)
    pad.down(1, 100, 100, 150)
    pad.move(1, 110, 100, 170)
    pad.up(1, 200)
    expect(intents).toEqual([click('left', 1), drag('start'), drag('move', 10), drag('end')])
  })

  it('segurar o botão e mover outro dedo arrasta até soltar o botão', () => {
    pad.pressButton()
    pad.down(1, 0, 0, 0)
    pad.move(1, 10, 0, 20)
    pad.up(1, 40)
    pad.down(1, 0, 0, 100)
    pad.move(1, 8, 0, 120)
    pad.releaseButton(200)
    expect(intents[0]).toEqual(drag('start'))
    expect(intents.at(-1)).toEqual(drag('end'))
    expect(intents.filter((i) => i.type === 'drag' && i.phase !== 'move')).toHaveLength(2)
    expect(intents).not.toContainEqual(click('left', 1))
  })

  it('botão sem movimento é clique, e repetido é duplo', () => {
    pad.pressButton()
    pad.releaseButton(50)
    pad.pressButton()
    pad.releaseButton(200)
    expect(intents).toEqual([click('left', 1), click('left', 2)])
  })

  it.each(['cancel', 'reset'] as const)('%s nunca deixa o arrasto preso', (how) => {
    tap(0)
    pad.down(1, 100, 100, 150)
    pad.move(1, 110, 100, 170)
    if (how === 'cancel') pad.cancel(1)
    else pad.reset()
    expect(intents.at(-1)).toEqual(drag('end'))
  })
})
