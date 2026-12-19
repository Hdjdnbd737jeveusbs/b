import SwiftUI
import SwiftData
import os

// MARK: - Movie Detail View (Full-Bleed Backdrop + TMDB Logo + Action Pill Bar)

struct MovieDetailView: View {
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

    // Streaming & Subtitles state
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
    @State private var movieImdbId: String?
    @State private var recommendedMovieTarget: TMDBMovie?

    private var customArtwork: CustomArtwork? {
        let key = CustomArtwork.makeKey(tmdbId: tmdbId, mediaType: "movie")
        return artworkOverrides.first { $0.key == key }
    }

    private var effectivePosterPath: String? {
        customArtwork?.customPosterPath ?? viewModel.movieDetail?.posterPath ?? initialPosterPath
    }

    private var effectiveBackdropPath: String? {
        customArtwork?.customBackdropPath ?? viewModel.movieDetail?.backdropPath ?? initialBackdropPath ?? effectivePosterPath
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

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
    }

    private var effectiveResumeTime: Double {
        let settings = settingsList.first
        return ExternalPlayerService.adjustedResumeTime(
            rawTime: viewModel.watchProgress?.currentTime ?? 0,
            behavior: settings?.resumePlaybackBehavior ?? "Ask",
            rewindSeconds: settings?.rewindOnResumeSeconds ?? 5
        )
    }

    private static var initialDetailFocusFromArguments: AuraDetailFocusButton {
        AuraDetailFocusButton.initialButtonFromLaunchArguments ?? .play
    }

    @FocusState private var focusedButton: AuraDetailFocusButton?
    @FocusState private var focusedCastMemberId: Int?
    @State private var lastActionButton: AuraDetailFocusButton = .play
    @State private var lastFocusedCastMemberId: Int?
    @State private var didApplyInitialFocus: Bool = false

    private var resolvedTitle: String? {
        viewModel.movieDetail?.title ?? initialTitle
    }

