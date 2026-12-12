# khs social save — Apple Platforms Handoff Specification (iOS + macOS)

> **Version baseline:** `v1.6.0` (feature parity with Android `ir.khs.save` & Windows Portable `KhsSocialSave`)  
> **App Display Name:** `khs social save`  
> **Suggested Bundle IDs:** `ir.khs.save` (iOS & macOS main app), `ir.khs.save.share` (iOS Share Extension)  
> **App Group (iOS):** `group.ir.khs.save` (shared SQLite/SwiftData store + offline media directory + UserDefaults between main app and Share Extension)  
> **Sync Server:** `https://save.aminkhs.com` (account-optional — 100% functional without login)

---

## 1. Visual Identity & KHS Design System v1.1 (`KHS-Design-System/`)
Follow `KHS-Design-System/design-system.md`, `tokens.json`, and `preview.html` strictly:
- **Layout Direction:** RTL Persian (`.environment(\.layoutDirection, .rightToLeft)`) with LTR overrides for URLs, `@usernames`, and Latin badges.
- **Typography:**
  - Persian UI: bundled static **Estedad** fonts (`assets/Fonts/Estedad-{Regular,Medium,SemiBold,Bold,ExtraBold}.ttf`), registered in `Info.plist` (`UIAppFonts` on iOS, `ATSApplicationFontsPath` on macOS).
  - Latin numbers/badges/URLs: Inter / SF Pro Rounded with `tabularNums`.
- **Signature Color Tokens:**
  - Primary Lime Accent: `#D4FA56` (hover `#BDE73F`), text on Lime: Ink `#161715`
  - Light Canvas: `#F5F5F2`, Surface: `#FFFFFF`, Surface Alt: `#E8E9E4`, Border: `#D9DCD5`, Muted: `#555A51`
  - Dark Canvas: `#10110F`, Surface: `#1C1E1A`, Surface Alt: `#2A2D27`, Border: `#3F453A`, Text: `#F7F8F5`, Muted: `#BAC0B5`
  - Collection Pastel Presets (6 keys, synced via `colorKey`):
    - `mint`: `#C9EDCF` / `#163C26` (dark: `#1E3A28` / `#C9EDCF`)
    - `butter`: `#F8E58D` / `#514116` (dark: `#3D3315` / `#F8E58D`)
    - `sky`: `#B9DDF5` / `#173C57` (dark: `#1B3345` / `#B9DDF5`)
    - `lilac`: `#DED3F7` / `#443567` (dark: `#31264A` / `#DED3F7`)
    - `neutral`: `#FFFFFF` / `#161715` (dark: `#1C1E1A` / `#F7F8F5`)
    - `dark`: `#161715` / `#D4FA56` (dark: `#272A23` / `#D4FA56`)
- **App Icon:** Generate full `AppIcon.appiconset` (including 1024×1024) from `assets/app-icon-source.jpg` (or `assets/app-icon.png`).

---

## 2. Core Feature Parity (Required in Both Phase 1 & Phase 2)

### A. Supported Platforms & Tested Media Extraction (No Login Required)
Port exact extraction logic from `reference-android/media/` (verified live):
1. **Instagram (`instagram.com`, `instagr.am`, `/reel/`, `/p/`, `/tv/`, `/stories/`, `/share/...`):**
   - Resolve `/share/...` redirects first.
   - Convert `shortcode` to numeric `media_id` mathematically (base64 alphabet `A-Za-z0-9-_` -> BigInt). See `InstagramMediaExtractor.kt`.
   - `POST https://www.instagram.com/api/graphql` with `doc_id = 27130156389949648` (`PolarisLoggedOutDesktopWWWPostRootContentQuery`), `X-IG-App-ID: 936619743392459`, `X-FB-LSD`, `X-ASBD-ID: 129477`, `Sec-Fetch-*` headers + `api/v1/oembed` metadata fallback + Embed HTML fallback.
   - **Multi-slide Carousel extraction:** Extract **ALL slides** from `carousel_media[]` and `edge_sidecar_to_children.edges[].node` (photos AND videos).
   - **Image loading headers:** All CDN image requests (`cdninstagram.com`, `fbcdn.net`) MUST send browser `User-Agent`, `Accept: image/*`, and `Referer: https://www.instagram.com/` so thumbnails & slides never hit HTTP 403.
