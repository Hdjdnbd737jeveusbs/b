# AuraTV — Current Technical Specification

> Native Apple TV 4K (tvOS 27.2) SwiftUI streaming media client built with Xcode 27.2.

---

## 1. Platform, Targets & Dependencies (Verified Current State)

| Component | Current Implementation | Status |
|---|---|---|
| **Platform / Deployment Target** | tvOS 27.2 (`TARGETED_DEVICE_FAMILY = 3`) across all 4 targets | Verified in `AuraTV.xcodeproj/project.pbxproj` |
| **Targets** | `AuraTV` (`com.auratv.AuraTV`), `AuraTVTopShelf` (`com.auratv.AuraTV.TopShelf`), `AuraTVTests`, `PlayerRemoteTests` | 81 `.swift` files across `AuraTV/`, `Shared/`, `AuraTVTopShelf/`, `Tests/` |
| **Language Mode** | `SWIFT_VERSION = 5.0` (Swift 6 strict concurrency migration deferred to Phase 03) | Pending Phase 03 |
| **Primary Video Engine** | `AetherEngine` (`>= 7.47.0` via Xcode SPM) | Active |
| **Fallback / Native Engine** | `AVPlayerViewController` (`showsPlaybackControls = false`) with custom HUD parity | Active |
| **Subtitles & ASS Renderer** | `SwiftAssRenderer` (`1.3.1` libass) + custom SwiftUI text/bitmap overlay | Active |
| **Image Caching** | `Nuke` (`>= 12.8.0`) + `AuraImageCache` (`NSCache`, `URLCache`, downsampled disk cache) | Active (needs cache-cap audit in Phase 04) |
| **Persistence** | SwiftData (`WatchHistory`, `WatchlistItem`, `AppSettings`, `CustomArtwork`) + `UserDefaults` + App Group `group.com.auratv.AuraTV` | Active |
| **UI Test / CI Build State** | GitHub Actions (`xcode-27` / Xcode 27.2) & Codemagic (`xcode: 27.2`); macOS/tvOS build & runtime verification pending (Windows inspection host) | Unverified on macOS CI / hardware |

---

## 2. Implemented Capabilities

### Navigation & Browse Shell
- Native `TabView` using `.tabViewStyle(.sidebarAdaptable)` in [`ContentView.swift`](AuraTV/ContentView.swift) with 7 tabs (`Search` with `role: .search`, `Home`, `Series`, `Movies`, `Collections`, `Settings`, and `Refresh`).
- Top Shelf extension (`AuraTVTopShelf`) serving `TVTopShelfSectionedContent` via App Group snapshot (`auratv_topshelf_snapshot.json`) and `auratv://detail?...` deep links.
- Multi-theme dynamic backdrop (`AppThemeCoordinator` / `AuraDynamicBackgroundView`: `OLED Black`, `Soft Glow`, `Poster Behind the Page`) and muted inline trailer previews (`TrailerPreviewService`).

### Metadata, Addons & Artwork
- **TMDB v3 (`TMDBService`)**: Trending, Popular, Top Rated, Now Playing, Upcoming, Airing Today, On The Air, collections, credits, person filmography, and ClearLogo selection.
- **Addons (`AIOStreamsService`)**: Stremio-compatible HTTP/HTTPS `.json` manifests for Streams, Catalogs, Meta, and Subtitles, ranked by `StreamAutoSelector` (4K, HDR10+/Dolby Vision rules, Cached/REMUX prioritization) and optional external player handoff (`Infuse`, `VidHub`, `VLC`, `SenPlayer`).
- **Ratings (`MDBListService`)**: Fetches IMDb, Letterboxd, Rotten Tomatoes, and Metacritic summaries; Detail views currently display Letterboxd/IMDb alongside technical stream badges.
- **Custom Artwork (`ChangeArtworkView`)**: TMDB Posters, Season Posters, Backdrops, ClearLogos, custom URL input, multi-artwork rotation, and per-title overrides.

