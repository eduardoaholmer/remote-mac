import CoreGraphics
import Foundation

package enum ScreenQuality: String, Codable, Sendable, CaseIterable {
    case light, balanced, sharp

    var maxWidth: Int { switch self { case .light: 1280; case .balanced: 1920; case .sharp: 2560 } }
    var bitsPerSecond: Int { switch self { case .light: 1_200_000; case .balanced: 3_000_000; case .sharp: 6_000_000 } }
    var framesPerSecond: Int { self == .light ? 20 : 30 }
}

/// O que o iPhone precisa para configurar o decodificador.
package struct VideoFormat: Equatable, Sendable {
    let codec: String
    let description: Data
    let width: Int
    let height: Int
    /// Largura da tela em pontos, a unidade da rolagem.
    let displayWidth: Int
}

package struct VideoFrame: Equatable, Sendable {
    static let marker: UInt8 = 1
    let sequence: UInt32
    let isKey: Bool
    let data: Data

    /// Tipo, quadro completo ou não, número do quadro (big-endian) e o H.264.
    var encoded: Data {
        var packet = Data(capacity: data.count + 6)
        packet.append(Self.marker)
        packet.append(isKey ? 1 : 0)
        withUnsafeBytes(of: sequence.bigEndian) { packet.append(contentsOf: $0) }
        packet.append(data)
        return packet
    }
}

package struct ScreenStats: Codable, Equatable, Sendable {
    let framesPerSecond: Int
    let kilobitsPerSecond: Int
    /// Da captura no Mac até o Mac saber que o quadro apareceu no iPhone.
    let delayMs: Int
    let worstDelayMs: Int
}

package enum ScreenEvent: Sendable {
    case format(VideoFormat)
    case frame(VideoFrame)
    case stats(ScreenStats)
    /// Parou sem que ninguém pedisse.
    case failed
}

package protocol ScreenStream: AnyObject, Sendable {
    /// O iPhone mostrou este quadro.
    func acknowledge(_ sequence: UInt32)
    func stop()
}

@MainActor
package protocol ScreenSharing: AnyObject {
    var isPermitted: Bool { get }
    func start(_ quality: ScreenQuality, onEvent: @escaping @MainActor (ScreenEvent) -> Void) -> any ScreenStream
}

@MainActor
package final class ScreenSharer: ScreenSharing {
    private var streams: UInt32 = 0

    package init() {}

    package var isPermitted: Bool { CGPreflightScreenCaptureAccess() }

    /// Mostra o aviso do macOS que leva a Ajustes do Sistema.
    package func requestPermission() { CGRequestScreenCaptureAccess() }

    package func start(_ quality: ScreenQuality, onEvent: @escaping @MainActor (ScreenEvent) -> Void) -> any ScreenStream {
        // Cada transmissão numera a partir de um ponto próprio: uma confirmação atrasada da
        // anterior não pode valer para esta.
        streams &+= 1
        let pipeline = ScreenPipeline(quality: quality, firstSequence: streams << 20) { event in
            DispatchQueue.main.async { MainActor.assumeIsolated { onEvent(event) } }
        }
        pipeline.start()
        return pipeline
    }
}
