import SwiftUI
import SwiftData
import UIKit
import os

// MARK: - Testable Preview / Staged / Committed State Helper

struct AuraArtworkSelectionDraft: Equatable, Sendable {
    var committedBackdropPath: String?
    var committedPosterPath: String?
    var committedLogoPath: String?

    var previewedBackdropPath: String?
    var previewedPosterPath: String?
    var previewedLogoPath: String?

    var committedRotationEnabled: Bool = false
    var committedRotationPosters: [String] = []
    var committedRotationBackdrops: [String] = []

    var pendingRotationEnabled: Bool = false
    var pendingRotationPosters: Set<String> = []
    var pendingRotationBackdrops: Set<String> = []

    mutating func syncCommitted(backdrop: String?, poster: String?, logo: String?) {
        committedBackdropPath = backdrop
        committedPosterPath = poster
        committedLogoPath = logo
        if previewedBackdropPath == nil { previewedBackdropPath = backdrop }
        if previewedPosterPath == nil { previewedPosterPath = poster }
        if previewedLogoPath == nil { previewedLogoPath = logo }
    }

    mutating func syncCommittedRotation(enabled: Bool, posters: [String], backdrops: [String]) {
        committedRotationEnabled = enabled
        committedRotationPosters = posters.sorted()
        committedRotationBackdrops = backdrops.sorted()
        pendingRotationEnabled = enabled
        pendingRotationPosters = Set(posters)
        pendingRotationBackdrops = Set(backdrops)
    }

    mutating func preview(_ path: String, category: ChangeArtworkView.ArtworkTab) {
        switch category {
        case .backdrops:
            previewedBackdropPath = path
        case .posters, .seasonPosters:
            previewedPosterPath = path
        case .logos:
            previewedLogoPath = path
        }
    }

    mutating func togglePendingRotationEnabled() {
        pendingRotationEnabled.toggle()
    }

    mutating func togglePendingRotationAsset(_ path: String, category: ChangeArtworkView.ArtworkTab) {
        switch category {
        case .posters, .seasonPosters:
            if pendingRotationPosters.contains(path) {
                pendingRotationPosters.remove(path)
            } else {
                pendingRotationPosters.insert(path)
            }
        case .backdrops:
            if pendingRotationBackdrops.contains(path) {
                pendingRotationBackdrops.remove(path)
            } else {
                pendingRotationBackdrops.insert(path)
            }
        case .logos:
            preview(path, category: .logos)
        }
    }

    func activePreviewPath(for category: ChangeArtworkView.ArtworkTab) -> String? {
        switch category {
        case .backdrops: return previewedBackdropPath ?? committedBackdropPath
        case .posters, .seasonPosters: return previewedPosterPath ?? committedPosterPath
        case .logos: return previewedLogoPath ?? committedLogoPath
        }
    }

    func committedPath(for category: ChangeArtworkView.ArtworkTab) -> String? {
        switch category {
        case .backdrops: return committedBackdropPath
        case .posters, .seasonPosters: return committedPosterPath
        case .logos: return committedLogoPath
        }
    }

    func hasUncommittedChange(for category: ChangeArtworkView.ArtworkTab) -> Bool {
        guard let preview = activePreviewPath(for: category) else { return false }
        return preview != committedPath(for: category)
    }

    var hasUncommittedRotationChange: Bool {
        pendingRotationEnabled != committedRotationEnabled
            || pendingRotationPosters != Set(committedRotationPosters)
            || pendingRotationBackdrops != Set(committedRotationBackdrops)
    }

    var hasAnyUncommittedChange: Bool {
        hasUncommittedChange(for: .backdrops)
            || hasUncommittedChange(for: .posters)
            || hasUncommittedChange(for: .logos)
            || hasUncommittedRotationChange
    }

    mutating func markCommitted(_ path: String, category: ChangeArtworkView.ArtworkTab) {
        preview(path, category: category)
        switch category {
        case .backdrops: committedBackdropPath = path
        case .posters, .seasonPosters: committedPosterPath = path
        case .logos: committedLogoPath = path
        }
    }

    mutating func markAllCommitted() {
        if let b = previewedBackdropPath { committedBackdropPath = b }
        if let p = previewedPosterPath { committedPosterPath = p }
        if let l = previewedLogoPath { committedLogoPath = l }
        committedRotationEnabled = pendingRotationEnabled
        committedRotationPosters = pendingRotationPosters.sorted()
        committedRotationBackdrops = pendingRotationBackdrops.sorted()
    }

    mutating func discardUncommitted() {
        previewedBackdropPath = committedBackdropPath
        previewedPosterPath = committedPosterPath
        previewedLogoPath = committedLogoPath
        pendingRotationEnabled = committedRotationEnabled
        pendingRotationPosters = Set(committedRotationPosters)
        pendingRotationBackdrops = Set(committedRotationBackdrops)
    }
}

// MARK: - Explicit Error-Handling Artwork Persistence Coordinator

