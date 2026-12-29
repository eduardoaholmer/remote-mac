import CoreMedia
import Foundation
import IOKit.pwr_mgt
import os
import ScreenCaptureKit

/// Captura, codifica e controla o ritmo. Todo o estado vive em `queue`.
///
/// O iPhone confirma cada quadro que mostra. Com `maxInFlight` quadros sem confirmação, o Mac para
/// de codificar e guarda só a imagem mais nova. Em rede ruim a tela perde fluidez, mas não acumula
/// atraso, e nenhum quadro codificado é descartado.
final class ScreenPipeline: NSObject, ScreenStream, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let maxInFlight = 4
    /// Depois que a tela para, a mesma imagem é reenviada para o texto ganhar nitidez.
    private static let refinements = 6
    private static let refineAfter: TimeInterval = 0.12

    private struct Image { let buffer: CVPixelBuffer; let capturedAt: TimeInterval }

    private let queue = DispatchQueue(label: "app.remotemac.screen", qos: .userInteractive)
    private let quality: ScreenQuality
    private let emit: @Sendable (ScreenEvent) -> Void
    private var isStopped = false
    private var stream: SCStream?
    private var encoder: VideoEncoder?
    private var displayAwake: PowerAssertion?
    private var waiting: Image?
    private var shown: Image?
    private var refinementsLeft = 0
    private var refineTimer: DispatchSourceTimer?
    private var isEncoding = false
    private var lastTime = CMTime.invalid
    private var sequence: UInt32
    private var inFlight: [(sequence: UInt32, sentAt: TimeInterval, capturedAt: TimeInterval?)] = []
    private var bitrate: BitrateController
    private var bitrateTimer: DispatchSourceTimer?
    private var meter = ScreenMeter()
    private var statsTimer: DispatchSourceTimer?

    init(quality: ScreenQuality, firstSequence: UInt32, emit: @escaping @Sendable (ScreenEvent) -> Void) {
        self.quality = quality
        self.emit = emit
        sequence = firstSequence
        bitrate = BitrateController(ceiling: quality.bitsPerSecond)
    }

    // MARK: Controle

    func start() {
        // Sem monitor aceso o macOS não lista nenhuma tela para capturar.
        Wake.now()
        queue.async { [self] in
            displayAwake = PowerAssertion(kIOPMAssertPreventUserIdleDisplaySleep, reason: "Remote Mac: tela em uso no iPhone")
        }
        Task { await open() }
    }

    func stop() {
        queue.async { [self] in close() }
    }

    func acknowledge(_ sequence: UInt32) {
        queue.async { [self] in
            guard let index = inFlight.firstIndex(where: { $0.sequence == sequence }) else { return }
            bitrate.arrived(after: Self.now - inFlight[index].sentAt)
            if let capturedAt = inFlight[index].capturedAt { meter.delay(Self.now - capturedAt) }
            inFlight.removeSubrange(...index)
            pump()
        }
    }

    private func open() async {
        do {
            let filter = try await Self.mainDisplay()
            let size = Self.size(of: filter, maxWidth: quality.maxWidth)
            let displayWidth = Int(filter.contentRect.width)
            let configuration = SCStreamConfiguration()
            configuration.width = size.width
            configuration.height = size.height
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(quality.framesPerSecond))
            configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            configuration.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
            configuration.colorSpaceName = CGColorSpace.sRGB
            configuration.queueDepth = 6
            configuration.showsCursor = true
            let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            let isWanted = queue.sync {
                guard !isStopped else { return false }
                encoder = VideoEncoder(width: size.width, height: size.height, displayWidth: displayWidth, quality: quality)
                self.stream = stream
                startTimers()
                return encoder != nil
            }
            guard isWanted else { return fail("codificador indisponível ou transmissão já encerrada") }
            try await stream.startCapture()
            // stop() pode ter chegado durante a abertura, quando ainda não havia o que parar.
            if queue.sync(execute: { isStopped }) { try? await stream.stopCapture() }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func fail(_ reason: String) {
        queue.async { [self] in
            guard !isStopped else { return }
            Self.logger.error("Tela interrompida: \(reason, privacy: .public)")
            close()
            emit(.failed)
        }
    }

    private func close() {
        guard !isStopped else { return }
        isStopped = true
        refineTimer?.cancel()
        statsTimer?.cancel()
        bitrateTimer?.cancel()
        stream?.stopCapture { _ in }
        stream = nil
        encoder = nil
        waiting = nil
        shown = nil
        displayAwake = nil
        let quality = quality.rawValue, summary = meter.summary
        Self.logger.notice("Tela encerrada: \(quality, privacy: .public), \(summary, privacy: .public)")
    }

    // MARK: Captura

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        // Só chegam imagens novas quando algo muda na tela.
        guard !isStopped, let status = attachments?.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let buffer = sample.imageBuffer else { return }
        waiting = Image(buffer: buffer, capturedAt: sample.presentationTimeStamp.seconds)
        pump()
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { fail(error.localizedDescription) }

    // MARK: Ritmo

    private func pump() {
        guard !isStopped, !isEncoding, inFlight.count < Self.maxInFlight else { return }
        if let image = waiting {
            waiting = nil
            shown = image
            refinementsLeft = Self.refinements
            encode(image, isRefinement: false)
        }
    }

    private func refine() {
        guard !isStopped, !isEncoding, waiting == nil, refinementsLeft > 0, let shown,
              inFlight.count < Self.maxInFlight else { return }
        refinementsLeft -= 1
        encode(shown, isRefinement: true)
    }

    private func encode(_ image: Image, isRefinement: Bool) {
        isEncoding = true
        var time = CMClockGetTime(CMClockGetHostTimeClock())
        if lastTime.isValid, time <= lastTime { time = lastTime + CMTime(value: 1, timescale: 1000) }
        lastTime = time
        let capturedAt = isRefinement ? nil : image.capturedAt
        encoder?.encode(image.buffer, at: time) { [self] output in
            queue.async { [self] in
                isEncoding = false
                guard !isStopped else { return }
                if let output { send(output, capturedAt: capturedAt) }
                scheduleRefinement()
                pump()
            }
        }
    }

    private func send(_ output: VideoEncoder.Output, capturedAt: TimeInterval?) {
        if let format = output.format { emit(.format(format)) }
        sequence &+= 1
        inFlight.append((sequence, Self.now, capturedAt))
        meter.sent(bytes: output.data.count, isNew: capturedAt != nil)
        emit(.frame(VideoFrame(sequence: sequence, isKey: output.isKey, data: output.data)))
    }

    private func scheduleRefinement() {
        refineTimer?.cancel()
        guard refinementsLeft > 0 else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.refineAfter)
        timer.setEventHandler { [weak self] in self?.refine() }
        timer.resume()
        refineTimer = timer
    }

    private func startTimers() {
        statsTimer = every(1) { [weak self] in
            guard let self, let stats = meter.lap() else { return }
            emit(.stats(stats))
        }
        bitrateTimer = every(0.4) { [weak self] in
            guard let self, let rate = bitrate.adjust(oldestWait: inFlight.first.map { Self.now - $0.sentAt }) else { return }
            encoder?.setBitrate(rate)
        }
    }

    private func every(_ seconds: TimeInterval, _ action: @escaping @Sendable () -> Void) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + seconds, repeating: seconds)
        timer.setEventHandler(handler: action)
        timer.resume()
        return timer
    }

    // MARK: Apoio

    private static let logger = Logger(subsystem: "app.remotemac.agent", category: "screen")
    /// O mesmo relógio das imagens do ScreenCaptureKit.
    private static var now: TimeInterval { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    private static func mainDisplay() async throws -> SCContentFilter {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let main = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == main }) ?? content.displays.first else {
            throw CocoaError(.featureUnsupported)
        }
        return SCContentFilter(display: display, excludingWindows: [])
    }

    private static func size(of filter: SCContentFilter, maxWidth: Int) -> (width: Int, height: Int) {
        let scale = CGFloat(filter.pointPixelScale)
        return fit(width: filter.contentRect.width * scale, height: filter.contentRect.height * scale, maxWidth: maxWidth)
    }

    /// Reduz sem ampliar. O H.264 exige lados pares.
    static func fit(width: Double, height: Double, maxWidth: Int) -> (width: Int, height: Int) {
        let factor = min(1, Double(maxWidth) / width)
        return (Int(width * factor / 2) * 2, Int(height * factor / 2) * 2)
    }
}

