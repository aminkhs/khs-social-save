import SwiftUI
import KhsSocialSaveCore

private enum ItemFilter: String, CaseIterable, Identifiable {
    case all = "همه"
    case offline = "آفلاین"
    case online = "فقط لینک"
    var id: String { rawValue }
}

private enum CollectionViewMode {
    case grid
    case timeline
}

struct CollectionDetailScreen: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var repository: KhsRepository
    @ObservedObject var toast: ToastCenter

    let collectionId: String? // nil => "همه ذخیره‌ها"
    let startInTimeline: Bool
    let onOpenItem: (String) -> Void

    @State private var filter: ItemFilter = .all
    @State private var viewMode: CollectionViewMode = .grid
    @State private var newestFirst = true
    @State private var showEditSheet = false
    @State private var showAddSheet = false

    // Timeline inline video state
    @State private var activePlayingId: String?
    @State private var isMuted = false
    @State private var manuallyPausedId: String?

    init(
        repository: KhsRepository,
        toast: ToastCenter,
        collectionId: String?,
        startInTimeline: Bool = false,
        onOpenItem: @escaping (String) -> Void
    ) {
        self.repository = repository
        self.toast = toast
        self.collectionId = collectionId
        self.startInTimeline = startInTimeline
        self.onOpenItem = onOpenItem
        self._viewMode = State(initialValue: startInTimeline ? .timeline : .grid)
    }

    private var collection: CollectionItem? {
        repository.collection(byId: collectionId)
    }

    private var rawItems: [SavedItem] {
        repository.items(in: collectionId)
    }

    private var filteredItems: [SavedItem] {
        let base: [SavedItem] = switch filter {
        case .all: rawItems
        case .offline: rawItems.filter(\.isOfflineReady)
        case .online: rawItems.filter { !$0.isOfflineReady }
        }
        return newestFirst
            ? base.sorted { $0.savedAt > $1.savedAt }
            : base.sorted { $0.savedAt < $1.savedAt }
    }

    private var screenTitle: String {
        collectionId == nil ? "همه ذخیره‌ها" : (collection?.name ?? "کالکشن")
    }

    var body: some View {
        let isDark = scheme == .dark
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        let colNamesById = Dictionary(uniqueKeysWithValues: repository.activeCollections.map { ($0.id, $0.name) })

        VStack(spacing: 0) {
            // Filter + Chronological Sort Bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(ItemFilter.allCases) { tab in
                        let selected = filter == tab
                        Button {
                            filter = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(KhsFont.labelMedium)
                                .foregroundStyle(selected ? KhsPalette.ink : KhsPalette.textColor(isDark: isDark))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(selected ? KhsPalette.lime : KhsPalette.surfaceAltColor(isDark: isDark))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
                Button {
                    newestFirst.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 12, weight: .semibold))
                        Text(newestFirst ? "جدیدترین" : "قدیمی‌ترین")
                            .font(KhsFont.labelSmall)
                    }
                    .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(KhsPalette.surfaceAltColor(isDark: isDark)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if filteredItems.isEmpty {
                ScrollView {
                    KhsCard {
                        VStack(spacing: 12) {
                            Circle()
                                .fill(KhsPalette.surfaceAltColor(isDark: isDark))
                                .frame(width: 58, height: 58)
                                .overlay(
                                    Image(systemName: "bookmark")
                                        .font(.system(size: 24))
                                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                )
                            Text("هنوز موردی اینجا ذخیره نشده")
                                .font(KhsFont.titleMedium)
                                .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            Text("از اینستاگرام، یوتیوب یا X روی Share بزن یا همین‌جا یک لینک اضافه کن.")
                                .font(KhsFont.bodySmall)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                .multilineTextAlignment(.center)
                            KhsPrimaryButton(action: { showAddSheet = true }) {
                                Image(systemName: "plus")
                                Text("افزودن لینک")
                            }
                        }
                        .padding(24)
                    }
                    .padding(16)
                }
            } else if viewMode == .grid {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(filteredItems) { item in
                            SavedMediaGridCard(
                                item: item,
                                cookie: repository.prefs.instagramCookie,
                                onTap: { onOpenItem(item.id) },
                                onDownload: { triggerDownload(item) },
                                onTogglePin: { triggerPin(item) }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 32)
                }
            } else {
                // Instagram-style chronological Timeline Feed with inline offline AVPlayer!
                ScrollView {
                    LazyVStack(spacing: 18) {
                        ForEach(filteredItems) { item in
                            TimelineFeedCard(
                                item: item,
                                collectionName: collectionId == nil ? item.collectionId.flatMap { colNamesById[$0] } : nil,
                                cookie: repository.prefs.instagramCookie,
                                loopVideos: repository.prefs.loopVideos,
                                isActiveVideo: activePlayingId == item.id,
                                isPaused: manuallyPausedId == item.id,
                                isMuted: isMuted,
                                onBecameVisible: {
                                    if item.isOfflineReady && item.isVideo && item.resolvedLocalMediaURL != nil {
                                        if activePlayingId == nil {
                                            activePlayingId = item.id
                                        }
                                    }
                                },
                                onTogglePlayPause: {
                                    if activePlayingId == item.id {
                                        manuallyPausedId = (manuallyPausedId == item.id) ? nil : item.id
                                    } else {
                                        activePlayingId = item.id
                                        manuallyPausedId = nil
                                    }
                                },
                                onToggleMute: { isMuted.toggle() },
                                onOpenDetail: { onOpenItem(item.id) },
                                onStartDownload: { triggerDownload(item) },
                                onTogglePin: { triggerPin(item) }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 40)
                }
            }
        }
        .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(screenTitle)
                        .font(KhsFont.titleMedium)
                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                    Text("\(rawItems.count) مورد • \(rawItems.filter(\.isOfflineReady).count) آفلاین")
                        .font(KhsFont.labelSmall)
                        .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewMode = (viewMode == .grid) ? .timeline : .grid
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewMode == .timeline ? "square.grid.2x2.fill" : "rectangle.stack.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(viewMode == .timeline ? "شبکه‌ای" : "تایم‌لاین")
                            .font(KhsFont.labelSmall)
                    }
                    .foregroundStyle(viewMode == .timeline ? KhsPalette.ink : KhsPalette.textColor(isDark: isDark))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(viewMode == .timeline ? KhsPalette.lime : KhsPalette.surfaceAltColor(isDark: isDark))
                    )
                }
                .buttonStyle(.plain)

                if collection != nil {
                    Button {
                        showEditSheet = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                }

                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            if let col = collection {
                CollectionEditorSheet(
                    title: "ویرایش کالکشن",
                    initialName: col.name,
                    initialColor: col.color,
                    confirmLabel: "ذخیره"
                ) { name, color in
                    Task {
                        await repository.updateCollection(col, newName: name, newColorKey: color.rawValue)
                        toast.show("کالکشن ویرایش شد")
                    }
                }
                .presentationDetents([.medium])
            }
        }
        .sheet(isPresented: $showAddSheet) {
            QuickAddLinkSheet(
                summaries: repository.collectionSummaries,
                preselectedCollectionId: collectionId ?? repository.prefs.lastUsedCollectionId,
                youtubeQuality: repository.prefs.youtubeQuality
            ) { url, colId, note, downloadOffline in
                Task {
                    do {
                        _ = try await repository.saveSharedLink(
                            rawUrlOrText: url,
                            collectionId: colId,
                            customTitle: note,
                            downloadOffline: downloadOffline
                        )
                        toast.show("ذخیره شد")
                    } catch {
                        toast.show("لینک معتبر نبود")
                    }
                }
            }
            .presentationDetents([.large])
        }
        .onDisappear {
            activePlayingId = nil
        }
    }

    private func triggerDownload(_ item: SavedItem) {
        Task {
            await repository.startOfflineDownload(itemId: item.id)
            if item.postType.isYouTube {
                toast.show("در حال دانلود با کیفیت \(repository.prefs.youtubeQuality.downloadingLabelFa)...")
            } else {
                toast.show("دانلود آفلاین شروع شد")
            }
        }
    }

    private func triggerPin(_ item: SavedItem) {
        Task {
            let (_, msg) = await repository.togglePinItem(item)
            toast.show(msg)
        }
    }
}