### Playback, Subtitles & Audio
- Dual-engine playback (`AetherEngine` + `AVPlayer`) with `AVDisplayManager` frame-rate/HDR matching (`AuraDisplayCriteriaManager`), `MPNowPlayingInfoCenter`, and `MPRemoteCommandCenter` (`AuraSystemMediaCoordinator`).
- `DialogueBoostConfiguration` speech enhancement (`AetherEngine.AudioShaping` and `AVMutableAudioMix` `MTAudioProcessingTap`).
- Subtitle pipeline (`SubtitleService`, `SubtitleProcessor`, `ArabicSubtitleSanitizer`, `SubtitleSyncEngine`, `AudioDialogueSyncAnalyzer`, `AITranslationService`, `ASSRenderCoordinator`): Wyzie, SubDL (native `zlib` raw-deflate `.zip` extraction), OpenSubtitles REST API, Windows-1256/ISO-8859-6 Arabic decoding, BiDi RTL normalization, imported `.ttf`/`.otf` fonts alongside 7 bundled fonts (`IBM Plex Sans Arabic`, `Tajawal`, `The Year of The Camel`), and live BYOK AI translation.
- `PlayerView` & `PlayerHUDView`: Timeline scrubbing (`ScrubAccelerator`), Skip Intro/Credits & chapter detection, PiP `Up Next`, post-movie recommendations, and telemetry stats overlay.

### Backup & Local LAN Setup
- Versioned JSON backup/restore (`AuraBackupService`) and temporary LAN HTTP QR onboarding server (`LocalConfigServer` + `PhoneQRSetupView`). *(Note: `LocalConfigServer` currently serves unauthenticated HTTP endpoints while open; tracked for security hardening.)*

---

## 3. Feature & Cleanup Disposition (Phase 02 Baseline)

- **Removed Abandoned Stubs / Non-Functional UI (Phase 02):**
  - **Trakt Settings UI (`SettingsCategory.trakt`)**: Intentionally excluded from scope; removed fake Settings screen & ViewModel controls while retaining legacy `@Model` fields on `AppSettings` and optional keys on `BackupAppSettingsDTO` for database & JSON backup migration compatibility.
  - **MediUX Artwork Tab (`ArtworkSource.mediux`)**: Always returned `[]` with zero API backend; removed from `ChangeArtworkView`.
  - **Unreachable `SettingsCategory.quickSetup`**: Filtered out of `visibleCategories`; removed duplicate case (`PhoneQRSetupView` remains accessible via `Servers & Accounts` and `Backup & Restore`).
  - **No-Op `"Export Watch History (JSON)"` Button**: Generated unused `Data` on tvOS without a share sheet; hidden from Settings UI while preserving `exportWatchHistory(context:)` API.
  - **`Use IntroDB` Toggle & Claim**: No IntroDB client exists; removed misleading toggle while retaining `AppSettings.useIntroDB` storage for schema/backup compatibility.
  - **Unused Ambient Settings Banner Fetch**: Removed unused `loadAmbientBannerIfNeeded()` TMDB call from `SettingsView`.
- **Partially Implemented / Unwired Persisted Preferences (Pending Product Decision):**
  - `secondarySubtitleLanguage`, `audioOutputMode`, `skipRecapMode`, `skipDelaySeconds`, `preferredArtworkLanguage`, and `seekPreviewThumbnailsEnabled` remain persisted in `AppSettings` and `BackupAppSettingsDTO` pending Phase 06 wiring or product deprecation.

---

## 4. Required Future Work (Phases 03–12)

- **Phase 03 — Swift 6 Concurrency & Architecture:** Resolve cross-actor data races in `TMDBService`, `AIOStreamsService`, `SubtitleService`, `MDBListService`, and `LocalConfigServer.HTTPClientConnection`; fix detached task cancellation leaks and remaining `async let` / `MainActor.assumeIsolated` usages.
- **Phase 04 — Performance, Memory & Storage:** Eliminate launch double snapshot reads and per-card SQLite queries, add eviction caps to `AuraDownsampledDiskCache` and `glowColorCache`, fix SwiftData `Equatable` identity suppression bugs, and lazily initialize `ASSRenderCoordinator`.
- **Phases 05+ — Native tvOS 27.2 Design System & UI Migration:** Replace global `AuraButtonStyle` / `.focusEffectDisabled()` / `PlayerPlainButtonStyle` overrides with native `.buttonStyle(.card)`, `.borderless`, `.glass`, `.glassProminent`, and `GlassEffectContainer`; migrate hardcoded fonts to Dynamic Type without the `.large` cap; remove stale `.padding(.top, 114)`; resolve `AccentColor` indigo mismatch; complete VoiceOver, Reduce Motion, and Reduce Transparency support; harden `LocalConfigServer` authentication & ATS policy.
