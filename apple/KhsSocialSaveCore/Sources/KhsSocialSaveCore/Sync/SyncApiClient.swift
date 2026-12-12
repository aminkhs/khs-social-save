import Foundation
#if canImport(UIKit)
import UIKit
#endif

public struct AuthResult: Equatable, Sendable {
    public let ok: Bool
    public let username: String
    public let token: String
    public let error: String?

    public init(ok: Bool, username: String = "", token: String = "", error: String? = nil) {
        self.ok = ok
        self.username = username
        self.token = token
        self.error = error
    }
}

public struct RemoteCollectionDto: Codable, Equatable, Sendable {
    public let syncId: String
    public let name: String
    public let colorKey: String
    public let isDefault: Bool
    public let createdAt: Int64
    public let updatedAt: Int64
    public let deletedAt: Int64?

    public init(
        syncId: String,
        name: String,
        colorKey: String,
        isDefault: Bool,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64?
    ) {
        self.syncId = syncId
        self.name = name
        self.colorKey = colorKey
        self.isDefault = isDefault
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

public struct RemoteItemDto: Codable, Equatable, Sendable {
    public let syncId: String
    public let collectionSyncId: String?
    public let originalUrl: String
    public let canonicalUrl: String
    public let shortcode: String?
    public let postType: String
    public let title: String
    public let caption: String
    public let authorUsername: String
    public let remoteThumbnailUrl: String?
    public let isVideo: Bool
    public let savedAt: Int64
    public let updatedAt: Int64
    public let deletedAt: Int64?
    public let pinnedAt: Int64?

    public init(
        syncId: String,
        collectionSyncId: String?,
        originalUrl: String,
        canonicalUrl: String,
        shortcode: String?,
        postType: String,
        title: String,
        caption: String,
        authorUsername: String,
        remoteThumbnailUrl: String?,
        isVideo: Bool,
        savedAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64?,
        pinnedAt: Int64? = nil
    ) {
        self.syncId = syncId
        self.collectionSyncId = collectionSyncId
        self.originalUrl = originalUrl
        self.canonicalUrl = canonicalUrl
        self.shortcode = shortcode
        self.postType = postType
        self.title = title
        self.caption = caption
        self.authorUsername = authorUsername
        self.remoteThumbnailUrl = remoteThumbnailUrl
        self.isVideo = isVideo
        self.savedAt = savedAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.pinnedAt = pinnedAt
    }
}

public struct SyncResponse: Equatable, Sendable {
    public let ok: Bool
    public let serverTime: Int64
    public let collections: [RemoteCollectionDto]
    public let items: [RemoteItemDto]
    public let unauthorized: Bool
    public let error: String?

    public init(
        ok: Bool,
        serverTime: Int64 = 0,
        collections: [RemoteCollectionDto] = [],
        items: [RemoteItemDto] = [],
        unauthorized: Bool = false,
        error: String? = nil
    ) {
        self.ok = ok
        self.serverTime = serverTime
        self.collections = collections
        self.items = items
        self.unauthorized = unauthorized
        self.error = error
    }
}

/// REST client for the cPanel PHP sync server (default: `https://save.aminkhs.com/api.php?route=...`).
public final class SyncApiClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = SyncApiClient.defaultSession()) {
        self.session = session
    }

