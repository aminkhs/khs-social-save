import SwiftUI
import UniformTypeIdentifiers
import KhsSocialSaveCore

struct BackupJsonDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let str = String(data: data, encoding: .utf8) {
            self.text = str
        } else {
            self.text = "{}"
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct SettingsScreen: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var repository: KhsRepository
    @ObservedObject var toast: ToastCenter

    @State private var storageBytes: Int64 = 0
    @State private var resolverInput = ""
    @State private var cookieInput = ""
    @State private var showAuthSheet = false
    @State private var showLogoutConfirm = false
    @State private var showClearConfirm = false
    @State private var isSyncing = false

    @State private var showExporter = false
    @State private var exportDoc = BackupJsonDocument(text: "{}")
    @State private var showImporter = false

    var body: some View {
        let isDark = scheme == .dark
        let prefs = repository.prefs

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("تنظیمات")
                    .font(KhsFont.headlineSmall)
                    .foregroundStyle(KhsPalette.textColor(isDark: isDark))

                // 0. Optional Cloud Sync Card (`save.aminkhs.com`)
                if prefs.isLoggedIn {
                    KhsCard(
                        backgroundColor: isDark ? Color(hex: 0x1E3A28) : KhsPalette.mint,
                        showBorder: false
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.icloud.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(isDark ? KhsPalette.mint : KhsPalette.mintInk)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("همگام‌سازی ابری فعال")
                                            .font(KhsFont.titleMedium)
                                            .foregroundStyle(isDark ? KhsPalette.mint : KhsPalette.mintInk)
                                        Text("@\(prefs.authUsername) • \(prefs.syncServerUrl.replacingOccurrences(of: "https://", with: ""))")
                                            .font(KhsFont.latin(12, weight: .medium))
                                            .foregroundStyle((isDark ? KhsPalette.mint : KhsPalette.mintInk).opacity(0.85))
                                            .environment(\.layoutDirection, .leftToRight)
                                    }
                                }
                                Spacer()
                                KhsBadge(
                                    text: "SYNC ON",
                                    backgroundColor: KhsPalette.ink,
                                    foregroundColor: KhsPalette.lime,
                                    useLatinFont: true
                                )
                            }

                            if !prefs.lastSyncStatus.isEmpty {
                                Text("وضعیت: \(prefs.lastSyncStatus)")
                                    .font(KhsFont.bodySmall)
                                    .foregroundStyle((isDark ? KhsPalette.mint : KhsPalette.mintInk).opacity(0.9))
                            }

                            HStack(spacing: 10) {
                                KhsDarkButton(
                                    action: {
                                        guard !isSyncing else { return }
                                        Task {
                                            isSyncing = true
                                            let (_, msg) = await repository.syncWithCloud()
                                            isSyncing = false
                                            toast.show(msg)
                                        }
                                    },
                                    disabled: isSyncing
                                ) {
                                    if isSyncing {
                                        ProgressView().tint(KhsPalette.lime)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                    }
                                    Text(isSyncing ? "در حال سینک..." : "همگام‌سازی الان")
                                }

                                KhsOutlineButton(action: { showLogoutConfirm = true }) {
                                    Image(systemName: "rectangle.portrait.and.arrow.right")
                                    Text("خروج")
                                }
                            }
                        }
                        .padding(18)
                    }
                } else {
                    KhsCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                HStack(spacing: 8) {
                                    Image(systemName: "icloud.and.arrow.up")
                                        .font(.system(size: 19))
                                    Text("همگام‌سازی بین دستگاه‌ها")
                                        .font(KhsFont.titleMedium)
                                }
                                .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                Spacer()
                                KhsBadge(text: "اختیاری")
                            }
                            Text("اپ بدون اکانت هم کاملاً کار می‌کند. اگر می‌خواهی کالکشن‌ها و لینک‌هایت در مک، ویندوز و وب (save.aminkhs.com) همگام باشند، وارد شو یا حساب بساز. ویدیوهای آفلاین فقط روی گوشی می‌مانند.")
                                .font(KhsFont.bodySmall)
                                .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))

                            KhsPrimaryButton(action: { showAuthSheet = true }) {
                                Image(systemName: "person.badge.key.fill")
                                Text("ورود یا ساخت حساب همگام‌سازی")
                            }
                        }
                        .padding(18)
                    }
                }

                // 1. Appearance (KHS Theme)
                KhsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("ظاهر اپلیکیشن (KHS)")
                            .font(KhsFont.titleMedium)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))

                        HStack(spacing: 8) {
                            ForEach(ThemeMode.allCases) { mode in
                                let selected = prefs.themeMode == mode
                                Button {
                                    repository.updatePreferences { $0.themeMode = mode }
                                } label: {
                                    Text(mode.labelFa)
                                        .font(KhsFont.labelLarge)
                                        .foregroundStyle(selected ? KhsPalette.ink : KhsPalette.textColor(isDark: isDark))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(
                                            Capsule()
                                                .fill(selected ? KhsPalette.lime : KhsPalette.surfaceAltColor(isDark: isDark))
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
                    .padding(18)
                }

                // 2. Offline Download & YouTube Quality Settings
                KhsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("تنظیمات دانلود آفلاین")
                            .font(KhsFont.titleMedium)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))

                        Text("حالت پیش‌فرض گزینه «دانلود ویدیو» در پنجره Share:")
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))

                        ForEach(AutoDownloadMode.allCases) { mode in
                            let selected = prefs.autoDownloadMode == mode
                            Button {
                                repository.updatePreferences { $0.autoDownloadMode = mode }
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                        .font(.system(size: 19))
                                        .foregroundStyle(selected ? KhsPalette.focusColor(isDark: isDark) : KhsPalette.mutedTextColor(isDark: isDark))
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(mode.labelFa)
                                            .font(KhsFont.titleSmall)
                                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                                        Text(mode.subtitleFa)
                                            .font(KhsFont.bodySmall)
                                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                        }

                        Divider()

                        Text("کیفیت دانلود ویدیوهای یوتیوب")
                            .font(KhsFont.titleSmall)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                        Text("به‌صورت پیش‌فرض روی 720p دانلود می‌شود. برای Full HD می‌توانید 1080p را انتخاب کنید (با Mux بدون افت کیفیت AVFoundation):")
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))

                        HStack(spacing: 8) {
                            ForEach(YouTubeQuality.allCases) { q in
                                let selected = prefs.youtubeQuality == q
                                Button {
                                    repository.updatePreferences { $0.youtubeQuality = q }
                                    toast.show("کیفیت یوتیوب روی \(q.labelFa) تنظیم شد")
                                } label: {
                                    VStack(spacing: 2) {
                                        Text(q.badge)
                                            .font(KhsFont.latin(14, weight: .bold))
                                        Text(q.shortSubtitleFa)
                                            .font(KhsFont.labelSmall)
                                    }
                                    .foregroundStyle(selected ? KhsPalette.ink : KhsPalette.textColor(isDark: isDark))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(
                                        Capsule()
                                            .fill(selected ? KhsPalette.lime : KhsPalette.surfaceAltColor(isDark: isDark))
                                    )
                                    .overlay(
                                        Capsule()
                                            .stroke(selected ? KhsPalette.ink : Color.clear, lineWidth: 1.5)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Divider()

                        Toggle(isOn: Binding(
                            get: { prefs.wifiOnlyDownloads },
                            set: { val in repository.updatePreferences { $0.wifiOnlyDownloads = val } }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("دانلود فقط روی وای‌فای")
                                    .font(KhsFont.titleSmall)
                                Text("تا اتصال به Wi-Fi دانلودها در صف بمانند")
                                    .font(KhsFont.bodySmall)
                                    .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                            }
                        }
                        .tint(KhsPalette.lime)

                        Toggle(isOn: Binding(
                            get: { prefs.loopVideos },
                            set: { val in repository.updatePreferences { $0.loopVideos = val } }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("پخش تکراری خودکار ریلزها و شورتس (Loop)")
                                    .font(KhsFont.titleSmall)
                                Text("مناسب برای تماشای ویدیوهای کوتاه آفلاین")
                                    .font(KhsFont.bodySmall)
                                    .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                            }
                        }
                        .tint(KhsPalette.lime)
                    }
                    .padding(18)
                }

                // 3. Advanced Downloader (Cobalt & Optional Instagram Cookie)
                KhsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("موتور دانلود پیشرفته")
                                .font(KhsFont.titleMedium)
                                .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            Spacer()
                            KhsBadge(text: "اختیاری")
                        }
                        Text("اپ به‌صورت پیش‌فرض ریلزها، اسلایدها و ویدیوهای عمومی اینستاگرام، یوتیوب و X را بدون لاگین دانلود می‌کند. در صورت نیاز می‌توانید سرور شخصی Cobalt یا کوکی نشست اینستاگرام وارد کنید:")
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))

                        KhsTextField(
                            placeholder: "https://your-cobalt-server.com/",
                            text: $resolverInput,
                            label: "آدرس API دانلودر (مثلاً Cobalt)",
                            isLTR: true
                        )
                        KhsTextField(
                            placeholder: "sessionid=...; ds_user_id=...",
                            text: $cookieInput,
                            label: "کوکی نشست اینستاگرام (اختیاری)",
                            isLTR: true
                        )

                        KhsPrimaryButton(action: {
                            repository.updatePreferences {
                                $0.customResolverUrl = resolverInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                $0.instagramCookie = cookieInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                            toast.show("تنظیمات دانلودر ذخیره شد")
                        }) {
                            Text("ذخیره تنظیمات دانلودر")
                        }
                    }
                    .padding(18)
                }

                // 4. Storage, Backup JSON & HTML/JSON Import
                KhsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("حافظه و پشتیبان‌گیری")
                            .font(KhsFont.titleMedium)
                            .foregroundStyle(KhsPalette.textColor(isDark: isDark))

                        HStack {
                            Text("فضای اشغال‌شده فایل‌های آفلاین:")
                                .font(KhsFont.bodyMedium)
                                .foregroundStyle(KhsPalette.textColor(isDark: isDark))
                            Spacer()
                            KhsBadge(text: KhsFormatters.formatBytes(storageBytes), useLatinFont: true)
                        }

                        KhsOutlineButton(action: { showClearConfirm = true }) {
                            Image(systemName: "trash")
                                .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                            Text("پاکسازی همه فایل‌های آفلاین")
                                .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                        }
                        .frame(maxWidth: .infinity)

                        HStack(spacing: 10) {
                            KhsDarkButton(action: {
                                exportDoc = BackupJsonDocument(text: repository.exportBackupJson())
                                showExporter = true
                            }) {
                                Image(systemName: "square.and.arrow.up")
                                Text("بکاپ JSON")
                            }

                            KhsOutlineButton(action: { showImporter = true }) {
                                Image(systemName: "square.and.arrow.down")
                                Text("ایمپورت HTML/JSON")
                            }
                            .frame(maxWidth: .infinity)
                        }

                        Text("پشتیبانی از فایل بکاپ JSON اپ و فایل HTML خروجی کالکشن‌های اینستاگرام (Muse و خروجی رسمی اینستاگرام).")
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(KhsPalette.mutedTextColor(isDark: isDark))
                    }
                    .padding(18)
                }

                // 5. About KHS
                KhsCard(backgroundColor: KhsPalette.ink, showBorder: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        KhsBadge(
                            text: "KHS DESIGN SYSTEM v1.1",
                            backgroundColor: KhsPalette.lime,
                            foregroundColor: KhsPalette.ink,
                            useLatinFont: true
                        )
                        Text("khs social save — نسخه 1.6.0 (iOS)")
                            .font(KhsFont.titleMedium)
                            .foregroundStyle(KhsPalette.white)
                        Text("مدیریت اختصاصی سیوهای اینستاگرام، یوتیوب و X (توییتر) با کالکشن‌بندی، آرشیو آفلاین و همگام‌سازی ابری اختیاری. تایپوگرافی: فونت استعداد (Estedad, OFL-1.1).")
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(Color(hex: 0xBAC0B5))
                    }
                    .padding(18)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 108)
        }
        .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
        .onAppear {
            storageBytes = repository.calculateOfflineStorageBytes()
            resolverInput = repository.prefs.customResolverUrl
            cookieInput = repository.prefs.instagramCookie
        }
        .sheet(isPresented: $showAuthSheet) {
            SyncAuthSheet(initialServerUrl: prefs.syncServerUrl, repository: repository) { msg in
                toast.show(msg)
            }
            .presentationDetents([.large])
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDoc,
            contentType: .json,
            defaultFilename: "khs-save-backup.json"
        ) { result in
            switch result {
            case .success:
                toast.show("فایل پشتیبان با موفقیت ذخیره شد")
            case .failure:
                toast.show("خطا در ذخیره فایل پشتیبان")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.html, .json, .plainText, .data]
        ) { result in
            guard case .success(let url) = result else { return }
            Task {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                do {
                    let raw = try String(contentsOf: url, encoding: .utf8)
                    let (cols, items) = try await repository.importCollectionsFromFile(raw)
                    if cols > 0 {
                        toast.show("\(cols) کالکشن و \(items) سیو با موفقیت ایمپورت شد", durationSeconds: 3.5)
                    } else {
                        toast.show("\(items) مورد با موفقیت ایمپورت شد", durationSeconds: 3.5)
                    }
                } catch {
                    toast.show(error.localizedDescription)
                }
            }
        }
        .alert("خروج از حساب همگام‌سازی؟", isPresented: $showLogoutConfirm) {
            Button("خروج از حساب", role: .destructive) {
                Task {
                    await repository.logoutAccount()
                    toast.show("از حساب خارج شدید")
                }
            }
            Button("انصراف", role: .cancel) {}
        } message: {
            Text("سیوها و فایل‌های آفلاین موجود روی گوشی پاک نمی‌شوند؛ فقط همگام‌سازی با سرور متوقف می‌شود.")
        }
        .alert("پاکسازی حافظه آفلاین؟", isPresented: $showClearConfirm) {
            Button("پاکسازی", role: .destructive) {
                Task {
                    await repository.clearAllOfflineFiles()
                    storageBytes = repository.calculateOfflineStorageBytes()
                    toast.show("فایل‌های آفلاین پاکسازی شدند")
                }
            }
            Button("انصراف", role: .cancel) {}
        } message: {
            Text("ویدیوهای دانلودشده پاک می‌شوند اما کالکشن‌ها و لینک‌های ذخیره شده حفظ می‌شوند.")
        }
    }
}

