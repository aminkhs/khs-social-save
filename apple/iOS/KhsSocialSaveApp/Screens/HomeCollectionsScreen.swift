import SwiftUI
import KhsSocialSaveCore

struct HomeCollectionsScreen: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var repository: KhsRepository
    @ObservedObject var toast: ToastCenter

    let onOpenCollection: (String) -> Void
    let onOpenAllSaves: (_ startInTimeline: Bool) -> Void
    let onOpenOffline: () -> Void
    let onOpenItem: (String) -> Void

    @State private var searchQuery = ""
    @State private var showCreateSheet = false
    @State private var editingCollection: CollectionItem?
    @State private var deletingCollection: CollectionItem?
    @State private var showAddLinkSheet = false

    private var filteredSummaries: [CollectionSummary] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return repository.collectionSummaries }
        return repository.collectionSummaries.filter {
            $0.collection.name.localizedCaseInsensitiveContains(q)
        }
    }

    private var matchingItems: [SavedItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return repository.activeItems.filter {
            $0.title.localizedCaseInsensitiveContains(q) ||
            $0.caption.localizedCaseInsensitiveContains(q) ||
            $0.authorUsername.localizedCaseInsensitiveContains(q) ||
            $0.canonicalUrl.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        let isDark = scheme == .dark
        let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Top Bar
                HStack(spacing: 10) {
                    KhsBrandMark(text: "khs.save")
                    Spacer()
                    Button {
                        showCreateSheet = true
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(KhsPalette.surfaceColor(isDark: isDark)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        showAddLinkSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 14, weight: .bold))
                            Text("لینک")
                                .font(KhsFont.labelMedium)
                        }
                        .foregroundStyle(KhsPalette.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(KhsPalette.lime))
                    }
                    .buttonStyle(.plain)
                }

                // Dark KHS Hero Summary Card
                KhsCard(backgroundColor: KhsPalette.ink, showBorder: false, cornerRadius: 32) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 8) {
                                KhsBadge(
                                    text: "IG • YT • X VAULT",
                                    backgroundColor: KhsPalette.lime,
                                    foregroundColor: KhsPalette.ink,
                                    useLatinFont: true
                                )
                                Text("کالکشن‌های من")
                                    .font(KhsFont.headlineMedium)
                                    .foregroundStyle(KhsPalette.white)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Button {
                                    onOpenAllSaves(true)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "rectangle.stack.fill")
                                            .font(.system(size: 12, weight: .bold))
                                        Text("تایم‌لاین")
                                            .font(KhsFont.labelMedium)
                                    }
                                    .foregroundStyle(KhsPalette.ink)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(KhsPalette.lime))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    onOpenAllSaves(false)
                                } label: {
                                    Text("همه ←")
                                        .font(KhsFont.labelMedium)
                                        .foregroundStyle(KhsPalette.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(Color(hex: 0x2B2E28)))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 10) {
                            HeroMetricTile(
                                label: "کل سیوها",
                                value: "\(repository.activeItems.count)",
                                accent: KhsPalette.lime
                            ) { onOpenAllSaves(false) }

                            HeroMetricTile(
                                label: "کالکشن‌ها",
                                value: "\(repository.collectionSummaries.count)",
                                accent: KhsPalette.butter
                            ) { showCreateSheet = true }

                            HeroMetricTile(
                                label: "آفلاین",
                                value: "\(repository.offlineReadyCount)",
                                accent: KhsPalette.mint
                            ) { onOpenOffline() }
                        }
                    }
                    .padding(20)
                }

                // Search Bar
                KhsTextField(
                    placeholder: "جستجو در کالکشن‌ها، کپشن یا اکانت‌ها...",
                    text: $searchQuery,
                    icon: "magnifyingglass"
                )

                // Pinned Posts Strip ABOVE Folders (Max 3)
                if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !repository.pinnedItems.isEmpty {
                    let colsById = Dictionary(uniqueKeysWithValues: repository.activeCollections.map { ($0.id, $0.name) })
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            HStack(spacing: 6) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                Text("پین‌شده‌ها (\(min(repository.pinnedItems.count, 3))/3)")
                                    .font(KhsFont.titleMedium)
                                    .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            }
                            Spacer()
                            KhsBadge(text: "دسترسی سریع")
                        }

                        ForEach(repository.pinnedItems.prefix(3)) { pinned in
                            PinnedPostBannerCard(
                                item: pinned,
                                collectionName: pinned.collectionId.flatMap { colsById[$0] },
                                cookie: repository.prefs.instagramCookie,
                                onTap: { onOpenItem(pinned.id) },
                                onUnpin: {
                                    Task {
                                        let (_, msg) = await repository.togglePinItem(pinned)
                                        toast.show(msg)
                                    }
                                }
                            )
                        }
                    }
                }

                // Folders Header
                HStack {
                    Text(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "فولدرها" : "کالکشن‌های منطبق")
                        .font(KhsFont.titleLarge)
                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                    Spacer()
                    Button {
                        showCreateSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .bold))
                            Text("کالکشن جدید")
                                .font(KhsFont.labelMedium)
                        }
                        .foregroundStyle(KhsPalette.focusColor(isDark: isDark))
                    }
                    .buttonStyle(.plain)
                }

                // 2-Column Collection Folder Grid
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(filteredSummaries) { summary in
                        CollectionFolderCard(
                            summary: summary,
                            cookie: repository.prefs.instagramCookie,
                            onTap: { onOpenCollection(summary.collection.id) },
                            onEdit: { editingCollection = summary.collection },
                            onDelete: summary.collection.isDefault ? nil : { deletingCollection = summary.collection }
                        )
                    }

                    if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            showCreateSheet = true
                        } label: {
                            KhsCard(cornerRadius: KhsRadius.card) {
                                VStack(spacing: 10) {
                                    ZStack {
                                        Circle()
                                            .fill(KhsPalette.lime)
                                            .frame(width: 50, height: 50)
                                        Image(systemName: "plus")
                                            .font(.system(size: 22, weight: .bold))
                                            .foregroundStyle(KhsPalette.ink)
                                    }
                                    Text("کالکشن جدید")
                                        .font(KhsFont.titleMedium)
                                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                    Text("فولدر تازه بساز")
                                        .font(KhsFont.bodySmall)
                                        .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 212)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Matching items when searching
                if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !matchingItems.isEmpty {
                    Text("سیوهای یافت‌شده (\(matchingItems.count))")
                        .font(KhsFont.titleLarge)
                        .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                        .padding(.top, 6)

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(matchingItems) { item in
                            Button {
                                onOpenItem(item.id)
                            } label: {
                                KhsCard {
                                    ZStack {
                                        KhsPalette.surfaceAltColor(isDark: isDark)
                                        AuthenticatedMediaImage(
                                            source: item.bestPreviewSource,
                                            referer: item.defaultReferer,
                                            cookie: repository.prefs.instagramCookie,
                                            contentMode: .fill
                                        )
                                    }
                                    .frame(height: 120)
                                    .clipped()

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.displayTitle)
                                            .font(KhsFont.titleSmall)
                                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                            .lineLimit(2)
                                        Text(item.isOfflineReady ? "آفلاین آماده پخش" : item.postType.labelFa)
                                            .font(KhsFont.labelSmall)
                                            .foregroundStyle(item.isOfflineReady ? KhsPalette.successColor(isDark: isDark) : KhsPalette.mutedTextColor(isDark: isDark))
                                    }
                                    .padding(12)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Helpful Share Tip Card when empty
                if repository.activeItems.isEmpty && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    KhsCard(
                        backgroundColor: isDark ? Color(hex: 0x1B3345) : KhsPalette.sky,
                        showBorder: false
                    ) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("چطور از اینستاگرام، یوتیوب یا X سیو کنیم؟")
                                .font(KhsFont.titleMedium)
                                .foregroundStyle(isDark ? KhsPalette.sky : KhsPalette.skyInk)
                            Text("در اینستاگرام، یوتیوب یا X (توییتر) زیر هر پست، ریلز یا ویدیو، دکمه Share (اشتراک‌گذاری) را بزن، سپس «khs social save» را انتخاب کن. همان‌جا کالکشن را انتخاب می‌کنی و اگر بخواهی ویدیو برایت آفلاین دانلود می‌شود!")
                                .font(KhsFont.bodyMedium)
                                .foregroundStyle((isDark ? KhsPalette.sky : KhsPalette.skyInk).opacity(0.92))
                        }
                        .padding(18)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 108)
        }
        .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
        .sheet(isPresented: $showCreateSheet) {
            CollectionEditorSheet(
                title: "ساخت کالکشن جدید",
                initialName: "",
                initialColor: .mint,
                confirmLabel: "ساخت کالکشن"
            ) { name, color in
                Task {
                    _ = await repository.createCollection(name: name, colorKey: color.rawValue)
                    toast.show("کالکشن «\(name)» ساخته شد")
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $editingCollection) { target in
            CollectionEditorSheet(
                title: "ویرایش کالکشن",
                initialName: target.name,
                initialColor: target.color,
                confirmLabel: "ذخیره تغییرات"
            ) { name, color in
                Task {
                    await repository.updateCollection(target, newName: name, newColorKey: color.rawValue)
                    toast.show("کالکشن ویرایش شد")
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showAddLinkSheet) {
            QuickAddLinkSheet(
                summaries: repository.collectionSummaries,
                preselectedCollectionId: repository.prefs.lastUsedCollectionId,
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
                        let isYt = SocialUrlParser.parse(url)?.isYouTube == true
                        if downloadOffline && isYt {
                            toast.show("ذخیره شد — دانلود با کیفیت \(repository.prefs.youtubeQuality.downloadingLabelFa) شروع شد")
                        } else if downloadOffline {
                            toast.show("ذخیره و دانلود آفلاین شروع شد")
                        } else {
                            toast.show("لینک ذخیره شد")
                        }
                    } catch {
                        toast.show("لینک معتبر نبود")
                    }
                }
            }
            .presentationDetents([.large])
        }
        .alert("حذف کالکشن «\(deletingCollection?.name ?? "")»؟", isPresented: Binding(
            get: { deletingCollection != nil },
            set: { if !$0 { deletingCollection = nil } }
        )) {
            Button("حذف کالکشن", role: .destructive) {
                if let col = deletingCollection {
                    Task {
                        await repository.deleteCollection(col)
                        toast.show("کالکشن حذف شد")
                    }
                }
                deletingCollection = nil
            }
            Button("انصراف", role: .cancel) { deletingCollection = nil }
        } message: {
            Text("سیوهای داخل این کالکشن پاک نمی‌شوند و به «ذخیره‌های عمومی» منتقل می‌شوند.")
        }
    }
}

private struct HeroMetricTile: View {
    let label: String
    let value: String
    let accent: Color
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(KhsFont.latin(23, weight: .heavy))
                    .foregroundStyle(accent)
                    .environment(\.layoutDirection, .leftToRight)
                Text(label)
                    .font(KhsFont.labelSmall)
                    .foregroundStyle(Color(hex: 0xBAC0B5))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                    .fill(Color(hex: 0x232520))
            )
        }
        .buttonStyle(.plain)
    }
}

