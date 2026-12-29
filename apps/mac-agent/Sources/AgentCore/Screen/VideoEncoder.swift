import CoreMedia
import Foundation
import VideoToolbox

/// H.264 pelo chip, sem quadros futuros: cada imagem sai assim que entra.
final class VideoEncoder {
    struct Output: Sendable {
        let format: VideoFormat?
        let isKey: Bool
        let data: Data
    }

    private let session: VTCompressionSession
    private let width: Int
    private let height: Int
    private let displayWidth: Int

    init?(width: Int, height: Int, displayWidth: Int, quality: ScreenQuality) {
        var created: VTCompressionSession?
        let specification = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true] as CFDictionary
        let status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264,
            encoderSpecification: specification, imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &created
        )
        guard status == noErr, let created else { return nil }
        session = created
        self.width = width
        self.height = height
        self.displayWidth = displayWidth
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_High_AutoLevel,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_AverageBitRate: quality.bitsPerSecond,
            kVTCompressionPropertyKey_ExpectedFrameRate: quality.framesPerSecond,
            // Nada se perde no caminho, então só o primeiro quadro precisa ser completo.
            kVTCompressionPropertyKey_MaxKeyFrameInterval: Int32.max,
            kVTCompressionPropertyKey_ColorPrimaries: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kVTCompressionPropertyKey_TransferFunction: kCVImageBufferTransferFunction_ITU_R_709_2,
            kVTCompressionPropertyKey_YCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
        ]
        VTSessionSetProperties(session, propertyDictionary: properties as CFDictionary)
        VTCompressionSessionPrepareToEncodeFrames(session)
    }

    deinit { VTCompressionSessionInvalidate(session) }

    func setBitrate(_ bitsPerSecond: Int) {
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: bitsPerSecond as CFNumber)
    }

    /// `completion` recebe nil se o codificador descartou o quadro. Pode vir de outra thread.
    func encode(_ image: CVPixelBuffer, at time: CMTime, completion: @escaping @Sendable (Output?) -> Void) {
        let width = width, height = height, displayWidth = displayWidth
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: image, presentationTimeStamp: time, duration: .invalid,
            frameProperties: nil, infoFlagsOut: nil
        ) { status, _, sample in
            guard status == noErr, let sample, let data = try? sample.dataBuffer?.dataBytes() else {
                return completion(nil)
            }
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
            let isKey = attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
            let format = isKey ? Self.format(of: sample, width: width, height: height, displayWidth: displayWidth) : nil
            completion(Output(format: format, isKey: isKey, data: data))
        }
        if status != noErr { completion(nil) }
    }

    private static func format(of sample: CMSampleBuffer, width: Int, height: Int, displayWidth: Int) -> VideoFormat? {
        guard let description = sample.formatDescription,
              let atoms = CMFormatDescriptionGetExtension(
                  description, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms
              ) as? [String: Any],
              let record = atoms["avcC"] as? Data, record.count > 3
        else { return nil }
        let profile = record.dropFirst().prefix(3).map { String(format: "%02x", $0) }.joined()
        return VideoFormat(codec: "avc1.\(profile)", description: record, width: width, height: height, displayWidth: displayWidth)
    }
}