enum AuraArtworkPersistenceCoordinator {
    @MainActor
    static func commit(
        draft: inout AuraArtworkSelectionDraft,
        selectedTab: ChangeArtworkView.ArtworkTab,
        activePath: String?,
        recordProvider: () -> CustomArtwork,
        save: () throws -> Void,
        rollback: () -> Void
    ) -> Result<Void, Error> {
        var stagedDraft = draft
        let record = recordProvider()
        var didMutateArtworkPath = false

        if let nextBackdrop = stagedDraft.previewedBackdropPath, nextBackdrop != stagedDraft.committedBackdropPath {
            record.customBackdropPath = nextBackdrop
            didMutateArtworkPath = true
        }
        if let nextPoster = stagedDraft.previewedPosterPath, nextPoster != stagedDraft.committedPosterPath {
            record.customPosterPath = nextPoster
            didMutateArtworkPath = true
        }
        if let nextLogo = stagedDraft.previewedLogoPath, nextLogo != stagedDraft.committedLogoPath {
            record.customLogoPath = nextLogo
            didMutateArtworkPath = true
        }
        if !didMutateArtworkPath, !stagedDraft.hasUncommittedRotationChange, let activePath {
            applyPath(activePath, to: record, category: selectedTab)
            stagedDraft.preview(activePath, category: selectedTab)
        }

        record.multipleArtworkEnabled = stagedDraft.pendingRotationEnabled
        record.rotationPosters = stagedDraft.pendingRotationPosters.sorted()
        record.rotationBackdrops = stagedDraft.pendingRotationBackdrops.sorted()
        record.updatedAt = Date()

        do {
            try save()
            stagedDraft.markAllCommitted()
            draft = stagedDraft
            return .success(())
        } catch {
            rollback()
            return .failure(error)
        }
    }

    @MainActor
    static func commitDirectPath(
        _ path: String,
        category: ChangeArtworkView.ArtworkTab,
        draft: inout AuraArtworkSelectionDraft,
        recordProvider: () -> CustomArtwork,
        save: () throws -> Void,
        rollback: () -> Void
    ) -> Result<Void, Error> {
        var stagedDraft = draft
        stagedDraft.preview(path, category: category)
        let record = recordProvider()
        applyPath(path, to: record, category: category)
        record.updatedAt = Date()

        do {
            try save()
            stagedDraft.markCommitted(path, category: category)
            draft = stagedDraft
            return .success(())
        } catch {
            rollback()
            draft.preview(path, category: category)
            return .failure(error)
        }
    }

    @MainActor
    static func restoreDefault(
        existingRecord: CustomArtwork?,
        defaultBackdropPath: String?,
        defaultPosterPath: String?,
        defaultLogoPath: String?,
        draft: inout AuraArtworkSelectionDraft,
        deleteRecord: (CustomArtwork) -> Void,
        save: () throws -> Void,
        rollback: () -> Void
    ) -> Result<Void, Error> {
        if let existingRecord {
            deleteRecord(existingRecord)
            do {
                try save()
            } catch {
                rollback()
                return .failure(error)
            }
        }
        draft = AuraArtworkSelectionDraft(
            committedBackdropPath: defaultBackdropPath,
            committedPosterPath: defaultPosterPath,
            committedLogoPath: defaultLogoPath,
            previewedBackdropPath: defaultBackdropPath,
            previewedPosterPath: defaultPosterPath,
            previewedLogoPath: defaultLogoPath,
            committedRotationEnabled: false,
            committedRotationPosters: [],
            committedRotationBackdrops: [],
            pendingRotationEnabled: false,
            pendingRotationPosters: [],
            pendingRotationBackdrops: []
        )
        return .success(())
    }

    @MainActor
    static func commitInContainer(
        container: ModelContainer,
        recordKey: String,
        tmdbId: Int,
        mediaType: String,
        draft: inout AuraArtworkSelectionDraft,
        selectedTab: ChangeArtworkView.ArtworkTab,
        activePath: String?,
        saveOverride: ((ModelContext) throws -> Void)? = nil
    ) -> Result<Void, Error> {
        let txContext = ModelContext(container)
        txContext.autosaveEnabled = false
        let key = recordKey
        let descriptor = FetchDescriptor<CustomArtwork>(
            predicate: #Predicate<CustomArtwork> { $0.key == key }
        )
        let existing: CustomArtwork?
        do {
            existing = try txContext.fetch(descriptor).first
        } catch {
            return .failure(error)
        }
        return commit(
            draft: &draft,
            selectedTab: selectedTab,
            activePath: activePath,
            recordProvider: {
                if let existing { return existing }
                let record = CustomArtwork(key: recordKey, tmdbId: tmdbId, mediaType: mediaType)
                txContext.insert(record)
                return record
            },
            save: {
                if let saveOverride {
                    try saveOverride(txContext)
                } else {
                    try txContext.save()
                }
            },
            rollback: { txContext.rollback() }
        )
    }

