export interface Size {
  width: number
  height: number
}

/** Onde a imagem do Mac fica na tela do iPhone. `scale` é em pontos do iPhone por pixel do vídeo. */
export interface View {
  scale: number
  x: number
  y: number
}

/** Larguras da imagem inteira, em pontos. Assim o zoom não muda com a qualidade do vídeo. */
const MAX_WIDTH = 3840
/** Toque duplo: o texto do Mac fica perto do tamanho natural. */
const READING_WIDTH = 1280

export const fitScale = (video: Size, box: Size): number => Math.min(box.width / video.width, box.height / video.height)

const place = (offset: number, image: number, box: number): number =>
  image <= box ? (box - image) / 2 : Math.min(0, Math.max(box - image, offset))

/** Centraliza o que sobra e não deixa a imagem sair da tela. */
export function settle(view: View, video: Size, box: Size): View {
  const fit = fitScale(video, box)
  const scale = Math.min(Math.max(view.scale, fit), Math.max(MAX_WIDTH / video.width, fit))
  return {
    scale,
    x: place(view.x, video.width * scale, box.width),
    y: place(view.y, video.height * scale, box.height),
  }
}

export const fitView = (video: Size, box: Size): View => settle({ scale: 0, x: 0, y: 0 }, video, box)

/** O ponto do Mac sob o dedo continua sob o dedo. */
export function zoomAt(view: View, scale: number, x: number, y: number, video: Size, box: Size): View {
  const target = settle({ ...view, scale }, video, box).scale
  const ratio = target / view.scale
  return settle({ scale: target, x: x - (x - view.x) * ratio, y: y - (y - view.y) * ratio }, video, box)
}

export function toggleZoom(view: View, x: number, y: number, video: Size, box: Size): View {
  const isFit = view.scale <= fitScale(video, box) * 1.01
  return isFit ? zoomAt(view, READING_WIDTH / video.width, x, y, video, box) : fitView(video, box)
}
