import Darwin
import Foundation

enum FileTransferEvent: Sendable {
    case chunk(Data)
    case finished
    case failed
}

/// Envia um arquivo em pedaços, sem passar do que o iPhone confirma ter recebido.
final class FileTransfer: @unchecked Sendable {
    static let chunk = 64 * 1024
    /// Quanto pode estar a caminho.
    static let window = 512 * 1024

    let id: UInt32
    private let queue = DispatchQueue(label: "app.remotemac.file")
    private let descriptor: Int32
    private let onEvent: @MainActor (FileTransferEvent) -> Void
    private var remaining: Int
    private var inFlight = 0
    private var isOver = false

    init(id: UInt32, file: OpenFile, onEvent: @escaping @MainActor (FileTransferEvent) -> Void) {
        self.id = id
        descriptor = file.descriptor
        remaining = file.size
        self.onEvent = onEvent
        queue.async { self.advance() }
    }

    func confirm(_ bytes: Int) {
        queue.async { [self] in
            inFlight = max(0, inFlight - bytes)
            advance()
        }
    }

    func cancel() { queue.async { self.finish(nil) } }

    private func advance() {
        while !isOver, remaining > 0, inFlight < Self.window {
            var buffer = Data(count: min(Self.chunk, remaining))
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            // O arquivo encolheu ou sumiu no meio do caminho.
            guard count > 0 else { return finish(.failed) }
            remaining -= count
            inFlight += count
            emit(.chunk(buffer.prefix(count)))
        }
        if remaining == 0 { finish(.finished) }
    }

    private func finish(_ event: FileTransferEvent?) {
        guard !isOver else { return }
        isOver = true
        close(descriptor)
        if let event { emit(event) }
    }

    private func emit(_ event: FileTransferEvent) {
        DispatchQueue.main.async { [onEvent] in MainActor.assumeIsolated { onEvent(event) } }
    }
}
