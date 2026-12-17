import SwiftUI
import SwiftData
import os

// MARK: - Series Detail View (Full-Bleed Backdrop + TMDB Logo + Episode Controls)

struct SeriesDetailView: View {
    let tmdbId: Int
    var autoPlayOnAppear: Bool = false
    var forceStreamPickerOnAppear: Bool = false
    var initialTitle: String? = nil
    var initialOverview: String? = nil
    var initialPosterPath: String? = nil
    var initialBackdropPath: String? = nil
    var initialLogoPath: String? = nil
    var initialYear: String? = nil
    var initialVoteAverage: Double? = nil
    var addonItem: StremioMetaPreview? = nil
    var addonMetadataLoader: ((String, String) async -> (addonName: String, meta: StremioMeta)?)? = nil
    var addonStreamLoader: ((String, String) async throws -> [StremioStream])? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]
    @State private var viewModel = DetailViewModel()
    @State private var detailToken = UUID()
    @State private var didTriggerAutoPlay = false
    @State private var prefetchTask: Task<Void, Never>?
    @State private var focusRestoreTask: Task<Void, Never>?
    @State private var headerBlurProgress: CGFloat = 0
    @State private var detailEntered = false
    @State private var ambientGlowColor: Color? = nil

    // Streaming & Trailer state
    @State private var showStreamPicker = false
    @State private var showPlayer = false
    @State private var pendingPlayerPresentation = false
    @State private var showChangeArtwork = false
    @State private var activeTrailer: AuraPlayableTrailer?
    @State private var trailerUnavailableMessage: String?
    @State private var availableStreams: [StremioStream] = []
    @State private var selectedStream: StremioStream?
    @State private var isLoadingStreams = false
    @State private var isLoadingMoreStreams = false
    @State private var activeStreamFetchTask: Task<Void, Never>?
    @State private var streamError: String?
    @State private var streamPickerError: String?
    @State private var playerViewModel = PlayerViewModel()
    @State private var pendingEpisodeSeason: Int?
    @State private var pendingEpisodeNumber: Int?
    @State private var pendingEpisodeTitle: String?
    @State private var pendingEpisodeStillPath: String?
    @State private var seriesImdbId: String?
    @State private var addonEpisodes: [AuraAddonEpisode] = []
    @State private var isLoadingAddonEpisodes = true

    private var usesAddonIdentity: Bool { tmdbId < 0 }

    private var displaySeasons: [TMDBSeason] {
        if !usesAddonIdentity { return AuraSeasonDisplayOrdering.orderedSeasons(from: viewModel.seriesDetail?.seasons ?? []) }
        return AuraSeasonDisplayOrdering.orderedSeasons(from: Dictionary(grouping: addonEpisodes, by: \.season).map { season, episodes in
            TMDBSeason(id: season, name: season == 0 ? "Specials" : "Season \(season)",
                       seasonNumber: season, episodeCount: episodes.count,
                       posterPath: nil, overview: nil, airDate: nil)
        })
    }

    private var addonDisplayEpisodes: [TMDBEpisode] {
        addonEpisodes.enumerated().map { index, item in
            TMDBEpisode(id: index, name: item.video.title ?? item.video.name ?? "Episode \(item.number)",
                        overview: item.video.overview, episodeNumber: item.number, seasonNumber: item.season,
                        stillPath: item.video.thumbnail, airDate: item.video.released, voteAverage: nil, runtime: nil)
        }
    }

    private func loadAddonSeries() async {
        guard let item = addonItem ?? AuraAddonSeriesIdentity.item(forLocalID: tmdbId) else {
            isLoadingAddonEpisodes = false
            return
        }
        if addonMetadataLoader == nil { AuraAddonSeriesIdentity.remember(item) }
        seriesImdbId = item.imdbIdIfAvailable
        viewModel.loadWatchProgress(tmdbId: tmdbId, mediaType: "series", context: modelContext)
        viewModel.checkWatchlistStatus(tmdbId: tmdbId, mediaType: "series", context: modelContext)
        isLoadingAddonEpisodes = true
        defer { isLoadingAddonEpisodes = false }
        let fetched: (addonName: String, meta: StremioMeta)?
        if let addonMetadataLoader {
            fetched = await addonMetadataLoader("series", item.id)
        } else {
            fetched = await AIOStreamsService.shared.fetchMetaFromEnabledAddons(
                type: "series", stremioId: item.id, preferPlayableEpisodes: true
            )
        }
        guard !Task.isCancelled, let fetched else { return }
        viewModel.addonMeta = fetched.meta
        viewModel.addonMetaSourceName = fetched.addonName
        let resolved = AuraAddonEpisode.resolve(fetched.meta.videos ?? [], seriesID: item.id)
        // A season and episode identify one shelf slot and one watch-progress record.
        var occupied = Set<String>()
        addonEpisodes = resolved.filter { occupied.insert("S\($0.season)E\($0.number)").inserted }
        let tracked = viewModel.watchProgress?.seasonNumber
        let season = tracked.flatMap { target in displaySeasons.first { $0.seasonNumber == target }?.seasonNumber }
            ?? displaySeasons.first?.seasonNumber ?? 1
        selectAddonSeason(season)
    }

    private func selectAddonSeason(_ season: Int) {
        viewModel.selectedSeasonNumber = season
        viewModel.seasonDetail = TMDBSeasonDetail(episodes: addonDisplayEpisodes.filter { $0.seasonNumber == season })
    }

    private var customArtwork: CustomArtwork? {
        let key = CustomArtwork.makeKey(tmdbId: tmdbId, mediaType: "series")
        return artworkOverrides.first { $0.key == key }
    }

    private var effectivePosterPath: String? {
        customArtwork?.customPosterPath ?? viewModel.seriesDetail?.posterPath ?? viewModel.addonMeta?.poster ?? initialPosterPath
    }

    private var effectiveBackdropPath: String? {
        customArtwork?.customBackdropPath ?? viewModel.seriesDetail?.backdropPath ?? viewModel.addonMeta?.background ?? initialBackdropPath ?? effectivePosterPath
    }

    private var effectiveLogoPath: String? {
        customArtwork?.customLogoPath ?? viewModel.logoPath ?? viewModel.addonMeta?.logo ?? initialLogoPath
    }

    private var preferredQuality: String {
        settingsList.first?.preferredQuality ?? "4K"
    }

    private var playAtOnceEnabled: Bool {
        settingsList.first?.playAtOnce ?? false
    }

    private var autoPlayBestStreamEnabled: Bool {
        settingsList.first?.autoPlayBestStream ?? true
    }

    private var blurUnwatchedThumbnails: Bool {
        settingsList.first?.blurUnwatchedEpisodeThumbnails ?? false
    }

    private var hideUnwatchedDescriptions: Bool {
        settingsList.first?.hideUnwatchedEpisodeDescriptions ?? false
    }

    private func effectiveResumeTime(forSeason season: Int, episode: Int) -> Double {
        guard let progress = viewModel.watchProgress,
              progress.seasonNumber == season,
              progress.episodeNumber == episode else {
            return 0
        }
        let settings = settingsList.first
        return ExternalPlayerService.adjustedResumeTime(
            rawTime: progress.currentTime,
            behavior: settings?.resumePlaybackBehavior ?? "Ask",
            rewindSeconds: settings?.rewindOnResumeSeconds ?? 5
        )
    }

    private static var initialDetailFocusFromArguments: AuraDetailFocusButton? {
        AuraDetailFocusButton.initialButtonFromLaunchArguments
    }

    @FocusState private var focusedButton: AuraDetailFocusButton?
    @FocusState private var focusedSeasonNumber: Int?
    @FocusState private var isSpoilerToggleFocused: Bool
    @FocusState private var focusedCastMemberId: Int?
    @State private var lastActionButton: AuraDetailFocusButton = .play
    @State private var presentedActor: TMDBCastMember?
    @State private var castReturnID: Int?
    @State private var castSectionVisible = false

    private var returningActorID: Int? {
        guard presentedActor == nil, let castReturnID,
              viewModel.cast.prefix(20).contains(where: { $0.id == castReturnID }) else { return nil }
        return castReturnID
    }

    @State private var didApplyInitialFocus: Bool = false
    @State private var restoreEpisodeToken: String? = nil
    @State private var restoreEpisodeTick: Int = 0
    @State private var lastLaunchFromEpisode: Bool = false

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
    }

    private var resolvedTitle: String? {
        viewModel.seriesDetail?.name ?? viewModel.addonMeta?.name ?? initialTitle
    }

    private var resolvedYear: String? {
        viewModel.seriesDetail?.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } ?? viewModel.addonMeta?.releaseInfo ?? initialYear
    }

    private var resolvedMetadataItems: [String] {
        guard let detail = viewModel.seriesDetail else {
            guard usesAddonIdentity else { return [] }
            let count = displaySeasons.filter { $0.seasonNumber > 0 }.count
            let countLabel = count > 0 ? "\(count) Season\(count == 1 ? "" : "s")" : nil
            let genre = (viewModel.addonMeta?.genres ?? addonItem?.genres ?? []).prefix(2).joined(separator: ", ")
            return [resolvedYear, countLabel, genre.isEmpty ? nil : genre].compactMap { $0 }
        }
        let year = detail.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let cert = viewModel.certification.flatMap { $0.isEmpty ? nil : $0 }
        let seasonsText = detail.numberOfSeasons.flatMap { n in
            n > 0 ? "\(n) Season\(n == 1 ? "" : "s")" : nil
        }
        let rawGenres = detail.genres?.map(\.name) ?? viewModel.addonMeta?.genres ?? []
        let joinedGenres = rawGenres.prefix(2).joined(separator: ", ")
        let genres = joinedGenres.isEmpty ? nil : joinedGenres
        return [year, cert, seasonsText, genres].compactMap { $0 }
    }

    private var detailMetadataBadgeName: String? {
        guard let name = viewModel.addonMetaSourceName,
              name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Cinemeta") != .orderedSame
        else { return nil }
        return name
    }

    private var resolvedOverview: String? {
        if let overview = viewModel.seriesDetail?.overview, !overview.isEmpty {
            return overview
        }
        if let addonOverview = viewModel.addonMeta?.description, !addonOverview.isEmpty {
            return addonOverview
        }
        return initialOverview
    }

    var body: some View {
        AuraMediaDetailShell(
            title: resolvedTitle ?? "Series",
            mediaType: "series",
            tmdbId: tmdbId,
            logoPath: effectiveLogoPath,
            yearText: resolvedYear,
            rating: preferredSeriesRating,
            backdropPath: effectiveBackdropPath,
            posterPath: effectivePosterPath,
            ambientGlowColor: ambientGlowColor,
            backgroundStyle: backgroundStyle,
            detailEntered: detailEntered,
            reduceMotion: reduceMotion,
            restoringCast: returningActorID != nil
        ) {
            VStack(alignment: .leading, spacing: 18) {
                AuraDetailHeroIdentityBlock(
                    title: resolvedTitle,
                    tmdbMediaType: "tv",
                    tmdbId: viewModel.seriesDetail?.id ?? tmdbId,
                    logoPath: effectiveLogoPath,
                    metadataItems: resolvedMetadataItems,
                    fallbackYear: initialYear,
                    addonMetaSourceName: detailMetadataBadgeName,
                    preferredRating: preferredSeriesRating,
                    overview: resolvedOverview
                )

                actionButtons
                    .padding(.top, AuraDesignMetrics.detailHeroActionTopPadding)
            }
        } sectionsContent: {
            episodesSection

            castSection
                .focusSection()
                .onScrollVisibilityChange(threshold: 0.9) { visible in
                    Task { @MainActor in castSectionVisible = visible }
                }
                .id(DetailScrollSection.cast)

            similarSeriesSection
                .focusSection()
        }
        .navigationDestination(item: $presentedActor) { actor in
            PersonDetailView(personId: actor.id, initialName: actor.name, initialProfilePath: actor.profilePath)
        }
        .defaultFocus(
            $focusedButton,
            (didApplyInitialFocus || castReturnID != nil) ? nil : (Self.initialDetailFocusFromArguments ?? .play)
        )
        .onAppear {
            AuraNavigationMemory.shared.pushDetail(id: detailToken) { dismiss() }
            if reduceMotion {
                detailEntered = true
            } else {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    detailEntered = true
                }
            }
            if castReturnID == nil, !didApplyInitialFocus, let initial = Self.initialDetailFocusFromArguments {
                didApplyInitialFocus = true
                if focusedButton == nil {
                    focusedButton = initial
                }
            }
        }
        .onDisappear {
            AuraNavigationMemory.shared.popDetail(id: detailToken)
            prefetchTask?.cancel()
            activeStreamFetchTask?.cancel()
            focusRestoreTask?.cancel()
            viewModel.stopPrefetchingDetailAssets(
                backdropPath: effectiveBackdropPath,
                cast: viewModel.cast,
                episodes: viewModel.seasonDetail?.episodes ?? []
            )
        }
        .onExitCommand {
            if isLoadingStreams {
                activeStreamFetchTask?.cancel()
                isLoadingStreams = false
                isLoadingMoreStreams = false
                restoreSeriesDetailFocus()
            } else if streamError != nil {
                streamError = nil
                restoreSeriesDetailFocus()
            } else if !showPlayer && !showStreamPicker && !showChangeArtwork {
                dismiss()
            }
        }
        .task {
            if usesAddonIdentity {
                await loadAddonSeries()
            } else {
                await viewModel.loadSeriesDetail(id: tmdbId, context: modelContext)
                #if DEBUG
                viewModel.applyOfflineSeriesManySeasonsIfRequested()
                #endif
            }
            if seriesImdbId == nil, let imdb = viewModel.resolvedImdbId {
                seriesImdbId = imdb
            }
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: effectivePosterPath,
                backdropPath: effectiveBackdropPath
            )
            startBackgroundEpisodePrefetch()
            if !didApplyInitialFocus && castReturnID == nil && focusedCastMemberId == nil {
                didApplyInitialFocus = true
                if usesAddonIdentity {
                    if activeEpisode != nil { focusedButton = .play }
                } else {
                #if DEBUG
                if let target = AuraDetailFocusButton.launchFocusArgument {
                    if target == "season" {
                        await Task.yield()
                        focusedSeasonNumber = viewModel.selectedSeasonNumber
                    } else if target == "episode", let firstEp = viewModel.seasonDetail?.episodes?.first {
                        await Task.yield()
                        restoreEpisodeToken = "S\(firstEp.seasonNumber)E\(firstEp.episodeNumber)"
                        restoreEpisodeTick += 1
                    } else if target == "cast", let firstCast = viewModel.cast.first {
                        await Task.yield()
                        focusedCastMemberId = firstCast.id
                    } else if focusedButton == nil {
                        focusedButton = Self.initialDetailFocusFromArguments ?? .play
                    }
                } else if focusedButton == nil {
                    focusedButton = .play
                }
                #else
                if focusedButton == nil {
                    focusedButton = .play
                }
                #endif
                }
            }
            if forceStreamPickerOnAppear && !didTriggerAutoPlay {
                didTriggerAutoPlay = true
                playSeries(forcePicker: true)
            } else if autoPlayOnAppear && !didTriggerAutoPlay {
                didTriggerAutoPlay = true
                playSeries()
            }
        }
        .task(id: effectiveBackdropPath ?? effectivePosterPath) {
            if let artworkPath = effectiveBackdropPath ?? effectivePosterPath,
               let url = AuraArtworkURLBuilder.primaryURL(path: artworkPath, role: .detailBackdrop) {
                ambientGlowColor = await AuraImageCache.shared.extractGlowColor(for: url)
            }
        }
        .onChange(of: showPlayer) { _, isPresented in
            if !isPresented {
                viewModel.loadWatchProgress(tmdbId: tmdbId, mediaType: "series", context: modelContext)
                viewModel.episodeWatchedVersion += 1
                startBackgroundEpisodePrefetch()
                restoreSeriesDetailFocus()
            }
        }
        .onChange(of: showChangeArtwork) { _, isPresented in
            if !isPresented {
                restoreFocusToButton(.more)
            }
        }
        .fullScreenCover(isPresented: $showStreamPicker, onDismiss: {
            if pendingPlayerPresentation {
                pendingPlayerPresentation = false
                showPlayer = true
            } else {
                restoreSeriesDetailFocus()
            }
        }) {
            StreamPickerSheet(
                title: resolvedTitle ?? "Series",
                streams: StreamAutoSelector.rankedCandidates(from: availableStreams, includeIncompatibleDVFallback: true),
                selectedStream: selectedStream,
                isLoadingMore: isLoadingMoreStreams || isLoadingStreams,
                mediaType: "series",
                tmdbId: usesAddonIdentity ? nil : tmdbId,
                backdropPath: effectiveBackdropPath ?? pendingEpisodeStillPath,
                posterPath: effectivePosterPath,
                logoPath: effectiveLogoPath,
                metadataText: resolvedMetadataItems.isEmpty ? nil : resolvedMetadataItems.joined(separator: " · "),
                errorMessage: streamPickerError,
                onRetry: {
                    fetchAndPlayEpisode(
                        season: pendingEpisodeSeason ?? 1,
                        episode: pendingEpisodeNumber ?? 1,
                        title: pendingEpisodeTitle,
                        stillPath: pendingEpisodeStillPath,
                        forcePicker: true
                    )
                },
                onSelect: { stream in
                    activeStreamFetchTask?.cancel()
                    isLoadingMoreStreams = false
                    streamPickerError = nil
                    selectedStream = stream
                    SeriesPlaybackPreferencesStore.recordStreamChoice(
                        seriesId: tmdbId,
                        mediaType: "series",
                        provider: stream.parsedInfo.providerName,
                        resolution: stream.parsedInfo.resolution.rawValue
                    )
                    if let urlString = stream.url, let url = URL(string: urlString) {
                        let s = pendingEpisodeSeason ?? 1
                        let e = pendingEpisodeNumber ?? 1
                        startPlayback(
                            url: url,
                            stream: stream,
                            season: s,
                            episode: e,
                            episodeTitle: pendingEpisodeTitle,
                            stillPath: pendingEpisodeStillPath,
                            resumeFrom: effectiveResumeTime(forSeason: s, episode: e)
                        )
                    }
                },
                onDismiss: {
                    activeStreamFetchTask?.cancel()
                    isLoadingStreams = false
                    isLoadingMoreStreams = false
                    streamPickerError = nil
                    pendingPlayerPresentation = false
                    showStreamPicker = false
                }
            )
            #if DEBUG
            .overlay(alignment: .topLeading) {
                if AuraTVApp.rawScreenshotTabArgument() != nil {
                    GeometryReader { geometry in
                        let size = geometry.size
                        let summary = "w=\(Int(size.width.rounded()))|h=\(Int(size.height.rounded()))"
                        Text(summary)
                            .font(.system(size: 1))
                            .lineLimit(1)
                            .frame(width: 2, height: 2)
                            .opacity(0.01)
                            .clipped()
                            .allowsHitTesting(false)
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("series-stream-picker-viewport")
                            .accessibilityLabel(summary)
                    }
                }
            }
            #endif
            .ignoresSafeArea()
            .presentationBackground(Color.black)
        }
        .fullScreenCover(isPresented: $showChangeArtwork, onDismiss: {
            restoreFocusToButton(.more)
        }) {
            ChangeArtworkView(
                tmdbId: tmdbId,
                mediaType: "series",
                title: resolvedTitle ?? "Series",
                defaultPosterPath: viewModel.seriesDetail?.posterPath ?? initialPosterPath,
                defaultBackdropPath: viewModel.seriesDetail?.backdropPath ?? initialBackdropPath,
                defaultLogoPath: viewModel.logoPath ?? initialLogoPath
            )
            .preferredColorScheme(.dark)
        }
        .fullScreenCover(isPresented: $showPlayer, onDismiss: {
            restoreSeriesDetailFocus()
        }) {
            PlayerView(viewModel: playerViewModel)
        }
        .fullScreenCover(item: $activeTrailer, onDismiss: {
            restoreFocusToButton(.more)
        }) { trailer in
            AuraTrailerModalView(trailer: trailer)
        }
        .overlay {
            if isLoadingStreams {
                ZStack {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.5)
                            .tint(.white)
                        Text("Finding streams...")
                            .modifier(AuraTypography.statusLabel)
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
        .alert("Stream Error", isPresented: .init(
            get: { streamError != nil },
            set: { if !$0 { streamError = nil } }
        )) {
            Button("OK", role: .cancel) {
                if usesAddonIdentity { restoreSeriesDetailFocus() }
            }
        } message: {
            Text(streamError ?? "Unknown error")
        }
        .alert("Trailer Unavailable", isPresented: .init(
            get: { trailerUnavailableMessage != nil },
            set: { if !$0 { trailerUnavailableMessage = nil } }
        )) {
            Button("OK", role: .cancel) {
                restoreFocusToButton(.more)
            }
        } message: {
            Text(trailerUnavailableMessage ?? "No playable trailer was found for this title.")
        }
    }

    private var preferredSeriesRating: Double? {
        if let imdb = viewModel.mdblistRatings?.imdb, imdb > 0 {
            return imdb
        }
        if let addonStr = viewModel.addonMeta?.imdbRating?.trimmingCharacters(in: .whitespacesAndNewlines),
           let addonImdb = Double(addonStr), addonImdb > 0 {
            return addonImdb
        }
        if let vote = viewModel.seriesDetail?.voteAverage ?? initialVoteAverage, vote > 0 {
            return vote
        }
        return nil
    }

    private var activeEpisode: TMDBEpisode? {
        guard usesAddonIdentity else { return viewModel.resolveActiveEpisode(tmdbId: tmdbId) }
        let ordered = displaySeasons.flatMap { season in addonDisplayEpisodes.filter { $0.seasonNumber == season.seasonNumber } }
        if let progress = viewModel.watchProgress,
           let index = ordered.firstIndex(where: { $0.seasonNumber == progress.seasonNumber && $0.episodeNumber == progress.episodeNumber }) {
            let ep = ordered[index]
            if !progress.isCompleted && progress.progress < 0.90 && !EpisodeWatchedStore.isWatched(tmdbId: tmdbId, season: ep.seasonNumber, episode: ep.episodeNumber) {
                return ep
            }
            if let next = ordered.dropFirst(index + 1).first(where: { !EpisodeWatchedStore.isWatched(tmdbId: tmdbId, season: $0.seasonNumber, episode: $0.episodeNumber) }) {
                return next
            }
        }
        return viewModel.resolveActiveEpisode(tmdbId: tmdbId)
    }

    // MARK: - Unified Detail Action Bar

    @ViewBuilder
    private var actionButtons: some View {
        let currentEp = activeEpisode
        let isResumingSameEpisode: Bool = {
            guard let progress = viewModel.watchProgress,
                  let ps = progress.seasonNumber,
                  let pe = progress.episodeNumber,
                  let currentEp else {
                return false
            }
            return ps == currentEp.seasonNumber
                && pe == currentEp.episodeNumber
                && progress.progress > 0
                && progress.progress < 0.90
                && !progress.isCompleted
        }()

        let resumeLabel: String? = {
            guard isResumingSameEpisode, let currentEp else { return nil }
            return "Resume S\(currentEp.seasonNumber), E\(currentEp.episodeNumber)"
        }()

        let playAccessibilityLabel: String = {
            guard let currentEp else { return "Play" }
            if isResumingSameEpisode, let rem = viewModel.watchProgress?.remainingTimeFormatted, !rem.isEmpty {
                return "Resume S\(currentEp.seasonNumber), E\(currentEp.episodeNumber), \(rem) left"
            }
            if isResumingSameEpisode {
                return "Resume S\(currentEp.seasonNumber), E\(currentEp.episodeNumber)"
            }
            return "Play S\(currentEp.seasonNumber), E\(currentEp.episodeNumber)"
        }()

        AuraDetailActionBar(
            playAccessibilityLabel: playAccessibilityLabel,
            resumeLabel: resumeLabel,
            resumeProgress: isResumingSameEpisode ? viewModel.watchProgress?.progress : nil,
            showRewatch: viewModel.watchProgress != nil && (isResumingSameEpisode || (viewModel.watchProgress?.currentTime ?? 0) > 0),
            isWatched: viewModel.isWatched,
            hasCustomArtwork: customArtwork != nil,
            isInWatchlist: viewModel.isInWatchlist,
            playAvailable: !usesAddonIdentity || currentEp != nil,
            artworkAvailable: !usesAddonIdentity,
            trailerAvailable: !usesAddonIdentity,
            focusedButton: $focusedButton,
            onPlay: { forcePicker in
                lastLaunchFromEpisode = false
                playSeries(forcePicker: forcePicker)
            },
            onRewatch: {
                lastLaunchFromEpisode = false
                rewatchSeries()
            },
            onToggleWatched: {
                viewModel.toggleWatched(
                    tmdbId: tmdbId,
                    mediaType: "series",
                    title: resolvedTitle ?? "",
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath,
                    context: modelContext
                )
            },
            onOpenArtwork: {
                showChangeArtwork = true
            },
            onToggleWatchlist: {
                viewModel.toggleWatchlist(
                    tmdbId: tmdbId,
                    mediaType: "series",
                    title: resolvedTitle ?? "",
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath,
                    context: modelContext
                )
            },
            onWatchTrailer: {
                launchSeriesTrailer()
            },
            onFocusRecorded: { btn in
                lastActionButton = btn
            }
        ) {
            if !usesAddonIdentity || !addonEpisodes.isEmpty {
                Button {
                    lastActionButton = .more
                    rewatchSeries()
                } label: {
                    Label(usesAddonIdentity ? "Restart Series" : "Restart from S1 • E1", systemImage: AuraSymbols.rewatch)
                }
            }
        }
    }

    // MARK: - Horizontal Season Selector & Episodes Shelf

    @ViewBuilder
    private var episodesSection: some View {
        let orderedSeasons = displaySeasons

        if usesAddonIdentity && isLoadingAddonEpisodes && orderedSeasons.isEmpty {
            ProgressView("Loading Episodes…")
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
        } else if usesAddonIdentity && orderedSeasons.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("No episodes available from this add-on.")
                    .foregroundStyle(AuraColorSystem.supportingLabel)
                AuraNativeCapsuleButton(title: "Retry Episodes", systemImage: AuraSymbols.rewatch) {
                    Task { await loadAddonSeries() }
                }
                .accessibilityIdentifier("series-episodes-retry")
            }
            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
            .focusSection()
        } else if !orderedSeasons.isEmpty || !(viewModel.seasonDetail?.episodes?.isEmpty ?? true) {
            VStack(alignment: .leading, spacing: 14) {
                if !orderedSeasons.isEmpty || blurUnwatchedThumbnails || hideUnwatchedDescriptions {
                    AuraHorizontalSeasonSelector(
                        seasons: orderedSeasons,
                        selectedSeasonNumber: viewModel.selectedSeasonNumber,
                        showSpoilerToggle: blurUnwatchedThumbnails || hideUnwatchedDescriptions,
                        showAllSpoilers: viewModel.showAllSpoilers,
                        focusedSeasonNumber: $focusedSeasonNumber,
                        isSpoilerToggleFocused: $isSpoilerToggleFocused,
                        onSelectSeason: { newSeason in
                            guard newSeason != viewModel.selectedSeasonNumber else { return }
                            if usesAddonIdentity {
                                selectAddonSeason(newSeason)
                                return
                            }
                            Task {
                                await viewModel.loadSeasonDetail(
                                    seriesId: tmdbId,
                                    seasonNumber: newSeason
                                )
                            }
                        },
                        onToggleSpoilers: {
                            viewModel.showAllSpoilers.toggle()
                        }
                    )
                }

                if let episodes = viewModel.seasonDetail?.episodes, !episodes.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: AuraDesignMetrics.detailShelfCardSpacing) {
                            ForEach(Array(episodes.enumerated()), id: \.element.id) { idx, episode in
                                let epProgress: Double? = {
                                    guard let wp = viewModel.watchProgress,
                                          wp.seasonNumber == episode.seasonNumber,
                                          wp.episodeNumber == episode.episodeNumber,
                                          wp.progress > 0,
                                          wp.progress < 0.90,
                                          !wp.isCompleted else {
                                        return nil
                                    }
                                    return wp.progress
                                }()
                                EpisodeCardView(
                                    episode: episode,
                                    isWatched: viewModel.isEpisodeWatched(
                                        tmdbId: tmdbId,
                                        season: episode.seasonNumber,
                                        episode: episode.episodeNumber
                                    ),
                                    progress: epProgress,
                                    fallbackBackdropPath: effectiveBackdropPath,
                                    blurThumbnail: blurUnwatchedThumbnails,
                                    hideDescription: hideUnwatchedDescriptions,
                                    isSpoilerRevealed: viewModel.isEpisodeSpoilerRevealed(
                                        season: episode.seasonNumber,
                                        episode: episode.episodeNumber
                                    ),
                                    restoreFocusToken: restoreEpisodeToken,
                                    restoreFocusTick: restoreEpisodeTick,
                                    onToggleWatched: {
                                        viewModel.toggleEpisodeWatched(
                                            tmdbId: tmdbId,
                                            season: episode.seasonNumber,
                                            episode: episode.episodeNumber
                                        )
                                    },
                                    onToggleSpoilerReveal: {
                                        viewModel.toggleEpisodeSpoilerReveal(
                                            season: episode.seasonNumber,
                                            episode: episode.episodeNumber
                                        )
                                    },
                                    onPlay: {
                                        playEpisode(episode: episode)
                                    },
                                    onChooseSource: {
                                        playEpisode(episode: episode, forcePicker: true)
                                    }
                                )
                                .equatable()
                                .onAppear {
                                    AuraImageCache.shared.prefetchWindow(
                                        items: episodes,
                                        currentIndex: idx,
                                        lookahead: 6,
                                        role: .episodeStill
                                    ) { candidate in
                                        AuraArtworkURLBuilder.primaryURL(path: candidate.stillPath, role: .episodeStill)
                                    }
                                }
                            }
                        }
                        .id("season_row_\(viewModel.selectedSeasonNumber)")
                        .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                        .padding(.vertical, 14)
                    }
                    .scrollClipDisabled()
                    .focusSection()
                    .animation(.easeInOut(duration: 0.22), value: viewModel.selectedSeasonNumber)
                }
            }
        }
    }

    // MARK: - Cast Section (Circular Portraits Linking to Person Details)

    @ViewBuilder
    private var castSection: some View {
        if !viewModel.cast.isEmpty {
            VStack(alignment: .leading, spacing: AuraDesignMetrics.shelfHeaderSpacing) {
                Text("Cast")
                    .modifier(AuraTypography.shelfHeading)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

                let castList = Array(viewModel.cast.prefix(20))

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 32) {
                        ForEach(Array(castList.enumerated()), id: \.element.id) { idx, member in
                            CastCardView(member: member, focusedMember: $focusedCastMemberId, onSelect: {
                                focusRestoreTask?.cancel()
                                didApplyInitialFocus = true
                                castReturnID = member.id
                                presentedActor = member
                            }, restoreFocus: castSectionVisible && returningActorID == member.id, onFocusRestored: {
                                if castReturnID == member.id { castReturnID = nil }
                            })
                                .id(member.id)
                                .onAppear {
                                    AuraImageCache.shared.prefetchWindow(
                                        items: castList,
                                        currentIndex: idx,
                                        lookahead: 6,
                                        role: .castAvatar
                                    ) { candidate in
                                        AuraArtworkURLBuilder.primaryURL(path: candidate.profilePath, role: .castAvatar)
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.vertical, 12)
                }
                .scrollClipDisabled()
                .modifier(CastReturnScroll(target: returningActorID))
            }
        }
    }

    // MARK: - Similar Series Row

    @ViewBuilder
    private var similarSeriesSection: some View {
        let similar = viewModel.similarSeries.filter { $0.id != tmdbId }
        if !similar.isEmpty {
            VStack(alignment: .leading, spacing: AuraDesignMetrics.shelfHeaderSpacing) {
                Text("More Like This")
                    .modifier(AuraTypography.shelfHeading)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: AuraDesignMetrics.detailShelfCardSpacing) {
                        ForEach(Array(similar.enumerated()), id: \.element.id) { idx, item in
                            AuraDetailShelfRecommendationCard(
                                title: item.name,
                                year: item.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                                rating: item.voteAverage,
                                genre: TMDBGenres.tvGenreNames(for: item.genreIds).first,
                                fallbackSubtitle: "TV Series",
                                backdropPath: item.backdropPath,
                                posterPath: item.posterPath,
                                cardSize: AuraDesignMetrics.detailShelfCardSize
                            ) {
                                SeriesDetailView(
                                    tmdbId: item.id,
                                    initialTitle: item.name,
                                    initialOverview: item.overview,
                                    initialPosterPath: item.posterPath,
                                    initialBackdropPath: item.backdropPath,
                                    initialYear: item.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                                    initialVoteAverage: item.voteAverage
                                )
                            }
                            .onAppear {
                                AuraImageCache.shared.prefetchWindow(
                                    items: similar,
                                    currentIndex: idx,
                                    lookahead: 6,
                                    role: .shelfCard
                                ) { candidate in
                                    AuraArtworkURLBuilder.primaryURL(path: candidate.backdropPath ?? candidate.posterPath, role: .shelfCard)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.vertical, 14)
                }
                .scrollClipDisabled()
            }
        }
    }

    private func launchSeriesTrailer() {
        let title = resolvedTitle ?? "Trailer"
        Task { @MainActor in
            let trailer = await TrailerPreviewService.shared.fetchTrailer(mediaType: "series", tmdbId: tmdbId)
            if let streamURL = trailer?.playableStreamURL {
                activeTrailer = AuraPlayableTrailer(title: trailer?.videoName ?? title, streamURL: streamURL)
            } else {
                trailerUnavailableMessage = "No playable trailer was found for \(title)."
            }
        }
    }

    // MARK: - Background Preloading & Playback Helpers

    private func startBackgroundEpisodePrefetch() {
        guard !usesAddonIdentity, let ep = activeEpisode else { return }
        let pref = SeriesPlaybackPreferencesStore.load(seriesId: tmdbId)
        let quality = pref?.preferredResolution ?? preferredQuality
        let provider = pref?.preferredProvider
        let seasonNum = ep.seasonNumber
        let episodeNum = ep.episodeNumber
        prefetchTask?.cancel()
        prefetchTask = Task { @MainActor in
            let streams = await AIOStreamsService.shared.prefetchStreamsForEpisode(
                tmdbId: tmdbId,
                season: seasonNum,
                episode: episodeNum,
                preferredQuality: quality,
                preferredProvider: provider
            )
            if !Task.isCancelled && availableStreams.isEmpty && !streams.isEmpty {
                availableStreams = streams
            }
        }
    }

    private func playSeries(forcePicker: Bool = false) {
        if let ep = activeEpisode {
            fetchAndPlayEpisode(
                season: ep.seasonNumber,
                episode: ep.episodeNumber,
                title: ep.name,
                stillPath: ep.stillPath,
                forcePicker: forcePicker
            )
        } else if !usesAddonIdentity {
            let s = viewModel.watchProgress?.seasonNumber ?? viewModel.selectedSeasonNumber
            let e = viewModel.watchProgress?.episodeNumber ?? 1
            fetchAndPlayEpisode(season: s, episode: e, title: nil, stillPath: nil, forcePicker: forcePicker)
        }
    }

    private func rewatchSeries() {
        let addonFirst = displaySeasons.first.flatMap { first in addonDisplayEpisodes.first { $0.seasonNumber == first.seasonNumber } }
        if usesAddonIdentity && addonFirst == nil { return }
        if let progress = viewModel.watchProgress {
            let previousTime = progress.currentTime
            let previousCompleted = progress.isCompleted
            let previousSeason = progress.seasonNumber
            let previousEpisode = progress.episodeNumber
            progress.currentTime = 0
            progress.isCompleted = false
            progress.seasonNumber = addonFirst?.seasonNumber ?? 1
            progress.episodeNumber = addonFirst?.episodeNumber ?? 1
            do {
                try modelContext.save()
            } catch {
                progress.currentTime = previousTime
                progress.isCompleted = previousCompleted
                progress.seasonNumber = previousSeason
                progress.episodeNumber = previousEpisode
                Logger(subsystem: "com.auratv.AuraTV", category: "Persistence")
                    .error("Failed to reset series watch progress for rewatch: \(error.localizedDescription, privacy: .public)")
            }
        }
        if let addonFirst, usesAddonIdentity {
            selectAddonSeason(addonFirst.seasonNumber)
            fetchAndPlayEpisode(season: addonFirst.seasonNumber, episode: addonFirst.episodeNumber,
                                title: addonFirst.name, stillPath: addonFirst.stillPath)
            return
        }
        if let firstEp = viewModel.seasonDetail?.episodes?.first(where: { $0.episodeNumber == 1 }) {
            playEpisode(episode: firstEp)
        } else {
            fetchAndPlayEpisode(season: 1, episode: 1, title: nil, stillPath: nil)
        }
    }

    func playEpisode(episode: TMDBEpisode, forcePicker: Bool = false) {
        lastLaunchFromEpisode = true
        restoreEpisodeToken = "S\(episode.seasonNumber)E\(episode.episodeNumber)"
        fetchAndPlayEpisode(
            season: episode.seasonNumber,
            episode: episode.episodeNumber,
            title: episode.name,
            stillPath: episode.stillPath,
            forcePicker: forcePicker
        )
    }

    private func restoreFocusToButton(_ target: AuraDetailFocusButton) {
        focusRestoreTask?.cancel()
        focusRestoreTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, !showPlayer, !showStreamPicker, !showChangeArtwork, activeTrailer == nil else { return }
            focusedButton = target
        }
    }

    private func restoreSeriesDetailFocus() {
        focusRestoreTask?.cancel()
        focusRestoreTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, !showPlayer, !showStreamPicker, !showChangeArtwork, activeTrailer == nil else { return }
            if lastLaunchFromEpisode, restoreEpisodeToken != nil {
                restoreEpisodeTick += 1
            } else {
                focusedButton = lastActionButton
            }
        }
    }

    private func fetchAndPlayEpisode(
        season: Int,
        episode: Int,
        title: String?,
        stillPath: String?,
        forcePicker: Bool = false,
        autoPlayBest: Bool = false
    ) {
        pendingEpisodeSeason = season
        pendingEpisodeNumber = episode
        pendingEpisodeTitle = title
        pendingEpisodeStillPath = stillPath

        if usesAddonIdentity {
            guard let target = addonEpisodes.first(where: { $0.season == season && $0.number == episode }) else {
                streamError = "This episode is no longer available from the add-on."
                return
            }
            fetchAddonEpisode(target, title: title, stillPath: stillPath, forcePicker: forcePicker, autoPlayBest: autoPlayBest)
            return
        }

        let externalName = settingsList.first?.externalPlayer ?? "Built-in AetherEngine"
        if !forcePicker && (autoPlayBestStreamEnabled || playAtOnceEnabled || autoPlayBest) && externalName == "Built-in AetherEngine" {
            activeStreamFetchTask?.cancel()
            isLoadingStreams = false
            isLoadingMoreStreams = false
            streamError = nil

            let detail = viewModel.seriesDetail
            let seriesTitle = detail?.name ?? initialTitle ?? "Series"
            let currentEpisodes = viewModel.seasonDetail?.episodes ?? []
            let nextEp = currentEpisodes.first(where: {
                $0.seasonNumber == season && $0.episodeNumber == episode + 1
            })
            let resume = autoPlayBest ? 0 : effectiveResumeTime(forSeason: season, episode: episode)

            let playerVM = PlayerViewModel()
            playerVM.loadSubtitleSettingsFromPreferences(context: modelContext)
            let releaseYear = detail?.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } ?? initialYear
            let genresSummary = detail?.genres?.prefix(2).map(\.name).joined(separator: ", ")
            let epRuntime = currentEpisodes.first(where: { $0.seasonNumber == season && $0.episodeNumber == episode })?.runtime ?? detail?.episodeRunTime?.first
            playerVM.configureForBackgroundResolution(
                title: seriesTitle,
                overview: detail?.overview ?? initialOverview ?? "",
                backdropPath: effectiveBackdropPath,
                posterPath: effectivePosterPath,
                logoPath: effectiveLogoPath,
                tmdbId: tmdbId,
                mediaType: "series",
                seasonNumber: season,
                episodeNumber: episode,
                episodeTitle: title,
                episodeStillPath: stillPath,
                resumeFrom: resume,
                imdbId: seriesImdbId ?? viewModel.resolvedImdbId ?? "",
                prefetchedStreams: (activeEpisode?.seasonNumber == season && activeEpisode?.episodeNumber == episode) ? availableStreams : [],
                nextEpisode: nextEp,
                seasonEpisodes: currentEpisodes,
                onPlayNextEpisode: { ep in
                    showPlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        fetchAndPlayEpisode(
                            season: ep.seasonNumber,
                            episode: ep.episodeNumber,
                            title: ep.name,
                            stillPath: ep.stillPath,
                            autoPlayBest: true
                        )
                    }
                },
                cast: viewModel.cast,
                releaseYear: releaseYear,
                runtimeMinutes: epRuntime,
                genresSummary: (genresSummary?.isEmpty == false ? genresSummary : nil)
            )
            playerViewModel = playerVM
            showPlayer = true
            playerVM.beginBackgroundStreamResolution(context: modelContext)
            return
        }

        activeStreamFetchTask?.cancel()
        activeStreamFetchTask = Task {
            isLoadingStreams = !forcePicker
            isLoadingMoreStreams = true
            streamError = nil
            streamPickerError = nil
            availableStreams = []

            if forcePicker {
                showStreamPicker = true
            }

            var didOpenOrLaunch = forcePicker
            do {
                if seriesImdbId == nil {
                    let ext = try? await TMDBService.shared.fetchSeriesExternalIds(id: tmdbId)
                    seriesImdbId = ext?.imdbId
                }
                let seriesPref = SeriesPlaybackPreferencesStore.load(seriesId: tmdbId)
                let targetQuality = seriesPref?.preferredResolution ?? preferredQuality
                let targetProvider = seriesPref?.preferredProvider
                let streams = try await AIOStreamsService.shared.fetchStreamsProgressiveForEpisode(
                    tmdbId: tmdbId,
                    season: season,
                    episode: episode,
                    preferredQuality: targetQuality,
                    preferredProvider: targetProvider
                ) { partialStreams, stillLoading in
                    guard !Task.isCancelled else { return }
                    availableStreams = partialStreams
                    isLoadingMoreStreams = stillLoading
                    isLoadingStreams = false
                    guard !didOpenOrLaunch,
                          let best = StreamAutoSelector.selectBestStream(from: partialStreams)
                            ?? partialStreams.first(where: { $0.url != nil && !($0.url?.isEmpty ?? true) })
                            ?? partialStreams.first else {
                        return
                    }
                    selectedStream = best
                    if ((!forcePicker && (playAtOnceEnabled || (!stillLoading && partialStreams.count == 1))) || autoPlayBest),
                       let urlString = best.url,
                       let url = URL(string: urlString) {
                        didOpenOrLaunch = true
                        activeStreamFetchTask?.cancel()
                        startPlayback(
                            url: url,
                            stream: best,
                            season: season,
                            episode: episode,
                            episodeTitle: title,
                            stillPath: stillPath,
                            resumeFrom: autoPlayBest ? 0 : effectiveResumeTime(forSeason: season, episode: episode)
                        )
                    } else if (!forcePicker && playAtOnceEnabled) || autoPlayBest {
                        return
                    } else {
                        didOpenOrLaunch = true
                        showStreamPicker = true
                    }
                }
                guard !Task.isCancelled else { return }
                isLoadingStreams = false
                isLoadingMoreStreams = false
                availableStreams = streams
                if !didOpenOrLaunch {
                    let best = StreamAutoSelector.selectBestStream(from: streams)
                        ?? streams.first(where: { $0.url != nil && !($0.url?.isEmpty ?? true) })
                        ?? streams.first
                    selectedStream = best
                    if ((!forcePicker && (playAtOnceEnabled || streams.count == 1)) || autoPlayBest),
                       let chosen = best,
                       let urlString = chosen.url,
                       let url = URL(string: urlString) {
                        startPlayback(
                            url: url,
                            stream: chosen,
                            season: season,
                            episode: episode,
                            episodeTitle: title,
                            stillPath: stillPath,
                            resumeFrom: autoPlayBest ? 0 : effectiveResumeTime(forSeason: season, episode: episode)
                        )
                    } else if streams.isEmpty {
                        streamError = "No playable streams found for S\(season):E\(episode)."
                    } else {
                        showStreamPicker = true
                    }
                } else if forcePicker && streams.isEmpty {
                    streamPickerError = nil
                }
            } catch {
                isLoadingStreams = false
                isLoadingMoreStreams = false
                guard !DetailViewModel.isCancellationError(error), !Task.isCancelled else { return }
                if forcePicker {
                    streamPickerError = error.localizedDescription
                } else {
                    streamError = error.localizedDescription
                }
            }
        }
    }

    private func fetchAddonEpisode(
        _ target: AuraAddonEpisode, title: String?, stillPath: String?, forcePicker: Bool, autoPlayBest: Bool
    ) {
        activeStreamFetchTask?.cancel()
        streamError = nil
        streamPickerError = nil
        availableStreams = []
        selectedStream = nil
        isLoadingStreams = !forcePicker
        isLoadingMoreStreams = true
        if forcePicker { showStreamPicker = true }

        activeStreamFetchTask = Task {
            do {
                let streams: [StremioStream]
                if let addonStreamLoader {
                    streams = try await addonStreamLoader("series", target.id)
                } else {
                    streams = try await AIOStreamsService.shared.fetchStreamsProgressive(type: "series", stremioId: target.id) { partial, loading in
                        guard !Task.isCancelled, forcePicker else { return }
                        availableStreams = partial
                        isLoadingMoreStreams = loading
                    }
                }
                guard !Task.isCancelled else { return }
                isLoadingStreams = false
                isLoadingMoreStreams = false
                availableStreams = streams
                let chosen = StreamAutoSelector.selectBestStream(from: streams)
                    ?? streams.first(where: { $0.url?.isEmpty == false })
                if streams.isEmpty {
                    let message = "No playable streams found for S\(target.season):E\(target.number)."
                    if forcePicker { streamPickerError = message } else { streamError = message }
                } else if !forcePicker && (autoPlayBest || autoPlayBestStreamEnabled || playAtOnceEnabled || streams.count == 1),
                          let chosen, let rawURL = chosen.url, let url = URL(string: rawURL) {
                    selectedStream = chosen
                    startPlayback(url: url, stream: chosen, season: target.season, episode: target.number,
                                  episodeTitle: title, stillPath: stillPath,
                                  resumeFrom: autoPlayBest ? 0 : effectiveResumeTime(forSeason: target.season, episode: target.number))
                } else {
                    selectedStream = chosen
                    showStreamPicker = true
                }
            } catch {
                guard !Task.isCancelled, !DetailViewModel.isCancellationError(error) else { return }
                isLoadingStreams = false
                isLoadingMoreStreams = false
                if forcePicker { streamPickerError = error.localizedDescription }
                else { streamError = error.localizedDescription }
            }
        }
    }

    private func startPlayback(
        url: URL,
        stream: StremioStream? = nil,
        season: Int,
        episode: Int,
        episodeTitle: String?,
        stillPath: String?,
        resumeFrom: Double = 0
    ) {
        let detail = viewModel.seriesDetail
        let currentEpisodes = usesAddonIdentity
            ? addonDisplayEpisodes.filter { $0.seasonNumber == season }
            : viewModel.seasonDetail?.episodes ?? []
        let nextEp = currentEpisodes.first(where: {
            $0.seasonNumber == season && $0.episodeNumber > episode
                && (usesAddonIdentity || $0.episodeNumber == episode + 1)
        }) ?? (usesAddonIdentity ? displaySeasons
            .drop(while: { $0.seasonNumber != season }).dropFirst()
            .compactMap { next in addonDisplayEpisodes.first { $0.seasonNumber == next.seasonNumber } }.first : nil)

        let seriesTitle = resolvedTitle ?? "Series"
        let displayTitle = episodeTitle.map { "\(seriesTitle) — S\(season) • E\(episode): \($0)" } ?? seriesTitle
        let externalName = settingsList.first?.externalPlayer ?? "Built-in AetherEngine"

        ExternalPlayerService.openExternalPlayerIfConfigured(
            playerName: externalName,
            streamURL: url,
            title: displayTitle
        ) { openedExternally in
            if openedExternally {
                showStreamPicker = false
                return
            }

            let playerVM = PlayerViewModel()
            let releaseYear = detail?.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } ?? initialYear
            let genresSummary = detail?.genres?.prefix(2).map(\.name).joined(separator: ", ")
            let epRuntime = currentEpisodes.first(where: { $0.seasonNumber == season && $0.episodeNumber == episode })?.runtime ?? detail?.episodeRunTime?.first
            playerVM.configure(
                url: url,
                title: seriesTitle,
                overview: resolvedOverview ?? "",
                backdropPath: effectiveBackdropPath,
                posterPath: effectivePosterPath,
                logoPath: effectiveLogoPath,
                tmdbId: tmdbId,
                mediaType: "series",
                seasonNumber: season,
                episodeNumber: episode,
                episodeTitle: episodeTitle,
                episodeStillPath: stillPath,
                resumeFrom: resumeFrom,
                imdbId: seriesImdbId ?? "",
                availableStreams: availableStreams,
                selectedStream: stream ?? selectedStream,
                nextEpisode: nextEp,
                onPlayNextEpisode: { ep in
                    showPlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        fetchAndPlayEpisode(
                            season: ep.seasonNumber,
                            episode: ep.episodeNumber,
                            title: ep.name,
                            stillPath: ep.stillPath,
                            autoPlayBest: true
                        )
                    }
                },
                seasonEpisodes: currentEpisodes,
                cast: viewModel.cast,
                releaseYear: releaseYear,
                runtimeMinutes: epRuntime,
                genresSummary: (genresSummary?.isEmpty == false ? genresSummary : nil)
            )
            if usesAddonIdentity, let target = addonEpisodes.first(where: { $0.season == season && $0.number == episode }) {
                playerVM.addonStreamTarget = (type: "series", id: target.id)
            }
            playerVM.loadSubtitleSettingsFromPreferences(context: modelContext)
            playerViewModel = playerVM
            if showStreamPicker {
                pendingPlayerPresentation = true
                showStreamPicker = false
            } else {
                showPlayer = true
            }
        }
    }
}
