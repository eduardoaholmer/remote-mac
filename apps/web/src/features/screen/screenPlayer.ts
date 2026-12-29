import type { VideoFormat, VideoPacket } from '@remote-mac/protocol'
import { fromBase64Url } from '@/services/base64url'

export const canPlayScreen = (): boolean => typeof VideoDecoder !== 'undefined'

interface PlayerDeps {
  /** Quem recebe a imagem precisa fechá-la. */
  onImage: (image: VideoFrame) => void
  onShown: (sequence: number) => void
  onFailure: () => void
}

/** Decodifica com o chip do iPhone. O número do quadro viaja como timestamp. */
export class ScreenPlayer {
  private decoder: VideoDecoder | null = null

  constructor(private readonly deps: PlayerDeps) {}

  configure(format: VideoFormat): void {
    this.close()
    const decoder = new VideoDecoder({
      output: (image) => {
        const sequence = image.timestamp
        this.deps.onImage(image)
        this.deps.onShown(sequence)
      },
      error: () => {
        if (this.decoder === decoder) this.fail()
      },
    })
    this.decoder = decoder
    try {
      decoder.configure({
        codec: format.codec,
        description: fromBase64Url(format.description),
        codedWidth: format.width,
        codedHeight: format.height,
        optimizeForLatency: true,
      })
    } catch {
      this.fail()
    }
  }

  /** Quadros de uma transmissão anterior chegam antes do novo formato e são ignorados. */
  push({ sequence, isKey, data }: VideoPacket): void {
    if (this.decoder?.state !== 'configured') return
    try {
      this.decoder.decode(new EncodedVideoChunk({ type: isKey ? 'key' : 'delta', timestamp: sequence, data }))
    } catch {
      this.fail()
    }
  }

  close(): void {
    const { decoder } = this
    this.decoder = null
    if (decoder && decoder.state !== 'closed') decoder.close()
  }

  private fail(): void {
    this.close()
    this.deps.onFailure()
  }
}
