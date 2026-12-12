import SwiftUI
import Network
import KhsSocialSaveCore

struct ShareExtensionRootView: View {
    let parsed: ParsedShareUrl?
    let rawText: String?
    let onDismiss: () -> Void

    @StateObject private var repository = KhsRepository()

    var body: some View {
        ShareSheetContent(
            repository: repository,
            parsed: parsed,
            onDismiss: onDismiss
        )
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(preferredScheme(repository.prefs.themeMode))
        .task {
            await repository.reloadFromDisk(pickUpPendingDownloads: false)
        }
    }

    private func preferredScheme(_ mode: ThemeMode) -> ColorScheme? {
        switch mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

private struct ShareSheetContent: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var repository: KhsRepository

    let parsed: ParsedShareUrl?
    let onDismiss: () -> Void

    @State private var selectedCollectionId: String = ""
    @State private var downloadOffline: Bool = false
    @State private var offlineTouched: Bool = false
    @State private var customTitle: String = ""
    @State private var showNewCollectionForm: Bool = false
    @State private var newCollectionName: String = ""
    @State private var newCollectionColor: CollectionColor = .mint
    @State private var isSaving: Bool = false
    @State private var savedBanner: String?

    var body: some View {
        let isDark = scheme == .dark

        ZStack(alignment: .bottom) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                // Drag Handle
                Capsule()
                    .fill(KhsPalette.borderColor(isDark: isDark))
                    .frame(width: 44, height: 5)
                    .padding(.top, 10)
                    .padding(.bottom, 12)

                if let parsed {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            // Header
                            HStack {
                                HStack(spacing: 10) {
                                    Text("khs.")
                                        .font(KhsFont.latin(17, weight: .heavy))
                                        .foregroundStyle(KhsPalette.lime)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(KhsPalette.ink))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("ذخیره در کالکشن")
                                            .font(KhsFont.titleLarge)
                                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                        Text("کالکشن مورد نظر را انتخاب یا ایجاد کن")
                                            .font(KhsFont.bodySmall)
                                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                    }
                                }
                                Spacer()
                                Button(action: onDismiss) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                        .frame(width: 34, height: 34)
                                        .background(Circle().fill(KhsPalette.surfaceAltColor(isDark: isDark)))
                                }
                                .buttonStyle(.plain)
                            }

