import SwiftUI
import UIKit
import KhsSocialSaveCore

// MARK: - Toast Manager

@MainActor
final class ToastCenter: ObservableObject {
    @Published var message: String?
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String, durationSeconds: Double = 2.4) {
        dismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            message = text
        }
        dismissTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(durationSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) {
                self.message = nil
            }
        }
    }
}

struct ToastOverlay: View {
    let message: String?

    var body: some View {
        if let message {
            Text(message)
                .font(KhsFont.labelLarge)
                .foregroundStyle(KhsPalette.lime)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(
                    Capsule()
                        .fill(KhsPalette.ink)
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                )
                .overlay(
                    Capsule()
                        .stroke(KhsPalette.lime.opacity(0.35), lineWidth: 1)
                )
                .padding(.horizontal, 20)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

// MARK: - Authenticated Media Image (sends Instagram / X / YouTube CDN Referer & UA headers)

struct AuthenticatedMediaImage: View {
    let source: String?
    var referer: String? = nil
    var cookie: String = ""
    var contentMode: ContentMode = .fill

    @State private var uiImage: UIImage?
    @State private var loadedKey: String = ""

    var body: some View {
        Color.clear
            .overlay {
                if let uiImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                }
            }
            .clipped()
            .task(id: source) {
            guard let source, !source.isEmpty else {
                uiImage = nil
                loadedKey = ""
                return
            }
            if loadedKey == source, uiImage != nil { return }
            if let data = await AuthenticatedImageCache.shared.loadImageData(
                source: source,
                referer: referer,
                cookie: cookie
            ), let img = UIImage(data: data) {
                await MainActor.run {
                    self.uiImage = img
                    self.loadedKey = source
                }
            }
        }
    }
}

// MARK: - KHS Buttons

struct KhsPrimaryButton<Label: View>: View {
    let action: () -> Void
    var disabled: Bool = false
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                label()
            }
            .font(KhsFont.labelLarge)
            .foregroundStyle(disabled ? KhsPalette.ink.opacity(0.5) : KhsPalette.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 18)
            .background(
                Capsule()
                    .fill(disabled ? KhsPalette.lime.opacity(0.45) : KhsPalette.lime)
            )
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }
}

struct KhsDarkButton<Label: View>: View {
    @Environment(\.colorScheme) private var scheme
    let action: () -> Void
    var disabled: Bool = false
    @ViewBuilder let label: () -> Label

    var body: some View {
        let isDark = scheme == .dark
        Button(action: action) {
            HStack(spacing: 8) {
                label()
            }
            .font(KhsFont.labelLarge)
            .foregroundStyle(KhsPalette.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 18)
            .background(
                Capsule()
                    .fill(isDark ? KhsPalette.darkSurfaceAlt : KhsPalette.ink)
                    .opacity(disabled ? 0.55 : 1)
            )
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }
}

struct KhsOutlineButton<Label: View>: View {
    @Environment(\.colorScheme) private var scheme
    let action: () -> Void
    var disabled: Bool = false
    @ViewBuilder let label: () -> Label

    var body: some View {
        let isDark = scheme == .dark
        Button(action: action) {
            HStack(spacing: 6) {
                label()
            }
            .font(KhsFont.labelLarge)
            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
            .frame(minHeight: 48)
            .padding(.horizontal, 18)
            .background(
                Capsule()
                    .stroke(KhsPalette.borderColor(isDark: isDark), lineWidth: 1.2)
            )
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }
}

// MARK: - KHS Surfaces, Badges, Brand Mark & Fields

struct KhsCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var backgroundColor: Color? = nil
    var showBorder: Bool = true
    var cornerRadius: CGFloat = KhsRadius.card
    @ViewBuilder let content: () -> Content

    var body: some View {
        let isDark = scheme == .dark
        let bg = backgroundColor ?? KhsPalette.surfaceColor(isDark: isDark)
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(bg)
        )
        .overlay(
            Group {
                if showBorder {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(KhsPalette.borderColor(isDark: isDark), lineWidth: 1)
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct KhsBadge: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    var backgroundColor: Color? = nil
    var foregroundColor: Color? = nil
    var useLatinFont: Bool = false

    var body: some View {
        let isDark = scheme == .dark
        let bg = backgroundColor ?? KhsPalette.surfaceAltColor(isDark: isDark)
        let fg = foregroundColor ?? KhsPalette.textColor(isDark: isDark)
        Text(text)
            .font(useLatinFont ? KhsFont.latin(11, weight: .bold) : KhsFont.labelMedium)
            .foregroundStyle(fg)
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(Capsule().fill(bg))
            .environment(\.layoutDirection, useLatinFont ? .leftToRight : .rightToLeft)
    }
}

struct KhsBrandMark: View {
    var text: String = "khs.save"

    var body: some View {
        Text(text)
            .font(KhsFont.latin(17, weight: .heavy))
            .foregroundStyle(KhsPalette.lime)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(KhsPalette.ink)
            )
            .environment(\.layoutDirection, .leftToRight)
    }
}

struct KhsTextField: View {
    @Environment(\.colorScheme) private var scheme
    let placeholder: String
    @Binding var text: String
    var label: String? = nil
    var icon: String? = nil
    var isSecure: Bool = false
    var isLTR: Bool = false

    var body: some View {
        let isDark = scheme == .dark
        VStack(alignment: .leading, spacing: 6) {
            if let label {
                Text(label)
                    .font(KhsFont.labelMedium)
                    .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
            }
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                }
                Group {
                    if isSecure {
                        SecureField(placeholder, text: $text)
                    } else {
                        TextField(placeholder, text: $text)
                    }
                }
                .font(isLTR ? KhsFont.latin(14, weight: .medium) : KhsFont.bodyLarge)
                .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(isLTR || isSecure)
                .environment(\.layoutDirection, isLTR ? .leftToRight : .rightToLeft)

                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                    .fill(KhsPalette.surfaceColor(isDark: isDark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                    .stroke(KhsPalette.borderColor(isDark: isDark), lineWidth: 1)
            )
        }
    }
}

struct CollectionColorPicker: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var selected: CollectionColor

    var body: some View {
        let isDark = scheme == .dark
        HStack(spacing: 10) {
            ForEach(CollectionColor.allCases) { preset in
                let isSelected = preset == selected
                Button {
                    selected = preset
                } label: {
                    ZStack {
                        Circle()
                            .fill(preset.swatchColor)
                            .frame(width: 38, height: 38)
                            .overlay(
                                Circle()
                                    .stroke(
                                        isSelected ? (isDark ? KhsPalette.lime : KhsPalette.ink) : KhsPalette.borderColor(isDark: isDark),
                                        lineWidth: isSelected ? 3 : 1
                                    )
                            )
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(preset == .dark ? KhsPalette.lime : KhsPalette.ink)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.labelFa)
            }
        }
    }
}
