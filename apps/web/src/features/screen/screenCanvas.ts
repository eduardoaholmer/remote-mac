import { fitScale, fitView, settle, toggleZoom, zoomAt, type Size, type View } from './viewport'

/**
 * Desenha a última imagem do Mac, com zoom e deslocamento. O canvas tem os pixels do iPhone,
 * não os do vídeo: assim o texto é reduzido uma vez só, com a melhor qualidade.
 */
export class ScreenCanvas {
  private readonly context: CanvasRenderingContext2D | null
  private image: VideoFrame | null = null
  private box: Size = { width: 0, height: 0 }
  private view: View | null = null
  private pending = 0
  private wasFit = true

  constructor(
    private readonly canvas: HTMLCanvasElement,
    /** Avisa quando a imagem passa a caber inteira ou deixa de caber. */
    private readonly onFitChange: (isFit: boolean) => void,
  ) {
    this.context = canvas.getContext('2d', { alpha: false })
  }

  resize(box: Size): void {
    const ratio = window.devicePixelRatio || 1
    const { isFit } = this
    this.box = { width: box.width, height: box.height }
    this.canvas.width = Math.round(box.width * ratio)
    this.canvas.height = Math.round(box.height * ratio)
    if (this.video && this.view) {
      this.view = isFit ? fitView(this.video, this.box) : settle(this.view, this.video, this.box)
    }
    this.draw()
  }

  /** Fica dono da imagem e a libera quando chega a próxima. */
  show(image: VideoFrame): void {
    const before = this.video
    this.image?.close()
    this.image = image
    const { video } = this
    if (video && (!this.view || before?.width !== video.width || before.height !== video.height)) {
      this.view = this.rescaled(before, video)
    }
    this.draw()
  }

  pan(dx: number, dy: number): void {
    if (this.view) this.change({ ...this.view, x: this.view.x + dx, y: this.view.y + dy })
  }

  zoom(factor: number, x: number, y: number, dx: number, dy: number): void {
    if (!this.view || !this.video) return
    const moved = { ...this.view, x: this.view.x + dx, y: this.view.y + dy }
    this.change(zoomAt(moved, moved.scale * factor, x, y, this.video, this.box))
  }

  /** Alterna entre a tela inteira e o tamanho de leitura, em volta de um ponto do Mac. */
  toggle(around: { x: number; y: number } | null): void {
    const { view, video, box } = this
    if (!view || !video) return
    const x = around ? view.x + around.x * video.width * view.scale : box.width / 2
    const y = around ? view.y + around.y * video.height * view.scale : box.height / 2
    this.change(toggleZoom(view, x, y, video, box))
  }

  /** Ponto do Mac sob o dedo, de 0 a 1 em cada eixo. null fora da imagem. */
  locate(x: number, y: number): { x: number; y: number } | null {
    if (!this.view || !this.video) return null
    const point = {
      x: (x - this.view.x) / (this.video.width * this.view.scale),
      y: (y - this.view.y) / (this.video.height * this.view.scale),
    }
    return point.x >= 0 && point.x <= 1 && point.y >= 0 && point.y <= 1 ? point : null
  }

  /** Largura da imagem inteira, em pontos do iPhone, com o zoom atual. */
  get shownWidth(): number {
    return this.view && this.video ? this.video.width * this.view.scale : 0
  }

  destroy(): void {
    cancelAnimationFrame(this.pending)
    this.image?.close()
    this.image = null
  }

  private get video(): Size | null {
    return this.image && { width: this.image.displayWidth, height: this.image.displayHeight }
  }

  private get isFit(): boolean {
    return !this.view || !this.video || this.view.scale <= fitScale(this.video, this.box) * 1.01
  }

  private change(view: View): void {
    if (!this.video) return
    this.view = settle(view, this.video, this.box)
    const { isFit } = this
    if (isFit !== this.wasFit) this.onFitChange(isFit)
    this.wasFit = isFit
    cancelAnimationFrame(this.pending)
    this.pending = requestAnimationFrame(() => this.draw())
  }

  /** Trocar a qualidade muda os pixels do vídeo, mas a pessoa continua vendo o mesmo pedaço. */
  private rescaled(before: Size | null, video: Size): View {
    if (!before || !this.view) return fitView(video, this.box)
    return settle({ ...this.view, scale: this.view.scale * (before.width / video.width) }, video, this.box)
  }

  private draw(): void {
    const { context, image, view, video } = this
    if (!context || !image || !view || !video) return
    const ratio = window.devicePixelRatio || 1
    const scale = view.scale * ratio
    context.fillStyle = '#08090b'
    context.fillRect(0, 0, this.canvas.width, this.canvas.height)
    context.imageSmoothingQuality = 'high'
    context.drawImage(image, view.x * ratio, view.y * ratio, video.width * scale, video.height * scale)
  }
}