                            // Detected URL preview card
                            HStack(spacing: 10) {
                                Text(parsed.postType.badgeEn)
                                    .font(KhsFont.latin(11, weight: .bold))
                                    .foregroundStyle(KhsPalette.ink)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(KhsPalette.lime))
                                    .environment(\.layoutDirection, .leftToRight)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sourceHeaderLabel(for: parsed))
                                        .font(KhsFont.labelLarge)
                                        .foregroundStyle(KhsPalette.white)
                                    Text(parsed.canonicalUrl
                                         .replacingOccurrences(of: "https://", with: "")
                                         .replacingOccurrences(of: "www.", with: ""))
                                        .font(KhsFont.latin(12, weight: .regular))
                                        .foregroundStyle(Color(hex: 0xBAC0B5))
                                        .lineLimit(1)
                                        .environment(\.layoutDirection, .leftToRight)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                                    .fill(KhsPalette.ink)
                            )

                            // Collection Picker Header
                            HStack {
                                Text("انتخاب کالکشن")
                                    .font(KhsFont.titleMedium)
                                    .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                Spacer()
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        showNewCollectionForm.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: showNewCollectionForm ? "xmark" : "plus")
                                            .font(.system(size: 12, weight: .bold))
                                        Text(showNewCollectionForm ? "بستن" : "کالکشن جدید")
                                            .font(KhsFont.labelMedium)
                                    }
                                    .foregroundStyle(showNewCollectionForm ? KhsPalette.lime : KhsPalette.textColor(isDark: isDark))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule()
                                            .fill(showNewCollectionForm ? KhsPalette.ink : KhsPalette.surfaceAltColor(isDark: isDark))
                                    )
                                }
                                .buttonStyle(.plain)
                            }

                            // Inline New Collection Creator
                            if showNewCollectionForm {
                                VStack(alignment: .leading, spacing: 12) {
                                    TextField("مثلاً: آموزش، آشپزی، طراحی...", text: $newCollectionName)
                                        .font(KhsFont.bodyLarge)
                                        .padding(12)
                                        .background(
                                            RoundedRectangle(cornerRadius: 16)
                                                .fill(KhsPalette.canvasColor(isDark: isDark))
                                        )

                                    HStack(spacing: 10) {
                                        ForEach(CollectionColor.allCases) { preset in
                                            let isSel = preset == newCollectionColor
                                            Button {
                                                newCollectionColor = preset
                                            } label: {
                                                ZStack {
                                                    Circle()
                                                        .fill(preset.swatchColor)
                                                        .frame(width: 34, height: 34)
                                                        .overlay(
                                                            Circle().stroke(isSel ? KhsPalette.ink : KhsPalette.borderColor(isDark: isDark), lineWidth: isSel ? 3 : 1)
                                                        )
                                                    if isSel {
                                                        Image(systemName: "checkmark")
                                                            .font(.system(size: 12, weight: .bold))
                                                            .foregroundStyle(preset == .dark ? KhsPalette.lime : KhsPalette.ink)
                                                    }
                                                }
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }

                                    Button {
                                        let trimmed = newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines)
                                        guard !trimmed.isEmpty else { return }
                                        Task {
                                            if let created = await repository.createCollection(name: trimmed, colorKey: newCollectionColor.rawValue) {
                                                selectedCollectionId = created.id
                                                newCollectionName = ""
                                                showNewCollectionForm = false
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "plus")
                                            Text("ساخت و انتخاب کالکشن")
                                        }
                                        .font(KhsFont.labelLarge)
                                        .foregroundStyle(KhsPalette.white)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(Capsule().fill(KhsPalette.ink))
                                    }
                                    .disabled(newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    .buttonStyle(.plain)
                                }
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: KhsRadius.card, style: .continuous)
                                        .fill(KhsPalette.surfaceColor(isDark: isDark))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: KhsRadius.card, style: .continuous)
                                        .stroke(KhsPalette.borderColor(isDark: isDark), lineWidth: 1)
                                )
                            }

                            // Collections Horizontal / Wrapping Chips
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(repository.collectionSummaries) { summary in
                                        let col = summary.collection
                                        let selected = col.id == selectedCollectionId
                                        let bg = selected ? KhsPalette.lime : col.color.containerColor(isDark: isDark)
                                        let fg = selected ? KhsPalette.ink : col.color.contentColor(isDark: isDark)

                                        Button {
                                            selectedCollectionId = col.id
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: selected ? "checkmark" : "folder.fill")
                                                    .font(.system(size: 13, weight: .bold))
                                                Text(col.name)
                                                    .font(KhsFont.labelLarge)
                                                    .lineLimit(1)
                                                Text("\(summary.itemCount)")
                                                    .font(KhsFont.latin(11, weight: .bold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Capsule().fill(fg.opacity(0.14)))
                                            }
                                            .foregroundStyle(fg)
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 9)
                                            .background(Capsule().fill(bg))
                                            .overlay(
                                                Capsule().stroke(selected ? KhsPalette.ink : KhsPalette.borderColor(isDark: isDark).opacity(0.4), lineWidth: selected ? 2 : 1)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 2)
                            }

                            // Optional note
                            VStack(alignment: .leading, spacing: 5) {
                                Text("عنوان یا یادداشت (اختیاری)")
                                    .font(KhsFont.labelMedium)
                                    .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                TextField("اگر خالی باشد عنوان از پست خوانده می‌شود", text: $customTitle)
                                    .font(KhsFont.bodyLarge)
                                    .padding(13)
                                    .background(
                                        RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                                            .fill(KhsPalette.surfaceColor(isDark: isDark))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                                            .stroke(KhsPalette.borderColor(isDark: isDark), lineWidth: 1)
                                    )
                            }

                            // Offline Video Download Toggle Card
                            let ytQuality = repository.prefs.youtubeQuality
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 24))
                                    .foregroundStyle(downloadOffline ? (isDark ? KhsPalette.mint : KhsPalette.mintInk) : KhsPalette.textColor(isDark: isDark))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("دانلود ویدیو و ذخیره آفلاین")
                                        .font(KhsFont.titleSmall)
                                        .foregroundStyle(downloadOffline ? (isDark ? KhsPalette.mint : KhsPalette.mintInk) : KhsPalette.textColor(isDark: isDark))
                                    Text(parsed.isYouTube
                                         ? "دانلود با کیفیت \(ytQuality.downloadingLabelFa) (قابل تغییر از تنظیمات)"
                                         : "درون اپلیکیشن بدون اینترنت قابل تماشا باشد")
                                        .font(KhsFont.bodySmall)
                                        .foregroundStyle(downloadOffline ? (isDark ? KhsPalette.mint : KhsPalette.mintInk).opacity(0.85) : KhsPalette.mutedTextColor(isDark: isDark))
                                }

                                Spacer()

                                Toggle("", isOn: Binding(
                                    get: { downloadOffline },
                                    set: { val in
                                        offlineTouched = true
                                        downloadOffline = val
                                    }
                                ))
                                .labelsHidden()
                                .tint(KhsPalette.lime)
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                                    .fill(downloadOffline ? (isDark ? Color(hex: 0x1E3A28) : KhsPalette.mint) : KhsPalette.surfaceColor(isDark: isDark))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                                    .stroke(downloadOffline ? Color.clear : KhsPalette.borderColor(isDark: isDark), lineWidth: 1)
                            )

                            if let savedBanner {
                                Text(savedBanner)
                                    .font(KhsFont.labelMedium)
                                    .foregroundStyle(KhsPalette.mintInk)
                                    .frame(maxWidth: .infinity)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(KhsPalette.mint))
                            }

                            // Primary KHS Lime CTA
                            Button {
                                saveAndClose(parsed: parsed)
                            } label: {
                                HStack(spacing: 8) {
                                    if isSaving {
                                        ProgressView().tint(KhsPalette.ink)
                                    } else {
                                        Image(systemName: downloadOffline ? "arrow.down.circle.fill" : "bookmark.fill")
                                    }
                                    Text(downloadOffline ? "ذخیره و دانلود آفلاین" : "ذخیره در کالکشن")
                                        .font(KhsFont.labelLarge)
                                }
                                .foregroundStyle(KhsPalette.ink)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(Capsule().fill(KhsPalette.lime))
                            }
                            .disabled(isSaving)
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                    }
                    .frame(maxHeight: 560)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "link.badge.plus")
                            .font(.system(size: 36))
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                        Text("لینک معتبری برای ذخیره پیدا نشد")
                            .font(KhsFont.titleMedium)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                        Button(action: onDismiss) {
                            Text("بستن")
                                .font(KhsFont.labelLarge)
                                .foregroundStyle(KhsPalette.ink)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(Capsule().fill(KhsPalette.lime))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(24)
                }
            }
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 34,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 34
                )
                .fill(KhsPalette.canvasColor(isDark: isDark))
                .ignoresSafeArea(edges: .bottom)
            )
        }
        .onChange(of: repository.collectionSummaries) { _, summaries in
            if selectedCollectionId.isEmpty && !summaries.isEmpty {
                let lastId = repository.prefs.lastUsedCollectionId
                selectedCollectionId = summaries.first(where: { $0.collection.id == lastId })?.collection.id
                    ?? summaries.first?.collection.id ?? ""
            }
            if !offlineTouched {
                switch repository.prefs.autoDownloadMode {
                case .always: downloadOffline = true
                case .wifi: downloadOffline = true
                case .off: downloadOffline = false
                }
            }
        }
    }

    private func sourceHeaderLabel(for parsed: ParsedShareUrl) -> String {
        if parsed.isYouTube || parsed.isTwitter {
            return parsed.postType.labelFa
        }
        if parsed.isInstagram {
            return "\(parsed.postType.labelFa) اینستاگرام"
        }
        return "لینک ذخیره شده"
    }

    private func saveAndClose(parsed: ParsedShareUrl) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            do {
                let colName = repository.collection(byId: selectedCollectionId)?.name ?? "ذخیره‌های عمومی"
                _ = try await repository.saveSharedLink(
                    rawUrlOrText: parsed.originalUrl,
                    collectionId: selectedCollectionId.isEmpty ? nil : selectedCollectionId,
                    customTitle: customTitle,
                    downloadOffline: downloadOffline,
                    runExtractionInProcess: false
                )
                if downloadOffline && parsed.isYouTube {
                    savedBanner = "در «\(colName)» ذخیره شد — در صف دانلود \(repository.prefs.youtubeQuality.downloadingLabelFa)"
                } else if downloadOffline {
                    savedBanner = "در «\(colName)» ذخیره شد — دانلود آفلاین در صف قرار گرفت"
                } else {
                    savedBanner = "در «\(colName)» ذخیره شد ✓"
                }
                try? await Task.sleep(nanoseconds: 550_000_000)
                onDismiss()
            } catch {
                isSaving = false
            }
        }
    }
}