/// Números da transmissão, sem nada do conteúdo.
struct ScreenMeter {
    private var frames = 0, bytes = 0
    private var delays: [TimeInterval] = []
    private var totalFrames = 0, totalBytes = 0, laps = 0
    private var allDelays: [TimeInterval] = []

    mutating func sent(bytes: Int, isNew: Bool) {
        self.bytes += bytes
        if isNew { frames += 1 }
    }

    mutating func delay(_ seconds: TimeInterval) { delays.append(seconds) }

    /// Fecha um segundo. Devolve nil se a tela ficou parada.
    mutating func lap() -> ScreenStats? {
        defer { frames = 0; bytes = 0; delays = [] }
        guard frames > 0 || bytes > 0 || !delays.isEmpty else { return nil }
        laps += 1
        totalFrames += frames
        totalBytes += bytes
        // Uma transmissão longa não pode crescer sem limite na memória.
        if allDelays.count < 50_000 { allDelays += delays }
        return ScreenStats(
            framesPerSecond: frames, kilobitsPerSecond: bytes * 8 / 1000,
            delayMs: Self.percentile(delays, 0.5), worstDelayMs: Self.percentile(delays, 1)
        )
    }

    var summary: String {
        guard laps > 0 else { return "sem quadros" }
        return "\(totalFrames / laps) quadros/s, \(totalBytes * 8 / 1000 / laps) kb/s em \(laps) s com movimento, atraso "
            + "mediano \(Self.percentile(allDelays, 0.5)) ms, 95% até \(Self.percentile(allDelays, 0.95)) ms"
    }

    private static func percentile(_ values: [TimeInterval], _ share: Double) -> Int {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return Int((sorted[Int(Double(sorted.count - 1) * share)] * 1000).rounded())
    }
}