    public static func defaultSession() -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 45
        return URLSession(configuration: cfg)
    }

    public static func normalizeBaseUrl(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.isEmpty {
            return UserPreferences.defaultSyncServerUrl
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return trimmed
        }
        return "https://\(trimmed)"
    }

    public static func parseSyncResponse(_ rawJson: String, httpCode: Int) -> SyncResponse {
        if httpCode == 401 {
            return SyncResponse(ok: false, unauthorized: true, error: "نشست کاربری منقضی شده است")
        }
        guard let data = rawJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return SyncResponse(ok: false, error: "پاسخ نامعتبر از سرور (کد \(httpCode))")
        }
        guard boolVal(root["ok"]) else {
            let err = (root["error"] as? String) ?? "خطای سرور (کد \(httpCode))"
            return SyncResponse(ok: false, unauthorized: httpCode == 401, error: err)
        }

        let serverTime = int64Val(root["serverTime"]) ?? KhsClock.nowMs()

        var cols: [RemoteCollectionDto] = []
        if let colsArr = root["collections"] as? [[String: Any]] {
            for c in colsArr {
                guard let syncId = c["syncId"] as? String, !syncId.isEmpty else { continue }
                cols.append(
                    RemoteCollectionDto(
                        syncId: syncId,
                        name: (c["name"] as? String) ?? "کالکشن",
                        colorKey: (c["colorKey"] as? String) ?? "mint",
                        isDefault: boolVal(c["isDefault"]),
                        createdAt: int64Val(c["createdAt"]) ?? serverTime,
                        updatedAt: int64Val(c["updatedAt"]) ?? serverTime,
                        deletedAt: optionalInt64(c["deletedAt"])
                    )
                )
            }
        }

        var items: [RemoteItemDto] = []
        if let itemsArr = root["items"] as? [[String: Any]] {
            for obj in itemsArr {
                guard let syncId = obj["syncId"] as? String, !syncId.isEmpty,
                      let canonical = obj["canonicalUrl"] as? String, !canonical.isEmpty else {
                    continue
                }
                items.append(
                    RemoteItemDto(
                        syncId: syncId,
                        collectionSyncId: nonEmptyString(obj["collectionSyncId"]),
                        originalUrl: (obj["originalUrl"] as? String) ?? canonical,
                        canonicalUrl: canonical,
                        shortcode: nonEmptyString(obj["shortcode"]),
                        postType: (obj["postType"] as? String) ?? PostType.reel.rawValue,
                        title: (obj["title"] as? String) ?? "",
                        caption: (obj["caption"] as? String) ?? "",
                        authorUsername: (obj["authorUsername"] as? String) ?? "",
                        remoteThumbnailUrl: nonEmptyString(obj["remoteThumbnailUrl"]),
                        isVideo: obj["isVideo"] == nil ? true : boolVal(obj["isVideo"]),
                        savedAt: int64Val(obj["savedAt"]) ?? serverTime,
                        updatedAt: int64Val(obj["updatedAt"]) ?? serverTime,
                        deletedAt: optionalInt64(obj["deletedAt"]),
                        pinnedAt: optionalInt64(obj["pinnedAt"])
                    )
                )
            }
        }

        return SyncResponse(ok: true, serverTime: serverTime, collections: cols, items: items)
    }

    private func endpoint(serverUrl: String, route: String) -> URL? {
        URL(string: "\(Self.normalizeBaseUrl(serverUrl))/api.php?route=\(route)")
    }

    private func deviceLabel() -> String {
        #if os(iOS)
        return "iOS Device"
        #elseif os(macOS)
        return "macOS Device"
        #else
        return "Apple Device"
        #endif
    }

    public func login(serverUrl: String, username: String, password: String) async -> AuthResult {
        await authCall(
            serverUrl: serverUrl,
            route: "login",
            payload: [
                "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password,
                "deviceName": deviceLabel()
            ]
        )
    }

    public func register(
        serverUrl: String,
        username: String,
        password: String,
        inviteCode: String = ""
    ) async -> AuthResult {
        await authCall(
            serverUrl: serverUrl,
            route: "register",
            payload: [
                "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password,
                "inviteCode": inviteCode.trimmingCharacters(in: .whitespacesAndNewlines),
                "deviceName": deviceLabel()
            ]
        )
    }

    public func logout(serverUrl: String, token: String) async {
        guard let url = endpoint(serverUrl: serverUrl, route: "logout") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = Data("{}".utf8)
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(token, forHTTPHeaderField: "X-Auth-Token")
        _ = try? await session.data(for: req)
    }

    public func sync(
        serverUrl: String,
        token: String,
        lastSyncAt: Int64,
        collections: [RemoteCollectionDto],
        items: [RemoteItemDto]
    ) async -> SyncResponse {
        guard let url = endpoint(serverUrl: serverUrl, route: "sync") else {
            return SyncResponse(ok: false, error: "آدرس سرور همگام‌سازی نامعتبر است")
        }

        let colsPayload: [[String: Any]] = collections.map { c in
            [
                "syncId": c.syncId,
                "name": c.name,
                "colorKey": c.colorKey,
                "isDefault": c.isDefault,
                "createdAt": c.createdAt,
                "updatedAt": c.updatedAt,
                "deletedAt": c.deletedAt as Any? ?? NSNull()
            ]
        }
        let itemsPayload: [[String: Any]] = items.map { i in
            [
                "syncId": i.syncId,
                "collectionSyncId": i.collectionSyncId as Any? ?? NSNull(),
                "originalUrl": i.originalUrl,
                "canonicalUrl": i.canonicalUrl,
                "shortcode": i.shortcode as Any? ?? NSNull(),
                "postType": i.postType,
                "title": i.title,
                "caption": i.caption,
                "authorUsername": i.authorUsername,
                "remoteThumbnailUrl": i.remoteThumbnailUrl as Any? ?? NSNull(),
                "isVideo": i.isVideo,
                "savedAt": i.savedAt,
                "updatedAt": i.updatedAt,
                "deletedAt": i.deletedAt as Any? ?? NSNull(),
                "pinnedAt": i.pinnedAt as Any? ?? NSNull()
            ]
        }
        let payload: [String: Any] = [
            "lastSyncAt": lastSyncAt,
            "collections": colsPayload,
            "items": itemsPayload
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return SyncResponse(ok: false, error: "خطا در آماده‌سازی اطلاعات همگام‌سازی")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(token, forHTTPHeaderField: "X-Auth-Token")

        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let raw = String(data: data, encoding: .utf8) ?? ""
            return Self.parseSyncResponse(raw, httpCode: code)
        } catch {
            return SyncResponse(ok: false, error: "خطا در اتصال به سرور همگام‌سازی: \(error.localizedDescription)")
        }
    }

    private func authCall(serverUrl: String, route: String, payload: [String: Any]) async -> AuthResult {
        guard let url = endpoint(serverUrl: serverUrl, route: route),
              let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return AuthResult(ok: false, error: "آدرس سرور نامعتبر است")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return AuthResult(ok: false, error: "سرور پاسخ JSON معتبر نداد (کد \(code))")
            }
            guard (200...299).contains(code), Self.boolVal(obj["ok"]) else {
                let msg = (obj["error"] as? String) ?? "خطا در ورود (کد \(code))"
                return AuthResult(ok: false, error: msg)
            }
            let token = (obj["token"] as? String) ?? ""
            let user = ((obj["user"] as? [String: Any])?["username"] as? String) ?? ""
            if token.isEmpty || user.isEmpty {
                return AuthResult(ok: false, error: "اطلاعات نشست از سرور ناقص بود")
            }
            return AuthResult(ok: true, username: user, token: token)
        } catch {
            return AuthResult(ok: false, error: "امکان اتصال به سرور نیست: \(error.localizedDescription)")
        }
    }

    private static func boolVal(_ v: Any?) -> Bool {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        return false
    }

    private static func int64Val(_ v: Any?) -> Int64? {
        if v == nil || v is NSNull { return nil }
        if let i = v as? Int64 { return i }
        if let i = v as? Int { return Int64(i) }
        if let n = v as? NSNumber { return n.int64Value }
        return nil
    }

    private static func optionalInt64(_ v: Any?) -> Int64? {
        guard let val = int64Val(v), val > 0 else { return nil }
        return val
    }

    private static func nonEmptyString(_ v: Any?) -> String? {
        guard let s = v as? String, !s.isEmpty else { return nil }
        return s
    }
}
