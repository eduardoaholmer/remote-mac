import type { TrackpadIntent } from './gestureRecognizer'

const DOT_GAP = 22
const GLOW_RADIUS = 58
const RIPPLE_MS = 460
/** Espaço para o cursor continuar visível na borda e acima da legenda. */
const CURSOR_MARGIN = { right: 16, bottom: 84 }
const ACCENT = '212, 255, 36'

interface Glow {
  x: number
  y: number
  strength: number
  active: boolean
}

interface Ripple {
  x: number
  y: number
  startedAt: number
  button: 'left' | 'right'
}

const wrap = (value: number, size: number) => ((value % size) + size) % size
const clamp = (value: number, max: number) => Math.max(Math.min(value, max), 0)

/**
 * Desenha a superfície: a malha acende sob os dedos e corre com a rolagem, e um cursor
 * local responde aos mesmos intents que o Mac receberá. Só anima enquanto há movimento.
 */
export class SurfaceRenderer {
  private readonly ctx: CanvasRenderingContext2D | null
  private width = 0
  private height = 0
  private cursor: { x: number; y: number } | null = null
  private marquee: { x: number; y: number } | null = null
  private scroll = { x: 0, y: 0 }
  private glows = new Map<number, Glow>()
  private ripples: Ripple[] = []
  private frame = 0

  /** Conectado, o cursor de verdade está no Mac e o local só confundiria. */
  private showsCursor = true

  constructor(private readonly canvas: HTMLCanvasElement) {
    this.ctx = canvas.getContext('2d')
  }

  resize(width: number, height: number): void {
    const ratio = window.devicePixelRatio || 1
    this.width = width
    this.height = height
    this.canvas.width = Math.round(width * ratio)
    this.canvas.height = Math.round(height * ratio)
    this.ctx?.setTransform(ratio, 0, 0, ratio, 0, 0)
    this.cursor = this.cursor
      ? this.keepVisible(this.cursor.x, this.cursor.y)
      : { x: width / 2, y: height * 0.42 }
    this.schedule()
  }

  setCursorVisible(visible: boolean): void {
    this.showsCursor = visible
    this.schedule()
  }

  touch(id: number, x: number, y: number): void {
    this.glows.set(id, { x, y, strength: 1, active: true })
    this.schedule()
  }

  release(id: number): void {
    const glow = this.glows.get(id)
    if (glow) glow.active = false
    this.schedule()
  }

  apply(intent: TrackpadIntent): void {
    if (!this.cursor) return
    if (intent.type === 'scroll') {
      this.scroll.x += intent.dx
      this.scroll.y += intent.dy
    } else if (intent.type === 'click') {
      this.ripples.push({ ...this.cursor, startedAt: performance.now(), button: intent.button })
    } else {
      this.cursor = this.keepVisible(this.cursor.x + intent.dx, this.cursor.y + intent.dy)
      if (intent.type === 'drag' && intent.phase === 'start') this.marquee = { ...this.cursor }
      if (intent.type === 'drag' && intent.phase === 'end') this.marquee = null
    }
    this.schedule()
  }

  destroy(): void {
    cancelAnimationFrame(this.frame)
    this.frame = 0
  }

  private keepVisible(x: number, y: number): { x: number; y: number } {
    return {
      x: clamp(x, this.width - CURSOR_MARGIN.right),
      y: clamp(y, this.height - CURSOR_MARGIN.bottom),
    }
  }

  private schedule(): void {
    if (this.frame === 0) this.frame = requestAnimationFrame(this.draw)
  }

  private readonly draw = (now: number): void => {
    this.frame = 0
    const { ctx } = this
    if (!ctx || !this.cursor) return
    ctx.clearRect(0, 0, this.width, this.height)

    for (const [id, glow] of this.glows) {
      if (glow.active) continue
      glow.strength *= 0.86
      if (glow.strength < 0.02) this.glows.delete(id)
    }
    this.ripples = this.ripples.filter((r) => now - r.startedAt < RIPPLE_MS)

    this.drawGrid(ctx)
    if (this.showsCursor) {
      if (this.marquee) this.drawMarquee(ctx, this.marquee, this.cursor)
      for (const ripple of this.ripples) this.drawRipple(ctx, ripple, now)
      this.drawCursor(ctx, this.cursor)
    }

    if (this.ripples.length > 0 || [...this.glows.values()].some((g) => !g.active)) this.schedule()
  }

  private drawGrid(ctx: CanvasRenderingContext2D): void {
    const glows = [...this.glows.values()]
    const startX = wrap(this.scroll.x + (this.width % DOT_GAP) / 2, DOT_GAP) - DOT_GAP
    const startY = wrap(this.scroll.y + (this.height % DOT_GAP) / 2, DOT_GAP) - DOT_GAP
    for (let x = startX; x < this.width + DOT_GAP; x += DOT_GAP) {
      for (let y = startY; y < this.height + DOT_GAP; y += DOT_GAP) {
        let heat = 0
        for (const glow of glows) {
          const d2 = (x - glow.x) ** 2 + (y - glow.y) ** 2
          heat = Math.max(heat, glow.strength * Math.exp(-d2 / (2 * GLOW_RADIUS ** 2)))
        }
        const lit = heat > 0.04
        ctx.fillStyle = lit ? `rgba(${ACCENT}, ${0.12 + heat * 0.88})` : 'rgba(255, 255, 255, 0.12)'
        ctx.beginPath()
        ctx.arc(x, y, 1 + (lit ? heat * 2.4 : 0), 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }

  private drawMarquee(ctx: CanvasRenderingContext2D, from: { x: number; y: number }, to: { x: number; y: number }): void {
    ctx.fillStyle = 'rgba(245, 245, 245, 0.08)'
    ctx.strokeStyle = 'rgba(245, 245, 245, 0.5)'
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.rect(from.x, from.y, to.x - from.x, to.y - from.y)
    ctx.fill()
    ctx.stroke()
  }

  private drawRipple(ctx: CanvasRenderingContext2D, ripple: Ripple, now: number): void {
    const progress = Math.max(0, (now - ripple.startedAt) / RIPPLE_MS)
    const eased = 1 - (1 - progress) ** 3
    ctx.strokeStyle = `rgba(${ACCENT}, ${1 - progress})`
    ctx.lineWidth = 2
    // Clique direito usa traço duplo para se distinguir do esquerdo.
    for (const inset of ripple.button === 'right' ? [0, 8] : [0]) {
      ctx.beginPath()
      ctx.arc(ripple.x, ripple.y, Math.max(6 + eased * 30 - inset, 0), 0, Math.PI * 2)
      ctx.stroke()
    }
  }

  private drawCursor(ctx: CanvasRenderingContext2D, { x, y }: { x: number; y: number }): void {
    ctx.save()
    ctx.translate(x, y)
    ctx.shadowColor = 'rgba(0, 0, 0, 0.6)'
    ctx.shadowBlur = 6
    ctx.shadowOffsetY = 2
    ctx.fillStyle = '#08090b'
    ctx.strokeStyle = '#f5f5f5'
    ctx.lineWidth = 1.5
    ctx.lineJoin = 'round'
    ctx.beginPath()
    for (const [px, py] of [[0, 0], [0, 17], [4.2, 13.2], [7, 19.5], [9.8, 18.3], [7, 12.2], [12.6, 12.2]] as const) {
      ctx.lineTo(px, py)
    }
    ctx.closePath()
    ctx.fill()
    ctx.stroke()
    ctx.restore()
  }
}
