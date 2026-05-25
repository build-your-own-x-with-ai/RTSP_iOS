import Foundation
import VideoToolbox
import CoreMedia
import CoreVideo

actor H264Decoder {
    private var decompressionSession: VTDecompressionSession?
    private var formatDescription: CMFormatDescription?
    private var sps: Data?
    private var pps: Data?

    var onFrameDecoded: ((CVPixelBuffer, CMTime) -> Void)?
    var onDebugMessage: ((DebugMessage) -> Void)?

    func setDebugMessageHandler(_ handler: @escaping (DebugMessage) -> Void) {
        self.onDebugMessage = handler
    }

    func setFrameDecodedHandler(_ handler: @escaping (CVPixelBuffer, CMTime) -> Void) {
        self.onFrameDecoded = handler
    }

    func configure(sps: Data, pps: Data) async throws {
        self.sps = sps
        self.pps = pps

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "配置解码器，SPS: \(sps.count) 字节，PPS: \(pps.count) 字节"))

        // 打印 SPS/PPS 的十六进制用于调试
        let spsHex = sps.map { String(format: "%02x", $0) }.joined()
        let ppsHex = pps.map { String(format: "%02x", $0) }.joined()
        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "SPS hex: \(spsHex)"))
        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "PPS hex: \(ppsHex)"))

        // 创建 format description
        // 注意：SPS/PPS 数据不应包含起始码（00 00 00 01 或 00 00 01）
        let parameterSetPointers: [UnsafePointer<UInt8>] = [
            sps.withUnsafeBytes { $0.baseAddress!.assumingMemoryBound(to: UInt8.self) },
            pps.withUnsafeBytes { $0.baseAddress!.assumingMemoryBound(to: UInt8.self) }
        ]

        let parameterSetSizes: [Int] = [sps.count, pps.count]

        var formatDesc: CMFormatDescription?
        let status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
            allocator: kCFAllocatorDefault,
            parameterSetCount: 2,
            parameterSetPointers: parameterSetPointers,
            parameterSetSizes: parameterSetSizes,
            nalUnitHeaderLength: 4,
            formatDescriptionOut: &formatDesc
        )

        guard status == noErr, let formatDesc = formatDesc else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "创建 format description 失败: \(status)"))
            throw DecoderError.formatDescriptionCreationFailed
        }

        self.formatDescription = formatDesc
        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "Format description 创建成功"))

        // 创建解压缩会话
        try await createDecompressionSession()
    }

    private func createDecompressionSession() async throws {
        guard let formatDescription = formatDescription else {
            throw DecoderError.noFormatDescription
        }

        // 解压缩会话的输出回调
        var callback = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { (
                decompressionOutputRefCon: UnsafeMutableRawPointer?,
                sourceFrameRefCon: UnsafeMutableRawPointer?,
                status: OSStatus,
                infoFlags: VTDecodeInfoFlags,
                imageBuffer: CVImageBuffer?,
                presentationTimeStamp: CMTime,
                presentationDuration: CMTime
            ) in
                guard status == noErr, let imageBuffer = imageBuffer else {
                    return
                }

                let decoder = Unmanaged<H264Decoder>.fromOpaque(decompressionOutputRefCon!).takeUnretainedValue()

                Task {
                    await decoder.handleDecodedFrame(imageBuffer, presentationTimeStamp)
                }
            },
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
        )

        // 解压缩会话属性
        let destinationPixelBufferAttributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey: true
        ]

        var session: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: formatDescription,
            decoderSpecification: nil,
            imageBufferAttributes: destinationPixelBufferAttributes as CFDictionary,
            outputCallback: &callback,
            decompressionSessionOut: &session
        )

        guard status == noErr, let session = session else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "创建解压缩会话失败: \(status)"))
            throw DecoderError.decompressionSessionCreationFailed
        }

        self.decompressionSession = session
        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "解压缩会话创建成功"))
    }

    func decode(nalUnit: NALUnit, timestamp: UInt32) async throws {
        guard let decompressionSession = decompressionSession else {
            throw DecoderError.noDecompressionSession
        }

        // 跳过 SPS/PPS，它们已经在配置时使用
        if nalUnit.type == .sps || nalUnit.type == .pps {
            return
        }

        // 只解码视频帧（IDR 和非 IDR slice）
        guard nalUnit.type == .idr || nalUnit.type == .slice else {
            return
        }

        // 转换为 AVCC 格式（4 字节长度 + NAL data）
        var nalData = Data()
        var length = UInt32(nalUnit.data.count).bigEndian
        nalData.append(Data(bytes: &length, count: 4))
        nalData.append(nalUnit.data)

        // 创建 CMBlockBuffer
        var blockBuffer: CMBlockBuffer?
        let status1 = nalData.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> OSStatus in
            CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: nalData.count,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: nalData.count,
                flags: 0,
                blockBufferOut: &blockBuffer
            )
        }

        guard status1 == noErr, let blockBuffer = blockBuffer else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "创建 block buffer 失败: \(status1)"))
            return
        }

        // 写入数据到 block buffer
        let status2 = nalData.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> OSStatus in
            CMBlockBufferReplaceDataBytes(
                with: buffer.baseAddress!,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: nalData.count
            )
        }

        guard status2 == noErr else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "写入 block buffer 失败: \(status2)"))
            return
        }

        // 创建 CMSampleBuffer
        var sampleBuffer: CMSampleBuffer?
        let status3 = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 0,
            sampleTimingArray: nil,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        )

        guard status3 == noErr, let sampleBuffer = sampleBuffer else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "创建 sample buffer 失败: \(status3)"))
            return
        }

        // 解码
        var flagsOut: VTDecodeInfoFlags = []
        let status4 = VTDecompressionSessionDecodeFrame(
            decompressionSession,
            sampleBuffer: sampleBuffer,
            flags: [._EnableAsynchronousDecompression],
            frameRefcon: nil,
            infoFlagsOut: &flagsOut
        )

        if status4 != noErr {
            let errorMessage: String
            switch status4 {
            case -12712:
                errorMessage = "解码失败 (kVTVideoDecoderBadDataErr): NAL unit 数据损坏或格式错误"
            case -12909:
                errorMessage = "解码失败 (kVTVideoDecoderMalfunctionErr): 解码器故障"
            case -12911:
                errorMessage = "解码失败 (kVTVideoDecoderNotAvailableNowErr): 解码器暂时不可用"
            default:
                errorMessage = "解码失败: \(status4)"
            }
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: errorMessage))
        }
    }

    private func handleDecodedFrame(_ imageBuffer: CVImageBuffer, _ presentationTime: CMTime) async {
        onFrameDecoded?(imageBuffer, presentationTime)
    }

    func flush() async {
        guard let decompressionSession = decompressionSession else { return }
        VTDecompressionSessionWaitForAsynchronousFrames(decompressionSession)
    }

    func reset() async {
        if let session = decompressionSession {
            VTDecompressionSessionInvalidate(session)
        }
        decompressionSession = nil
        formatDescription = nil
        sps = nil
        pps = nil

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "解码器已重置"))
    }

    private func notifyDebug(_ message: DebugMessage) async {
        onDebugMessage?(message)
    }
}

enum DecoderError: Error {
    case formatDescriptionCreationFailed
    case decompressionSessionCreationFailed
    case noFormatDescription
    case noDecompressionSession
}