    @MainActor
    static func commitDirectPathInContainer(
        _ path: String,
        category: ChangeArtworkView.ArtworkTab,
        container: ModelContainer,
        recordKey: String,
        tmdbId: Int,
        mediaType: String,
        draft: inout AuraArtworkSelectionDraft,
        saveOverride: ((ModelContext) throws -> Void)? = nil
    ) -> Result<Void, Error> {
        let txContext = ModelContext(container)
        txContext.autosaveEnabled = false
        let key = recordKey
        let descriptor = FetchDescriptor<CustomArtwork>(
            predicate: #Predicate<CustomArtwork> { $0.key == key }
        )
        let existing: CustomArtwork?
        do {
            existing = try txContext.fetch(descriptor).first
        } catch {
            return .failure(error)
        }
        return commitDirectPath(
            path,
            category: category,
            draft: &draft,
            recordProvider: {
                if let existing { return existing }
                let record = CustomArtwork(key: recordKey, tmdbId: tmdbId, mediaType: mediaType)
                txContext.insert(record)
                return record
            },
            save: {
                if let saveOverride {
                    try saveOverride(txContext)
                } else {
                    try txContext.save()
                }
            },
            rollback: { txContext.rollback() }
        )
    }

    @MainActor
    static func restoreDefaultInContainer(
        container: ModelContainer,
        recordKey: String,
        defaultBackdropPath: String?,
        defaultPosterPath: String?,
        defaultLogoPath: String?,
        draft: inout AuraArtworkSelectionDraft,
        saveOverride: ((ModelContext) throws -> Void)? = nil
    ) -> Result<Void, Error> {
        let txContext = ModelContext(container)
        txContext.autosaveEnabled = false
        let key = recordKey
        let descriptor = FetchDescriptor<CustomArtwork>(
            predicate: #Predicate<CustomArtwork> { $0.key == key }
        )
        let existing: CustomArtwork?
        do {
            existing = try txContext.fetch(descriptor).first
        } catch {
            return .failure(error)
        }
        return restoreDefault(
            existingRecord: existing,
            defaultBackdropPath: defaultBackdropPath,
            defaultPosterPath: defaultPosterPath,
            defaultLogoPath: defaultLogoPath,
            draft: &draft,
            deleteRecord: { txContext.delete($0) },
            save: {
                if let saveOverride {
                    try saveOverride(txContext)
                } else {
                    try txContext.save()
                }
            },
            rollback: { txContext.rollback() }
        )
    }

    @MainActor
    private static func applyPath(_ path: String, to record: CustomArtwork, category: ChangeArtworkView.ArtworkTab) {
        switch category {
        case .backdrops:
            record.customBackdropPath = path
        case .posters, .seasonPosters:
            record.customPosterPath = path
        case .logos:
            record.customLogoPath = path
        }
    }
}

// MARK: - Change Artwork View (Approved Fullscreen Live Preview + Upper-Right Apply + Floating Dock)

