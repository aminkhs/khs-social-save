import SwiftUI

/// Exact SwiftUI mapping of KHS Design System v1.1 (`KHS-Design-System/tokens.json` & `design-system.md`).
public enum KhsPalette {
    // Core brand & neutral palette
    public static let lime = Color(hex: 0xD4FA56)
    public static let limeHover = Color(hex: 0xBDE73F)
    public static let ink = Color(hex: 0x161715)
    public static let canvas = Color(hex: 0xF5F5F2)
    public static let white = Color(hex: 0xFFFFFF)
    public static let stone = Color(hex: 0xE8E9E4)
    public static let border = Color(hex: 0xD9DCD5)
    public static let muted = Color(hex: 0x555A51)

    // Pastel category surfaces & accessible inks
    public static let mint = Color(hex: 0xC9EDCF)
    public static let mintInk = Color(hex: 0x163C26)
    public static let butter = Color(hex: 0xF8E58D)
    public static let butterInk = Color(hex: 0x514116)
    public static let sky = Color(hex: 0xB9DDF5)
    public static let skyInk = Color(hex: 0x173C57)
    public static let lilac = Color(hex: 0xDED3F7)
    public static let lilacInk = Color(hex: 0x443567)

    // Semantic tokens (independent from brand lime)
    public static let success = Color(hex: 0x216B43)
    public static let warning = Color(hex: 0x885300)
    public static let error = Color(hex: 0xB42318)
    public static let errorDark = Color(hex: 0xFFB4A9)
    public static let focus = Color(hex: 0x2A5AC8)

    // Dark canvas tokens
    public static let darkCanvas = Color(hex: 0x10110F)
    public static let darkInk = Color(hex: 0xF7F8F5)
    public static let darkSurface = Color(hex: 0x1C1E1A)
    public static let darkSurfaceAlt = Color(hex: 0x2A2D27)
    public static let darkBorder = Color(hex: 0x3F453A)
    public static let darkMuted = Color(hex: 0xBAC0B5)

    // Adaptive helpers
    public static func canvasColor(isDark: Bool) -> Color { isDark ? darkCanvas : canvas }
    public static func surfaceColor(isDark: Bool) -> Color { isDark ? darkSurface : white }
    public static func surfaceAltColor(isDark: Bool) -> Color { isDark ? darkSurfaceAlt : stone }
    public static func textColor(isDark: Bool) -> Color { isDark ? darkInk : ink }
    public static func mutedTextColor(isDark: Bool) -> Color { isDark ? darkMuted : muted }
    public static func borderColor(isDark: Bool) -> Color { isDark ? darkBorder : border }
    public static func successColor(isDark: Bool) -> Color { isDark ? mint : success }
    public static func warningColor(isDark: Bool) -> Color { isDark ? butter : warning }
    public static func errorColor(isDark: Bool) -> Color { isDark ? errorDark : error }
    public static func focusColor(isDark: Bool) -> Color { isDark ? sky : focus }
}

public enum KhsRadius {
    public static let sm: CGFloat = 12
    public static let field: CGFloat = 20
    public static let card: CGFloat = 28
    public static let feature: CGFloat = 36
    public static let pill: CGFloat = 999
}

/// Collection folder color presets mapped to KHS tokens & synced via `colorKey`.
public enum CollectionColor: String, CaseIterable, Codable, Identifiable, Sendable {
    case mint
    case butter
    case sky
    case lilac
    case neutral
    case dark

    public var id: String { rawValue }

    public var labelFa: String {
        switch self {
        case .mint: return "نعنایی"
        case .butter: return "کره‌ای"
        case .sky: return "آسمانی"
        case .lilac: return "یاسی"
        case .neutral: return "سفید"
        case .dark: return "تیره"
        }
    }

