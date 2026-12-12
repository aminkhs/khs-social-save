import SwiftUI
import KhsSocialSaveCore

struct OfflineFilesScreen: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var repository: KhsRepository
    @ObservedObject var toast: ToastCenter

    let onOpenItem: (String) -> Void

    @State private var showClearConfirm = false

    private var completed: [SavedItem] {
        repository.offlineAndActiveItems.filter(\.isOfflineReady)
    }

    private var inProgressOrFailed: [SavedItem] {
        repository.offlineAndActiveItems.filter { !$0.isOfflineReady }
    }

    private var totalBytes: Int64 {
        completed.reduce(0) { $0 + $1.fileSizeBytes }
    }

    var body: some View {
        let isDark = scheme == .dark
        let colsById = Dictionary(uniqueKeysWithValues: repository.activeCollections.map { ($0.id, $0.name) })

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack {
                    Text("فایل‌های آفلاین")
                        .font(KhsFont.headlineSmall)
                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                    Spacer()
                    if !completed.isEmpty {
                        Button {
                            showClearConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(KhsPalette.surfaceColor(isDark: isDark)))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Mint Storage Summary Hero Card
                KhsCard(
                    backgroundColor: isDark ? Color(hex: 0x1E3A28) : KhsPalette.mint,
                    showBorder: false,
                    cornerRadius: 32
                ) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            KhsBadge(
                                text: "OFFLINE LIBRARY",
                                backgroundColor: KhsPalette.ink,
                                foregroundColor: KhsPalette.lime,
                                useLatinFont: true
                            )
                            Text("\(completed.count) فایل آماده پخش")
                                .font(KhsFont.headlineSmall)
                                .foregroundStyle(isDark ? KhsPalette.mint : KhsPalette.mintInk)
                            Text("فضای مصرفی: \(KhsFormatters.formatBytes(totalBytes))")
                                .font(KhsFont.bodyMedium)
                                .foregroundStyle((isDark ? KhsPalette.mint : KhsPalette.mintInk).opacity(0.9))
                        }
                        Spacer()
                        Circle()
                            .fill(KhsPalette.ink)
                            .frame(width: 56, height: 56)
                            .overlay(
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 28))
                                    .foregroundStyle(KhsPalette.lime)
                            )
                    }
                    .padding(20)
                }

                if !inProgressOrFailed.isEmpty {
                    Text("در حال دانلود / نیازمند بررسی")
                        .font(KhsFont.titleMedium)
                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                        .padding(.top, 4)

                    ForEach(inProgressOrFailed) { item in
                        OfflineItemRow(
                            item: item,
                            collectionName: item.collectionId.flatMap { colsById[$0] },
                            youtubeQuality: repository.prefs.youtubeQuality,
                            cookie: repository.prefs.instagramCookie,
                            onOpen: { onOpenItem(item.id) },
                            onRetry: {
                                Task {
                                    await repository.startOfflineDownload(itemId: item.id)
                                    toast.show(item.postType.isYouTube
                                               ? "در حال دانلود با کیفیت \(repository.prefs.youtubeQuality.downloadingLabelFa)..."
                                               : "تلاش مجدد شروع شد")
                                }
                            },
                            onExport: { exportToGallery(item) },
                            onDeleteOffline: { deleteOffline(item) }
                        )
                    }
                }

                if !completed.isEmpty {
                    Text("ویدیوها و فایل‌های ذخیره شده")
                        .font(KhsFont.titleMedium)
                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                        .padding(.top, 4)

                    ForEach(completed) { item in
                        OfflineItemRow(
                            item: item,
                            collectionName: item.collectionId.flatMap { colsById[$0] },
                            youtubeQuality: repository.prefs.youtubeQuality,
                            cookie: repository.prefs.instagramCookie,
                            onOpen: { onOpenItem(item.id) },
                            onRetry: {},
                            onExport: { exportToGallery(item) },
                            onDeleteOffline: { deleteOffline(item) }
                        )
                    }
                }

                if repository.offlineAndActiveItems.isEmpty {
                    KhsCard {
                        VStack(spacing: 10) {
                            Image(systemName: "arrow.down.doc")
                                .font(.system(size: 38))
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                            Text("فایل آفلاینی دانلود نشده")
                                .font(KhsFont.titleMedium)
                                .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            Text("هنگام اشتراک‌گذاری از اینستاگرام، یوتیوب یا X یا داخل هر پست، گزینه «دانلود آفلاین» را بزن تا بدون اینترنت همین‌جا تماشا کنی.")
                                .font(KhsFont.bodySmall)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(28)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 108)
        }
        .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
        .alert("حذف همه فایل‌های آفلاین؟", isPresented: $showClearConfirm) {
            Button("پاکسازی فایل‌ها", role: .destructive) {
                Task {
                    await repository.clearAllOfflineFiles()
                    toast.show("همه فایل‌های آفلاین پاک شدند")
                }
            }
            Button("انصراف", role: .cancel) {}
        } message: {
            Text("تمام ویدیوهای دانلود شده از حافظه پاک می‌شوند اما لینک‌های سیو شده داخل کالکشن‌ها باقی می‌مانند.")
        }
    }

    private func exportToGallery(_ item: SavedItem) {
        Task {
            let count = await PhotosExporter.exportAllDownloaded(for: item)
            toast.show(count > 0 ? "در گالری گوشی ذخیره شد" : "خطا در ذخیره در گالری")
        }
    }

    private func deleteOffline(_ item: SavedItem) {
        Task {
            await repository.deleteOfflineMediaOnly(item)
            toast.show("فایل آفلاین حذف شد")
        }
    }
}

