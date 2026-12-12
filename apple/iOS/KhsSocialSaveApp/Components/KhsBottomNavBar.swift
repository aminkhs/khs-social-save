import SwiftUI
import KhsSocialSaveCore

enum MainTab: String, CaseIterable, Identifiable {
    case collections
    case offline
    case settings

    var id: String { rawValue }

    var labelFa: String {
        switch self {
        case .collections: return "کالکشن‌ها"
        case .offline: return "آفلاین‌ها"
        case .settings: return "تنظیمات"
        }
    }

    var systemIcon: String {
        switch self {
        case .collections: return "folder.fill"
        case .offline: return "arrow.down.circle.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Floating KHS capsule bottom navigation bar (3 tabs, no hamburger drawer).
struct KhsBottomNavBar: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var selectedTab: MainTab
    let offlineBadgeCount: Int

    var body: some View {
        let isDark = scheme == .dark
        HStack(spacing: 6) {
            ForEach(MainTab.allCases) { tab in
                let selected = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.systemIcon)
                            .font(.system(size: 16, weight: .semibold))
                        Text(tab.labelFa)
                            .font(KhsFont.persian(13, weight: selected ? .bold : .medium))
                            .lineLimit(1)
                        if tab == .offline && offlineBadgeCount > 0 {
                            Text(offlineBadgeCount > 99 ? "99+" : "\(offlineBadgeCount)")
                                .font(KhsFont.latin(10, weight: .bold))
                                .foregroundStyle(KhsPalette.lime)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(selected ? KhsPalette.ink : Color(hex: 0x2D302A))
                                )
                        }
                    }
                    .foregroundStyle(selected ? KhsPalette.ink : Color(hex: 0xCED3C9))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(selected ? KhsPalette.lime : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(isDark ? KhsPalette.darkSurface : KhsPalette.ink)
                .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(isDark ? Color(hex: 0x343830) : Color(hex: 0x282A25), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}