private struct SavedMediaGridCard: View {
    @Environment(\.colorScheme) private var scheme
    let item: SavedItem
    let cookie: String
    let onTap: () -> Void
    let onDownload: () -> Void
    let onTogglePin: () -> Void

    var body: some View {
        let isDark = scheme == .dark
        Button(action: onTap) {
            KhsCard {
                ZStack {
                    KhsPalette.ink
                    if let preview = item.bestPreviewSource {
                        AuthenticatedMediaImage(
                            source: preview,
                            referer: item.defaultReferer,
                            cookie: cookie,
                            contentMode: .fill
                        )
                    } else {
                        Image(systemName: item.isVideo ? "video.fill" : "photo.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.white.opacity(0.4))
                    }

                    // Top overlay: Badge + Pin
                    VStack {
                        HStack {
                            KhsBadge(
                                text: item.slides.count > 1 ? "\(item.slides.count) اسلاید" : item.postType.badgeEn,
                                backgroundColor: item.isOfflineReady ? KhsPalette.lime : KhsPalette.ink.opacity(0.78),
                                foregroundColor: item.isOfflineReady ? KhsPalette.ink : KhsPalette.white,
                                useLatinFont: item.slides.count <= 1
                            )
                            Spacer()
                            Button(action: onTogglePin) {
                                Image(systemName: item.isPinned ? "pin.fill" : "pin")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(item.isPinned ? KhsPalette.ink : KhsPalette.white)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(item.isPinned ? KhsPalette.lime : KhsPalette.ink.opacity(0.68)))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        if item.downloadStatus == .downloading || item.downloadStatus == .queued {
                            ProgressView(value: Double(max(item.downloadProgress, 5)), total: 100)
                                .tint(KhsPalette.lime)
                                .padding(8)
                                .background(Color.black.opacity(0.65))
                                .clipShape(Capsule())
                        } else if !item.isOfflineReady {
                            HStack {
                                Button(action: onDownload) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.down.circle.fill")
                                            .font(.system(size: 12))
                                        Text("آفلاین")
                                            .font(KhsFont.labelSmall)
                                    }
                                    .foregroundStyle(KhsPalette.ink)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(KhsPalette.lime))
                                }
                                .buttonStyle(.plain)
                                Spacer()
                            }
                        } else if item.isVideo {
                            HStack {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(KhsPalette.lime)
                                Spacer()
                            }
                        }
                    }
                    .padding(8)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 185)
                .clipped()

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(KhsFont.titleSmall)
                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                        .lineLimit(2)
                    HStack {
                        if !item.authorUsername.isEmpty {
                            Text(item.postType.isYouTube ? item.authorUsername : "@\(item.authorUsername)")
                                .font(KhsFont.labelSmall)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                .lineLimit(1)
                        }
                        Spacer()
                        if item.isOfflineReady && item.fileSizeBytes > 0 {
                            Text(KhsFormatters.formatBytes(item.fileSizeBytes))
                                .font(KhsFont.latin(10, weight: .semibold))
                                .foregroundStyle(KhsPalette.successColor(isDark: isDark))
                        }
                    }
                }
                .padding(11)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct TimelineFeedCard: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    let item: SavedItem
    let collectionName: String?
    let cookie: String
    let loopVideos: Bool
    let isActiveVideo: Bool
    let isPaused: Bool
    let isMuted: Bool
    let onBecameVisible: () -> Void
    let onTogglePlayPause: () -> Void
    let onToggleMute: () -> Void
    let onOpenDetail: () -> Void
    let onStartDownload: () -> Void
    let onTogglePin: () -> Void

    @State private var currentSlideIndex = 0

    var body: some View {
        let isDark = scheme == .dark
        let isWidescreen = item.postType == .youtube

        KhsCard {
            // Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.authorUsername.isEmpty
                             ? item.postType.labelFa
                             : (item.postType.isYouTube ? item.authorUsername : "@\(item.authorUsername)"))
                            .font(KhsFont.titleSmall)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            .lineLimit(1)

                        KhsBadge(
                            text: item.postType.badgeEn,
                            backgroundColor: item.isOfflineReady ? KhsPalette.lime : KhsPalette.surfaceAltColor(isDark: isDark),
                            foregroundColor: item.isOfflineReady ? KhsPalette.ink : KhsPalette.textColor(isDark: isDark),
                            useLatinFont: true
                        )
                    }
                    HStack(spacing: 6) {
                        Text(KhsFormatters.formatTimelineDate(epochMs: item.savedAt))
                            .font(KhsFont.labelSmall)
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                        if let colName = collectionName, !colName.isEmpty {
                            Text("• \(colName)")
                                .font(KhsFont.labelSmall)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()

                Button(action: onTogglePin) {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(item.isPinned ? KhsPalette.focusColor(isDark: isDark) : KhsPalette.mutedTextColor(isDark: isDark))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)

            // Media Stage
            ZStack {
                KhsPalette.ink

                if isActiveVideo, item.isOfflineReady, item.isVideo, let localURL = item.resolvedLocalMediaURL {
                    InlineFeedVideoPlayerView(
                        url: localURL,
                        isPlaying: !isPaused,
                        isMuted: isMuted,
                        loop: loopVideos && item.postType != .youtube,
                        isWidescreen: isWidescreen
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { onTogglePlayPause() }

                    if isPaused {
                        Circle()
                            .fill(KhsPalette.lime.opacity(0.92))
                            .frame(width: 56, height: 56)
                            .overlay(
                                Image(systemName: "play.fill")
                                    .font(.system(size: 24, weight: .bold))
                                    .foregroundStyle(KhsPalette.ink)
                            )
                            .allowsHitTesting(false)
                    }

                    // Inline Controls (Mute, Play/Pause, Fullscreen)
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Spacer()
                            Button(action: onToggleMute) {
                                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(KhsPalette.white)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(KhsPalette.ink.opacity(0.72)))
                            }
                            .buttonStyle(.plain)

                            Button(action: onTogglePlayPause) {
                                Image(systemName: isPaused ? "play.fill" : "pause.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(KhsPalette.white)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(KhsPalette.ink.opacity(0.72)))
                            }
                            .buttonStyle(.plain)

                            Button(action: onOpenDetail) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(KhsPalette.ink)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(KhsPalette.lime))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                    }
                } else if item.slides.count > 1 {
                    ZStack {
                        TabView(selection: $currentSlideIndex) {
                            ForEach(item.slides) { slide in
                                AuthenticatedMediaImage(
                                    source: slide.previewSource ?? slide.remoteUrl,
                                    referer: item.defaultReferer,
                                    cookie: cookie,
                                    contentMode: .fit
                                )
                                .tag(slide.index)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .environment(\.layoutDirection, .leftToRight)

                        VStack {
                            HStack {
                                KhsBadge(
                                    text: "\(currentSlideIndex + 1) / \(item.slides.count)",
                                    backgroundColor: KhsPalette.ink.opacity(0.8),
                                    foregroundColor: KhsPalette.white,
                                    useLatinFont: true
                                )
                                Spacer()
                            }
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach(item.slides) { s in
                                    Circle()
                                        .fill(s.index == currentSlideIndex ? KhsPalette.lime : (s.isDownloaded ? KhsPalette.mint : Color.white.opacity(0.4)))
                                        .frame(width: s.index == currentSlideIndex ? 7 : 5, height: s.index == currentSlideIndex ? 7 : 5)
                                }
                            }
                        }
                        .padding(10)
                    }
                    .onTapGesture { onOpenDetail() }
                } else {
                    Group {
                        if let preview = item.bestPreviewSource {
                            AuthenticatedMediaImage(
                                source: preview,
                                referer: item.defaultReferer,
                                cookie: cookie,
                                contentMode: isWidescreen ? .fit : (item.isVideo ? .fill : .fit)
                            )
                        } else {
                            Image(systemName: "video.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(.white.opacity(0.4))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if item.isOfflineReady && item.isVideo {
                            onTogglePlayPause()
                        } else {
                            onOpenDetail()
                        }
                    }

                    if item.isOfflineReady && item.isVideo {
                        Button(action: onTogglePlayPause) {
                            Circle()
                                .fill(KhsPalette.lime.opacity(0.92))
                                .frame(width: 54, height: 54)
                                .overlay(
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 24, weight: .bold))
                                        .foregroundStyle(KhsPalette.ink)
                                )
                        }
                        .buttonStyle(.plain)
                    } else if item.downloadStatus == .downloading || item.downloadStatus == .queued {
                        VStack {
                            Spacer()
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.downloadStatus == .queued ? "در صف دانلود..." : "دانلود \(item.downloadProgress)%")
                                    .font(KhsFont.labelMedium)
                                    .foregroundStyle(KhsPalette.lime)
                                ProgressView(value: Double(max(item.downloadProgress, 5)), total: 100)
                                    .tint(KhsPalette.lime)
                            }
                            .padding(12)
                            .background(Color.black.opacity(0.7))
                        }
                    } else if !item.isOfflineReady {
                        VStack {
                            Spacer()
                            HStack {
                                Button(action: onStartDownload) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "arrow.down.circle.fill")
                                        Text("دانلود آفلاین")
                                            .font(KhsFont.labelMedium)
                                    }
                                    .foregroundStyle(KhsPalette.ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(KhsPalette.lime))
                                }
                                .buttonStyle(.plain)
                                Spacer()
                            }
                            .padding(12)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(isWidescreen ? 16.0 / 9.0 : 0.85, contentMode: .fit)
            .clipped()
            .onAppear { onBecameVisible() }

            // Footer Caption & Actions
            VStack(alignment: .leading, spacing: 8) {
                Text(item.displayTitle)
                    .font(KhsFont.titleSmall)
                    .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                    .lineLimit(2)

                if !item.caption.isEmpty && item.caption != item.displayTitle {
                    Text(item.caption)
                        .font(KhsFont.bodySmall)
                        .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                        .lineLimit(3)
                }

                HStack(spacing: 10) {
                    Button(action: onOpenDetail) {
                        Text("جزئیات و اسلایدها")
                            .font(KhsFont.labelMedium)
                            .foregroundStyle(KhsPalette.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(KhsPalette.lime))
                    }
                    .buttonStyle(.plain)

                    if let url = URL(string: item.canonicalUrl) {
                        Button {
                            openURL(url)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.right.square")
                                Text("لینک اصلی")
                            }
                            .font(KhsFont.labelMedium)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(KhsPalette.surfaceAltColor(isDark: isDark)))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }
            .padding(14)
        }
    }
}
