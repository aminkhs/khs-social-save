# khs social save — Apple Platforms (iOS & macOS)

Native Apple implementation of **khs social save** (`v1.6.0`) built with Swift, SwiftUI, AVFoundation, and **KHS Design System v1.1**.

## Structure

- **`KhsSocialSaveCore/`** — Shared Swift Package (iOS 17+ & macOS 14+):
  - KHS Design System v1.1 tokens (`KhsPalette`, `CollectionColor`, `KhsFont` for Estedad)
  - URL parser & login-free media extractors for **Instagram** (Reels, Posts, Carousels, rate-limit proxy fallback), **YouTube** (`360p` / `720p HD` / `1080p Full HD` InnerTube + chunked `Range` downloader), and **X / Twitter** (Syndication + FxTwitter)
  - Lossless `AVFoundationMp4Muxer` (`AVAssetExportPresetPassthrough` + `AVAssetReader`/`AVAssetWriter` passthrough fallback)
  - HTML/JSON collection importer (Muse HTML, Meta export JSON, native KHS backup)
  - Account-optional Cloud Sync client for `save.aminkhs.com` (including `pinnedAt`)
  - Shared App Group (`group.ir.khs.save`) local store & preferences
- **`iOS/KhsSocialSaveApp/`** — Main iOS SwiftUI app (`ir.khs.save`) with KHS floating capsule bottom navigation, 3-Pin strip, Grid/Timeline Feed with inline offline `AVPlayer`, multi-slide Instagram-style carousel viewer (Download All / Per-Slide + Photos Library export), and Settings
- **`iOS/KhsShareExtension/`** — iOS Share Extension (`ir.khs.save.share`) sharing `group.ir.khs.save`
- **`KhsSocialSave.xcodeproj`** — Xcode project (regeneratable via `python3 scripts/generate_xcodeproj.py`)

## Build & Test

### Run `KhsSocialSaveCore` Unit Tests
```bash
cd apple/KhsSocialSaveCore
swift test
```

### Build iOS App + Share Extension (Simulator)
```bash
xcodebuild -project apple/KhsSocialSave.xcodeproj \
  -scheme KhsSocialSave \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

### Run on a Physical iPhone
1. Open `apple/KhsSocialSave.xcodeproj` in Xcode.
2. Select your Apple Development Team under **Signing & Capabilities** for both `KhsSocialSave` and `KhsShareExtension`.
3. Ensure both targets share the same App Group (`group.ir.khs.save` or your team-prefixed App Group).
4. Build & Run (`Cmd+R`).

## Roadmap
- **Phase 1 (Complete):** Shared `KhsSocialSaveCore` + Native iOS App + iOS Share Extension
- **Phase 2 (Next):** Native macOS Desktop App + Menu Bar quick-save (reusing `KhsSocialSaveCore`)
