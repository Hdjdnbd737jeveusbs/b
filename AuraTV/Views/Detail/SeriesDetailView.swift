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
    var zoomSourceID: String? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auraZoomNamespace) private var envZoomNamespace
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
    @ScaledMetric(relativeTo: .title3) private var sectionHeaderFontSize: CGFloat = 26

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

    private var customArtwork: CustomArtwork? {
        let key = CustomArtwork.makeKey(tmdbId: tmdbId, mediaType: "series")
        return artworkOverrides.first { $0.key == key }
    }

    private var effectivePosterPath: String? {
        customArtwork?.customPosterPath ?? viewModel.seriesDetail?.posterPath ?? initialPosterPath
    }

    private var effectiveBackdropPath: String? {
        customArtwork?.customBackdropPath ?? viewModel.seriesDetail?.backdropPath ?? initialBackdropPath ?? effectivePosterPath
    }

    private var effectiveLogoPath: String? {
        customArtwork?.customLogoPath ?? viewModel.logoPath ?? initialLogoPath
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
    @State private var lastFocusedCastMemberId: Int?
    @State private var didApplyInitialFocus: Bool = false
    @State private var restoreEpisodeToken: String? = nil
    @State private var restoreEpisodeTick: Int = 0
    @State private var lastLaunchFromEpisode: Bool = false

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
    }

    private var resolvedTitle: String? {
        viewModel.seriesDetail?.name ?? initialTitle
    }

    private var resolvedYear: String? {
        viewModel.seriesDetail?.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } ?? initialYear
    }

    private var resolvedMetadataItems: [String] {
        guard let detail = viewModel.seriesDetail else { return [] }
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
            heroLayoutStyle: .lowerThirdWithPeekingShelf
        ) {
            VStack(alignment: .leading, spacing: 18) {
                AuraDetailHeroIdentityBlock(
                    title: resolvedTitle,
                    tmdbMediaType: "tv",
                    tmdbId: viewModel.seriesDetail?.id ?? tmdbId,
                    logoPath: effectiveLogoPath,
                    metadataItems: resolvedMetadataItems,
                    fallbackYear: initialYear,
                    addonMetaSourceName: viewModel.addonMetaSourceName,
                    preferredRating: preferredSeriesRating
                )

                actionButtons
                    .padding(.top, 4)
            }
        } sectionsContent: {
            let isReduceMotion = reduceMotion

            // Keep above-the-fold Season Selector + Episodes shelf free of .scrollTransition
            // transforms so UIFocusSystem reliably stops on series-season-pill-1 when moving
            // Down from detail-play-button rather than skipping to episode-card-S1-E1.
            episodesSection

            castSection
                .scrollTransition(.interactive, axis: .vertical) { content, phase in
                    content
                        .opacity(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.80))
                        .scaleEffect(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.985))
                }
                .focusSection()

            similarSeriesSection
                .scrollTransition(.interactive, axis: .vertical) { content, phase in
                    content
                        .opacity(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.80))
                        .scaleEffect(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.985))
                }
                .focusSection()

            AuraDetailSynopsisSection(overview: resolvedOverview)
        }
        .defaultFocus(
            $focusedButton,
            (didApplyInitialFocus || lastFocusedCastMemberId != nil) ? nil : (Self.initialDetailFocusFromArguments ?? .play)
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
            if !didApplyInitialFocus, let initial = Self.initialDetailFocusFromArguments {
                didApplyInitialFocus = true
                if focusedButton == nil {
                    focusedButton = initial
                }
            } else if let castId = lastFocusedCastMemberId, focusedSeasonNumber == nil {
                didApplyInitialFocus = true
                focusedButton = nil
                focusedCastMemberId = castId
                focusRestoreTask?.cancel()
                focusRestoreTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled, !showPlayer, !showStreamPicker, !showChangeArtwork, activeTrailer == nil else { return }
                    focusedButton = nil
                    focusedCastMemberId = castId
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled, !showPlayer, !showStreamPicker, !showChangeArtwork, activeTrailer == nil else { return }
                    focusedButton = nil
                    focusedCastMemberId = castId
                }
            }
        }
        .onChange(of: focusedButton) { _, newValue in
            if newValue != nil && didApplyInitialFocus {
                lastFocusedCastMemberId = nil
            }
        }
        .onChange(of: focusedSeasonNumber) { _, newValue in
            if newValue != nil && didApplyInitialFocus {
                lastFocusedCastMemberId = nil
            }
        }
        .onChange(of: focusedCastMemberId) { _, newValue in
            if let newValue {
                lastFocusedCastMemberId = newValue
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
            await viewModel.loadSeriesDetail(id: tmdbId, context: modelContext)
            #if DEBUG
            viewModel.applyOfflineSeriesManySeasonsIfRequested()
            #endif
            if seriesImdbId == nil, let imdb = viewModel.resolvedImdbId {
                seriesImdbId = imdb
            }
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: effectivePosterPath,
                backdropPath: effectiveBackdropPath
            )
            startBackgroundEpisodePrefetch()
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
        .onChange(of: showStreamPicker) { _, isPresented in
            if !isPresented && !showPlayer && !pendingPlayerPresentation {
                restoreSeriesDetailFocus()
            }
        }
        .onChange(of: showChangeArtwork) { _, isPresented in
            if !isPresented {
                restoreFocusToButton(.more)
            }
        }
        .sheet(isPresented: $showStreamPicker, onDismiss: {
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
                subtitle: streamPickerTitle,
                mediaType: "series",
                tmdbId: tmdbId,
                backdropPath: effectiveBackdropPath ?? pendingEpisodeStillPath,
                posterPath: effectivePosterPath,
                logoPath: effectiveLogoPath,
                metadataText: resolvedMetadataItems.isEmpty ? nil : resolvedMetadataItems.joined(separator: " · "),
                contextBadgeText: (pendingEpisodeSeason != nil && pendingEpisodeNumber != nil)
                    ? "S\(pendingEpisodeSeason!) · E\(pendingEpisodeNumber!)"
                    : nil,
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
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .alert("Stream Error", isPresented: .init(
            get: { streamError != nil },
            set: { if !$0 { streamError = nil } }
        )) {
            Button("OK", role: .cancel) {}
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
        .auraZoomNavigationTransition(
            sourceID: zoomSourceID ?? AuraZoomTransitionID.homeShelf(mediaType: "series", tmdbId: tmdbId),
            in: envZoomNamespace,
            reduceMotion: reduceMotion
        )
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
        viewModel.resolveActiveEpisode(tmdbId: tmdbId)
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

        let canRewatch = viewModel.watchProgress != nil && (isResumingSameEpisode || (viewModel.watchProgress?.currentTime ?? 0) > 0)

        AuraDetailActionBar(
            playAccessibilityLabel: playAccessibilityLabel,
            resumeLabel: resumeLabel,
            resumeProgress: isResumingSameEpisode ? viewModel.watchProgress?.progress : nil,
            showRewatch: canRewatch,
            isWatched: viewModel.isWatched,
            isInWatchlist: viewModel.isInWatchlist,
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
                    title: viewModel.seriesDetail?.name ?? "",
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
                    title: viewModel.seriesDetail?.name ?? "",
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
            if !canRewatch {
                Button {
                    lastActionButton = .more
                    rewatchSeries()
                } label: {
                    Label("Restart from S1 • E1", systemImage: AuraSymbols.rewatch)
                }
            }
        }
    }

    // MARK: - Horizontal Season Selector & Episodes Shelf

    @ViewBuilder
    private var episodesSection: some View {
        let orderedSeasons = AuraSeasonDisplayOrdering.orderedSeasons(
            from: viewModel.seriesDetail?.seasons ?? []
        )

        if !orderedSeasons.isEmpty || !(viewModel.seasonDetail?.episodes?.isEmpty ?? true) {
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
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            VStack(alignment: .leading, spacing: 18) {
                Text("Cast & Crew")
                    .font(.system(size: sectionHeaderFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

                let castList = Array(viewModel.cast.prefix(20))

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 32) {
                        ForEach(Array(castList.enumerated()), id: \.element.id) { idx, member in
                            NavigationLink(
                                destination: PersonDetailView(
                                    personId: member.id,
                                    initialName: member.name,
                                    initialProfilePath: member.profilePath
                                )
                            ) {
                                CastCardView(member: member, imageSize: AuraDesignMetrics.detailCastAvatarSize, wrapInButton: false)
                                    .equatable()
                            }
                            .buttonStyle(.borderless)
                            .buttonBorderShape(.circle)
                            .focused($focusedCastMemberId, equals: member.id)
                            .accessibilityIdentifier("card-cast-\(member.id)")
                            .accessibilityLabel(member.character.map { "\(member.name) as \($0)" } ?? member.name)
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
                    .padding(.vertical, 14)
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: - Similar Series Row

    @ViewBuilder
    private var similarSeriesSection: some View {
        let similar = viewModel.similarSeries.filter { $0.id != tmdbId }
        if !similar.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text("More Like This")
                    .font(.system(size: sectionHeaderFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: AuraDesignMetrics.detailShelfCardSpacing) {
                        ForEach(Array(similar.enumerated()), id: \.element.id) { idx, item in
                            let similarZoomId = "zoom_similar_\(tmdbId)_series_\(item.id)"
                            AuraDetailShelfRecommendationCard(
                                title: item.name,
                                year: item.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                                rating: item.voteAverage,
                                genre: TMDBGenres.tvGenreNames(for: item.genreIds).first,
                                fallbackSubtitle: "TV Series",
                                backdropPath: item.backdropPath,
                                posterPath: item.posterPath,
                                cardSize: AuraDesignMetrics.detailShelfCardSize,
                                zoomSourceID: similarZoomId
                            ) {
                                SeriesDetailView(
                                    tmdbId: item.id,
                                    initialTitle: item.name,
                                    initialOverview: item.overview,
                                    initialPosterPath: item.posterPath,
                                    initialBackdropPath: item.backdropPath,
                                    initialYear: item.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                                    initialVoteAverage: item.voteAverage,
                                    zoomSourceID: similarZoomId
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
        guard let ep = activeEpisode else { return }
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

    private var streamPickerTitle: String {
        let name = resolvedTitle ?? "Series"
        if let s = pendingEpisodeSeason, let e = pendingEpisodeNumber {
            return "\(name) · S\(s):E\(e)"
        }
        return name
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
        } else {
            let s = viewModel.watchProgress?.seasonNumber ?? viewModel.selectedSeasonNumber
            let e = viewModel.watchProgress?.episodeNumber ?? 1
            fetchAndPlayEpisode(season: s, episode: e, title: nil, stillPath: nil, forcePicker: forcePicker)
        }
    }

    private func rewatchSeries() {
        if let progress = viewModel.watchProgress {
            let previousTime = progress.currentTime
            let previousCompleted = progress.isCompleted
            let previousSeason = progress.seasonNumber
            let previousEpisode = progress.episodeNumber
            progress.currentTime = 0
            progress.isCompleted = false
            progress.seasonNumber = 1
            progress.episodeNumber = 1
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
        let currentEpisodes = viewModel.seasonDetail?.episodes ?? []
        let nextEp = currentEpisodes.first(where: {
            $0.seasonNumber == season && $0.episodeNumber == episode + 1
        })

        let seriesTitle = detail?.name ?? "Series"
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
                overview: detail?.overview ?? "",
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
