# AuraTV — Progress Tracker

---

## Historical Log (Phases 1–4 — Original Prototype Era)

*Preserved for historical context. Note: Earlier milestones referenced tvOS 18+, a standalone `Package.swift`, `KSPlayer`/`MPVKit`, and 45 source files prior to the Xcode project SPM transition to `AetherEngine`, `SwiftAssRenderer`, `Nuke`, `AuraTVTopShelf`, and tvOS 27.2.*

| Phase | Historical Summary | Superseded / Current Notes |
|---|---|---|
| **Phase 1 — Foundation & UI** | Initial SwiftUI tabs, TMDB client, SwiftData schema, focus modifiers | Replaced `AsyncImage` with `AuraImageCache`/`Nuke`; target upgraded to `tvOS 27.2` |
| **Phase 2 — Streaming & Playback** | Initial Stremio manifest & KSPlayer integration | Replaced KSPlayer/MPVKit with `AetherEngine >= 7.47.0` + `AVPlayer` dual pipeline |
| **Phase 3 — Subtitles** | Multi-source subtitles, SRT/VTT/ASS, RTL normalization, manual/auto sync | Added `SwiftAssRenderer 1.3.1`, bundled fonts, VAD audio sync, and AI translation |
| **Phase 4 — Codebase Audit & Polish** | Raw deflate zlib extraction, tvOS fonts checklist, initial HUD layout | Upgraded to custom HUD/popovers, `AuraTVTopShelf`, `LocalConfigServer`, and Dialogue Boost |

---

## Systematic Modernization Program (Current Roadmap)

| Phase | Scope | Status | Verified Notes |
|---|---|---|---|
| **Phase 01/12** | **Comprehensive Native tvOS 27.2 Audit** | ✅ Completed | Audited all 83 source files, `.pbxproj`, `.xcscheme`, plists, CI workflows, Liquid Glass/Focus usage, concurrency, performance, tests, and docs |
| **Phase 02/12** | **Controlled Cleanup, Build Alignment & Release Hygiene** | ✅ Implemented *(Build Pending on macOS CI)* | Pinned GitHub Actions (`xcode-27` / Xcode 27.2) & Codemagic (`xcode: 27.2`); removed `SeriesPosterCardView.swift` & `MDBListRatingsRow.swift` (`83 -> 81` Swift files); pruned dead symbols & `view+Focus` no-op navigation scaffolding; removed Trakt/MediUX/QuickSetup/Export-button/UseIntroDB stubs & wasted Settings TMDB fetch; gated `-screenshotTab` fixtures behind `#if DEBUG` with isolated in-memory SwiftData container; removed `LSRequiresIPhoneOS` & sensitive/redundant `print` logs; updated `Phase5Tests`, `SPEC.md`, and `PROGRESS.md`. Windows host cannot run `xcodebuild` or generate `Package.resolved`. |
| **Phase 03/12** | **Swift 6 Concurrency & Architecture Remediation** | ⏳ Pending | Singletons actor isolation, detached task cancellation, `HTTPClientConnection` thread-safety |
| **Phase 04/12** | **Performance, Caching & SwiftData Optimization** | ⏳ Pending | Async launch snapshot, per-card SQLite query removal, bounded disk cache, `.equatable()` fix |
| **Phases 05–12** | **Native tvOS 27.2 UI, Liquid Glass, Focus Engine, Accessibility, Security & Hardware Verification** | ⏳ Pending | Native `.card`/`.glass` styles, `GlassEffectContainer`, Dynamic Type, VoiceOver, Reduce Motion, LAN config auth & ATS narrowing, Apple TV 4K 3rd gen Instruments profiling |