private struct OfflineItemRow: View {
    @Environment(\.colorScheme) private var scheme
    let item: SavedItem
    let collectionName: String?
    let youtubeQuality: YouTubeQuality
    let cookie: String
    let onOpen: () -> Void
    let onRetry: () -> Void
    let onExport: () -> Void
    let onDeleteOffline: () -> Void

    var body: some View {
        let isDark = scheme == .dark
        Button(action: onOpen) {
            KhsCard {
                HStack(spacing: 12) {
                    ZStack {
                        KhsPalette.surfaceAltColor(isDark: isDark)
                        if let preview = item.bestPreviewSource {
                            AuthenticatedMediaImage(
                                source: preview,
                                referer: item.defaultReferer,
                                cookie: cookie,
                                contentMode: .fill
                            )
                        } else {
                            Image(systemName: "video.fill")
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                        }
                        if item.isOfflineReady && item.isVideo {
                            Circle()
                                .fill(KhsPalette.lime.opacity(0.92))
                                .frame(width: 32, height: 32)
                                .overlay(
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(KhsPalette.ink)
                                )
                        }
                    }
                    .frame(width: 82, height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous))

                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.displayTitle)
                            .font(KhsFont.titleSmall)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            if let colName = collectionName, !colName.isEmpty {
                                KhsBadge(text: colName)
                            }
                            if item.isOfflineReady && item.fileSizeBytes > 0 {
                                Text(KhsFormatters.formatBytes(item.fileSizeBytes))
                                    .font(KhsFont.latin(11, weight: .semibold))
                                    .foregroundStyle(KhsPalette.successColor(isDark: isDark))
                            }
                        }

                        if item.downloadStatus == .queued || item.downloadStatus == .downloading {
                            let label = item.postType.isYouTube
                                ? "در حال دانلود با کیفیت \(youtubeQuality.downloadingLabelFa) (\(item.downloadProgress)%)"
                                : "در حال دانلود (\(item.downloadProgress)%)"
                            Text(label)
                                .font(KhsFont.labelSmall)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                            ProgressView(value: Double(max(item.downloadProgress, 5)), total: 100)
                                .tint(KhsPalette.lime)
                        } else if item.downloadStatus == .failed {
                            Text(item.downloadError ?? "خطا در دانلود")
                                .font(KhsFont.bodySmall)
                                .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                                .lineLimit(2)
                        }
                    }

                    Spacer()

                    VStack(spacing: 6) {
                        if item.isOfflineReady {
                            Button(action: onExport) {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)

                            Button(action: onDeleteOffline) {
                                Image(systemName: "trash")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                        } else if item.downloadStatus == .failed {
                            Button(action: onRetry) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(KhsPalette.focusColor(isDark: isDark))
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(12)
            }
        }
        .buttonStyle(.plain)
    }
}
