import AVFoundation
import Foundation

public enum Mp4MuxerError: Error, LocalizedError {
    case missingVideoTrack
    case exportSessionCreationFailed
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingVideoTrack:
            return "ترک ویدیو برای ترکیب یافت نشد"
        case .exportSessionCreationFailed:
            return "امکان ایجاد جلسه ترکیب ویدیو وجود ندارد"
        case .exportFailed(let reason):
            return "خطا در ترکیب صدا و تصویر: \(reason)"
        }
    }
}

/// Lossless native Apple AVFoundation MP4 muxer (zero FFmpeg needed).
/// Combines YouTube adaptive H.264 (`avc1`) video + AAC (`mp4a`) audio into a single `.mp4`.
/// Uses `AVAssetExportPresetPassthrough` first and automatically falls back to lossless `AVAssetReader` + `AVAssetWriter`
/// sample-buffer passthrough for fragmented YouTube DASH fMP4 files.
public enum AVFoundationMp4Muxer {
    public static func mux(videoURL: URL, audioURL: URL, outputURL: URL) async throws {
        do {
            try await muxWithExportSession(videoURL: videoURL, audioURL: audioURL, outputURL: outputURL)
            let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
            if size > 0 { return }
        } catch {
            // Fall through to lossless AVAssetReader + AVAssetWriter passthrough
        }

        try await muxWithAssetWriterPassthrough(videoURL: videoURL, audioURL: audioURL, outputURL: outputURL)
    }

    private static func muxWithExportSession(videoURL: URL, audioURL: URL, outputURL: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw Mp4MuxerError.missingVideoTrack
        }