    public func containerColor(isDark: Bool) -> Color {
        switch self {
        case .mint: return isDark ? Color(hex: 0x1E3A28) : KhsPalette.mint
        case .butter: return isDark ? Color(hex: 0x3D3315) : KhsPalette.butter
        case .sky: return isDark ? Color(hex: 0x1B3345) : KhsPalette.sky
        case .lilac: return isDark ? Color(hex: 0x31264A) : KhsPalette.lilac
        case .neutral: return isDark ? KhsPalette.darkSurface : KhsPalette.white
        case .dark: return isDark ? Color(hex: 0x272A23) : KhsPalette.ink
        }
    }

    public func contentColor(isDark: Bool) -> Color {
        switch self {
        case .mint: return isDark ? KhsPalette.mint : KhsPalette.mintInk
        case .butter: return isDark ? KhsPalette.butter : KhsPalette.butterInk
        case .sky: return isDark ? KhsPalette.sky : KhsPalette.skyInk
        case .lilac: return isDark ? KhsPalette.lilac : KhsPalette.lilacInk
        case .neutral: return isDark ? KhsPalette.darkInk : KhsPalette.ink
        case .dark: return isDark ? KhsPalette.lime : KhsPalette.white
        }
    }

    public var swatchColor: Color {
        switch self {
        case .mint: return KhsPalette.mint
        case .butter: return KhsPalette.butter
        case .sky: return KhsPalette.sky
        case .lilac: return KhsPalette.lilac
        case .neutral: return KhsPalette.stone
        case .dark: return KhsPalette.ink
        }
    }

    public static func fromKey(_ key: String?) -> CollectionColor {
        guard let key else { return .mint }
        return CollectionColor(rawValue: key.lowercased()) ?? .mint
    }
}

/// Bundled Estedad Persian font helpers + Latin rounded/tabular numbers.
public enum KhsFont {
    public enum Weight {
        case regular
        case medium
        case semibold
        case bold
        case extrabold

        var postScriptName: String {
            switch self {
            case .regular: return "Estedad-Regular"
            case .medium: return "Estedad-Medium"
            case .semibold: return "Estedad-SemiBold"
            case .bold: return "Estedad-Bold"
            case .extrabold: return "Estedad-ExtraBold"
            }
        }
    }

    public static func persian(_ size: CGFloat, weight: Weight = .regular) -> Font {
        Font.custom(weight.postScriptName, size: size)
    }

    public static func latin(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        Font.system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    // Named semantic text styles matching KHS Design System v1.1
    public static let headlineMedium = persian(24, weight: .extrabold)
    public static let headlineSmall = persian(20, weight: .bold)
    public static let titleLarge = persian(19, weight: .bold)
    public static let titleMedium = persian(16, weight: .bold)
    public static let titleSmall = persian(14, weight: .semibold)
    public static let bodyLarge = persian(15, weight: .regular)
    public static let bodyMedium = persian(14, weight: .regular)
    public static let bodySmall = persian(12, weight: .regular)
    public static let labelLarge = persian(14, weight: .semibold)
    public static let labelMedium = persian(12, weight: .semibold)
    public static let labelSmall = persian(11, weight: .medium)
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

public enum KhsFormatters {
    public static func formatBytes(_ bytes: Int64) -> String {
        if bytes <= 0 { return "۰ بایت" }
        let kb = Double(bytes) / 1024.0
        let mb = kb / 1024.0
        let gb = mb / 1024.0
        if gb >= 1.0 {
            return String(format: "%.2f GB", gb)
        } else if mb >= 1.0 {
            return String(format: "%.1f MB", mb)
        } else if kb >= 1.0 {
            return String(format: "%.0f KB", kb)
        } else {
            return "\(bytes) B"
        }
    }

    public static func formatTimelineDate(epochMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000.0)
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .persian)
        formatter.locale = Locale(identifier: "fa_IR")
        formatter.dateFormat = "d MMMM yyyy • HH:mm"
        return formatter.string(from: date)
    }
}