struct ChangeArtworkView: View {
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "ChangeArtwork")

    let tmdbId: Int
    let mediaType: String // "movie" or "series"
    let title: String
    let defaultPosterPath: String?
    let defaultBackdropPath: String?
    let defaultLogoPath: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var matchingCustomArtwork: [CustomArtwork]

    @State private var selectedTab: ArtworkTab = .backdrops
    @State private var draft = AuraArtworkSelectionDraft()

    @State private var posters: [TMDBImageAsset] = []
    @State private var seasonPosters: [TMDBImageAsset] = []
    @State private var backdrops: [TMDBImageAsset] = []
    @State private var logos: [TMDBImageAsset] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var saveErrorMessage: String?
    @State private var showSaveErrorAlert: Bool = false
    @State private var resolvedPreviewState: AuraArtworkResolvedState?

    @State private var showFromLinkAlert: Bool = false
    @State private var customLinkInput: String = ""

    @FocusState private var focusTarget: ArtworkFocus?
    @Environment(\.resetFocus) private var resetFocus
    @Namespace private var artworkFocusScope
    @State private var initialArtworkFocusResolved = false
    @State private var visibleArtworkPaths: Set<String> = []

    init(
        tmdbId: Int,
        mediaType: String,
        title: String,
        defaultPosterPath: String?,
        defaultBackdropPath: String?,
        defaultLogoPath: String?
    ) {
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.title = title
        self.defaultPosterPath = defaultPosterPath
        self.defaultBackdropPath = defaultBackdropPath
        self.defaultLogoPath = defaultLogoPath
        let key = CustomArtwork.makeKey(tmdbId: tmdbId, mediaType: mediaType)
        _matchingCustomArtwork = Query(filter: #Predicate<CustomArtwork> { $0.key == key })
    }

    enum ArtworkTab: String, CaseIterable, Identifiable, Sendable {
        case backdrops = "Backdrops"
        case posters = "Posters"
        case seasonPosters = "Season Posters"
        case logos = "Logos"
        var id: String { rawValue }

        var cardSize: CGSize {
            switch self {
            case .posters, .seasonPosters:
                return CGSize(width: 135, height: 202)
            case .backdrops:
                return CGSize(width: 376, height: 174)
            case .logos:
                return CGSize(width: 300, height: 170)
            }
        }
    }

    enum ArtworkFocus: Hashable {
        case back
        case more
        case apply
        case asset(String)
    }

    private var focusedAssetPath: String? {
        if case .asset(let path) = focusTarget {
            return path
        }
        return nil
    }

    private var recordKey: String {
        CustomArtwork.makeKey(tmdbId: tmdbId, mediaType: mediaType)
    }

    private var currentRecord: CustomArtwork? {
        matchingCustomArtwork.first
    }

    private var committedPosterPath: String? {
        currentRecord?.customPosterPath ?? defaultPosterPath
    }

    private var committedBackdropPath: String? {
        currentRecord?.customBackdropPath ?? defaultBackdropPath
    }

    private var committedLogoPath: String? {
        currentRecord?.customLogoPath ?? defaultLogoPath
    }

    private var currentAssets: [TMDBImageAsset] {
        switch selectedTab {
        case .backdrops: return backdrops
        case .posters: return posters
        case .seasonPosters: return seasonPosters
        case .logos: return logos
        }
    }

    private var previewedBackdropPath: String? {
        draft.previewedBackdropPath ?? committedBackdropPath
    }

    private var previewedPosterPath: String? {
        draft.previewedPosterPath ?? committedPosterPath
    }

    private var previewedLogoPath: String? {
        draft.previewedLogoPath ?? committedLogoPath
    }

    private var focusedAsset: TMDBImageAsset? {
        guard let focusedAssetPath else { return nil }
        return currentAssets.first(where: { $0.filePath == focusedAssetPath })
    }

    private var activeStagedOrFirstPath: String? {
        focusedAssetPath ?? draft.activePreviewPath(for: selectedTab) ?? currentAssets.first?.filePath
    }

    private var hasAnyUncommittedChange: Bool {
        draft.hasAnyUncommittedChange
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            fullscreenHeroPreviewLayer

            VStack(spacing: 0) {
                topBarHeader
                    .padding(.top, 49)
                    .padding(.horizontal, 58)

                Spacer()

                lowerLeftLogoAndStatus
                    .padding(.horizontal, 72)
                    .padding(.bottom, 46)

                bottomFloatingDock
                    .padding(.horizontal, 94)
                    .padding(.bottom, 28)
            }

            VStack {
                HStack {
                    AuraUITestArtworkProbeView(
                        identifier: "hero-artwork-probe-changeartwork",
                        state: resolvedPreviewState
                    )
                    Spacer()
                }
                Spacer()
            }
        }
        .focusScope(artworkFocusScope)
        .onChange(of: visibleInitialArtworkPath, initial: true) { _, visiblePath in
            guard visiblePath != nil else { return }
            #if DEBUG
            print("[ArtworkFocus] reset requested; prior=\(String(describing: focusTarget.map { Self.focusKind($0) }))")
            #endif
            resetFocus(in: artworkFocusScope)
        }
        .ignoresSafeArea()
        .task {
            draft.syncCommitted(
                backdrop: committedBackdropPath,
                poster: committedPosterPath,
                logo: committedLogoPath
            )
            if let record = currentRecord {
                draft.syncCommittedRotation(
                    enabled: record.multipleArtworkEnabled,
                    posters: record.rotationPosters,
                    backdrops: record.rotationBackdrops
                )
            }
            await loadArtwork()
        }
        .onChange(of: focusTarget) { _, newTarget in
            #if DEBUG
            print("[ArtworkFocus] native binding=\(String(describing: newTarget.map { Self.focusKind($0) })); loading=\(isLoading)")
            #endif
            guard case .asset(let newPath) = newTarget else { return }
            initialArtworkFocusResolved = true
            draft.preview(newPath, category: selectedTab)
        }
        .onExitCommand {
            dismissWithoutCommitting()
        }
        .alert("Custom Artwork URL", isPresented: $showFromLinkAlert) {
            TextField("https://image.tmdb.org/t/p/original/...", text: $customLinkInput)
            Button("Apply") {
                let trimmed = customLinkInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    draft.preview(trimmed, category: selectedTab)
                    applyAndCommitPath(trimmed, dismissAfter: false)
                }
                customLinkInput = ""
            }
            Button("Cancel", role: .cancel) {
                customLinkInput = ""
            }
        } message: {
            Text("Paste an image URL for \(selectedTab.rawValue).")
        }
        .alert("Unable to Save Artwork", isPresented: $showSaveErrorAlert) {
            Button("Retry") {
                commitPendingAndDismiss()
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text(saveErrorMessage ?? "Your artwork changes are still staged. Try saving again.")
        }
    }

    // MARK: - Fullscreen Live Artwork Hero Layer

    private var fullscreenHeroPreviewLayer: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height

            ZStack(alignment: .trailing) {
                let heroBackdropURLs = AuraArtworkURLBuilder.candidateURLs(
                    paths: [previewedBackdropPath],
                    role: .changeArtworkPreview
                )
                if let url = heroBackdropURLs.first {
                    AuraCachedImage(
                        url: url,
                        role: .changeArtworkPreview,
                        targetSize: CGSize(width: 1920, height: 1080),
                        keepPreviousWhileLoading: true,
                        crossfadeDuration: reduceMotion ? 0.0 : 0.25,
                        fallbackURLs: Array(heroBackdropURLs.dropFirst()),
                        presentationIdentity: "changeArtwork:\(recordKey):\(previewedBackdropPath ?? "none")",
                        onPresentationResolved: { state in
                            if resolvedPreviewState != state {
                                resolvedPreviewState = state
                            }
                        }
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: width, height: height, alignment: .top)
                            .clipped()
                    } placeholder: {
                        Color.auraSurface.frame(width: width, height: height)
                    }
                    .animation(AuraAccessibility.effectiveAnimation(AuraMotion.atmosphericTransition, reduceMotion: reduceMotion), value: previewedBackdropPath)
                } else {
                    LinearGradient(
                        colors: [Color.auraSurface, Color.black],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: width, height: height)
                }

                // When browsing 2:3 Posters / Season Posters, float a crisp proportional poster card on the right without stretching
                let posterPreviewURLs = (selectedTab == .posters || selectedTab == .seasonPosters)
                    ? AuraArtworkURLBuilder.candidateURLs(paths: [previewedPosterPath], role: .posterCard)
                    : []
                if let posterURL = posterPreviewURLs.first {
                    AuraCachedImage(
                        url: posterURL,
                        role: .posterCard,
                        targetSize: CGSize(width: 320, height: 480),
                        keepPreviousWhileLoading: true,
                        crossfadeDuration: reduceMotion ? 0.0 : 0.22,
                        fallbackURLs: Array(posterPreviewURLs.dropFirst())
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 320, height: 480)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 1.5)
                            )
                            .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.auraSurface)
                            .frame(width: 320, height: 480)
                    }
                    .padding(.trailing, 96)
                    .padding(.bottom, 160)
                    .allowsHitTesting(false)
                }

                // Top & bottom scrims preserving header legibility and dock contrast
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.42), location: 0.0),
                        .init(color: .clear, location: 0.22),
                        .init(color: .clear, location: 0.52),
                        .init(color: Color.black.opacity(0.28), location: 0.78),
                        .init(color: Color.black.opacity(0.64), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.27), location: 0),
                        .init(color: .clear, location: 0.62)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .allowsHitTesting(false)
            }
            .frame(width: width, height: height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Top Navigation & Upper-Right Apply Action

    private var topBarHeader: some View {
        HStack(alignment: .center, spacing: 20) {
            Button(action: dismissWithoutCommitting) {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 18, weight: .semibold))
                    Text("Change Artwork")
                        .font(.system(size: 24, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .buttonBorderShape(.capsule)
            .focused($focusTarget, equals: .back)
            .accessibilityIdentifier("artwork-back-button")
            .accessibilityLabel("Back without saving")

            Spacer()

            AuraNativeGlassActionGroup(spacing: 12) {
                AuraNativeMoreMenu(accessibilityTitle: "Artwork Options") {
                    Section("Artwork Category") {
                        ForEach(availableArtworkTabs) { tab in
                            Button {
                                // Let tvOS return focus to this Menu as it dismisses.
                                // The next movement into the dock uses its native focus section.
                                selectedTab = tab
                            } label: {
                                if selectedTab == tab {
                                    Label(tab.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(tab.rawValue)
                                }
                            }
                            .accessibilityIdentifier("artwork-category-\(tab.id)")
                        }
                    }
                    Button {
                        showFromLinkAlert = true
                    } label: {
                        Label("Add from URL...", systemImage: "link")
                    }

                    Button {
                        draft.togglePendingRotationEnabled()
                    } label: {
                        Label(
                            draft.pendingRotationEnabled ? "Disable Artwork Rotation" : "Enable Artwork Rotation",
                            systemImage: "square.stack"
                        )
                    }

                    Button(role: .destructive) {
                        restoreDefaultArtwork()
                    } label: {
                        Label("Restore Default Artwork", systemImage: AuraSymbols.rewatch)
                    }
                }
                .focused($focusTarget, equals: .more)
                .accessibilityIdentifier("artwork-more-menu")
                .accessibilityValue(selectedTab.rawValue)

                Button(action: commitPendingAndDismiss) {
                    Text("Apply")
                        .font(AuraTypography.actionLabel)
                        .foregroundStyle(.black)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(.white)
                .controlSize(.large)
                .focused($focusTarget, equals: .apply)
                .accessibilityIdentifier("artwork-apply-button")
                .accessibilityLabel("Apply Artwork")
                .accessibilityValue(hasAnyUncommittedChange ? "Uncommitted Preview" : "Applied")
            }
        }
        .focusSection()
    }

    private var availableArtworkTabs: [ArtworkTab] {
        ArtworkTab.allCases.filter { mediaType != "movie" || $0 != .seasonPosters }
    }

    // MARK: - Lower-Left Live Logo & Preview/Committed Status

    private var lowerLeftLogoAndStatus: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                TitleLogoView(
                    title: title,
                    mediaType: mediaType == "series" ? "tv" : "movie",
                    tmdbId: tmdbId,
                    preloadedLogoPath: previewedLogoPath,
                    maxWidth: 730,
                    maxHeight: 116,
                    fallbackFontSize: 58,
                    alignment: .leading
                )
                .id(previewedLogoPath ?? defaultLogoPath ?? title)

                if hasAnyUncommittedChange || saveErrorMessage != nil || selectedTab != .backdrops {
                    Text(statusCaptionText)
                        .modifier(AuraTypography.artworkMetadata)
                        .foregroundStyle(AuraColorSystem.supportingLabel)
                        .lineLimit(1)
                        .accessibilityIdentifier("artwork-preview-status")
                }
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var statusCaptionText: String {
        if saveErrorMessage != nil {
            return "Save Failed — Press Apply to Retry"
        }
        let asset = focusedAsset ?? currentAssets.first(where: { $0.filePath == draft.activePreviewPath(for: selectedTab) })
        let stateTag: String = {
            if draft.hasUncommittedRotationChange {
                return "Rotation Pending — Press Apply to Save"
            }
            if let path = asset?.filePath {
                if path == draft.committedPath(for: selectedTab) {
                    return "Committed Artwork"
                }
                if path == draft.activePreviewPath(for: selectedTab) {
                    return "Previewing — Press Apply to Save"
                }
            }
            return hasAnyUncommittedChange ? "Previewing — Press Apply to Save" : title
        }()

        if let w = asset?.width, let h = asset?.height {
            return "\(stateTag) · \(w) × \(h)"
        }
        return stateTag
    }

    // MARK: - Floating Bottom Liquid Glass Thumbnail Strip Dock

    private var bottomFloatingDock: some View {
        Group {
            if isLoading {
                HStack(spacing: 16) {
                    ProgressView().tint(.white)
                    Text("Loading \(selectedTab.rawValue)...")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(AuraColorSystem.supportingLabel)
                }
                .frame(maxWidth: .infinity, minHeight: 224)
            } else if let errorMessage, currentAssets.isEmpty {
                VStack(spacing: 8) {
                    Text("Unable to Load Artwork")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                    Text(errorMessage)
                        .font(.system(size: 16))
                        .foregroundStyle(AuraColorSystem.supportingLabel)
                }
                .frame(maxWidth: .infinity, minHeight: 224)
            } else if currentAssets.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 24))
                        .foregroundStyle(.white.opacity(0.45))
                    Text("No \(selectedTab.rawValue) Available")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(AuraColorSystem.supportingLabel)
                }
                .frame(maxWidth: .infinity, minHeight: 224)
            } else {
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: max(26, AuraDesignMetrics.artworkClearance(selectedTab.cardSize.width))) {
                            ForEach(Array(currentAssets.enumerated()), id: \.element.filePath) { idx, asset in
                                ArtworkThumbnailCardView(
                                    index: idx,
                                    asset: asset,
                                    tab: selectedTab,
                                    isFocused: focusedAssetPath == asset.filePath,
                                    isPreviewed: draft.activePreviewPath(for: selectedTab) == asset.filePath,
                                    isCommitted: draft.committedPath(for: selectedTab) == asset.filePath,
                                    isMultiEnabled: draft.pendingRotationEnabled,
                                    isMultiSelected: isAssetMultiSelected(asset.filePath),
                                    onActivate: {
                                        if draft.pendingRotationEnabled && selectedTab != .logos {
                                            toggleMultiArtwork(asset.filePath)
                                        } else {
                                            draft.preview(asset.filePath, category: selectedTab)
                                            focusTarget = .apply
                                        }
                                    }
                                )
                                .equatable()
                                .focused($focusTarget, equals: .asset(asset.filePath))
                                .prefersDefaultFocus(
                                    pendingInitialArtworkPath == asset.filePath,
                                    in: artworkFocusScope
                                )
                                .id(asset.filePath)
                                .onScrollVisibilityChange(threshold: 0.5) { visible in
                                    #if DEBUG
                                    if pendingInitialArtworkPath == asset.filePath {
                                        print("[ArtworkFocus] preferred tile index=\(idx); visible=\(visible)")
                                    }
                                    #endif
                                    if visible {
                                        visibleArtworkPaths.insert(asset.filePath)
                                    } else {
                                        visibleArtworkPaths.remove(asset.filePath)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 50)
                        .padding(.vertical, 32)
                    }
                    .scrollClipDisabled()
                    .frame(height: max(242, selectedTab.cardSize.height + 64))
                    .focusSection()
                    .task(id: pendingInitialArtworkPath) { @MainActor in
                        if let path = pendingInitialArtworkPath {
                            reader.scrollTo(path, anchor: .center)
                        }
                    }
                }
            }
        }
        .auraNativeMaterialContainerSurface(cornerRadius: 42)
        .overlay {
            RoundedRectangle(cornerRadius: 42, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("artwork-thumbnail-dock")
    }

    // MARK: - Persistence & Data Loading

    private func isAssetMultiSelected(_ path: String) -> Bool {
        switch selectedTab {
        case .posters, .seasonPosters: return draft.pendingRotationPosters.contains(path)
        case .backdrops: return draft.pendingRotationBackdrops.contains(path)
        case .logos: return draft.activePreviewPath(for: .logos) == path
        }
    }

    private func toggleMultiArtwork(_ path: String) {
        draft.togglePendingRotationAsset(path, category: selectedTab)
    }

    @MainActor
    private func loadArtwork() async {
        isLoading = true
        errorMessage = nil
        do {
            let response = try await TMDBService.shared.fetchAllArtwork(mediaType: mediaType, id: tmdbId)
            posters = response.posters ?? []
            var loadedBackdrops = response.backdrops ?? []
            if let defaultBackdrop = defaultBackdropPath, !defaultBackdrop.isEmpty {
                if let defaultIdx = loadedBackdrops.firstIndex(where: { $0.filePath == defaultBackdrop }) {
                    if defaultIdx != 0 {
                        let asset = loadedBackdrops.remove(at: defaultIdx)
                        loadedBackdrops.insert(asset, at: 0)
                    }
                } else {
                    loadedBackdrops.insert(
                        TMDBImageAsset(filePath: defaultBackdrop, iso6391: "en", aspectRatio: 1.778, width: 1920, height: 1080),
                        at: 0
                    )
                }
            }
            backdrops = loadedBackdrops
            logos = (response.logos ?? []).filter { !$0.filePath.lowercased().hasSuffix(".svg") }

            if mediaType == "series",
               let seriesDetail = try? await TMDBService.shared.fetchSeriesDetails(id: tmdbId) {
                seasonPosters = (seriesDetail.seasons ?? []).compactMap { season in
                    guard let poster = season.posterPath else { return nil }
                    return TMDBImageAsset(filePath: poster, iso6391: nil, aspectRatio: 0.667, width: 1000, height: 1500)
                }
            }
            ensureFallbackArtworkIfNeeded()
        } catch {
            ensureFallbackArtworkIfNeeded()
            if currentAssets.isEmpty {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
        #if DEBUG
        print("[ArtworkFocus] artwork loaded; count=\(currentAssets.count); preferred index=\(String(describing: preferredArtworkFocusPath.flatMap { path in currentAssets.firstIndex { $0.filePath == path } }))")
        #endif
    }

    #if DEBUG
    private static func focusKind(_ focus: ArtworkFocus) -> String {
        switch focus {
        case .back: return "back"
        case .more: return "more"
        case .apply: return "apply"
        case .asset: return "asset"
        }
    }
    #endif

    private func ensureFallbackArtworkIfNeeded() {
        #if DEBUG
        if backdrops.isEmpty {
            let fallbackBackdropPaths: [String] = [
                defaultBackdropPath,
                "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
                "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg",
                "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg",
                "/xS0g3s4blsiPmtpjjb7chFjI1ip.jpg"
            ]
            .compactMap { $0 }
            .reduce(into: [String]()) { acc, path in
                if !acc.contains(path) { acc.append(path) }
            }
            backdrops = fallbackBackdropPaths.map {
                TMDBImageAsset(filePath: $0, iso6391: "en", aspectRatio: 1.778, width: 1920, height: 1080)
            }
        }
        if posters.isEmpty, let poster = defaultPosterPath {
            posters = [TMDBImageAsset(filePath: poster, iso6391: "en", aspectRatio: 0.667, width: 1000, height: 1500)]
        }
        if logos.isEmpty, let logo = defaultLogoPath {
            logos = [TMDBImageAsset(filePath: logo, iso6391: "en", aspectRatio: 2.5, width: 800, height: 320)]
        }
        #endif
    }

    private var pendingInitialArtworkPath: String? {
        guard !isLoading, !initialArtworkFocusResolved else { return nil }
        return preferredArtworkFocusPath
    }

    private var visibleInitialArtworkPath: String? {
        guard let path = pendingInitialArtworkPath, visibleArtworkPaths.contains(path) else { return nil }
        return path
    }

    private var preferredArtworkFocusPath: String? {
        let candidates = [
            draft.activePreviewPath(for: selectedTab),
            draft.committedPath(for: selectedTab)
        ].compactMap { $0 }
        return candidates.first(where: { candidate in
            currentAssets.contains(where: { $0.filePath == candidate })
        }) ?? currentAssets.first?.filePath
    }

    private func focusInitialAssetForCurrentTab() {
        guard let path = preferredArtworkFocusPath else { return }
        focusTarget = .asset(path)
    }

    @MainActor
    private func commitPendingAndDismiss() {
        saveErrorMessage = nil
        let previousPaths = [committedBackdropPath, committedPosterPath, committedLogoPath]
        let result = AuraArtworkPersistenceCoordinator.commitInContainer(
            container: modelContext.container,
            recordKey: recordKey,
            tmdbId: tmdbId,
            mediaType: mediaType,
            draft: &draft,
            selectedTab: selectedTab,
            activePath: activeStagedOrFirstPath
        )
        switch result {
        case .success:
            let nextSet = Set([draft.committedBackdropPath, draft.committedPosterPath, draft.committedLogoPath].compactMap { $0 })
            let replacedPaths = previousPaths.compactMap { $0 }.filter { !nextSet.contains($0) }
            AuraImageCache.shared.invalidateArtworkPaths(replacedPaths, includeDiskForExternalURLs: false)
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: draft.committedPosterPath ?? defaultPosterPath,
                backdropPath: draft.committedBackdropPath ?? defaultBackdropPath
            )
            dismiss()
        case .failure(let error):
            Self.logger.error("Failed to save custom artwork: \(error.localizedDescription, privacy: .public)")
            saveErrorMessage = error.localizedDescription
            showSaveErrorAlert = true
        }
    }

    @MainActor
    private func applyAndCommitPath(_ path: String, dismissAfter: Bool) {
        saveErrorMessage = nil
        let previousPaths = [committedBackdropPath, committedPosterPath, committedLogoPath]
        let result = AuraArtworkPersistenceCoordinator.commitDirectPathInContainer(
            path,
            category: selectedTab,
            container: modelContext.container,
            recordKey: recordKey,
            tmdbId: tmdbId,
            mediaType: mediaType,
            draft: &draft
        )
        switch result {
        case .success:
            AuraImageCache.shared.invalidateArtworkPaths(previousPaths + [Optional(path)], includeDiskForExternalURLs: true)
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: draft.committedPosterPath ?? defaultPosterPath,
                backdropPath: draft.committedBackdropPath ?? defaultBackdropPath
            )
            if dismissAfter {
                dismiss()
            }
        case .failure(let error):
            Self.logger.error("Failed to save custom artwork URL: \(error.localizedDescription, privacy: .public)")
            saveErrorMessage = error.localizedDescription
            showSaveErrorAlert = true
        }
    }

    @MainActor
    private func dismissWithoutCommitting() {
        saveErrorMessage = nil
        draft.discardUncommitted()
        dismiss()
    }

    @MainActor
    private func restoreDefaultArtwork() {
        saveErrorMessage = nil
        let previousPaths = [committedBackdropPath, committedPosterPath, committedLogoPath]
        let result = AuraArtworkPersistenceCoordinator.restoreDefaultInContainer(
            container: modelContext.container,
            recordKey: recordKey,
            defaultBackdropPath: defaultBackdropPath,
            defaultPosterPath: defaultPosterPath,
            defaultLogoPath: defaultLogoPath,
            draft: &draft
        )
        switch result {
        case .success:
            AuraImageCache.shared.invalidateArtworkPaths(previousPaths, includeDiskForExternalURLs: false)
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: defaultPosterPath,
                backdropPath: defaultBackdropPath
            )
            focusInitialAssetForCurrentTab()
        case .failure(let error):
            Self.logger.error("Failed to restore default artwork: \(error.localizedDescription, privacy: .public)")
            saveErrorMessage = error.localizedDescription
            showSaveErrorAlert = true
        }
    }
}

