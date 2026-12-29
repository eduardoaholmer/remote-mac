const FRICTION = 0.95
const MIN_SPEED = 0.02
const FRAME_MS = 16

/** Transforma o arrasto do dedo em linhas, com a inércia que se espera no iPhone. */
export class TerminalScroll {
  private last: { y: number; time: number } | null = null
  private speed = 0
  private rest = 0
  private frame: number | undefined

  constructor(
    private readonly rowHeight: () => number,
    /** Negativo sobe, em direção ao que já passou. */
    private readonly onLines: (lines: number) => void,
  ) {}

  down(y: number, time: number): void {
    this.stop()
    this.last = { y, time }
  }

  move(y: number, time: number): void {
    if (!this.last) return
    const distance = this.last.y - y
    this.speed = 0.6 * (distance / Math.max(1, time - this.last.time)) + 0.4 * this.speed
    this.last = { y, time }
    this.advance(distance)
  }

  up(time: number): void {
    // Dedo parado antes de soltar: sem inércia.
    if (this.last && time - this.last.time > 80) this.speed = 0
    this.last = null
    if (Math.abs(this.speed) > MIN_SPEED) this.frame = requestAnimationFrame(this.glide)
  }

  stop(): void {
    if (this.frame !== undefined) cancelAnimationFrame(this.frame)
    this.frame = undefined
    this.last = null
    this.speed = 0
    this.rest = 0
  }

  private readonly glide = (): void => {
    this.advance(this.speed * FRAME_MS)
    this.speed *= FRICTION
    this.frame = Math.abs(this.speed) > MIN_SPEED ? requestAnimationFrame(this.glide) : undefined
  }

  private advance(distance: number): void {
    this.rest += distance / this.rowHeight()
    const lines = Math.trunc(this.rest)
    if (lines === 0) return
    this.rest -= lines
    this.onLines(lines)
  }
}
