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
        // Sanitize YouTube fragmented MP4 (fMP4) headers before opening with AVURLAsset:
        // YouTube writes total duration into `moov` (`mvhd`/`tkhd`/`mdhd`) even though `mvex` + `moof`
        // fragments carry the media, causing Apple CoreMedia to report 2x video duration!
        sanitizeFragmentedMp4Header(at: videoURL)
        sanitizeFragmentedMp4Header(at: audioURL)

        // Primary: AVMutableComposition + AVAssetExportPresetPassthrough.
        do {
            try await muxWithExportSession(videoURL: videoURL, audioURL: audioURL, outputURL: outputURL)
            let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
            if size > 0 { return }
        } catch {
            // Fall back to lossless sample-buffer passthrough (AVAssetReader + AVAssetWriter)
        }

        try await muxWithAssetWriterPassthrough(videoURL: videoURL, audioURL: audioURL, outputURL: outputURL)
    }

    /// Zeroes `mvhd`, `tkhd`, and `mdhd` durations inside a fragmented MP4's `moov` box (when `mvex` is present),
    /// per ISO 14496-12 §8.8.1, so CoreMedia computes exact 1x duration from `moof` fragments.
    public static func sanitizeFragmentedMp4Header(at fileURL: URL) {
        guard let handle = try? FileHandle(forUpdating: fileURL) else { return }
        defer { try? handle.close() }

        // Read first 64 KB (more than enough to contain `ftyp` + `moov`)
        guard let headerData = try? handle.read(upToCount: 65_536), headerData.count >= 16 else { return }
        var bytes = [UInt8](headerData)

        // Find top-level `moov` box
        var pos = 0
        var moovStart = -1
        var moovEnd = -1
        while pos + 8 <= bytes.count {
            let sz = Int(readUInt32BE(bytes, at: pos))
            let name = boxName(bytes, at: pos + 4)
            guard sz >= 8, pos + sz <= bytes.count else { break }
            if name == "moov" {
                moovStart = pos
                moovEnd = pos + sz
                break
            }
            pos += sz
        }
        guard moovStart >= 0, moovEnd > moovStart else { return }

        // Confirm this is a fragmented MP4 (contains `mvex` inside `moov`)
        guard containsChildBox(bytes, start: moovStart + 8, end: moovEnd, target: "mvex") else { return }

        var modified = false
        zeroDurationsInContainer(&bytes, start: moovStart + 8, end: moovEnd, modified: &modified)
        if modified {
            try? handle.seek(toOffset: UInt64(moovStart))
            try? handle.write(contentsOf: Data(bytes[moovStart..<moovEnd]))
        }
    }

    private static func containsChildBox(_ bytes: [UInt8], start: Int, end: Int, target: String) -> Bool {
        var pos = start
        while pos + 8 <= end {
            let sz = Int(readUInt32BE(bytes, at: pos))
            let name = boxName(bytes, at: pos + 4)
            guard sz >= 8, pos + sz <= end else { break }
            if name == target { return true }
            pos += sz
        }
        return false
    }

    private static func zeroDurationsInContainer(_ bytes: inout [UInt8], start: Int, end: Int, modified: inout Bool) {
        var pos = start
        while pos + 8 <= end {
            let sz = Int(readUInt32BE(bytes, at: pos))
            let name = boxName(bytes, at: pos + 4)
            guard sz >= 8, pos + sz <= end else { break }

            switch name {
            case "mvhd", "mdhd":
                if pos + 28 <= pos + sz {
                    let ver = bytes[pos + 8]
                    if ver == 0 && pos + 28 <= pos + sz {
                        zeroBytes(&bytes, at: pos + 24, count: 4)
                        modified = true
                    } else if ver == 1 && pos + 40 <= pos + sz {
                        zeroBytes(&bytes, at: pos + 32, count: 8)
                        modified = true
                    }
                }
            case "tkhd":
                if pos + 32 <= pos + sz {
                    let ver = bytes[pos + 8]
                    if ver == 0 && pos + 32 <= pos + sz {
                        zeroBytes(&bytes, at: pos + 28, count: 4)
                        modified = true
                    } else if ver == 1 && pos + 44 <= pos + sz {
                        zeroBytes(&bytes, at: pos + 36, count: 8)
                        modified = true
                    }
                }
            case "elst":
                // Clear non-zero segment duration inside edit list if it mirrors the full movie duration
                if pos + 16 <= pos + sz {
                    let ver = bytes[pos + 8]
                    let entryCount = Int(readUInt32BE(bytes, at: pos + 12))
                    if entryCount == 1 {
                        if ver == 0 && pos + 20 <= pos + sz {
                            zeroBytes(&bytes, at: pos + 16, count: 4)
                            modified = true
                        } else if ver == 1 && pos + 24 <= pos + sz {
                            zeroBytes(&bytes, at: pos + 16, count: 8)
                            modified = true
                        }
                    }
                }
            case "trak", "mdia", "edts":
                zeroDurationsInContainer(&bytes, start: pos + 8, end: pos + sz, modified: &modified)
            default:
                break
            }
            pos += sz
        }
    }

    private static func readUInt32BE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24) |
        (UInt32(bytes[offset + 1]) << 16) |
        (UInt32(bytes[offset + 2]) << 8) |
        UInt32(bytes[offset + 3])
    }

    private static func boxName(_ bytes: [UInt8], at offset: Int) -> String {
        String(bytes: bytes[offset..<(offset + 4)], encoding: .ascii) ?? ""
    }

    private static func zeroBytes(_ bytes: inout [UInt8], at offset: Int, count: Int) {
        for i in 0..<count {
            bytes[offset + i] = 0
        }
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
        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        let sourceAudioTrack = audioTracks.first
        let audioDuration: CMTime? = if sourceAudioTrack != nil {
            try? await audioAsset.load(.duration)
        } else {
            nil
        }

        // YouTube fragmented MP4 (moov + moof) video streams can cause CoreMedia to report 2x duration
        // (moov header + moof fragments), while audio reports the true duration. Clamp both tracks to the
        // shorter valid duration so the exported MP4 has exact duration and zero trailing black frames!
        let effectiveDuration: CMTime
        if let ad = audioDuration, ad.isValid, ad.seconds > 0.5 {
            effectiveDuration = CMTimeMinimum(videoDuration, ad)
        } else {
            effectiveDuration = videoDuration
        }
        let sharedRange = CMTimeRange(start: .zero, duration: effectiveDuration)

        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw Mp4MuxerError.missingVideoTrack
        }
        try compVideoTrack.insertTimeRange(sharedRange, of: sourceVideoTrack, at: .zero)
        if let transform = try? await sourceVideoTrack.load(.preferredTransform) {
            compVideoTrack.preferredTransform = transform
        }

        if let sourceAudioTrack,
           let compAudioTrack = composition.addMutableTrack(
               withMediaType: .audio,
               preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try compAudioTrack.insertTimeRange(sharedRange, of: sourceAudioTrack, at: .zero)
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