private struct PinnedPostBannerCard: View {
    @Environment(\.colorScheme) private var scheme
    let item: SavedItem
    let collectionName: String?
    let cookie: String
    let onTap: () -> Void
    let onUnpin: () -> Void

    var body: some View {
        let isDark = scheme == .dark
        Button(action: onTap) {
            KhsCard(cornerRadius: KhsRadius.field) {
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
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                        }
                        if item.isOfflineReady && item.isVideo {
                            Circle()
                                .fill(KhsPalette.lime.opacity(0.92))
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(KhsPalette.ink)
                                )
                        }
                    }
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: KhsRadius.sm, style: .continuous))

                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.displayTitle)
                            .font(KhsFont.titleSmall)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            if let colName = collectionName, !colName.isEmpty {
                                KhsBadge(text: colName)
                            }
                            KhsBadge(
                                text: item.isOfflineReady ? "آفلاین" : item.postType.badgeEn,
                                backgroundColor: item.isOfflineReady ? KhsPalette.mint : KhsPalette.lime,
                                foregroundColor: item.isOfflineReady ? KhsPalette.mintInk : KhsPalette.ink,
                                useLatinFont: !item.isOfflineReady
                            )
                        }
                    }

                    Spacer()

                    Button(action: onUnpin) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(KhsPalette.focusColor(isDark: isDark))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct CollectionFolderCard: View {
    @Environment(\.colorScheme) private var scheme
    let summary: CollectionSummary
    let cookie: String
    let onTap: () -> Void
    let onEdit: () -> Void
    let onDelete: (() -> Void)?

    var body: some View {
        let isDark = scheme == .dark
        let preset = summary.collection.color
        let bg = preset.containerColor(isDark: isDark)
        let fg = preset.contentColor(isDark: isDark)

        Button(action: onTap) {
            KhsCard(backgroundColor: bg, showBorder: preset == .neutral) {
                VStack(alignment: .leading, spacing: 12) {
                    ZStack(alignment: .topTrailing) {
                        if !summary.previewSources.isEmpty {
                            FolderPreviewCollage(sources: summary.previewSources, cookie: cookie)
                        } else {
                            RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous)
                                .fill(fg.opacity(0.08))
                                .overlay(
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 32))
                                        .foregroundStyle(fg.opacity(0.65))
                                )
                        }

                        Menu {
                            Button {
                                onEdit()
                            } label: {
                                Label("ویرایش نام و رنگ", systemImage: "pencil")
                            }
                            if let onDelete {
                                Button(role: .destructive) {
                                    onDelete()
                                } label: {
                                    Label("حذف کالکشن", systemImage: "trash")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(KhsPalette.white)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(KhsPalette.ink.opacity(0.65)))
                        }
                        .padding(6)
                    }
                    .frame(height: 108)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary.collection.name)
                            .font(KhsFont.titleMedium)
                            .foregroundStyle(fg)
                            .lineLimit(1)

                        HStack {
                            Text("\(summary.itemCount) ذخیره")
                                .font(KhsFont.bodySmall)
                                .foregroundStyle(fg.opacity(0.82))
                            Spacer()
                            if summary.offlineCount > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: "arrow.down.circle.fill")
                                        .font(.system(size: 11))
                                    Text("\(summary.offlineCount)")
                                        .font(KhsFont.latin(11, weight: .bold))
                                }
                                .foregroundStyle(fg)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(fg.opacity(0.14)))
                            }
                        }
                    }
                }
                .padding(14)
                .frame(height: 212)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct FolderPreviewCollage: View {
    let sources: [String]
    let cookie: String

    var body: some View {
        let shown = Array(sources.prefix(4))
        Group {
            if shown.count == 1 {
                AuthenticatedMediaImage(source: shown[0], cookie: cookie, contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                HStack(spacing: 3) {
                    AuthenticatedMediaImage(source: shown[0], cookie: cookie, contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                    VStack(spacing: 3) {
                        AuthenticatedMediaImage(source: shown[1], cookie: cookie, contentMode: .fill)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                        if shown.count >= 3 {
                            AuthenticatedMediaImage(source: shown[2], cookie: cookie, contentMode: .fill)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                        }
                    }
                }
            }
        }
        .background(KhsPalette.ink.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: KhsRadius.field, style: .continuous))
    }
}

// MARK: - Sheets

struct CollectionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let title: String
    let confirmLabel: String
    let onConfirm: (String, CollectionColor) -> Void

    @State private var name: String
    @State private var selectedColor: CollectionColor

    init(
        title: String,
        initialName: String,
        initialColor: CollectionColor,
        confirmLabel: String,
        onConfirm: @escaping (String, CollectionColor) -> Void
    ) {
        self.title = title
        self.confirmLabel = confirmLabel
        self.onConfirm = onConfirm
        self._name = State(initialValue: initialName)
        self._selectedColor = State(initialValue: initialColor)
    }

    var body: some View {
        let isDark = scheme == .dark
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                KhsTextField(
                    placeholder: "مثلاً: ورزش، موزیک، ایده‌ها...",
                    text: $name,
                    label: "نام کالکشن"
                )

                VStack(alignment: .leading, spacing: 10) {
                    Text("انتخاب رنگ فولدر (KHS)")
                        .font(KhsFont.labelMedium)
                        .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                    CollectionColorPicker(selected: $selectedColor)
                }

                Spacer()

                HStack(spacing: 10) {
                    KhsOutlineButton(action: { dismiss() }) {
                        Text("انصراف")
                    }
                    KhsPrimaryButton(
                        action: {
                            onConfirm(name.trimmingCharacters(in: .whitespacesAndNewlines), selectedColor)
                            dismiss()
                        },
                        disabled: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        Text(confirmLabel)
                    }
                }
            }
            .padding(20)
            .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct QuickAddLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let summaries: [CollectionSummary]
    let preselectedCollectionId: String
    let youtubeQuality: YouTubeQuality
    let onConfirm: (_ url: String, _ collectionId: String?, _ title: String, _ downloadOffline: Bool) -> Void

    @State private var urlText = ""
    @State private var titleText = ""
    @State private var downloadOffline = true
    @State private var selectedColId = ""

    private var detectedParsed: ParsedShareUrl? {
        SocialUrlParser.parse(urlText)
    }

    var body: some View {
        let isDark = scheme == .dark
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    KhsTextField(
                        placeholder: "https://instagram.com/... یا https://youtu.be/... یا https://x.com/...",
                        text: $urlText,
                        label: "لینک اینستاگرام، یوتیوب یا X (توییتر)",
                        icon: "link",
                        isLTR: true
                    )

                    if let pasted = UIPasteboard.general.string,
                       urlText.isEmpty,
                       SocialUrlParser.parse(pasted) != nil {
                        Button {
                            urlText = pasted
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.on.clipboard")
                                Text("جایگذاری لینک از کلیپ‌بورد")
                            }
                            .font(KhsFont.labelMedium)
                            .foregroundStyle(KhsPalette.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(KhsPalette.butter))
                        }
                        .buttonStyle(.plain)
                    }

                    KhsTextField(
                        placeholder: "توضیح کوتاه (اختیاری)...",
                        text: $titleText,
                        label: "عنوان یا یادداشت"
                    )

                    if !summaries.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("کالکشن مقصد:")
                                .font(KhsFont.labelMedium)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(summaries) { s in
                                        let col = s.collection
                                        let selected = col.id == selectedColId
                                        Button {
                                            selectedColId = col.id
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: selected ? "checkmark" : "folder.fill")
                                                    .font(.system(size: 12, weight: .bold))
                                                Text(col.name)
                                                    .font(KhsFont.labelMedium)
                                            }
                                            .foregroundStyle(selected ? KhsPalette.ink : col.color.contentColor(isDark: isDark))
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 9)
                                            .background(
                                                Capsule()
                                                    .fill(selected ? KhsPalette.lime : col.color.containerColor(isDark: isDark))
                                            )
                                            .overlay(
                                                Capsule()
                                                    .stroke(selected ? KhsPalette.ink : Color.clear, lineWidth: 1.5)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    KhsCard(
                        backgroundColor: downloadOffline ? (isDark ? Color(hex: 0x1E3A28) : KhsPalette.mint) : KhsPalette.surfaceColor(isDark: isDark),
                        showBorder: !downloadOffline,
                        cornerRadius: KhsRadius.field
                    ) {
                        Toggle(isOn: $downloadOffline) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("دانلود آفلاین ویدیو / اسلایدها")
                                    .font(KhsFont.titleSmall)
                                    .foregroundStyle(downloadOffline ? (isDark ? KhsPalette.mint : KhsPalette.mintInk) : KhsPalette.textColor(isDark: isDark))
                                Text(detectedParsed?.isYouTube == true
                                     ? "کیفیت فعال یوتیوب: \(youtubeQuality.downloadingLabelFa)"
                                     : "درون اپلیکیشن بدون اینترنت قابل تماشا باشد")
                                    .font(KhsFont.bodySmall)
                                    .foregroundStyle(downloadOffline ? (isDark ? KhsPalette.mint : KhsPalette.mintInk).opacity(0.85) : KhsPalette.mutedTextColor(isDark: isDark))
                            }
                        }
                        .tint(KhsPalette.lime)
                        .padding(14)
                    }

                    KhsPrimaryButton(
                        action: {
                            onConfirm(
                                urlText.trimmingCharacters(in: .whitespacesAndNewlines),
                                selectedColId.isEmpty ? nil : selectedColId,
                                titleText.trimmingCharacters(in: .whitespacesAndNewlines),
                                downloadOffline
                            )
                            dismiss()
                        },
                        disabled: detectedParsed == nil
                    ) {
                        Image(systemName: downloadOffline ? "arrow.down.circle.fill" : "bookmark.fill")
                        Text(downloadOffline ? "ذخیره و دانلود آفلاین" : "ذخیره در کالکشن")
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
            .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
            .navigationTitle("افزودن لینک جدید")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("بستن") { dismiss() }
                }
            }
            .onAppear {
                if !preselectedCollectionId.isEmpty && summaries.contains(where: { $0.collection.id == preselectedCollectionId }) {
                    selectedColId = preselectedCollectionId
                } else {
                    selectedColId = summaries.first?.collection.id ?? ""
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