    private var resolvedYear: String? {
        viewModel.movieDetail?.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } ?? initialYear
    }

    private var resolvedMetadataItems: [String] {
        guard let detail = viewModel.movieDetail else { return [] }
        let year = detail.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let runtime = detail.runtime.flatMap { $0 > 0 ? formatRuntime($0) : nil }
        let rawGenres = detail.genres?.map(\.name) ?? viewModel.addonMeta?.genres ?? []
        let joinedGenres = rawGenres.prefix(2).joined(separator: ", ")
        let genres = joinedGenres.isEmpty ? nil : joinedGenres
        return [year, runtime, genres].compactMap { $0 }
    }

    private var resolvedOverview: String? {
        if let overview = viewModel.movieDetail?.overview, !overview.isEmpty {
            return overview
        }
        if let addonOverview = viewModel.addonMeta?.description, !addonOverview.isEmpty {
            return addonOverview
        }
        return initialOverview
    }

    @ViewBuilder
    private var detailShellView: some View {
        AuraMediaDetailShell(
            title: resolvedTitle ?? "Movie",
            mediaType: "movie",
            tmdbId: tmdbId,
            logoPath: effectiveLogoPath,
            yearText: resolvedYear,
            rating: preferredMovieRating?.value,
            ratingScale: preferredMovieRating?.scale ?? .ten,
            backdropPath: effectiveBackdropPath,
            posterPath: effectivePosterPath,
            ambientGlowColor: ambientGlowColor,
            backgroundStyle: backgroundStyle,
            detailEntered: detailEntered,
            reduceMotion: reduceMotion,
            heroLayoutStyle: .fullViewportBottomAnchored
        ) {
            VStack(alignment: .leading, spacing: 18) {
                AuraDetailHeroIdentityBlock(
                    title: resolvedTitle,
                    tmdbMediaType: "movie",
                    tmdbId: viewModel.movieDetail?.id ?? tmdbId,
                    logoPath: effectiveLogoPath,
                    metadataItems: resolvedMetadataItems,
                    fallbackYear: initialYear,
                    addonMetaSourceName: viewModel.addonMetaSourceName,
                    preferredRating: preferredMovieRating?.value,
                    preferredRatingScale: preferredMovieRating?.scale ?? .ten
                )

                actionButtons
                    .padding(.top, 4)
            }
        } sectionsContent: {
            let isReduceMotion = reduceMotion

            similarMoviesSection
                .focusSection()
                .scrollTransition(.interactive, axis: .vertical) { content, phase in
                    content
                        .opacity(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.80))
                        .scaleEffect(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.985))
                }

            castSection
                .focusSection()
                .scrollTransition(.interactive, axis: .vertical) { content, phase in
                    content
                        .opacity(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.80))
                        .scaleEffect(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.985))
                }

            collectionSection
                .focusSection()
                .scrollTransition(.interactive, axis: .vertical) { content, phase in
                    content
                        .opacity(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.80))
                        .scaleEffect(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.985))
                }

            AuraDetailSynopsisSection(overview: resolvedOverview)
        }
        .defaultFocus(
            $focusedButton,
            (didApplyInitialFocus || lastFocusedCastMemberId != nil) ? nil : Self.initialDetailFocusFromArguments
        )
    }

    @ViewBuilder
    private var detailWithLifecycle: some View {
        detailShellView
            .onAppear {
                AuraNavigationMemory.shared.pushDetail(id: detailToken) { dismiss() }
                if reduceMotion {
                    detailEntered = true
                } else {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                        detailEntered = true
                    }
                }
                if !didApplyInitialFocus, let initial = AuraDetailFocusButton.initialButtonFromLaunchArguments {
                    didApplyInitialFocus = true
                    if focusedButton == nil {
                        focusedButton = initial
                    }
                } else if let castId = lastFocusedCastMemberId {
                    didApplyInitialFocus = true
                    restoreCastFocusAfterNavigationPop(castId: castId)
                }
            }
            .onChange(of: focusedButton) { _, newValue in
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
                    collectionParts: viewModel.collectionParts
                )
            }
            .onExitCommand {
                if isLoadingStreams {
                    activeStreamFetchTask?.cancel()
                    isLoadingStreams = false
                    isLoadingMoreStreams = false
                    DispatchQueue.main.async {
                        focusedButton = lastActionButton
                    }
                } else if streamError != nil {
                    streamError = nil
                    DispatchQueue.main.async {
                        focusedButton = lastActionButton
                    }
                } else if !showPlayer && !showStreamPicker && !showChangeArtwork {
                    dismiss()
                }
            }
            .task(id: effectiveBackdropPath ?? effectivePosterPath) {
                if let artworkPath = effectiveBackdropPath ?? effectivePosterPath,
                   let url = AuraArtworkURLBuilder.primaryURL(path: artworkPath, role: .detailBackdrop) {
                    ambientGlowColor = await AuraImageCache.shared.extractGlowColor(for: url)
                }
            }
            .task {
                let quality = preferredQuality
                prefetchTask?.cancel()
                prefetchTask = Task { @MainActor in
                    let streams = await AIOStreamsService.shared.prefetchStreamsForMovie(
                        tmdbId: tmdbId,
                        preferredQuality: quality
                    )
                    if !Task.isCancelled && availableStreams.isEmpty && !streams.isEmpty {
                        availableStreams = streams
                    }
                }

                await viewModel.loadMovieDetail(id: tmdbId, context: modelContext)
                if movieImdbId == nil, let imdb = viewModel.resolvedImdbId {
                    movieImdbId = imdb
                }
                AppThemeCoordinator.shared.updateFocusedArtwork(
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath
                )
                #if DEBUG
                if AuraDetailFocusButton.launchFocusArgument == "cast", let firstCast = viewModel.cast.first {
                    await Task.yield()
                    focusedCastMemberId = firstCast.id
                } else if !didApplyInitialFocus && focusedButton == nil && focusedCastMemberId == nil && lastFocusedCastMemberId == nil {
                    didApplyInitialFocus = true
                    focusedButton = Self.initialDetailFocusFromArguments
                }
                #else
                if !didApplyInitialFocus && focusedButton == nil && focusedCastMemberId == nil && lastFocusedCastMemberId == nil {
                    didApplyInitialFocus = true
                    focusedButton = Self.initialDetailFocusFromArguments
                }
                #endif
                if forceStreamPickerOnAppear && !didTriggerAutoPlay {
                    didTriggerAutoPlay = true
                    playMovie(forcePicker: true)
                } else if autoPlayOnAppear && !didTriggerAutoPlay {
                    didTriggerAutoPlay = true
                    playMovie(forcePicker: false)
                }
            }
            .onChange(of: showPlayer) { _, isPresented in
                if !isPresented {
                    viewModel.loadWatchProgress(tmdbId: tmdbId, mediaType: "movie", context: modelContext)
                    restoreFocusAfterPresentationDismiss(target: lastActionButton)
                }
            }
            .onChange(of: showStreamPicker) { _, isPresented in
                if !isPresented && !showPlayer && !pendingPlayerPresentation {
                    restoreFocusAfterPresentationDismiss(target: lastActionButton)
                }
            }
            .onChange(of: showChangeArtwork) { _, isPresented in
                if !isPresented {
                    restoreFocusAfterPresentationDismiss(target: .more)
                }
            }
    }

    var body: some View {
        detailWithLifecycle
            .fullScreenCover(isPresented: $showStreamPicker, onDismiss: {
                if pendingPlayerPresentation {
                    pendingPlayerPresentation = false
                    showPlayer = true
                } else {
                    restoreFocusAfterPresentationDismiss(target: lastActionButton)
                }
            }) {
                StreamPickerSheet(
                    title: resolvedTitle ?? "Movie",
                    streams: StreamAutoSelector.rankedCandidates(from: availableStreams, includeIncompatibleDVFallback: true),
                    selectedStream: selectedStream,
                    isLoadingMore: isLoadingMoreStreams || isLoadingStreams,
                    mediaType: "movie",
                    tmdbId: tmdbId,
                    backdropPath: effectiveBackdropPath,
                    posterPath: effectivePosterPath,
                    logoPath: effectiveLogoPath,
                    metadataText: resolvedMetadataItems.isEmpty ? nil : resolvedMetadataItems.joined(separator: " · "),
                    errorMessage: streamPickerError,
                    onRetry: {
                        playMovie(forcePicker: true)
                    },
                    onSelect: { stream in
                        activeStreamFetchTask?.cancel()
                        isLoadingMoreStreams = false
                        streamPickerError = nil
                        selectedStream = stream
                        if let urlString = stream.url, let url = URL(string: urlString) {
                            startPlayback(url: url, stream: stream, resumeFrom: effectiveResumeTime)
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
            }
            .fullScreenCover(isPresented: $showChangeArtwork, onDismiss: {
                restoreFocusAfterPresentationDismiss(target: .more)
            }) {
                ChangeArtworkView(
                    tmdbId: tmdbId,
                    mediaType: "movie",
                    title: resolvedTitle ?? "Movie",
                    defaultPosterPath: viewModel.movieDetail?.posterPath ?? initialPosterPath,
                    defaultBackdropPath: viewModel.movieDetail?.backdropPath ?? initialBackdropPath,
                    defaultLogoPath: viewModel.logoPath ?? initialLogoPath
                )
                .preferredColorScheme(.dark)
            }
            .fullScreenCover(isPresented: $showPlayer, onDismiss: {
                restoreFocusAfterPresentationDismiss(target: lastActionButton)
            }) {
                PlayerView(viewModel: playerViewModel)
            }
            .fullScreenCover(item: $activeTrailer, onDismiss: {
                restoreFocusAfterPresentationDismiss(target: .more)
            }) { trailer in
                AuraTrailerModalView(trailer: trailer)
            }
            .navigationDestination(item: $recommendedMovieTarget) { target in
                MovieDetailView(
                    tmdbId: target.id,
                    initialTitle: target.title,
                    initialOverview: target.overview,
                    initialPosterPath: target.posterPath,
                    initialBackdropPath: target.backdropPath,
                    initialYear: target.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                    initialVoteAverage: target.voteAverage
                )
            }
            .alert("Stream Error", isPresented: .init(
                get: { streamError != nil },
                set: { if !$0 { streamError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(streamError ?? "Unknown error")
            }
            .onChange(of: streamError) { oldValue, newValue in
                if oldValue != nil && newValue == nil {
                    restoreFocusAfterPresentationDismiss(target: lastActionButton)
                }
            }
            .alert("Trailer Unavailable", isPresented: .init(
                get: { trailerUnavailableMessage != nil },
                set: { if !$0 { trailerUnavailableMessage = nil } }
            )) {
                Button("OK", role: .cancel) {
                    restoreFocusAfterPresentationDismiss(target: .more)
                }
            } message: {
                Text(trailerUnavailableMessage ?? "No playable trailer was found for this title.")
            }
            .auraZoomNavigationTransition(
                sourceID: zoomSourceID ?? AuraZoomTransitionID.homeShelf(mediaType: "movie", tmdbId: tmdbId),
                in: envZoomNamespace,
                reduceMotion: reduceMotion
            )
    }

    private var preferredMovieRating: AuraResolvedRating? {
        if let letterboxd = viewModel.mdblistRatings?.letterboxd, letterboxd > 0 {
            return AuraResolvedRating(value: letterboxd, scale: .five)
        }
        if let imdb = viewModel.mdblistRatings?.imdb, imdb > 0 {
            return AuraResolvedRating(value: imdb, scale: .ten)
        }
        if let addonStr = viewModel.addonMeta?.imdbRating?.trimmingCharacters(in: .whitespacesAndNewlines),
           let addonImdb = Double(addonStr), addonImdb > 0 {
            return AuraResolvedRating(value: addonImdb, scale: .ten)
        }
        if let vote = viewModel.movieDetail?.voteAverage ?? initialVoteAverage, vote > 0 {
            return AuraResolvedRating(value: vote, scale: .ten)
        }
        return nil
    }

    // MARK: - Unified Detail Action Bar

    @ViewBuilder
    private var actionButtons: some View {
        let hasProgress = viewModel.watchProgress.map { $0.progress > 0 && $0.progress < 0.90 && !$0.isCompleted } ?? false
        let remainingLabel = (viewModel.watchProgress?.remainingTimeFormatted.isEmpty == false)
            ? viewModel.watchProgress!.remainingTimeFormatted
            : "Resume"

        AuraDetailActionBar(
            playAccessibilityLabel: hasProgress ? "Resume, \(remainingLabel)" : "Play",
            resumeLabel: remainingLabel,
            resumeProgress: hasProgress ? viewModel.watchProgress?.progress : nil,
            showRewatch: hasProgress || ((viewModel.watchProgress?.currentTime ?? 0) > 0),
            isWatched: viewModel.isWatched,
            isInWatchlist: viewModel.isInWatchlist,
            focusedButton: $focusedButton,
            onPlay: { forcePicker in
                playMovie(forcePicker: forcePicker)
            },
            onRewatch: {
                rewatchMovie()
            },
            onToggleWatched: {
                viewModel.toggleWatched(
                    tmdbId: tmdbId,
                    mediaType: "movie",
                    title: viewModel.movieDetail?.title ?? "",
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
                    mediaType: "movie",
                    title: viewModel.movieDetail?.title ?? "",
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath,
                    context: modelContext
                )
            },
            onWatchTrailer: {
                launchMovieTrailer()
            },
            onFocusRecorded: { btn in
                lastActionButton = btn
            }
        ) {
            EmptyView()
        }
    }

    // MARK: - Cast Section (32pt Bold Header + 150x150 Circular Portraits)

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

    // MARK: - Franchise / Collection Section

    @ViewBuilder
    private var collectionSection: some View {
        let parts = viewModel.collectionParts
        let collectionTitle = (viewModel.collectionName?.isEmpty == false)
            ? viewModel.collectionName!
            : (viewModel.movieDetail?.belongsToCollection?.name ?? "")

        if parts.count > 1, !collectionTitle.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text("Part of \(collectionTitle)")
                    .font(.system(size: sectionHeaderFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 80)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: AuraDesignMetrics.detailShelfCardSpacing) {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { idx, part in
                            let partZoomId = "zoom_collection_\(tmdbId)_movie_\(part.id)"
                            let resolvedPartRating = MDBListService.shared.cachedMovieRating(
                                tmdbId: part.id,
                                fallbackVoteAverage: part.voteAverage
                            )
                            AuraDetailShelfRecommendationCard(
                                title: part.title,
                                year: part.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                                rating: resolvedPartRating?.value,
                                ratingScale: resolvedPartRating?.scale ?? .ten,
                                genre: nil,
                                fallbackSubtitle: part.id == tmdbId ? "Current" : "Movie",
                                backdropPath: part.backdropPath,
                                posterPath: part.posterPath,
                                badgeText: part.id == tmdbId ? "This Film" : nil,
                                cardSize: AuraDesignMetrics.detailShelfCardSize,
                                isCurrentTitle: part.id == tmdbId,
                                accessibilityId: "card-collection-movie-\(part.id)",
                                zoomSourceID: partZoomId
                            ) {
                                MovieDetailView(
                                    tmdbId: part.id,
                                    initialTitle: part.title,
                                    initialOverview: part.overview,
                                    initialPosterPath: part.posterPath,
                                    initialBackdropPath: part.backdropPath,
                                    initialYear: part.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                                    initialVoteAverage: part.voteAverage,
                                    zoomSourceID: partZoomId
                                )
                            }
                            .onAppear {
                                AuraImageCache.shared.prefetchWindow(
                                    items: parts,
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

    // MARK: - Similar Movies Row

    @ViewBuilder
    private var similarMoviesSection: some View {
        let collectionIds = Set(viewModel.collectionParts.map(\.id))
        let similar = viewModel.similarMovies.filter { $0.id != tmdbId && !collectionIds.contains($0.id) }
        if !similar.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text("More Like This")
                    .font(.system(size: sectionHeaderFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: AuraDesignMetrics.detailShelfCardSpacing) {
                        ForEach(Array(similar.enumerated()), id: \.element.id) { idx, item in
                            let similarZoomId = "zoom_similar_\(tmdbId)_movie_\(item.id)"
                            let resolvedSimilarRating = MDBListService.shared.cachedMovieRating(
                                tmdbId: item.id,
                                fallbackVoteAverage: item.voteAverage
                            )
                            AuraDetailShelfRecommendationCard(
                                title: item.title,
                                year: item.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                                rating: resolvedSimilarRating?.value,
                                ratingScale: resolvedSimilarRating?.scale ?? .ten,
                                genre: TMDBGenres.movieGenreNames(for: item.genreIds).first,
                                fallbackSubtitle: "Movie",
                                backdropPath: item.backdropPath,
                                posterPath: item.posterPath,
                                cardSize: AuraDesignMetrics.detailShelfCardSize,
                                accessibilityId: idx == 0 ? "detail-first-similar-card" : "card-similar-movie-\(item.id)",
                                zoomSourceID: similarZoomId
                            ) {
                                MovieDetailView(
                                    tmdbId: item.id,
                                    initialTitle: item.title,
                                    initialOverview: item.overview,
                                    initialPosterPath: item.posterPath,
                                    initialBackdropPath: item.backdropPath,
                                    initialYear: item.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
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

    // MARK: - Helpers & Playback

    private func restoreFocusAfterPresentationDismiss(target: AuraDetailFocusButton) {
        focusRestoreTask?.cancel()
        focusRestoreTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, !showPlayer, !showStreamPicker, !showChangeArtwork, activeTrailer == nil else { return }
            focusedButton = target
        }
    }

    private func restoreCastFocusAfterNavigationPop(castId: Int) {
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

    private func launchMovieTrailer() {
        let title = resolvedTitle ?? "Trailer"
        Task { @MainActor in
            let trailer = await TrailerPreviewService.shared.fetchTrailer(mediaType: "movie", tmdbId: tmdbId)
            if let streamURL = trailer?.playableStreamURL {
                activeTrailer = AuraPlayableTrailer(title: trailer?.videoName ?? title, streamURL: streamURL)
            } else {
                trailerUnavailableMessage = "No playable trailer was found for \(title)."
            }
        }
    }

    private func formatRuntime(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 && mins > 0 {
            return "\(hours)h \(mins)m"
        } else if hours > 0 {
            return "\(hours)h"
        } else {
            return "\(mins)m"
        }
    }

    private func playMovie(forcePicker: Bool = false) {
        let externalName = settingsList.first?.externalPlayer ?? "Built-in AetherEngine"
        let detail = viewModel.movieDetail
        let movieTitle = detail?.title ?? initialTitle ?? "Movie"

        if !forcePicker && (autoPlayBestStreamEnabled || playAtOnceEnabled) && externalName == "Built-in AetherEngine" {
            activeStreamFetchTask?.cancel()
            isLoadingStreams = false
            isLoadingMoreStreams = false
            streamError = nil

            let playerVM = PlayerViewModel()
            playerVM.loadSubtitleSettingsFromPreferences(context: modelContext)
            let releaseYear = detail?.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } ?? initialYear
            let genresSummary = (detail?.genres?.prefix(2).map(\.name).joined(separator: ", "))
            playerVM.configureForBackgroundResolution(
                title: movieTitle,
                overview: detail?.overview ?? initialOverview ?? "",
                backdropPath: effectiveBackdropPath,
                posterPath: effectivePosterPath,
                logoPath: effectiveLogoPath,
                tmdbId: tmdbId,
                mediaType: "movie",
                resumeFrom: effectiveResumeTime,
                imdbId: movieImdbId ?? viewModel.resolvedImdbId ?? "",
                prefetchedStreams: availableStreams,
                onSelectRecommendedMovie: { selectedMovie in
                    showPlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        recommendedMovieTarget = selectedMovie
                    }
                },
                cast: viewModel.cast,
                releaseYear: releaseYear,
                runtimeMinutes: detail?.runtime,
                genresSummary: (genresSummary?.isEmpty == false ? genresSummary : nil)
            )
            playerViewModel = playerVM
            showPlayer = true
            playerVM.beginBackgroundStreamResolution(context: modelContext)
            return
        }

        #if DEBUG
        if forcePicker && ProcessInfo.processInfo.arguments.contains("-previewStreams") {
            activeStreamFetchTask?.cancel()
            isLoadingStreams = false
            isLoadingMoreStreams = false
            streamError = nil
            streamPickerError = nil
            availableStreams = ScreenshotPreviewStoreFactory.samplePreviewStreams
            selectedStream = availableStreams.first
            showStreamPicker = true
            return
        }
        #endif

        activeStreamFetchTask?.cancel()
        activeStreamFetchTask = Task {
            let opensPickerImmediately = forcePicker || !playAtOnceEnabled
            isLoadingStreams = !opensPickerImmediately
            isLoadingMoreStreams = true
            streamError = nil
            streamPickerError = nil
            availableStreams = []

            if opensPickerImmediately {
                showStreamPicker = true
            }

            var didOpenOrLaunch = opensPickerImmediately
            do {
                if movieImdbId == nil {
                    let ext = try? await TMDBService.shared.fetchMovieExternalIds(id: tmdbId)
                    movieImdbId = ext?.imdbId
                }
                let streams = try await AIOStreamsService.shared.fetchStreamsProgressiveForMovie(
                    tmdbId: tmdbId,
                    preferredQuality: preferredQuality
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
                    if !forcePicker && (playAtOnceEnabled || (!stillLoading && partialStreams.count == 1)),
                       let url = URL(string: best.url ?? "") {
                        didOpenOrLaunch = true
                        activeStreamFetchTask?.cancel()
                        startPlayback(url: url, stream: best, resumeFrom: effectiveResumeTime)
                    } else if !forcePicker && playAtOnceEnabled {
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
                    if !forcePicker && (playAtOnceEnabled || streams.count == 1),
                       let chosen = best,
                       let url = URL(string: chosen.url ?? "") {
                        startPlayback(url: url, stream: chosen, resumeFrom: effectiveResumeTime)
                    } else if streams.isEmpty {
                        streamError = "No playable streams found for \(movieTitle)."
                    } else {
                        showStreamPicker = true
                    }
                } else if opensPickerImmediately && streams.isEmpty {
                    streamPickerError = nil
                }
            } catch {
                isLoadingStreams = false
                isLoadingMoreStreams = false
                guard !DetailViewModel.isCancellationError(error), !Task.isCancelled else { return }
                if opensPickerImmediately || showStreamPicker {
                    streamPickerError = error.localizedDescription
                } else {
                    streamError = error.localizedDescription
                }
            }
        }
    }

    private func rewatchMovie() {
        if let progress = viewModel.watchProgress {
            let previousTime = progress.currentTime
            let previousCompleted = progress.isCompleted
            progress.currentTime = 0
            progress.isCompleted = false
            do {
                try modelContext.save()
            } catch {
                progress.currentTime = previousTime
                progress.isCompleted = previousCompleted
                Logger(subsystem: "com.auratv.AuraTV", category: "Persistence")
                    .error("Failed to reset movie watch progress for rewatch: \(error.localizedDescription, privacy: .public)")
            }
        }
        playMovie()
    }

    private func startPlayback(url: URL, stream: StremioStream? = nil, resumeFrom: Double = 0) {
        let detail = viewModel.movieDetail
        let movieTitle = detail?.title ?? initialTitle ?? "Movie"
        let externalName = settingsList.first?.externalPlayer ?? "Built-in AetherEngine"

        ExternalPlayerService.openExternalPlayerIfConfigured(
            playerName: externalName,
            streamURL: url,
            title: movieTitle
        ) { openedExternally in
            if openedExternally {
                showStreamPicker = false
                return
            }

            let playerVM = PlayerViewModel()
            let releaseYear = detail?.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } ?? initialYear
            let genresSummary = (detail?.genres?.prefix(2).map(\.name).joined(separator: ", "))
            playerVM.configure(
                url: url,
                title: movieTitle,
                overview: detail?.overview ?? "",
                backdropPath: effectiveBackdropPath,
                posterPath: effectivePosterPath,
                logoPath: effectiveLogoPath,
                tmdbId: tmdbId,
                mediaType: "movie",
                resumeFrom: resumeFrom,
                imdbId: movieImdbId ?? "",
                availableStreams: availableStreams,
                selectedStream: stream ?? selectedStream,
                onSelectRecommendedMovie: { selectedMovie in
                    showPlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        recommendedMovieTarget = selectedMovie
                    }
                },
                cast: viewModel.cast,
                releaseYear: releaseYear,
                runtimeMinutes: detail?.runtime,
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
