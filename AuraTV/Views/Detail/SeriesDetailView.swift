import SwiftUI
import SwiftData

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

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]
    @State private var viewModel = DetailViewModel()
    @State private var detailToken = UUID()
    @State private var didTriggerAutoPlay = false
    @State private var prefetchTask: Task<Void, Never>?
    @State private var headerBlurProgress: CGFloat = 0
    @State private var detailEntered = false
    @State private var ambientGlowColor: Color? = nil

    // Streaming state
    @State private var showStreamPicker = false
    @State private var showPlayer = false
    @State private var pendingPlayerPresentation = false
    @State private var showMoreOptions = false
    @State private var showChangeArtwork = false
    @State private var availableStreams: [StremioStream] = []
    @State private var selectedStream: StremioStream?
    @State private var isLoadingStreams = false
    @State private var isLoadingMoreStreams = false
    @State private var activeStreamFetchTask: Task<Void, Never>?
    @State private var streamError: String?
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

    enum SeriesButton: Hashable {
        case play
        case rewatch
        case watched
        case artwork
        case more
    }

    enum SeasonFocusTarget: Hashable {
        case seasonMenu
        case spoilerToggle
    }

    @FocusState private var focusedButton: SeriesButton?
    @FocusState private var focusedSeasonControl: SeasonFocusTarget?
    @State private var lastActionButton: SeriesButton = .play
    @State private var restoreEpisodeToken: String? = nil
    @State private var restoreEpisodeTick: Int = 0
    @State private var lastLaunchFromEpisode: Bool = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()

                // Full-bleed dark cinema backdrop fading seamlessly into pure black (#000000)
                backdropLayer(geometry: geometry)

                // Scrollable foreground content
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 34) {
                        Color.clear
                            .frame(height: 1)
                            .background(
                                GeometryReader { scrollGeo in
                                    let minY = scrollGeo.frame(in: .named("detailScroll")).minY
                                    Color.clear
                                        .onChange(of: minY) { _, newY in
                                            let progress = min(max((-newY - 260) / 140, 0), 1)
                                            if abs(progress - headerBlurProgress) > 0.02 {
                                                headerBlurProgress = progress
                                            }
                                        }
                                }
                            )

                        // Left hero metadata column
                        VStack(alignment: .leading, spacing: 18) {
                            Spacer().frame(height: geometry.size.height * 0.13)

                            titleSection

                            metadataLine

                            technicalBadgesRow

                            overviewSection

                            currentEpisodeSubtitle

                            actionButtons
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: geometry.size.width * 0.60, minHeight: geometry.size.height * 0.66, alignment: .topLeading)
                        .padding(.leading, 80)
                        .focusSection()

                        // Full-width Episodes section with inline Season Pill Tabs
                        episodesSection
                            .focusSection()

                        // Full-width circular Cast row
                        castSection
                            .focusSection()

                        // Similar Series / More Like This row
                        similarSeriesSection
                            .focusSection()

                        Spacer().frame(height: 60)
                    }
                }
                .coordinateSpace(name: "detailScroll")
                .auraSoftScrollEdge(.vertical)

                if headerBlurProgress > 0.02 {
                    detailStickyHeaderBar
                        .opacity(headerBlurProgress)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .defaultFocus($focusedButton, .play)
        .onAppear {
            AuraNavigationMemory.shared.pushDetail(id: detailToken) { dismiss() }
            detailEntered = true
            if focusedButton == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    if focusedButton == nil {
                        focusedButton = .play
                    }
                }
            }
        }
        .onDisappear {
            AuraNavigationMemory.shared.popDetail(id: detailToken)
            prefetchTask?.cancel()
            activeStreamFetchTask?.cancel()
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
            } else if !showPlayer && !showStreamPicker && !showChangeArtwork && !showMoreOptions {
                dismiss()
            }
        }
        .onPlayPauseCommand {
            guard !showPlayer && !showStreamPicker && !showChangeArtwork && !showMoreOptions && !isLoadingStreams else { return }
            playSeries()
        }
        .task {
            await viewModel.loadSeriesDetail(id: tmdbId, context: modelContext)
            if seriesImdbId == nil, let imdb = viewModel.resolvedImdbId {
                seriesImdbId = imdb
            }
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: effectivePosterPath,
                backdropPath: effectiveBackdropPath
            )
            startBackgroundEpisodePrefetch()
            if focusedButton == nil {
                focusedButton = .play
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
               let url = TMDBService.shared.imageURL(path: artworkPath, size: "w300") {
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    focusedButton = .artwork
                }
            }
        }
        .onChange(of: showMoreOptions) { _, isPresented in
            if !isPresented && !showStreamPicker && !showChangeArtwork && !showPlayer {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    focusedButton = .more
                }
            }
        }
        .sheet(isPresented: $showStreamPicker, onDismiss: {
            if pendingPlayerPresentation {
                pendingPlayerPresentation = false
                showPlayer = true
            }
        }) {
            StreamPickerSheet(
                title: streamPickerTitle,
                streams: StreamAutoSelector.rankedCandidates(from: availableStreams, includeIncompatibleDVFallback: true),
                selectedStream: selectedStream,
                preferredQuality: preferredQuality,
                isLoadingMore: isLoadingMoreStreams || isLoadingStreams,
                onSelect: { stream in
                    activeStreamFetchTask?.cancel()
                    isLoadingMoreStreams = false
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
                    pendingPlayerPresentation = false
                    showStreamPicker = false
                }
            )
            .presentationBackground(.ultraThinMaterial)
            .preferredColorScheme(.dark)
        }
        .fullScreenCover(isPresented: $showChangeArtwork) {
            ChangeArtworkView(
                tmdbId: tmdbId,
                mediaType: "series",
                title: viewModel.seriesDetail?.name ?? "Series",
                defaultPosterPath: viewModel.seriesDetail?.posterPath,
                defaultBackdropPath: viewModel.seriesDetail?.backdropPath,
                defaultLogoPath: viewModel.logoPath
            )
        }
        .fullScreenCover(isPresented: $showPlayer) {
            PlayerView(viewModel: playerViewModel)
        }
        .confirmationDialog("Options", isPresented: $showMoreOptions, titleVisibility: .visible) {
            Button("Choose Stream Source...") {
                playSeries(forcePicker: true)
            }
            Button(viewModel.isInWatchlist ? "Remove from Watchlist" : "Add to Watchlist") {
                viewModel.toggleWatchlist(
                    tmdbId: tmdbId,
                    mediaType: "series",
                    title: viewModel.seriesDetail?.name ?? "",
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath,
                    context: modelContext
                )
            }
            Button("Change Artwork...") {
                showChangeArtwork = true
            }
            Button(viewModel.isWatched ? "Mark as Unwatched" : "Mark as Watched") {
                viewModel.toggleWatched(
                    tmdbId: tmdbId,
                    mediaType: "series",
                    title: viewModel.seriesDetail?.name ?? "",
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath,
                    context: modelContext
                )
            }
            Button("Restart from S1 • E1") {
                rewatchSeries()
            }
            Button("Cancel", role: .cancel) {}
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
    }

    // MARK: - Backdrop Layer with Vignettes

    @ViewBuilder
    private func backdropLayer(geometry: GeometryProxy) -> some View {
        let width = geometry.size.width
        let fullHeight = geometry.size.height
        let heroHeight = fullHeight * 0.84
        let backgroundStyle = settingsList.first?.backgroundStyle ?? "Soft Glow"
        ZStack(alignment: .topTrailing) {
            if let path = effectiveBackdropPath,
               let url = TMDBService.shared.imageURL(path: path, size: "w1280") {
                AuraCachedImage(
                    url: url,
                    targetSize: CGSize(width: 1440, height: 840),
                    keepPreviousWhileLoading: true,
                    crossfadeDuration: 0.28
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: width * 0.80, height: heroHeight)
                        .clipped()
                } placeholder: {
                    backdropPlaceholder(width: width * 0.80, height: heroHeight)
                }
            } else {
                backdropPlaceholder(width: width * 0.80, height: heroHeight)
            }
        }
        .frame(width: width, height: fullHeight, alignment: .topTrailing)
        .overlay {
            if let ambientGlowColor, backgroundStyle != "OLED Black" {
                RadialGradient(
                    stops: [
                        .init(color: ambientGlowColor.opacity(0.14), location: 0.0),
                        .init(color: ambientGlowColor.opacity(0.04), location: 0.46),
                        .init(color: .clear, location: 0.82)
                    ],
                    center: UnitPoint(x: 0.68, y: 0.14),
                    startRadius: 20,
                    endRadius: 680
                )
                .allowsHitTesting(false)
                .animation(AuraMotion.atmosphericTransition, value: ambientGlowColor)
            }
        }
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.88), location: 0.0),
                    .init(color: Color.black.opacity(0.42), location: 0.44),
                    .init(color: .clear, location: 0.85)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.34),
                    .init(color: Color.black.opacity(0.62), location: 0.60),
                    .init(color: Color.black, location: 0.78),
                    .init(color: Color.black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    @ViewBuilder
    private func backdropPlaceholder(width: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(Color.auraSurface)
            .frame(width: width, height: height)
    }

    // MARK: - Title Logo

    @ViewBuilder
    private var titleSection: some View {
        if let detail = viewModel.seriesDetail {
            TitleLogoView(
                title: detail.name,
                mediaType: "tv",
                tmdbId: detail.id,
                preloadedLogoPath: effectiveLogoPath,
                maxWidth: 580,
                maxHeight: 140,
                fallbackFontSize: 58,
                alignment: .leading
            )
        } else if let initialTitle, !initialTitle.isEmpty {
            TitleLogoView(
                title: initialTitle,
                mediaType: "tv",
                tmdbId: tmdbId,
                preloadedLogoPath: effectiveLogoPath,
                maxWidth: 580,
                maxHeight: 140,
                fallbackFontSize: 58,
                alignment: .leading
            )
        } else {
            ProgressView()
                .tint(.white)
        }
    }

    // MARK: - Metadata Line

    @ViewBuilder
    private var metadataLine: some View {
        if let detail = viewModel.seriesDetail {
            HStack(spacing: 10) {
                if let date = detail.firstAirDate, date.count >= 4 {
                    Text(String(date.prefix(4)))
                }

                if let cert = viewModel.certification, !cert.isEmpty {
                    Text("·")
                        .foregroundStyle(.white.opacity(0.5))
                    Text(cert)
                }

                if let numSeasons = detail.numberOfSeasons, numSeasons > 0 {
                    Text("·")
                        .foregroundStyle(.white.opacity(0.5))
                    Text("\(numSeasons) Season\(numSeasons == 1 ? "" : "s")")
                }

                let rawGenres = detail.genres?.map(\.name) ?? viewModel.addonMeta?.genres ?? []
                if !rawGenres.isEmpty {
                    Text("·")
                        .foregroundStyle(.white.opacity(0.5))
                    Text(rawGenres.prefix(2).joined(separator: ", "))
                        .lineLimit(1)
                }
                if let metaSource = viewModel.addonMetaSourceName, !metaSource.isEmpty {
                    Text(metaSource)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(AppPalette.badgeFill, in: Capsule())
                        .overlay(Capsule().stroke(AppPalette.badgeBorder, lineWidth: 1))
                }
            }
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.84))
        } else if let initialYear, !initialYear.isEmpty {
            Text(initialYear)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.84))
        }
    }

    @ViewBuilder
    private var detailStickyHeaderBar: some View {
        HStack(spacing: 18) {
            TitleLogoView(
                title: viewModel.seriesDetail?.name ?? initialTitle ?? "",
                mediaType: "tv",
                tmdbId: tmdbId,
                preloadedLogoPath: effectiveLogoPath,
                maxWidth: 260,
                maxHeight: 54,
                fallbackFontSize: 28,
                alignment: .leading
            )

            Spacer()

            HStack(spacing: 12) {
                if let year = viewModel.seriesDetail?.firstAirDate.flatMap({ $0.count >= 4 ? String($0.prefix(4)) : nil }) ?? initialYear, !year.isEmpty {
                    Text(year)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                }
                if let rating = preferredSeriesRating, rating > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.white.opacity(0.72))
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 18, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.88))
                    }
                }
            }
        }
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity)
        .frame(height: 102)
        .background(.ultraThinMaterial)
        .background(Color.black.opacity(0.45))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)
        }
    }

    // MARK: - Technical Badges + Star Rating (16pt Semibold, ~25% Larger)

    @ViewBuilder
    private var technicalBadgesRow: some View {
        TechnicalMetadataBadgeStrip(rating: preferredSeriesRating)
    }

    /// Series prioritize IMDb rating via MDBList (or addon IMDb fallback), falling back to TMDB only if unavailable.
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

    // MARK: - 3-Line Synopsis

    @ViewBuilder
    private var overviewSection: some View {
        let effectiveOverview = (viewModel.seriesDetail?.overview?.isEmpty == false)
            ? viewModel.seriesDetail?.overview
            : ((viewModel.addonMeta?.description?.isEmpty == false) ? viewModel.addonMeta?.description : initialOverview)
        if let overview = effectiveOverview, !overview.isEmpty {
            Text(overview)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.84))
                .lineLimit(3)
                .lineSpacing(5)
                .frame(maxWidth: 740, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Current Episode Subtitle ("S2 · E1 - Episode Title")

    @ViewBuilder
    private var currentEpisodeSubtitle: some View {
        if let ep = activeEpisode {
            Text("S\(ep.seasonNumber) · E\(ep.episodeNumber) — \(ep.name)")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        }
    }

    private var activeEpisode: TMDBEpisode? {
        viewModel.resolveActiveEpisode(tmdbId: tmdbId)
    }

    // MARK: - Action Buttons Row (72pt Scale + Smart Queue Label ▶ S1 · E5)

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

        let playButtonLabel: String = {
            guard let currentEp else { return "Play" }
            if isResumingSameEpisode, let rem = viewModel.watchProgress?.remainingTimeFormatted, !rem.isEmpty {
                return "S\(currentEp.seasonNumber) · E\(currentEp.episodeNumber) · \(rem)"
            }
            return "S\(currentEp.seasonNumber) · E\(currentEp.episodeNumber)"
        }()

        HStack(spacing: 16) {
            DetailPlayPillButton(
                title: playButtonLabel,
                progress: isResumingSameEpisode ? viewModel.watchProgress?.progress : nil,
                onLongPress: {
                    lastActionButton = .play
                    lastLaunchFromEpisode = false
                    playSeries(forcePicker: true)
                }
            ) {
                lastActionButton = .play
                lastLaunchFromEpisode = false
                playSeries()
            }
            .focused($focusedButton, equals: .play)

            if viewModel.watchProgress != nil && (isResumingSameEpisode || (viewModel.watchProgress?.currentTime ?? 0) > 0) {
                DetailSecondaryPillButton(title: "Rewatch", systemName: "arrow.counterclockwise") {
                    lastActionButton = .rewatch
                    lastLaunchFromEpisode = false
                    rewatchSeries()
                }
                .focused($focusedButton, equals: .rewatch)
            }

            DetailCircleGlassButton(
                systemName: viewModel.isWatched ? "checkmark.circle.fill" : "checkmark",
                isActive: viewModel.isWatched
            ) {
                lastActionButton = .watched
                viewModel.toggleWatched(
                    tmdbId: tmdbId,
                    mediaType: "series",
                    title: viewModel.seriesDetail?.name ?? "",
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath,
                    context: modelContext
                )
            }
            .focused($focusedButton, equals: .watched)

            DetailCircleGlassButton(
                systemName: "paintpalette",
                isActive: customArtwork != nil
            ) {
                lastActionButton = .artwork
                showChangeArtwork = true
            }
            .focused($focusedButton, equals: .artwork)

            DetailCircleGlassButton(systemName: "ellipsis") {
                lastActionButton = .more
                showMoreOptions = true
            }
            .focused($focusedButton, equals: .more)
        }
    }

    // MARK: - Episodes Section (32pt Bold Header + 56pt Season Picker Pill)

    @ViewBuilder
    private var episodesSection: some View {
        let seasons = viewModel.seriesDetail?.seasons?.filter { $0.seasonNumber > 0 }
            ?? viewModel.seriesDetail?.seasons
            ?? []

        if !seasons.isEmpty || !(viewModel.seasonDetail?.episodes?.isEmpty ?? true) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Episodes")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)

                    if !seasons.isEmpty || blurUnwatchedThumbnails || hideUnwatchedDescriptions {
                        HStack(spacing: 14) {
                            if !seasons.isEmpty {
                                let selectedSeason = seasons.first(where: { $0.seasonNumber == viewModel.selectedSeasonNumber }) ?? seasons.first
                                let selectedSeasonLabel = {
                                    if let selectedSeason {
                                        return selectedSeason.name.isEmpty ? "Season \(selectedSeason.seasonNumber)" : selectedSeason.name
                                    }
                                    return "Season \(viewModel.selectedSeasonNumber)"
                                }()
                                let menuFocused = focusedSeasonControl == .seasonMenu

                                Menu {
                                    ForEach(seasons) { season in
                                        let seasonTitle = season.name.isEmpty ? "Season \(season.seasonNumber)" : season.name
                                        let isSelected = season.seasonNumber == viewModel.selectedSeasonNumber
                                        Button {
                                            guard season.seasonNumber != viewModel.selectedSeasonNumber else { return }
                                            Task {
                                                await viewModel.loadSeasonDetail(
                                                    seriesId: tmdbId,
                                                    seasonNumber: season.seasonNumber
                                                )
                                            }
                                        } label: {
                                            if isSelected {
                                                Label(seasonTitle, systemImage: "checkmark")
                                            } else {
                                                Text(seasonTitle)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(selectedSeasonLabel)
                                            .font(.system(size: 21, weight: .semibold))
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.system(size: 15, weight: .bold))
                                    }
                                    .foregroundStyle(menuFocused ? .black : .white)
                                    .padding(.horizontal, 22)
                                    .frame(height: 52)
                                    .background {
                                        Capsule()
                                            .fill(menuFocused ? AnyShapeStyle(Color.white) : AnyShapeStyle(.ultraThinMaterial))
                                            .environment(\.colorScheme, .dark)
                                            .overlay {
                                                if !menuFocused {
                                                    Capsule().fill(Color.auraDarkGlassTint)
                                                }
                                            }
                                    }
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(menuFocused ? 1.0 : 0.18), lineWidth: menuFocused ? 2 : 1)
                                    )
                                    .scaleEffect(menuFocused ? 1.05 : 1.0)
                                    .animation(AuraMotion.quickSpring, value: menuFocused)
                                }
                                .buttonStyle(AuraButtonStyle())
                                .focusEffectDisabled()
                                .focused($focusedSeasonControl, equals: .seasonMenu)
                            }

                            Spacer(minLength: 0)

                            if blurUnwatchedThumbnails || hideUnwatchedDescriptions {
                                let spoilerFocused = focusedSeasonControl == .spoilerToggle
                                Button {
                                    viewModel.showAllSpoilers.toggle()
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: viewModel.showAllSpoilers ? "eye.fill" : "eye.slash.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                        Text(viewModel.showAllSpoilers ? "Hide Spoilers" : "Reveal Spoilers")
                                            .font(.system(size: 24, weight: .semibold))
                                    }
                                    .foregroundStyle(spoilerFocused ? .black : .white.opacity(0.92))
                                    .padding(.horizontal, 22)
                                    .frame(height: 52)
                                    .background {
                                        Capsule()
                                            .fill(spoilerFocused ? AnyShapeStyle(Color.white) : AnyShapeStyle(.ultraThinMaterial))
                                            .environment(\.colorScheme, .dark)
                                            .overlay {
                                                if !spoilerFocused {
                                                    Capsule().fill(Color.auraDarkGlassTint)
                                                }
                                            }
                                    }
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(spoilerFocused ? 1.0 : 0.18), lineWidth: spoilerFocused ? 2 : 1)
                                    )
                                    .scaleEffect(spoilerFocused ? 1.05 : 1.0)
                                    .animation(AuraMotion.quickSpring, value: spoilerFocused)
                                }
                                .buttonStyle(AuraButtonStyle())
                                .focusEffectDisabled()
                                .focused($focusedSeasonControl, equals: .spoilerToggle)
                            }
                        }
                        .focusSection()
                    }
                }
                .padding(.horizontal, 80)

                if let episodes = viewModel.seasonDetail?.episodes, !episodes.isEmpty {
                    let episodeURLs = episodes.compactMap { TMDBService.shared.imageURL(path: $0.stillPath, size: "w780") }
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 32) {
                            ForEach(Array(episodes.enumerated()), id: \.element.id) { idx, episode in
                                EpisodeCardView(
                                    episode: episode,
                                    isWatched: viewModel.isEpisodeWatched(
                                        tmdbId: tmdbId,
                                        season: episode.seasonNumber,
                                        episode: episode.episodeNumber
                                    ),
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
                                        urls: episodeURLs,
                                        currentIndex: idx,
                                        lookahead: 6,
                                        targetSize: CGSize(width: 400, height: 225)
                                    )
                                }
                            }
                        }
                        .id("season_row_\(viewModel.selectedSeasonNumber)")
                        .padding(.horizontal, 80)
                        .padding(.vertical, 14)
                    }
                    .scrollClipDisabled()
                    .auraSoftScrollEdge(.horizontal)
                    .focusSection()
                    .animation(.easeInOut(duration: 0.22), value: viewModel.selectedSeasonNumber)
                }
            }
        }
    }

    // MARK: - Cast Section (32pt Bold Header + 150x150 Circular Portraits)

    @ViewBuilder
    private var castSection: some View {
        if !viewModel.cast.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text("Cast")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 80)

                let castList = Array(viewModel.cast.prefix(20))
                let castURLs: [URL] = castList.compactMap {
                    TMDBService.shared.imageURL(path: $0.profilePath, size: "w342")
                }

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
                                CastCardView(member: member, imageSize: 150, wrapInButton: false)
                                    .equatable()
                            }
                            .buttonStyle(.borderless)
                            .onAppear {
                                AuraImageCache.shared.prefetchWindow(
                                    urls: castURLs,
                                    currentIndex: idx,
                                    lookahead: 6,
                                    targetSize: CGSize(width: 150, height: 150)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 12)
                }
                .scrollClipDisabled()
                .auraSoftScrollEdge(.horizontal)
            }
        }
    }

    // MARK: - Similar Series Row

    @ViewBuilder
    private var similarSeriesSection: some View {
        let similar = viewModel.similarSeries.filter { $0.id != tmdbId }
        if !similar.isEmpty {
            let urls: [URL] = similar.compactMap {
                TMDBService.shared.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
            }
            VStack(alignment: .leading, spacing: 18) {
                Text("More Like This")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 80)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 32) {
                        ForEach(Array(similar.enumerated()), id: \.element.id) { idx, item in
                            SeriesCardView(
                                series: item,
                                cardWidth: 400
                            )
                            .equatable()
                            .onAppear {
                                AuraImageCache.shared.prefetchWindow(
                                    urls: urls,
                                    currentIndex: idx,
                                    lookahead: 6,
                                    targetSize: CGSize(width: 400, height: 225)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 14)
                }
                .scrollClipDisabled()
                .auraSoftScrollEdge(.horizontal)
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
            let streams = await Task.detached(priority: .utility) { [tmdbId] in
                await AIOStreamsService.shared.prefetchStreamsForEpisode(
                    tmdbId: tmdbId,
                    season: seasonNum,
                    episode: episodeNum,
                    preferredQuality: quality,
                    preferredProvider: provider
                )
            }.value
            if !Task.isCancelled && availableStreams.isEmpty && !streams.isEmpty {
                availableStreams = streams
            }
        }
    }

    private var streamPickerTitle: String {
        let name = viewModel.seriesDetail?.name ?? "Series"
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
            progress.currentTime = 0
            progress.isCompleted = false
            progress.seasonNumber = 1
            progress.episodeNumber = 1
            try? modelContext.save()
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

    private func restoreSeriesDetailFocus() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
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
                    showStreamPicker = false
                    streamError = "No playable streams found for S\(season):E\(episode)."
                }
            } catch is CancellationError {
                isLoadingStreams = false
                isLoadingMoreStreams = false
            } catch {
                isLoadingStreams = false
                isLoadingMoreStreams = false
                if forcePicker {
                    showStreamPicker = false
                }
                streamError = error.localizedDescription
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
