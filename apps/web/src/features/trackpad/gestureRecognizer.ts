import type { TrackpadSettings } from '@/stores/settings'

/** O que o usuário quis fazer, já sem detalhes de toque. */
export type TrackpadIntent =
  | { type: 'move'; dx: number; dy: number }
  | { type: 'scroll'; dx: number; dy: number }
  | { type: 'click'; button: 'left' | 'right'; count: 1 | 2 }
  | { type: 'drag'; phase: 'start' | 'move' | 'end'; dx: number; dy: number }

export const TAP_MAX_MS = 220
export const TAP_SLOP = 6
export const DOUBLE_TAP_MS = 300
const DOUBLE_TAP_DISTANCE = 44
/** Passado o tempo de um toque, qualquer movimento já é intencional. */
const SETTLED_SLOP = 1
const MAX_SPEED = 3

type Mode = 'idle' | 'pending' | 'moving' | 'dragging' | 'scrolling' | 'settled'

interface Touch {
  originX: number
  originY: number
  x: number
  y: number
  t: number
}

interface Tap {
  x: number
  y: number
  t: number
  count: 1 | 2
}

/**
 * Máquina de estados do trackpad. Não conhece DOM nem relógio: recebe coordenadas e
 * tempos e emite intenções, o que permite testar cada gesto de forma determinística.
 */
export class GestureRecognizer {
  private touches = new Map<number, Touch>()
  private mode: Mode = 'idle'
  private startedAt = 0
  private maxTouches = 0
  private followsTap = false
  private lastTap: Tap | null = null
  private dragTouch: number | null = null
  private button: { dragged: boolean } | null = null
  private lastButtonClick: { t: number; count: 1 | 2 } | null = null

  constructor(
    private readonly settings: () => TrackpadSettings,
    private readonly emit: (intent: TrackpadIntent) => void,
  ) {}

  down(id: number, x: number, y: number, t: number): void {
    if (this.touches.size === 0 && this.button?.dragged) {
      // Botão ainda segurado: o dedo só foi reposicionado e o mesmo arrasto continua.
      this.mode = 'dragging'
      this.dragTouch = id
    } else if (this.touches.size === 0) {
      this.mode = 'pending'
      this.startedAt = t
      this.maxTouches = 0
      this.followsTap =
        this.lastTap !== null &&
        t - this.lastTap.t <= DOUBLE_TAP_MS &&
        Math.hypot(x - this.lastTap.x, y - this.lastTap.y) <= DOUBLE_TAP_DISTANCE
    }
    this.touches.set(id, { originX: x, originY: y, x, y, t })
    this.maxTouches = Math.max(this.maxTouches, this.touches.size)

    if (this.mode === 'dragging') return
    if (this.touches.size === 2 && this.mode === 'moving') this.mode = 'scrolling'
    if (this.touches.size > 2) this.mode = 'settled'
  }

  move(id: number, x: number, y: number, t: number): void {
    const touch = this.touches.get(id)
    if (!touch) return
    const dx = x - touch.x
    const dy = y - touch.y
    const dt = Math.max(t - touch.t, 1)
    touch.x = x
    touch.y = y
    touch.t = t
    if (dx === 0 && dy === 0) return

    if (this.mode === 'pending') {
      const slop = t - this.startedAt > TAP_MAX_MS ? SETTLED_SLOP : TAP_SLOP
      if (Math.hypot(x - touch.originX, y - touch.originY) < slop) return
      if (this.touches.size === 2) this.mode = 'scrolling'
      else if (this.followsTap && this.settings().tapToClick) this.startDrag(id)
      else this.mode = 'moving'
    }

    if (this.mode === 'moving' && this.button) {
      this.button.dragged = true
      this.startDrag(id)
    }

    if (this.mode === 'moving') {
      this.emit({ type: 'move', ...this.applyGain(dx, dy, dt) })
    } else if (this.mode === 'dragging' && id === this.dragTouch) {
      this.emit({ type: 'drag', phase: 'move', ...this.applyGain(dx, dy, dt) })
    } else if (this.mode === 'scrolling') {
      const { scrollSpeed, naturalScroll } = this.settings()
      // Cada dedo contribui com metade, o que equivale a seguir o ponto médio.
      const factor = (scrollSpeed * (naturalScroll ? 1 : -1)) / this.touches.size
      // Somar 0 normaliza -0.
      this.emit({ type: 'scroll', dx: dx * factor + 0, dy: dy * factor + 0 })
    }
  }