// MARK: - Thumbnail Card (Low-Res Decode + Focused / Previewed / Committed Distinction)

private struct ArtworkThumbnailCardView: View, Equatable {
    let index: Int
    let asset: TMDBImageAsset
    let tab: ChangeArtworkView.ArtworkTab
    let isFocused: Bool
    let isPreviewed: Bool
    let isCommitted: Bool
    let isMultiEnabled: Bool
    let isMultiSelected: Bool
    let onActivate: () -> Void

    static func == (lhs: ArtworkThumbnailCardView, rhs: ArtworkThumbnailCardView) -> Bool {
        lhs.index == rhs.index &&
        lhs.asset == rhs.asset &&
        lhs.tab == rhs.tab &&
        lhs.isFocused == rhs.isFocused &&
        lhs.isPreviewed == rhs.isPreviewed &&
        lhs.isCommitted == rhs.isCommitted &&
        lhs.isMultiEnabled == rhs.isMultiEnabled &&
        lhs.isMultiSelected == rhs.isMultiSelected
    }

    private var cardSize: CGSize { tab.cardSize }

    private var thumbnailRole: AuraArtworkRole {
        switch tab {
        case .backdrops: return .changeArtworkThumb
        case .posters, .seasonPosters: return .listRowPoster
        case .logos: return .compactTitleLogo
        }
    }

