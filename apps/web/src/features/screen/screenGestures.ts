export type ScreenGesture =
  | { type: 'pan'; dx: number; dy: number }
  | { type: 'zoom'; factor: number; x: number; y: number; dx: number; dy: number }
  | { type: 'click'; button: 'left' | 'right'; count: 1 | 2; x: number; y: number }
  | { type: 'scroll'; x: number; y: number; dx: number; dy: number }
  /** O dedo ficou parado: soltar abre o clique direito, deslizar arrasta. */
  | { type: 'hold'; x: number; y: number }
  | { type: 'drag'; phase: 'start' | 'move' | 'end'; x: number; y: number }

export const HOLD_MS = 450
export const DOUBLE_TAP_MS = 320
const TAP_SLOP = 10
const PAIR_TAP_MS = 260
const DOUBLE_TAP_DISTANCE = 36

type Mode = 'idle' | 'pending' | 'panning' | 'held' | 'dragging' | 'pair' | 'scrolling' | 'zooming' | 'settled'

interface Point {
  x: number
  y: number
}

/** Toques sobre a tela do Mac. Não conhece DOM nem rede: recebe pontos e emite gestos. */
export class ScreenGestures {
  private touches = new Map<number, Point>()
  private mode: Mode = 'idle'
  private origin: Point = { x: 0, y: 0 }
  private pairStart = { x: 0, y: 0, spread: 0, t: 0 }
  private lastClick: (Point & { t: number }) | null = null
  private holdTimer: number | undefined

  constructor(private readonly emit: (gesture: ScreenGesture) => void) {}

  down(id: number, x: number, y: number, t: number): void {
    this.touches.set(id, { x, y })
    window.clearTimeout(this.holdTimer)
    if (this.touches.size === 1) {
      this.mode = 'pending'
      this.origin = { x, y }
      this.holdTimer = window.setTimeout(() => {
        this.mode = 'held'
        this.emit({ type: 'hold', ...this.origin })
      }, HOLD_MS)
    } else if (this.touches.size === 2 && (this.mode === 'pending' || this.mode === 'panning')) {
      this.pairStart = { ...this.grip(), t: this.mode === 'pending' ? t : -Infinity }
      this.mode = 'pair'
    } else if (this.mode !== 'dragging') {
      this.mode = 'settled'
    }
  }

  move(id: number, x: number, y: number): void {
    const touch = this.touches.get(id)
    if (!touch) return
    const before = this.grip()
    touch.x = x
    touch.y = y
    const after = this.grip()
    const dx = after.x - before.x
    const dy = after.y - before.y

    if (this.mode === 'pending' || this.mode === 'held') {
      const travelled = Math.hypot(x - this.origin.x, y - this.origin.y)
      if (travelled < TAP_SLOP) return
      window.clearTimeout(this.holdTimer)
      if (this.mode === 'held') {
        // Pega o item onde o dedo segurou, não onde ele já chegou.
        this.mode = 'dragging'
        this.emit({ type: 'drag', phase: 'start', ...this.origin })
      } else {
        this.mode = 'panning'
        return this.emit({ type: 'pan', dx: x - this.origin.x, dy: y - this.origin.y })
      }
    }
    if (this.mode === 'pair') this.classifyPair(after)

    switch (this.mode) {
      case 'panning':
        return this.emit({ type: 'pan', dx, dy })
      case 'dragging':
        // Outro dedo que encoste não desvia o arrasto.
        if (id === this.touches.keys().next().value) this.emit({ type: 'drag', phase: 'move', x, y })
        return
      case 'scrolling':
        return this.emit({ type: 'scroll', x: this.pairStart.x, y: this.pairStart.y, dx, dy })
      case 'zooming':
        return this.emit({ type: 'zoom', factor: after.spread / Math.max(before.spread, 1), x: after.x, y: after.y, dx, dy })
    }
  }

  up(id: number, t: number): void {
    const touch = this.touches.get(id)
    if (!touch) return
    const isHolder = id === this.touches.keys().next().value
    this.touches.delete(id)
    window.clearTimeout(this.holdTimer)
    switch (this.mode) {
      case 'pending':
        this.click(t)
        break
      case 'held':
        this.emit({ type: 'click', button: 'right', count: 1, ...this.origin })
        break
      case 'dragging':
        if (isHolder) this.endDrag(touch)
        break
      case 'pair':
        if (t - this.pairStart.t <= PAIR_TAP_MS) {
          this.emit({ type: 'click', button: 'right', count: 1, x: this.pairStart.x, y: this.pairStart.y })
        }
        break
    }
    this.rest()
  }

  /** O sistema tomou o toque. Nada vira clique, e um arrasto nunca fica preso. */
  cancel(id: number): void {
    const touch = this.touches.get(id)
    if (!touch) return
    this.touches.delete(id)
    window.clearTimeout(this.holdTimer)
    if (this.mode === 'dragging') this.endDrag(touch)
    this.mode = 'settled'
    this.rest()
  }

  reset(): void {
    for (const id of [...this.touches.keys()]) this.cancel(id)
    this.lastClick = null
  }

  private click(t: number): void {
    const previous = this.lastClick
    const isDouble =
      previous !== null &&
      t - previous.t <= DOUBLE_TAP_MS &&
      Math.hypot(this.origin.x - previous.x, this.origin.y - previous.y) <= DOUBLE_TAP_DISTANCE
    // O segundo cai no mesmo ponto do primeiro: o dedo nunca acerta duas vezes o mesmo lugar.
    const at = isDouble ? { x: previous.x, y: previous.y } : this.origin
    this.lastClick = isDouble ? null : { ...at, t }
    this.emit({ type: 'click', button: 'left', count: isDouble ? 2 : 1, ...at })
  }

  private endDrag({ x, y }: Point): void {
    this.mode = 'settled'
    this.emit({ type: 'drag', phase: 'end', x, y })
  }

  /** Depois de um gesto de dois dedos, o que sobra não deve mover nada. */
  private rest(): void {
    if (this.touches.size === 0) this.mode = 'idle'
    else if (this.mode !== 'dragging') this.mode = 'settled'
  }

  private classifyPair(now: Point & { spread: number }): void {
    const slid = Math.hypot(now.x - this.pairStart.x, now.y - this.pairStart.y)
    const opened = Math.abs(now.spread - this.pairStart.spread)
    if (Math.max(slid, opened) < TAP_SLOP) return
    this.mode = opened > slid ? 'zooming' : 'scrolling'
  }

  /** Centro e abertura dos dedos. Com um só, a abertura é zero. */
  private grip(): Point & { spread: number } {
    const [a, b] = [...this.touches.values()]
    if (!a) return { x: 0, y: 0, spread: 0 }
    if (!b) return { ...a, spread: 0 }
    return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, spread: Math.hypot(a.x - b.x, a.y - b.y) }
  }
}
