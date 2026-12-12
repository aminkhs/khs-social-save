import SwiftUI
import UniformTypeIdentifiers
import KhsSocialSaveCore

struct MediaDetailScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    @ObservedObject var repository: KhsRepository
    @ObservedObject var toast: ToastCenter

    let itemId: String

    @State private var currentSlideIndex = 0
    @State private var showMoveSheet = false
    @State private var showEditTitleSheet = false
    @State private var showDirectUrlSheet = false
    @State private var showDeleteConfirm = false
    @State private var showFileImporter = false
    @State private var editTitleText = ""
    @State private var directUrlText = ""
    @State private var didAutoRefresh = false
    @State private var detectedVideoAspect: CGFloat?

    private var item: SavedItem? {
        repository.item(byId: itemId)
    }

    var body: some View {
        let isDark = scheme == .dark

        Group {
            if let item {
                detailContent(item: item, isDark: isDark)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 36))
                    Text("این مورد دیگر موجود نیست")
                        .font(KhsFont.titleMedium)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
        .navigationTitle(item?.postType.labelFa ?? "جزئیات ذخیره")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let item {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task {
                            let (_, msg) = await repository.togglePinItem(item)
                            toast.show(msg)
                        }
                    } label: {
                        Image(systemName: item.isPinned ? "pin.fill" : "pin")
                            .foregroundStyle(item.isPinned ? KhsPalette.focusColor(isDark: isDark) : KhsPalette.textColor(isDark: isDark))
                    }

                    Button {
                        editTitleText = item.title
                        showEditTitleSheet = true
                    } label: {
                        Image(systemName: "pencil")
                    }

                    ShareLink(item: item.canonicalUrl) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .sheet(isPresented: $showMoveSheet) {
            if let item {
                MoveCollectionSheet(
                    collections: repository.activeCollections,
                    currentCollectionId: item.collectionId
                ) { targetId in
                    Task {
                        await repository.moveItemToCollection(itemId: item.id, targetCollectionId: targetId)
                        toast.show("به کالکشن جدید منتقل شد")
                    }
                }
                .presentationDetents([.medium])
            }
        }
        .sheet(isPresented: $showEditTitleSheet) {
            if let item {
                NavigationStack {
                    VStack(spacing: 16) {
                        KhsTextField(placeholder: "عنوان دلخواه...", text: $editTitleText, label: "عنوان یا یادداشت")
                        Spacer()
                        KhsPrimaryButton(action: {
                            Task {
                                await repository.updateItemTitle(itemId: item.id, newTitle: editTitleText)
                                showEditTitleSheet = false
                                toast.show("عنوان ذخیره شد")
                            }
                        }) {
                            Text("ذخیره عنوان")
                        }
                    }
                    .padding(20)
                    .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
                    .navigationTitle("ویرایش عنوان")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("انصراف") { showEditTitleSheet = false }
                        }
                    }
                }
                .environment(\.layoutDirection, .rightToLeft)
                .presentationDetents([.height(260)])
            }
        }
        .sheet(isPresented: $showDirectUrlSheet) {
            if let item {
                NavigationStack {
                    VStack(spacing: 16) {
                        KhsTextField(
                            placeholder: "https://.../video.mp4",
                            text: $directUrlText,
                            label: "لینک مستقیم MP4 یا تصویر",
                            icon: "link",
                            isLTR: true
                        )
                        Spacer()
                        KhsPrimaryButton(
                            action: {
                                let url = directUrlText.trimmingCharacters(in: .whitespacesAndNewlines)
                                Task {
                                    await repository.startOfflineDownload(itemId: item.id, directUrlOverride: url)
                                    showDirectUrlSheet = false
                                    toast.show("دانلود با لینک مستقیم شروع شد")
                                }
                            },
                            disabled: !directUrlText.lowercased().hasPrefix("http")
                        ) {
                            Text("شروع دانلود")
                        }
                    }
                    .padding(20)
                    .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
                    .navigationTitle("دانلود با لینک مستقیم")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("انصراف") { showDirectUrlSheet = false }
                        }
                    }
                }
                .environment(\.layoutDirection, .rightToLeft)
                .presentationDetents([.height(260)])
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .image]
        ) { result in
            guard let item, case .success(let url) = result else { return }
            let isVid = !["jpg", "jpeg", "png", "webp", "heic"].contains(url.pathExtension.lowercased())
            Task {
                let ok = await repository.attachLocalMedia(itemId: item.id, sourceURL: url, isVideo: isVid)
                toast.show(ok ? "فایل آفلاین پیوست شد" : "خطا در خواندن فایل")
            }
        }
        .alert("حذف کامل این ذخیره؟", isPresented: $showDeleteConfirm) {
            Button("حذف کامل", role: .destructive) {
                if let item {
                    Task {
                        await repository.deleteItemCompletely(item)
                        toast.show("حذف شد")
                        dismiss()
                    }
                }
            }
            Button("انصراف", role: .cancel) {}
        } message: {
            Text("لینک و تمام فایل‌های آفلاین این پست حذف می‌شوند.")
        }
    }

    @ViewBuilder
    private func detailContent(item: SavedItem, isDark: Bool) -> some View {
        let currentCollection = repository.collection(byId: item.collectionId)
        let slides = item.slides
        let isMultiSlide = slides.count > 1
        let isBusy = item.downloadStatus == .downloading || item.downloadStatus == .queued

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1. Media Stage: Multi-slide Carousel OR Single Offline Player OR Online Preview
                if isMultiSlide {
                    carouselStage(item: item, slides: slides, isBusy: isBusy)
                } else if item.isOfflineReady, let localURL = item.resolvedLocalMediaURL {
                    singleOfflineStage(item: item, localURL: localURL, isDark: isDark)
                } else {
                    onlinePreviewStage(item: item, slides: slides, isBusy: isBusy)
                }

                // 2. Metadata Card
                KhsCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button {
                                showMoveSheet = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 12))
                                    Text(currentCollection?.name ?? "بدون کالکشن")
                                        .font(KhsFont.labelMedium)
                                }
                                .foregroundStyle(KhsPalette.ink)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(KhsPalette.lime))
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            KhsBadge(text: item.postType.badgeEn, useLatinFont: true)
                        }

                        Text(item.displayTitle)
                            .font(KhsFont.titleLarge)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))

                        if !item.authorUsername.isEmpty {
                            Text(item.postType.isYouTube ? "کانال: \(item.authorUsername)" : "پیج: @\(item.authorUsername)")
                                .font(KhsFont.labelLarge)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                        }

                        if !item.caption.isEmpty && item.caption != item.displayTitle {
                            Text(item.caption)
                                .font(KhsFont.bodyMedium)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                        }

                        Text(item.canonicalUrl)
                            .font(KhsFont.latin(12, weight: .regular))
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                            .lineLimit(2)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    .padding(18)
                }

                // 3. Action Buttons
                HStack(spacing: 10) {
                    if let url = URL(string: item.canonicalUrl) {
                        KhsDarkButton(action: { openURL(url) }) {
                            Image(systemName: "arrow.up.right.square")
                            Text(openOriginalLabel(for: item))
                                .lineLimit(1)
                        }
                    }
                    KhsOutlineButton(action: { showMoveSheet = true }) {
                        Image(systemName: "folder")
                        Text("جابجایی")
                    }
                }

                // 4. Secondary Offline & Destructive Actions
                HStack(spacing: 10) {
                    if item.isOfflineReady {
                        KhsOutlineButton(action: {
                            Task {
                                await repository.deleteOfflineMediaOnly(item)
                                toast.show("فایل آفلاین حذف شد")
                            }
                        }) {
                            Image(systemName: "trash")
                                .foregroundStyle(KhsPalette.warningColor(isDark: isDark))
                            Text("حذف فایل آفلاین")
                                .foregroundStyle(KhsPalette.warningColor(isDark: isDark))
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        KhsOutlineButton(action: {
                            Task {
                                await repository.refreshItemMetadata(itemId: item.id)
                                toast.show("در حال به‌روزرسانی اطلاعات پست...")
                            }
                        }) {
                            Image(systemName: "arrow.clockwise")
                            Text("بروزرسانی اطلاعات")
                        }
                        .frame(maxWidth: .infinity)
                    }

                    KhsOutlineButton(action: { showDeleteConfirm = true }) {
                        Image(systemName: "trash.fill")
                            .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                        Text("حذف کامل")
                            .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .task(id: item.id) {
            if !didAutoRefresh &&
                item.slides.isEmpty &&
                item.localMediaRelPath == nil &&
                item.downloadStatus != .downloading &&
                item.downloadStatus != .queued {
                didAutoRefresh = true
                await repository.refreshItemMetadata(itemId: item.id)
            }
        }
    }

    @ViewBuilder
    private func carouselStage(item: SavedItem, slides: [MediaSlide], isBusy: Bool) -> some View {
        let safeIdx = min(max(currentSlideIndex, 0), max(0, slides.count - 1))
        let currentSlide = slides[safeIdx]
        let downloadedCount = slides.filter(\.isDownloaded).count
        let allDownloaded = downloadedCount == slides.count

        KhsCard(backgroundColor: KhsPalette.ink, showBorder: false) {
            ZStack {
                TabView(selection: $currentSlideIndex) {
                    ForEach(slides) { slide in
                        ZStack {
                            KhsPalette.ink
                            if slide.isVideo, let localURL = slide.resolvedLocalURL, currentSlideIndex == slide.index {
                                OfflineVideoPlayerView(url: localURL, loop: repository.prefs.loopVideos)
                            } else {
                                AuthenticatedMediaImage(
                                    source: slide.previewSource ?? slide.remoteUrl,
                                    referer: item.defaultReferer,
                                    cookie: repository.prefs.instagramCookie,
                                    contentMode: .fit
                                )
                                if slide.isVideo && !slide.isDownloaded {
                                    HStack(spacing: 6) {
                                        Image(systemName: "video.fill")
                                            .foregroundStyle(KhsPalette.lime)
                                        Text("اسلاید ویدیویی — برای پخش دانلود کن")
                                            .font(KhsFont.labelMedium)
                                            .foregroundStyle(KhsPalette.white)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(KhsPalette.ink.opacity(0.75)))
                                }
                            }
                        }
                        .tag(slide.index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .environment(\.layoutDirection, .leftToRight)

                // Top-left 1/10 badge + Top-right offline pill
                VStack {
                    HStack {
                        KhsBadge(
                            text: "\(safeIdx + 1) / \(slides.count)",
                            backgroundColor: KhsPalette.ink.opacity(0.82),
                            foregroundColor: KhsPalette.white,
                            useLatinFont: true
                        )
                        Spacer()
                        KhsBadge(
                            text: currentSlide.isDownloaded ? "آفلاین ✓" : "آنلاین",
                            backgroundColor: currentSlide.isDownloaded ? KhsPalette.mint : KhsPalette.ink.opacity(0.75),
                            foregroundColor: currentSlide.isDownloaded ? KhsPalette.mintInk : Color(hex: 0xCED3C9)
                        )
                    }
                    Spacer()
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(0.92, contentMode: .fit)
            .clipped()

            // Pagination Dots (Lime active, Mint downloaded)
            HStack(spacing: 5) {
                ForEach(slides) { s in
                    let isActive = s.index == safeIdx
                    Circle()
                        .fill(isActive ? KhsPalette.lime : (s.isDownloaded ? KhsPalette.mint.opacity(0.88) : Color.white.opacity(0.3)))
                        .frame(width: isActive ? 8 : 6, height: isActive ? 8 : 6)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
            .padding(.bottom, 4)

            // Carousel Download Controls (Download All OR Download This Slide + Save to Photos)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("پست اسلایدی (\(slides.count) اسلاید • \(downloadedCount) آفلاین)")
                            .font(KhsFont.titleSmall)
                            .foregroundStyle(KhsPalette.white)
                        Text("می‌توانید همه اسلایدها را یک‌جا یا هر اسلاید را جداگانه دانلود کنید.")
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(Color(hex: 0xBAC0B5))
                    }
                    Spacer()
                    if item.fileSizeBytes > 0 {
                        KhsBadge(
                            text: KhsFormatters.formatBytes(item.fileSizeBytes),
                            backgroundColor: Color(hex: 0x2B2E28),
                            foregroundColor: KhsPalette.lime,
                            useLatinFont: true
                        )
                    }
                }

                if isBusy {
                    Text("در حال دانلود اسلایدها (\(item.downloadProgress)%)...")
                        .font(KhsFont.labelLarge)
                        .foregroundStyle(KhsPalette.lime)
                    ProgressView(value: Double(max(item.downloadProgress, 5)), total: 100)
                        .tint(KhsPalette.lime)
                }

                if item.downloadStatus == .failed, let err = item.downloadError, !err.isEmpty {
                    Text(err)
                        .font(KhsFont.bodySmall)
                        .foregroundStyle(KhsPalette.errorDark)
                }

                HStack(spacing: 8) {
                    if !allDownloaded {
                        KhsPrimaryButton(
                            action: {
                                Task {
                                    await repository.startOfflineDownload(itemId: item.id, slideIndex: -1)
                                    toast.show("دانلود همه اسلایدها شروع شد...")
                                }
                            },
                            disabled: isBusy
                        ) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text(downloadedCount > 0 ? "دانلود بقیه (\(slides.count - downloadedCount))" : "دانلود همه \(slides.count) اسلاید")
                                .lineLimit(1)
                        }
                    } else {
                        KhsPrimaryButton(action: {
                            Task {
                                let count = await PhotosExporter.exportAllDownloaded(for: item)
                                toast.show(count > 0 ? "\(count) اسلاید در گالری ذخیره شد" : "خطا در ذخیره در گالری")
                            }
                        }) {
                            Image(systemName: "square.and.arrow.down.on.square.fill")
                            Text("ذخیره همه در گالری")
                                .lineLimit(1)
                        }
                    }

                    if !currentSlide.isDownloaded {
                        Button {
                            guard !isBusy else { return }
                            Task {
                                await repository.startOfflineDownload(itemId: item.id, slideIndex: currentSlide.index)
                                toast.show("دانلود اسلاید \(safeIdx + 1) شروع شد...")
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.down")
                                Text("اسلاید \(safeIdx + 1)")
                            }
                            .font(KhsFont.labelLarge)
                            .foregroundStyle(KhsPalette.lime)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(Capsule().fill(Color(hex: 0x2B2E28)))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            Task {
                                let ok = await PhotosExporter.exportSlide(currentSlide)
                                toast.show(ok ? "اسلاید \(safeIdx + 1) در گالری ذخیره شد" : "خطا در ذخیره در گالری")
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.down")
                                Text("گالری #\(safeIdx + 1)")
                            }
                            .font(KhsFont.labelLarge)
                            .foregroundStyle(KhsPalette.mintInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(Capsule().fill(KhsPalette.mint))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func singleOfflineStage(item: SavedItem, localURL: URL, isDark: Bool) -> some View {
        let isWidescreenDefault = item.postType == .youtube
        let fallbackAspect: CGFloat = isWidescreenDefault ? (16.0 / 9.0) : 0.78
        let resolvedAspect = detectedVideoAspect ?? fallbackAspect

        if item.isVideo {
            Color.black
                .frame(maxWidth: .infinity)
                .aspectRatio(resolvedAspect, contentMode: .fit)
                .frame(maxHeight: resolvedAspect >= 1.1 ? 260 : 540)
                .overlay {
                    OfflineVideoPlayerView(
                        url: localURL,
                        loop: repository.prefs.loopVideos && !isWidescreenDefault && resolvedAspect < 1.1
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: KhsRadius.card, style: .continuous))
                .task(id: localURL) {
                    detectedVideoAspect = await VideoDimensionsHelper.aspectRatio(for: localURL)
                }
        } else {
            KhsPalette.ink
                .frame(maxWidth: .infinity)
                .aspectRatio(0.92, contentMode: .fit)
                .overlay {
                    AuthenticatedMediaImage(source: localURL.path, contentMode: .fit)
                }
                .clipShape(RoundedRectangle(cornerRadius: KhsRadius.card, style: .continuous))
        }

        KhsCard(
            backgroundColor: isDark ? Color(hex: 0x1E3A28) : KhsPalette.mint,
            showBorder: false,
            cornerRadius: KhsRadius.field
        ) {
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(isDark ? KhsPalette.mint : KhsPalette.mintInk)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ذخیره شده برای مشاهده آفلاین")
                            .font(KhsFont.titleSmall)
                            .foregroundStyle(isDark ? KhsPalette.mint : KhsPalette.mintInk)
                        Text(KhsFormatters.formatBytes(item.fileSizeBytes))
                            .font(KhsFont.latin(12, weight: .semibold))
                            .foregroundStyle((isDark ? KhsPalette.mint : KhsPalette.mintInk).opacity(0.85))
                    }
                }
                Spacer()
                Button {
                    Task {
                        let count = await PhotosExporter.exportAllDownloaded(for: item)
                        toast.show(count > 0 ? "در گالری ذخیره شد" : "خطا در ذخیره در گالری")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 13))
                        Text("ذخیره در گالری")
                            .font(KhsFont.labelMedium)
                    }
                    .foregroundStyle(KhsPalette.lime)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(KhsPalette.ink))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder
    private func onlinePreviewStage(item: SavedItem, slides: [MediaSlide], isBusy: Bool) -> some View {
        let ytQuality = repository.prefs.youtubeQuality
        let isWidescreen = item.postType == .youtube
        KhsCard(backgroundColor: KhsPalette.ink, showBorder: false) {
            if let preview = item.bestPreviewSource ?? slides.first?.previewSource {
                KhsPalette.ink
                    .frame(maxWidth: .infinity)
                    .aspectRatio(isWidescreen ? 16.0 / 9.0 : 0.95, contentMode: .fit)
                    .overlay {
                        AuthenticatedMediaImage(
                            source: preview,
                            referer: item.defaultReferer,
                            cookie: repository.prefs.instagramCookie,
                            contentMode: isWidescreen ? .fit : (item.isVideo ? .fill : .fit)
                        )
                    }
                    .clipped()
            }

            VStack(alignment: .leading, spacing: 12) {
                if isBusy {
                    let ytSuffix = item.postType.isYouTube ? " با کیفیت \(ytQuality.downloadingLabelFa)" : ""
                    Text(item.downloadStatus == .queued
                         ? "در صف دانلود آفلاین\(ytSuffix)..."
                         : "در حال دانلود ویدیو\(ytSuffix) (\(item.downloadProgress)%)...")
                        .font(KhsFont.titleSmall)
                        .foregroundStyle(KhsPalette.lime)
                    ProgressView(value: Double(max(item.downloadProgress, 5)), total: 100)
                        .tint(KhsPalette.lime)
                } else if item.downloadStatus == .failed {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(KhsPalette.errorDark)
                        Text(item.downloadError ?? "دانلود خودکار موفق نبود.")
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(Color(hex: 0xFFDAD4))
                    }

                    KhsPrimaryButton(action: {
                        Task {
                            await repository.startOfflineDownload(itemId: item.id)
                            toast.show(item.postType.isYouTube
                                       ? "در حال دانلود با کیفیت \(ytQuality.downloadingLabelFa)..."
                                       : "تلاش مجدد شروع شد")
                        }
                    }) {
                        Image(systemName: "arrow.clockwise")
                        Text("تلاش مجدد برای دانلود")
                    }

                    HStack(spacing: 8) {
                        Button {
                            directUrlText = ""
                            showDirectUrlSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "link")
                                Text("لینک مستقیم")
                            }
                            .font(KhsFont.labelMedium)
                            .foregroundStyle(KhsPalette.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(Capsule().fill(Color(hex: 0x2B2E28)))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showFileImporter = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "paperclip")
                                Text("پیوست فایل")
                            }
                            .font(KhsFont.labelMedium)
                            .foregroundStyle(KhsPalette.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(Capsule().fill(Color(hex: 0x2B2E28)))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("این پست هنوز دانلود نشده است")
                        .font(KhsFont.titleMedium)
                        .foregroundStyle(KhsPalette.white)
                    Text(item.postType.isYouTube
                         ? "کیفیت دانلود یوتیوب: \(ytQuality.downloadingLabelFa) (قابل تغییر از تنظیمات)"
                         : "برای تماشای آفلاین داخل اپلیکیشن، دکمه زیر را بزن.")
                        .font(KhsFont.bodySmall)
                        .foregroundStyle(Color(hex: 0xBAC0B5))

                    KhsPrimaryButton(action: {
                        Task {
                            await repository.startOfflineDownload(itemId: item.id)
                            toast.show(item.postType.isYouTube
                                       ? "در حال دانلود با کیفیت \(ytQuality.downloadingLabelFa)..."
                                       : "دانلود آفلاین شروع شد")
                        }
                    }) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("دانلود برای تماشای آفلاین")
                    }
                }
            }
            .padding(18)
        }
    }

    private func openOriginalLabel(for item: SavedItem) -> String {
        if item.postType.isYouTube { return "باز کردن در یوتیوب" }
        if item.postType.isTwitter { return "باز کردن در X (توییتر)" }
        if item.canonicalUrl.localizedCaseInsensitiveContains("instagram") { return "باز کردن در اینستاگرام" }
        return "باز کردن لینک اصلی"
    }
}

private struct MoveCollectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let collections: [CollectionItem]
    let currentCollectionId: String?
    let onSelect: (String) -> Void

    var body: some View {
        let isDark = scheme == .dark
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(collections) { col in
                        let selected = col.id == currentCollectionId
                        Button {
                            onSelect(col.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(col.color.swatchColor)
                                    .frame(width: 16, height: 16)
                                Text(col.name)
                                    .font(KhsFont.titleSmall)
                                    .foregroundStyle(selected ? KhsPalette.ink : KhsPalette.textColor(isDark: isDark))
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(KhsPalette.ink)
                                }
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                                    .fill(selected ? KhsPalette.lime : KhsPalette.surfaceColor(isDark: isDark))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
            .navigationTitle("انتقال به کالکشن")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("بستن") { dismiss() }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
