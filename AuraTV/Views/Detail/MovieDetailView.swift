import SwiftUI
import SwiftData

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
    @ScaledMetric(relativeTo: .body) private var overviewFontSize: CGFloat = 22
    @ScaledMetric(relativeTo: .title3) private var sectionHeaderFontSize: CGFloat = 26

    // Streaming & Subtitles state
    @State private var showStreamPicker = false
    @State private var showPlayer = false
    @State private var pendingPlayerPresentation = false
    @State private var showChangeArtwork = false
    @State private var availableStreams: [StremioStream] = []
    @State private var selectedStream: StremioStream?
    @State private var isLoadingStreams = false
    @State private var isLoadingMoreStreams = false
    @State private var activeStreamFetchTask: Task<Void, Never>?
    @State private var streamError: String?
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

    enum DetailButton: Hashable {
        case play
        case rewatch
        case watched
        case artwork
        case more
    }

    private static var detailFocusArgument: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-detailFocus"), args.indices.contains(idx + 1) {
            return args[idx + 1].lowercased()
        }
        #endif
        return nil
    }

    private static var initialDetailFocusFromArguments: DetailButton {
        #if DEBUG
        switch detailFocusArgument {
        case "rewatch": return .rewatch
        case "watched": return .watched
        case "artwork": return .artwork
        case "more": return .more
        default: break
        }
        #endif
        return .play
    }

    @FocusState private var focusedButton: DetailButton?
    @FocusState private var focusedCastMemberId: Int?
    @State private var lastActionButton: DetailButton = .play

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()

                // Full-bleed dark cinema backdrop fading seamlessly into pure black (#000000)
                backdropLayer(geometry: geometry)

                // Scrollable foreground content
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0) {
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

                        // Left hero metadata column (aligned at leading: 80pt)
                        VStack(alignment: .leading, spacing: 18) {
                            Spacer().frame(height: 120)

                            titleSection

                            metadataLine

                            technicalBadgesRow

                            overviewSection

                            actionButtons
                                .padding(.top, 8)
                        }
                        .frame(maxWidth: geometry.size.width * 0.60, minHeight: geometry.size.height * 0.85, alignment: .topLeading)
                        .padding(.leading, 80)
                        .focusSection()

                        // Cast section pinned near bottom of initial viewport
                        castSection
                            .padding(.top, 16)
                            .focusSection()

                        collectionSection
                            .padding(.top, 26)
                            .focusSection()

                        similarMoviesSection
                            .padding(.top, 26)
                            .focusSection()

                        Spacer().frame(height: 60)
                    }
                }
                .coordinateSpace(name: "detailScroll")

                if headerBlurProgress > 0.02 {
                    detailStickyHeaderBar
                        .opacity(headerBlurProgress)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .scaleEffect(detailEntered ? 1.0 : 0.97)
            .opacity(detailEntered ? 1.0 : 0.0)
        }
        .ignoresSafeArea()
        .defaultFocus($focusedButton, Self.initialDetailFocusFromArguments)
        .onAppear {
            AuraNavigationMemory.shared.pushDetail(id: detailToken) { dismiss() }
            if reduceMotion {
                detailEntered = true
            } else {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    detailEntered = true
                }
            }
            if focusedButton == nil {
                focusedButton = Self.initialDetailFocusFromArguments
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
               let url = TMDBService.shared.imageURL(path: artworkPath, size: "w300") {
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
            if Self.detailFocusArgument == "cast", let firstCast = viewModel.cast.first {
                await Task.yield()
                focusedCastMemberId = firstCast.id
            } else if focusedButton == nil {
                focusedButton = Self.initialDetailFocusFromArguments
            }
            #else
            if focusedButton == nil {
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
                restoreFocusAfterPresentationDismiss(target: .artwork)
            }
        }
        .sheet(isPresented: $showStreamPicker, onDismiss: {
            if pendingPlayerPresentation {
                pendingPlayerPresentation = false
                showPlayer = true
            } else {
                restoreFocusAfterPresentationDismiss(target: lastActionButton)
            }
        }) {
            StreamPickerSheet(
                title: viewModel.movieDetail?.title ?? "Movie",
                streams: StreamAutoSelector.rankedCandidates(from: availableStreams, includeIncompatibleDVFallback: true),
                selectedStream: selectedStream,
                isLoadingMore: isLoadingMoreStreams || isLoadingStreams,
                onSelect: { stream in
                    activeStreamFetchTask?.cancel()
                    isLoadingMoreStreams = false
                    selectedStream = stream
                    if let urlString = stream.url, let url = URL(string: urlString) {
                        startPlayback(url: url, stream: stream, resumeFrom: effectiveResumeTime)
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
        }
        .fullScreenCover(isPresented: $showChangeArtwork, onDismiss: {
            restoreFocusAfterPresentationDismiss(target: .artwork)
        }) {
            ChangeArtworkView(
                tmdbId: tmdbId,
                mediaType: "movie",
                title: viewModel.movieDetail?.title ?? "Movie",
                defaultPosterPath: viewModel.movieDetail?.posterPath,
                defaultBackdropPath: viewModel.movieDetail?.backdropPath,
                defaultLogoPath: viewModel.logoPath
            )
        }
        .fullScreenCover(isPresented: $showPlayer, onDismiss: {
            restoreFocusAfterPresentationDismiss(target: lastActionButton)
        }) {
            PlayerView(viewModel: playerViewModel)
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
        .onChange(of: streamError) { oldValue, newValue in
            if oldValue != nil && newValue == nil {
                restoreFocusAfterPresentationDismiss(target: lastActionButton)
            }
        }
    }

    // MARK: - Backdrop Layer with Cinematic Vignettes

    @ViewBuilder
    private func backdropLayer(geometry: GeometryProxy) -> some View {
        let width = geometry.size.width
        let fullHeight = geometry.size.height
        let heroHeight = fullHeight * 0.90
        ZStack(alignment: .top) {
            if let path = effectiveBackdropPath,
               let url = TMDBService.shared.imageURL(path: path, size: "w1280") {
                AuraCachedImage(
                    url: url,
                    targetSize: CGSize(width: 1920, height: 950),
                    keepPreviousWhileLoading: true,
                    crossfadeDuration: 0.28
                ) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: heroHeight)
                        .clipped()
                        .backgroundExtensionEffect()
                } placeholder: {
                    backdropPlaceholder(width: width, height: heroHeight)
                }
            } else {
                backdropPlaceholder(width: width, height: heroHeight)
            }
        }
        .frame(width: width, height: fullHeight, alignment: .top)
        .overlay {
            if let ambientGlowColor, backgroundStyle != "OLED Black" {
                RadialGradient(
                    stops: [
                        .init(color: ambientGlowColor.opacity(0.14), location: 0.0),
                        .init(color: ambientGlowColor.opacity(0.04), location: 0.46),
                        .init(color: .clear, location: 0.84)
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
                    .init(color: Color.black.opacity(0.84), location: 0.0),
                    .init(color: Color.black.opacity(0.42), location: 0.44),
                    .init(color: .clear, location: 0.82)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.36),
                    .init(color: Color.black.opacity(0.58), location: 0.64),
                    .init(color: Color.black, location: 0.84),
                    .init(color: Color.black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .ignoresSafeArea()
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
        if let detail = viewModel.movieDetail {
            TitleLogoView(
                title: detail.title,
                mediaType: "movie",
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
                mediaType: "movie",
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

    // MARK: - Metadata Line (Year · Rating · Runtime · Genres)

    @ViewBuilder
    private var metadataLine: some View {
        if let detail = viewModel.movieDetail {
            let year = detail.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
            let cert = viewModel.certification.flatMap { $0.isEmpty ? nil : $0 }
            let runtime = detail.runtime.flatMap { $0 > 0 ? formatRuntime($0) : nil }
            let rawGenres = detail.genres?.map(\.name) ?? viewModel.addonMeta?.genres ?? []
            let genres: String? = {
                let joined = rawGenres.prefix(2).joined(separator: ", ")
                return joined.isEmpty ? nil : joined
            }()
            let text = [year, cert, runtime, genres].compactMap { $0 }.joined(separator: " · ")

            if !text.isEmpty {
                HStack(spacing: 12) {
                    Text(text)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .lineLimit(1)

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
            }
        } else if let initialYear, !initialYear.isEmpty {
            Text(initialYear)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.84))
                .lineLimit(1)
        }
    }

    // MARK: - Solid 4K + Dolby Vision + Outlined Technical Badges + Score

    @ViewBuilder
    private var detailStickyHeaderBar: some View {
        HStack(spacing: 18) {
            TitleLogoView(
                title: viewModel.movieDetail?.title ?? initialTitle ?? "",
                mediaType: "movie",
                tmdbId: tmdbId,
                preloadedLogoPath: effectiveLogoPath,
                maxWidth: 260,
                maxHeight: 54,
                fallbackFontSize: 28,
                alignment: .leading
            )

            Spacer()

            HStack(spacing: 12) {
                if let year = viewModel.movieDetail?.releaseDate.flatMap({ $0.count >= 4 ? String($0.prefix(4)) : nil }) ?? initialYear, !year.isEmpty {
                    Text(year)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                }
                if let rating = preferredMovieRating, rating > 0 {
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

    @ViewBuilder
    private var technicalBadgesRow: some View {
        TechnicalMetadataBadgeStrip(rating: preferredMovieRating)
    }

    /// Movies prioritize Letterboxd 5-star score via MDBList, falling back cleanly if unavailable.
    private var preferredMovieRating: Double? {
        if let letterboxd = viewModel.mdblistRatings?.letterboxd, letterboxd > 0 {
            return letterboxd
        }
        if let imdb = viewModel.mdblistRatings?.imdb, imdb > 0 {
            return imdb
        }
        if let addonStr = viewModel.addonMeta?.imdbRating?.trimmingCharacters(in: .whitespacesAndNewlines),
           let addonImdb = Double(addonStr), addonImdb > 0 {
            return addonImdb
        }
        if let vote = viewModel.movieDetail?.voteAverage ?? initialVoteAverage, vote > 0 {
            return vote
        }
        return nil
    }

    // MARK: - 3-Line Synopsis

    @ViewBuilder
    private var overviewSection: some View {
        let effectiveOverview = (viewModel.movieDetail?.overview?.isEmpty == false)
            ? viewModel.movieDetail?.overview
            : ((viewModel.addonMeta?.description?.isEmpty == false) ? viewModel.addonMeta?.description : initialOverview)
        if let overview = effectiveOverview, !overview.isEmpty {
            Text(overview)
                .font(.system(size: overviewFontSize, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.84))
                .lineLimit(3)
                .lineSpacing(5)
                .frame(maxWidth: 740, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Action Buttons Row (Genuine Native tvOS 27.2 Glass Action Bar)

    @ViewBuilder
    private var actionButtons: some View {
        let hasProgress = viewModel.watchProgress.map { $0.progress > 0 && !$0.isCompleted } ?? false
        let playLabel = hasProgress
            ? (viewModel.watchProgress?.remainingTimeFormatted.isEmpty == false ? viewModel.watchProgress!.remainingTimeFormatted : "Resume")
            : "Play"

        AuraNativeGlassActionGroup(spacing: AuraDesignMetrics.detailActionSpacing) {
            AuraNativePlayCapsuleButton(
                title: playLabel,
                progress: hasProgress ? viewModel.watchProgress?.progress : nil,
                onLongPress: {
                    lastActionButton = .play
                    playMovie(forcePicker: true)
                }
            ) {
                lastActionButton = .play
                playMovie()
            }
            .focused($focusedButton, equals: .play)
            .accessibilityIdentifier("detail-play-button")

            if hasProgress {
                AuraNativeCapsuleButton(title: "Rewatch", systemImage: AuraSymbols.rewatch) {
                    lastActionButton = .rewatch
                    rewatchMovie()
                }
                .focused($focusedButton, equals: .rewatch)
                .accessibilityIdentifier("detail-rewatch-button")
            }

            AuraNativeCircleButton(
                systemImage: viewModel.isWatched ? AuraSymbols.watchedFill : AuraSymbols.checkmark,
                accessibilityTitle: viewModel.isWatched ? "Marked as Watched" : "Mark as Watched",
                isSelected: viewModel.isWatched
            ) {
                lastActionButton = .watched
                viewModel.toggleWatched(
                    tmdbId: tmdbId,
                    mediaType: "movie",
                    title: viewModel.movieDetail?.title ?? "",
                    posterPath: effectivePosterPath,
                    backdropPath: effectiveBackdropPath,
                    context: modelContext
                )
            }
            .focused($focusedButton, equals: .watched)
            .accessibilityIdentifier("detail-watched-button")

            AuraNativeCircleButton(
                systemImage: AuraSymbols.artwork,
                accessibilityTitle: "Change Artwork",
                isSelected: customArtwork != nil
            ) {
                lastActionButton = .artwork
                showChangeArtwork = true
            }
            .focused($focusedButton, equals: .artwork)
            .accessibilityIdentifier("detail-artwork-button")

            AuraNativeMoreMenu {
                Button {
                    lastActionButton = .more
                    playMovie(forcePicker: true)
                } label: {
                    Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                }

                Button {
                    lastActionButton = .more
                    viewModel.toggleWatchlist(
                        tmdbId: tmdbId,
                        mediaType: "movie",
                        title: viewModel.movieDetail?.title ?? "",
                        posterPath: effectivePosterPath,
                        backdropPath: effectiveBackdropPath,
                        context: modelContext
                    )
                } label: {
                    Label(
                        viewModel.isInWatchlist ? "Remove from Watchlist" : "Add to Watchlist",
                        systemImage: viewModel.isInWatchlist ? "bookmark.slash" : "bookmark"
                    )
                }

                Button {
                    lastActionButton = .more
                    showChangeArtwork = true
                } label: {
                    Label("Change Artwork...", systemImage: AuraSymbols.artwork)
                }

                Button {
                    lastActionButton = .more
                    viewModel.toggleWatched(
                        tmdbId: tmdbId,
                        mediaType: "movie",
                        title: viewModel.movieDetail?.title ?? "",
                        posterPath: effectivePosterPath,
                        backdropPath: effectiveBackdropPath,
                        context: modelContext
                    )
                } label: {
                    Label(
                        viewModel.isWatched ? "Mark as Unwatched" : "Mark as Watched",
                        systemImage: viewModel.isWatched ? "eye.slash" : AuraSymbols.checkmark
                    )
                }
            }
            .focused($focusedButton, equals: .more)
            .accessibilityIdentifier("detail-more-menu")
        }
    }

    // MARK: - Cast Section (32pt Bold Header + 150x150 Circular Portraits)

    @ViewBuilder
    private var castSection: some View {
        if !viewModel.cast.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text("Cast")
                    .font(.system(size: sectionHeaderFontSize, weight: .bold))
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
                            .focused($focusedCastMemberId, equals: member.id)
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
            let urls: [URL] = parts.compactMap {
                TMDBService.shared.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
            }
            VStack(alignment: .leading, spacing: 18) {
                Text("Part of \(collectionTitle)")
                    .font(.system(size: sectionHeaderFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 80)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 32) {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { idx, part in
                            CollectionMovieCardView(
                                movie: part,
                                isCurrentTitle: part.id == tmdbId
                            )
                            .equatable()
                            .onAppear {
                                AuraImageCache.shared.prefetchWindow(
                                    urls: urls,
                                    currentIndex: idx,
                                    lookahead: 6,
                                    targetSize: CGSize(width: 415, height: 233)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 80)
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
            let urls: [URL] = similar.compactMap {
                TMDBService.shared.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
            }
            VStack(alignment: .leading, spacing: 18) {
                Text("More Like This")
                    .font(.system(size: sectionHeaderFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 80)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 32) {
                        ForEach(Array(similar.enumerated()), id: \.element.id) { idx, item in
                            CollectionMovieCardView(
                                movie: item,
                                isCurrentTitle: false
                            )
                            .equatable()
                            .onAppear {
                                AuraImageCache.shared.prefetchWindow(
                                    urls: urls,
                                    currentIndex: idx,
                                    lookahead: 6,
                                    targetSize: CGSize(width: 415, height: 233)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 14)
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: - Helpers & Playback

    private func restoreFocusAfterPresentationDismiss(target: DetailButton) {
        focusRestoreTask?.cancel()
        focusRestoreTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, !showPlayer, !showStreamPicker, !showChangeArtwork else { return }
            focusedButton = target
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
            availableStreams = ScreenshotPreviewStoreFactory.samplePreviewStreams
            selectedStream = availableStreams.first
            showStreamPicker = true
            return
        }
        #endif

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
                } else if forcePicker && streams.isEmpty {
                    showStreamPicker = false
                    streamError = "No playable streams found for \(movieTitle)."
                }
            } catch {
                isLoadingStreams = false
                isLoadingMoreStreams = false
                guard !DetailViewModel.isCancellationError(error), !Task.isCancelled else { return }
                if forcePicker {
                    showStreamPicker = false
                }
                streamError = error.localizedDescription
            }
        }
    }

    private func rewatchMovie() {
        if let progress = viewModel.watchProgress {
            progress.currentTime = 0
            progress.isCompleted = false
            try? modelContext.save()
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

// MARK: - Collection / Franchise Movie Card

private struct CollectionMovieCardView: View, Equatable {
    let movie: TMDBMovie
    let isCurrentTitle: Bool

    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 16

    static func == (lhs: CollectionMovieCardView, rhs: CollectionMovieCardView) -> Bool {
        lhs.movie == rhs.movie && lhs.isCurrentTitle == rhs.isCurrentTitle
    }

    private var subtitleLine: String {
        let year = movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let vote = movie.voteAverage.flatMap { $0 > 0 ? "★ \(String(format: "%.1f", $0))" : nil }
        let status = isCurrentTitle ? "Current" : nil
        let parts = [year, vote, status].compactMap { $0 }
        return parts.isEmpty ? "Movie" : parts.joined(separator: " · ")
    }

    var body: some View {
        Group {
            if isCurrentTitle {
                Button {} label: {
                    cardContent
                }
            } else {
                NavigationLink(
                    destination: MovieDetailView(
                        tmdbId: movie.id,
                        initialTitle: movie.title,
                        initialOverview: movie.overview,
                        initialPosterPath: movie.posterPath,
                        initialBackdropPath: movie.backdropPath,
                        initialYear: movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                        initialVoteAverage: movie.voteAverage
                    )
                ) {
                    cardContent
                }
            }
        }
        .buttonStyle(.borderless)
        .focused($isFocused)
        .accessibilityLabel("\(movie.title), \(subtitleLine)")
        .accessibilityHint(isCurrentTitle ? "Current title" : "Opens movie details")
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                if let path = movie.backdropPath ?? movie.posterPath,
                   let url = TMDBService.shared.imageURL(path: path, size: "w780") {
                    AuraCachedImage(url: url, targetSize: CGSize(width: 415, height: 233)) { image in
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 415, height: 233)
                    } placeholder: {
                        placeholderCard
                    }
                } else {
                    placeholderCard
                }

                if isCurrentTitle {
                    Text("This Film")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.92), in: Capsule())
                        .padding(12)
                }
            }
            .frame(width: 415, height: 233)
            .auraNativeArtworkFocusShape(cornerRadius: 18)

            VStack(alignment: .leading, spacing: 4) {
                Text(movie.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(subtitleLine)
                    .font(.system(size: subtitleFontSize, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
            }
            .frame(width: 415, alignment: .leading)
        }
    }

    private var placeholderCard: some View {
        AuraShimmerPlaceholderView(cornerRadius: 18, iconName: "film")
            .frame(width: 415, height: 233)
    }
}
