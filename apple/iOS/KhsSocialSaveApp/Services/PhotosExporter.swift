import Foundation
import Photos
import KhsSocialSaveCore

/// Exports offline saved videos & photos (single slide or all downloaded slides) to the iOS Photos Library.
public enum PhotosExporter {
    public static func requestAccess() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            return true
        case .notDetermined:
            let next = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            return next == .authorized || next == .limited
        default:
            return false
        }
    }

    public static func exportFile(at url: URL, isVideo: Bool) async -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        guard await requestAccess() else { return false }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                if isVideo {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                } else {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                }
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    public static func exportSlide(_ slide: MediaSlide) async -> Bool {
        guard let url = slide.resolvedLocalURL else { return false }
        return await exportFile(at: url, isVideo: slide.isVideo)
    }

    public static func exportAllDownloaded(for item: SavedItem) async -> Int {
        let downloadedSlides = item.slides.filter(\.isDownloaded)
        if !downloadedSlides.isEmpty {
            var count = 0
            for s in downloadedSlides {
                if await exportSlide(s) {
                    count += 1
                }
            }
            return count
        }
        guard let url = item.resolvedLocalMediaURL else { return 0 }
        return (await exportFile(at: url, isVideo: item.isVideo)) ? 1 : 0
    }
}
