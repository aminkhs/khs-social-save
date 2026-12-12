import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
public typealias KhsPlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
public typealias KhsPlatformImage = NSImage
#endif

/// Loads local files or remote CDN images with proper `User-Agent`, `Accept`, and `Referer` headers
/// so Instagram (`cdninstagram.com` / `fbcdn.net`), X (`pbs.twimg.com`), and YouTube thumbnails never hit HTTP 403.
public actor AuthenticatedImageCache {
    public static let shared = AuthenticatedImageCache()

    private var memoryCache: [String: Data] = [:]
    private var cacheOrder: [String] = []
    private let maxCachedItems = 120

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()

    public func loadImageData(source: String, referer: String? = nil, cookie: String = "") async -> Data? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Local file path
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            let url = AppGroupContainer.resolveFileURL(relativePath: trimmed)
            return try? Data(contentsOf: url)
        }

        if let cached = memoryCache[trimmed] {
            return cached
        }

        guard let url = URL(string: trimmed) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(InstagramMediaExtractor.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")

        let effectiveReferer = referer ?? inferReferer(for: trimmed)
        req.setValue(effectiveReferer, forHTTPHeaderField: "Referer")

        if !cookie.isEmpty && trimmed.contains("instagram.com") {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
                return nil
            }
            storeInMemory(key: trimmed, data: data)
            return data
        } catch {
            return nil
        }
    }

    private func storeInMemory(key: String, data: Data) {
        if memoryCache[key] == nil {
            cacheOrder.append(key)
        }
        memoryCache[key] = data
        if cacheOrder.count > maxCachedItems {
            let oldest = cacheOrder.removeFirst()
            memoryCache.removeValue(forKey: oldest)
        }
    }

    private func inferReferer(for url: String) -> String {
        let lower = url.lowercased()
        if lower.contains("twimg.com") || lower.contains("x.com") || lower.contains("twitter.com") {
            return "https://x.com/"
        }
        if lower.contains("ytimg.com") || lower.contains("youtube.com") || lower.contains("googlevideo.com") {
            return "https://www.youtube.com/"
        }
        return "https://www.instagram.com/"
    }
}

public extension KhsPlatformImage {
    static func fromData(_ data: Data) -> KhsPlatformImage? {
        #if canImport(UIKit)
        return UIImage(data: data)
        #elseif canImport(AppKit)
        return NSImage(data: data)
        #endif
    }
}