  up(id: number, t: number): void {
    const touch = this.touches.get(id)
    if (!touch) return
    this.touches.delete(id)

    if (this.mode === 'dragging' && id === this.dragTouch && !this.button) this.endDrag()
    if (this.touches.size > 0) {
      // Depois de um gesto, o dedo que sobra não deve mover o cursor.
      if (this.mode === 'scrolling') this.mode = 'settled'
      if (this.mode === 'dragging' && id === this.dragTouch) {
        this.dragTouch = this.touches.keys().next().value ?? null
      }
      return
    }

    const isTap = this.mode === 'pending' && t - this.startedAt <= TAP_MAX_MS
    if (this.mode !== 'dragging') this.mode = 'idle'
    if (isTap && !this.button && this.settings().tapToClick) this.tap(touch, t)
  }

  /** O sistema tomou o toque (ligação, gesto do iOS). Encerra sem gerar clique. */
  cancel(id: number): void {
    if (!this.touches.delete(id)) return
    if (this.mode === 'dragging' && id === this.dragTouch && !this.button) this.endDrag()
    if (this.mode !== 'dragging') this.mode = this.touches.size > 0 ? 'settled' : 'idle'
  }

  /** Botão físico na tela: segurar e mover outro dedo arrasta; soltar sem mover clica. */
  pressButton(): void {
    this.button = { dragged: false }
  }

  releaseButton(t: number): void {
    if (!this.button) return
    const { dragged } = this.button
    this.button = null
    if (dragged) {
      this.endDrag()
      this.mode = this.touches.size === 1 ? 'moving' : this.touches.size > 1 ? 'settled' : 'idle'
      return
    }
    const previous = this.lastButtonClick
    const count = previous?.count === 1 && t - previous.t <= DOUBLE_TAP_MS ? 2 : 1
    this.lastButtonClick = { t, count }
    this.emit({ type: 'click', button: 'left', count })
  }

  rightClick(): void {
    this.emit({ type: 'click', button: 'right', count: 1 })
  }

  /** Solta tudo. Um arrasto nunca pode ficar preso se a tela sair de foco. */
  reset(): void {
    if (this.mode === 'dragging') this.endDrag()
    this.touches.clear()
    this.button = null
    this.lastTap = null
    this.mode = 'idle'
  }

  private tap(touch: Touch, t: number): void {
    if (this.maxTouches === 2) {
      this.lastTap = null
      this.emit({ type: 'click', button: 'right', count: 1 })
      return
    }
    if (this.maxTouches !== 1) return
    const count = this.followsTap && this.lastTap?.count === 1 ? 2 : 1
    this.lastTap = { x: touch.x, y: touch.y, t, count }
    this.emit({ type: 'click', button: 'left', count })
  }

  private startDrag(id: number): void {
    this.mode = 'dragging'
    this.dragTouch = id
    this.lastTap = null
    this.emit({ type: 'drag', phase: 'start', dx: 0, dy: 0 })
  }

  private endDrag(): void {
    this.dragTouch = null
    this.mode = 'settled'
    this.emit({ type: 'drag', phase: 'end', dx: 0, dy: 0 })
  }

  private applyGain(dx: number, dy: number, dt: number): { dx: number; dy: number } {
    const { sensitivity, acceleration } = this.settings()
    const speed = Math.min(Math.hypot(dx, dy) / dt, MAX_SPEED)
    const gain = sensitivity * (1 + acceleration * speed)
    return { dx: dx * gain, dy: dy * gain }
  }
}