        let videoDuration = try await videoAsset.load(.duration)
        let videoRange = CMTimeRange(start: .zero, duration: videoDuration)

        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw Mp4MuxerError.missingVideoTrack
        }
        try compVideoTrack.insertTimeRange(videoRange, of: sourceVideoTrack, at: .zero)
        if let transform = try? await sourceVideoTrack.load(.preferredTransform) {
            compVideoTrack.preferredTransform = transform
        }

        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        if let sourceAudioTrack = audioTracks.first,
           let compAudioTrack = composition.addMutableTrack(
               withMediaType: .audio,
               preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            let audioDuration = try await audioAsset.load(.duration)
            let minDuration = CMTimeMinimum(videoDuration, audioDuration)
            let audioRange = CMTimeRange(start: .zero, duration: minDuration)
            try compAudioTrack.insertTimeRange(audioRange, of: sourceAudioTrack, at: .zero)
        }

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetPassthrough
        ) else {
            throw Mp4MuxerError.exportSessionCreationFailed
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.shouldOptimizeForNetworkUse = true

        await exportSession.export()

        if exportSession.status != .completed {
            let msg = exportSession.error?.localizedDescription ?? "وضعیت \(exportSession.status.rawValue)"
            throw Mp4MuxerError.exportFailed(msg)
        }
    }

    /// Lossless sample-buffer passthrough muxer (`outputSettings: nil`) that handles YouTube fragmented DASH fMP4 reliably.
    private static func muxWithAssetWriterPassthrough(videoURL: URL, audioURL: URL, outputURL: URL) async throws {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw Mp4MuxerError.missingVideoTrack
        }
        let audioTrack = try? await audioAsset.loadTracks(withMediaType: .audio).first

        let videoFormatDesc = try? await videoTrack.load(.formatDescriptions).first
        let videoTransform = (try? await videoTrack.load(.preferredTransform)) ?? .identity
        let audioFormatDesc = try? await audioTrack?.load(.formatDescriptions).first

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        // Video reader + writer input (passthrough: nil settings)
        let videoReader = try AVAssetReader(asset: videoAsset)
        let videoReaderOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
        videoReaderOutput.alwaysCopiesSampleData = false
        guard videoReader.canAdd(videoReaderOutput) else {
            throw Mp4MuxerError.exportFailed("خواندن ترک ویدیو ممکن نشد")
        }
        videoReader.add(videoReaderOutput)

        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: videoFormatDesc)
        videoWriterInput.expectsMediaDataInRealTime = false
        videoWriterInput.transform = videoTransform
        guard writer.canAdd(videoWriterInput) else {
            throw Mp4MuxerError.exportFailed("افزودن ترک ویدیو به خروجی ممکن نشد")
        }
        writer.add(videoWriterInput)

        // Optional Audio reader + writer input (passthrough: nil settings)
        var audioReader: AVAssetReader?
        var audioReaderOutput: AVAssetReaderTrackOutput?
        var audioWriterInput: AVAssetWriterInput?

        if let audioTrack {
            let ar = try AVAssetReader(asset: audioAsset)
            let aro = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
            aro.alwaysCopiesSampleData = false
            let awi = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: audioFormatDesc)
            awi.expectsMediaDataInRealTime = false
            if ar.canAdd(aro) && writer.canAdd(awi) {
                ar.add(aro)
                writer.add(awi)
                audioReader = ar
                audioReaderOutput = aro
                audioWriterInput = awi
            }
        }

        guard writer.startWriting() else {
            throw Mp4MuxerError.exportFailed(writer.error?.localizedDescription ?? "شروع نوشتن فایل خروجی ناموفق بود")
        }
        guard videoReader.startReading() else {
            throw Mp4MuxerError.exportFailed(videoReader.error?.localizedDescription ?? "شروع خواندن ویدیو ناموفق بود")
        }
        if let audioReader, !audioReader.startReading() {
            throw Mp4MuxerError.exportFailed(audioReader.error?.localizedDescription ?? "شروع خواندن صدا ناموفق بود")
        }

        writer.startSession(atSourceTime: .zero)

        let copyVideo = Task.detached(priority: .userInitiated) {
            await Self.pumpSamples(from: videoReaderOutput, to: videoWriterInput)
        }
        let copyAudio: Task<Void, Never>? = if let audioReaderOutput, let audioWriterInput {
            Task.detached(priority: .userInitiated) {
                await Self.pumpSamples(from: audioReaderOutput, to: audioWriterInput)
            }
        } else {
            nil
        }

        await copyVideo.value
        await copyAudio?.value

        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }

        if writer.status != .completed {
            let msg = writer.error?.localizedDescription ?? "وضعیت \(writer.status.rawValue)"
            throw Mp4MuxerError.exportFailed(msg)
        }
    }

    private struct UncheckedSendableBox<T>: @unchecked Sendable {
        let value: T
    }

    private static func pumpSamples(from output: AVAssetReaderTrackOutput, to input: AVAssetWriterInput) async {
        let queue = DispatchQueue(label: "ir.khs.save.mux.\(UUID().uuidString)")
        let outBox = UncheckedSendableBox(value: output)
        let inBox = UncheckedSendableBox(value: input)
        await withCheckedContinuation { continuation in
            inBox.value.requestMediaDataWhenReady(on: queue) {
                let writerInput = inBox.value
                let readerOutput = outBox.value
                while writerInput.isReadyForMoreMediaData {
                    if let sample = readerOutput.copyNextSampleBuffer() {
                        if !writerInput.append(sample) {
                            writerInput.markAsFinished()
                            continuation.resume()
                            return
                        }
                    } else {
                        writerInput.markAsFinished()
                        continuation.resume()
                        return
                    }
                }
            }
        }
    }

    /// Extracts a JPEG frame thumbnail from a local video file using `AVAssetImageGenerator`.
    public static func extractVideoThumbnailData(from videoURL: URL) async -> Data? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 1280)

        let times: [CMTime] = [
            CMTime(seconds: 0.4, preferredTimescale: 600),
            CMTime(seconds: 0.0, preferredTimescale: 600)
        ]

        for time in times {
            if let cgImage = try? await generator.image(at: time).image {
                return jpegData(from: cgImage)
            }
        }
        return nil
    }

    private static func jpegData(from cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