private struct SyncAuthSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let initialServerUrl: String
    @ObservedObject var repository: KhsRepository
    let onSuccess: (String) -> Void

    @State private var isRegister = false
    @State private var serverUrl: String
    @State private var username = ""
    @State private var password = ""
    @State private var inviteCode = ""
    @State private var busy = false
    @State private var errorMsg: String?

    init(initialServerUrl: String, repository: KhsRepository, onSuccess: @escaping (String) -> Void) {
        self.initialServerUrl = initialServerUrl
        self.repository = repository
        self.onSuccess = onSuccess
        self._serverUrl = State(initialValue: initialServerUrl)
    }

    var body: some View {
        let isDark = scheme == .dark
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        modeButton(title: "ورود", active: !isRegister) {
                            isRegister = false
                            errorMsg = nil
                        }
                        modeButton(title: "ساخت حساب", active: isRegister) {
                            isRegister = true
                            errorMsg = nil
                        }
                    }

                    KhsTextField(placeholder: "aminkhs", text: $username, label: "نام کاربری (انگلیسی)", isLTR: true)
                    KhsTextField(placeholder: "حداقل ۶ کاراکتر", text: $password, label: "رمز عبور", isSecure: true, isLTR: true)

                    if isRegister {
                        KhsTextField(placeholder: "اختیاری", text: $inviteCode, label: "کد دعوت (در صورت نیاز)", isLTR: true)
                    }

                    KhsTextField(placeholder: UserPreferences.defaultSyncServerUrl, text: $serverUrl, label: "آدرس سرور همگام‌سازی", isLTR: true)

                    if let errorMsg {
                        Text(errorMsg)
                            .font(KhsFont.bodySmall)
                            .foregroundStyle(KhsPalette.errorColor(isDark: isDark))
                    }

                    KhsPrimaryButton(
                        action: submit,
                        disabled: busy || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.count < 6
                    ) {
                        if busy {
                            ProgressView().tint(KhsPalette.ink)
                        }
                        Text(isRegister ? "ثبت‌نام و سینک" : "ورود و سینک")
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
            .background(KhsPalette.canvasColor(isDark: isDark).ignoresSafeArea())
            .navigationTitle(isRegister ? "ساخت حساب همگام‌سازی" : "ورود به حساب همگام‌سازی")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("بستن") { if !busy { dismiss() } }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func modeButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        let isDark = scheme == .dark
        return Button(action: action) {
            Text(title)
                .font(KhsFont.labelLarge)
                .foregroundStyle(active ? KhsPalette.lime : KhsPalette.textColor(isDark: isDark))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Capsule().fill(active ? KhsPalette.ink : KhsPalette.surfaceAltColor(isDark: isDark)))
        }
        .buttonStyle(.plain)
    }

    private func submit() {
        guard !busy else { return }
        Task {
            busy = true
            errorMsg = nil
            let res: AuthResult
            if isRegister {
                res = await repository.registerAndSync(serverUrl: serverUrl, username: username, password: password, inviteCode: inviteCode)
            } else {
                res = await repository.loginAndSync(serverUrl: serverUrl, username: username, password: password)
            }
            busy = false
            if res.ok {
                onSuccess(isRegister
                          ? "حساب @\(res.username) ساخته و همگام‌سازی شد"
                          : "خوش آمدی @\(res.username)! همگام‌سازی انجام شد")
                dismiss()
            } else {
                errorMsg = res.error ?? "خطا در ارتباط با سرور"
            }
        }
    }
}