2. **YouTube (`youtube.com/watch?v=`, `youtu.be/`, `youtube.com/shorts/`, `/embed/`, `/live/`):**
   - Fetch `visitorData` from `GET https://www.youtube.com/sw.js_data`.
   - Cascade InnerTube `/youtubei/v1/player` clients: `ANDROID (20.10.38)` -> `IOS (20.10.4)` -> `ANDROID_VR (1.65.10)`. See `YouTubeMediaExtractor.kt`.
   - **Quality selector in Settings:** `360p (کم‌حجم)` | `720p HD (پیش‌فرض)` *(default)* | `1080p Full HD`.
   - When downloading YouTube, explicitly display the active quality in UI/toast (e.g., `در حال دانلود با کیفیت 720p (پیش‌فرض)...`).
   - For 720p/1080p adaptive `avc1` + `mp4a` streams, **losslessly mux** using native Apple **AVFoundation** (`AVMutableComposition` + `AVAssetExportSession` with `AVAssetExportPresetPassthrough` -> `.mp4`, zero FFmpeg needed!), with automatic fallback to progressive `itag=18` if muxing fails.
3. **X / Twitter (`x.com`, `twitter.com`, `mobile.twitter.com`, `vxtwitter.com`, `fxtwitter.com`, `fixupx.com`):**
   - Extract tweet ID from `/status/<id>`. See `XMediaExtractor.kt`.
   - Strategy 1: Official Twitter Syndication API `GET https://cdn.syndication.twimg.com/tweet-result?id=<id>&lang=en&token=<token>`.
   - Strategy 2 (Fallback): `GET https://api.fxtwitter.com/<user>/status/<id>`.
   - Extract **ALL slides** (all photos with `?name=large` and/or highest-bitrate `video/mp4` videos/GIFs) + caption + author + thumbnail. Send `Referer: https://x.com/` when fetching media.
4. **Optional Advanced Settings:** Custom Cobalt resolver URL & optional Instagram session cookie.

### B. Multi-Slide Carousel Viewer & Per-Slide / Bulk Download
- Store slides per item (`slides: [MediaSlide]`: `index`, `remoteUrl`, `thumbnailUrl`, `isVideo`, `localRelPath`, `fileSizeBytes`).
- Instagram-style swipeable carousel (`TabView(.page)` on iOS, prev/next + keyboard arrows on macOS) with:
  - Top counter pill (`1 / 10`), per-slide offline status pill (`آفلاین ✓` / `آنلاین`), pagination dots (Lime active, Mint downloaded).
  - Clear actions: **«دانلود همه X اسلاید»** AND **«دانلود اسلاید فعلی»** (individually), plus **Save to Photos / Export** (single slide or all downloaded slides).

### C. Timeline Feed Mode + 3-Pin Strip Above Collections
- **Pinning (Max 3):** Any saved post/link can be pinned (`pinnedAt: Int64?`), strictly capped at **3** simultaneously, displayed in a **«پین‌شده‌ها (X/3)»** strip right above the Collections folders, and synced via `pinnedAt`.
- **Timeline Feed View:** Available in BOTH **"همه ذخیره‌ها"** and **every individual collection**, with Grid ⇄ Timeline toggle and Newest ↓ / Oldest ↑ sort toggle. Offline videos play inline in the feed (using `AVPlayer` with mute/unmute, pause/play, fullscreen controls).

### D. HTML / JSON Collection Importer & Backup
- Port `InstagramExportImporter.kt`: support native KHS JSON backup, **Muse Instagram HTML export** (`var COLLECTIONS = [...]` with smart deduplication of `ALL_MEDIA_AUTO_COLLECTION`), official Meta saved collections JSON, and plain HTML/text URL extraction.

