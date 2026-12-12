# khs social save

Open-source, offline-first social bookmark & media manager for **Instagram**, **YouTube**, and **X (Twitter)** — designed with **KHS Design System v1.1** (Persian RTL, Estedad typography, Lime `#D4FA56` + Ink `#161715` + pastel folder surfaces).

Website & Live Sync Instance: **[save.aminkhs.com](https://save.aminkhs.com)**

---

## Features (`v1.6.0`)

- **Save Directly from Share Sheet / Clipboard:** Share any Instagram Reel/Post/Carousel, YouTube Video/Short, or X (Twitter) post directly into custom color-coded collections.
- **Offline Video & Photo Downloads (No Login Required):**
  - **Instagram:** Reels, single photos, and **multi-slide Carousels (10+ slides)** with swipeable Instagram-style viewer and **Download All** or **per-slide download**.
  - **YouTube:** Configurable quality in Settings (**`360p`**, **`720p HD (default)`**, **`1080p Full HD`**) with lossless native MP4 video+audio muxing (`MediaMuxer` on Android, Windows Media Foundation on Windows, `AVFoundation` on Apple).
  - **X (Twitter):** Highest-bitrate MP4 videos, GIFs, and multi-photo posts.
- **Instagram-Style Timeline Feed & Pinning:**
  - Switch between **Grid** and **Timeline Feed** (newest/oldest) in both *All Saves* and individual collections, with inline offline video playback.
  - Pin up to **3 posts** above your Collections folders.
- **100% Account-Optional + Optional Cloud Sync:**
  - Works completely locally without creating an account.
  - Optional encrypted HTTPS sync across Android, Windows, Web Vault, iOS, and macOS via `server-cpanel/` (runs on any shared PHP 8 + SQLite/MySQL cPanel host).
- **Instagram HTML & JSON Importer:** Import existing Instagram collections from Muse HTML exports (`var COLLECTIONS = [...]`), official Meta exports, or native KHS JSON backups.

---

## Monorepo Structure

| Directory | Platform | Tech Stack | Status |
| :--- | :--- | :--- | :--- |
| [`app/`](app/) | **Android** (`ir.khs.save`) | Kotlin, Jetpack Compose, Room, WorkManager, Media3 ExoPlayer | Ready (`v1.6.0`) |
| [`windows-app/`](windows-app/) | **Windows Portable** | C#, .NET 8 WPF (single-file portable `.exe`), Windows Media Foundation | Ready (`v1.6.0`) |
| [`server-cpanel/`](server-cpanel/) | **Web Vault, Landing & Sync API** | PHP 8, SQLite / MySQL, Vanilla JS, KHS CSS | Ready (`v1.6.0`) |
| [`apple/`](apple/) | **iOS + Share Extension & macOS** | Swift, SwiftUI, `KhsSocialSaveCore`, AVFoundation | iOS Ready (`v1.6.0`), macOS Next |
| [`docs/`](docs/) | **Design System & Specs** | KHS Design System v1.1 tokens + `APPLE_HANDOFF_SPEC.md` | Reference |

---

## Building from Source

### Android (`app/`)
- Requires JDK 17 and Android SDK (API 36/37).
- Create `local.properties` pointing to your Android SDK (`sdk.dir=...`).
- For release signing, create `keystore.properties` (ignored by git); debug builds work out of the box:
```bash
./gradlew testDebugUnitTest
./gradlew assembleDebug
```

### Windows Portable (`windows-app/`)
- Requires .NET 8 SDK on Windows:
```powershell
cd windows-app
dotnet publish -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true
```

### cPanel Sync Server & Web Vault (`server-cpanel/`)
- Upload the contents of `server-cpanel/` to your PHP 8+ subdomain root (e.g. `save.aminkhs.com`).
- SQLite database auto-initializes inside `storage/` (protected by `storage/.htaccess`); edit `config.php` for MySQL, invite codes, or download metadata.

### iOS & macOS (`apple/`)
- Requires Xcode 15+ (iOS 17+ SDK) on macOS. See [`apple/README.md`](apple/README.md) for signing & device instructions:
```bash
cd apple/KhsSocialSaveCore && swift test
xcodebuild -project apple/KhsSocialSave.xcodeproj -scheme KhsSocialSave -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

---

## معرفی فارسی

اپلیکیشن متن‌باز **khs social save** برای مدیریت، دسته‌بندی و دانلود آفلاین سیوهای **اینستاگرام، یوتیوب و X (توییتر)** با طراحی مبتنی بر **KHS Design System** (فونت فارسی استعداد، راست‌به‌چپ، تم روشن و تاریک):
- ذخیره مستقیم از منوی **Share** گوشی یا کلیپ‌بورد دسکتاپ بدون نیاز به اکانت.
- دانلود و پخش آفلاین ریلز، پست‌های **چنداسلایدی (۱۰+ اسلاید)** با نمایشگر اسلایدی عین اینستاگرام (دانلود همگانی یا تک‌به‌تک)، ویدیوهای یوتیوب با انتخاب کیفیت (**360p / 720p پیش‌فرض / 1080p Full HD**) و ویدیوها و عکس‌های **توییتر (X)**.
- حالت **تایم‌لاین فید اینستاگرامی**، پین‌کردن تا **۳ پست** بالای کالکشن‌ها، ایمپورت فایل HTML خروجی کالکشن‌های اینستاگرام (Muse) و همگام‌سازی اختیاری بین دستگاه‌ها.

## License

MIT License — see [`LICENSE`](LICENSE).