    private var stateBadgeText: String? {
        if isCommitted {
            return tab == .backdrops && !isMultiEnabled ? nil : "Current"
        }
        if isPreviewed && !isFocused {
            return "Preview"
        }
        return nil
    }

    var body: some View {
        Button(action: onActivate) {
            ZStack {
                Group {
                    let thumbURLs = AuraArtworkURLBuilder.candidateURLs(
                        paths: [asset.filePath],
                        role: thumbnailRole
                    )
                    if let url = thumbURLs.first {
                        AuraCachedImage(
                            url: url,
                            role: thumbnailRole,
                            targetSize: cardSize,
                            fallbackURLs: Array(thumbURLs.dropFirst())
                        ) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: tab == .logos ? .fit : .fill)
                                .padding(tab == .logos ? 18 : 0)
                                .frame(width: cardSize.width, height: cardSize.height)
                                .clipped()
                        } placeholder: {
                            Color.auraSurface
                                .frame(width: cardSize.width, height: cardSize.height)
                        }
                    } else {
                        Color.auraSurface
                            .frame(width: cardSize.width, height: cardSize.height)
                    }
                }
                .background(tab == .logos ? Color.auraSurface : Color.clear)

                if let stateBadgeText {
                    VStack {
                        Spacer()
                        HStack {
                            HStack(spacing: 4) {
                                if isCommitted {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                Text(stateBadgeText)
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(isCommitted ? .black : .white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                isCommitted ? Color.white : Color.black.opacity(0.74),
                                in: Capsule(style: .continuous)
                            )
                            .padding(8)

                            Spacer()
                        }
                    }
                }

                if isMultiEnabled {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: isMultiSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundStyle(.white)
                                .padding(8)
                        }
                        Spacer()
                    }
                }
            }
            .frame(width: cardSize.width, height: cardSize.height)
            .auraNativeArtworkFocusShape(cornerRadius: tab == .backdrops ? 20 : 12)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("artwork-option-\(index)")
        .accessibilityLabel("\(tab.rawValue) option \(index + 1)")
        .accessibilityValue(isCommitted ? "Committed" : (isPreviewed ? "Previewing" : ""))
    }
}