### E. Optional Cloud Sync with `https://save.aminkhs.com`
- Reference exact contract in `reference-server/api.php` and `reference-android/data/SyncApiClient.kt`:
  - Base URL: `https://save.aminkhs.com` (configurable in Settings).
  - Endpoints: `api.php?route=register|login|logout|me|sync` (POST JSON for register/login/logout/sync, GET for me).
  - Headers: `Authorization: Bearer <token>` AND `X-Auth-Token: <token>`.
  - `POST api.php?route=sync` payload:
    ```json
    {
      "lastSyncAt": 0,
      "collections": [{ "syncId": "...", "name": "...", "colorKey": "mint", "isDefault": false, "createdAt": 0, "updatedAt": 0, "deletedAt": null }],
      "items": [{ "syncId": "...", "collectionSyncId": "...", "originalUrl": "...", "canonicalUrl": "...", "shortcode": "...", "postType": "REEL|POST|STORY|TV|YOUTUBE|YOUTUBE_SHORT|X_POST|LINK", "title": "...", "caption": "...", "authorUsername": "...", "remoteThumbnailUrl": null, "isVideo": true, "savedAt": 0, "updatedAt": 0, "deletedAt": null, "pinnedAt": null }]
    }
    ```
  - **100% Account-Optional:** App works completely locally/offline with zero login prompts. Offline videos/photos stay local only; only collections, links, metadata, and `pinnedAt` sync.

---

## 3. Two-Phase Delivery Plan

### Phase 1: Native iOS App (SwiftUI + Share Extension)
- **Navigation:** KHS floating bottom capsule navigation bar (NO hamburger drawer!) with 3 tabs: **کالکشن‌ها**, **آفلاین‌ها** (with ready-count badge), **تنظیمات** — matching Android `v1.6.0`.
- **iOS Share Extension (`ir.khs.save.share`):**
  - Accepts URLs & shared text from Instagram, YouTube, X (Twitter), Safari, etc.
  - Displays a KHS bottom-sheet UI inside the Share Extension to pick/create a collection, add an optional note, toggle **دانلود آفلاین** (showing active YouTube quality e.g. `720p (پیش‌فرض)` for YouTube links), save immediately to the shared App Group store (`group.ir.khs.save`), and trigger background download (`URLSession` background configuration or main-app pickup).
- **Photos Export:** Save offline videos & images (single slide or all slides) directly to the iOS Photos Library (`PHPhotoLibrary`).
- **Offline Player:** Native `AVKit` / `AVPlayer` with vertical aspect ratio for Reels/Shorts, 16:9 for YouTube, loop toggle, and inline autoplay in Timeline Feed mode.
- **Shared Core Swift Package (`KhsSocialSaveCore`):** Put models, URL parser, Instagram/YouTube/X extractors, AVFoundation MP4 muxer, HTML/JSON importer, Sync API client, and KHS design tokens inside a shared local Swift Package so **Phase 2 (macOS)** reuses 90%+ of the core without duplication!

### Phase 2: Native macOS App (SwiftUI Desktop + Menu Bar)
- Reuse `KhsSocialSaveCore` from Phase 1.
- **Desktop Layout:** RTL sidebar (`NavigationSplitView`) with KHS dark brand card, folders list, search, Grid ⇄ Timeline Feed view, 3-Pin strip above folders, inline `AVPlayer` video playback, Instagram-style slide viewer with keyboard left/right navigation + Download Slide / Download All / Export Copy.
- **macOS Native Superpowers:**
  - **Menu Bar Extra (`MenuBarExtra`)** for 1-click quick save from clipboard (auto-detecting Instagram, YouTube, and X URLs) + optional macOS Share Extension.
  - Drag & drop HTML/JSON export files directly onto the window to import.
  - Build a clean signed/ad-hoc `.app` + distributable `.dmg` (or `.zip`) ready to upload to `save.aminkhs.com/downloads/` (remember `server-cpanel/config.php` already has `MAC_VERSION` & `MAC_FILENAME` placeholders ready!).
