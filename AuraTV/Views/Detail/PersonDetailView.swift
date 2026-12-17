import SwiftUI

// MARK: - Actor / Person Detail View (Approved Pure Cinematic Gallery)

struct PersonDetailView: View {
    let personId: Int
    var initialName: String? = nil
    var initialProfilePath: String? = nil
    var initialKnownFor: String? = nil
    var isPresentedOverPlayer: Bool = false
    var onClose: (() -> Void)? = nil
    var onSelectCreditFromPlayer: ((_ tmdbId: Int, _ mediaType: String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var detailToken = UUID()
    @State private var detail: TMDBPersonDetail?
    @State private var works: [TMDBPersonCredit] = []
    @State private var isLoading: Bool = true
    @State private var bioExpanded: Bool = false
    @State private var ambientGlowColor: Color? = nil
    @State private var lastFocusedCreditKey: String? = nil
    @State private var didApplyInitialFocus: Bool = false
    @FocusState private var focusedCreditKey: String?
    @FocusState private var isBioFocused: Bool
    @FocusState private var isCloseFocused: Bool

    private static var forceFallbackHero: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-personFallback")
        #else
        false
        #endif
    }

    private static var debugFocusCredit: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-detailFocus"), args.indices.contains(idx + 1) {
            return args[idx + 1].lowercased() == "credit"
        }
        #endif
        return false
    }

    private var effectiveName: String {
        detail?.name ?? initialName ?? "Actor"
    }

    private var heroArtwork: TMDBPersonPresentationHelper.PersonHeroArtwork {
        TMDBPersonPresentationHelper.resolveHeroArtwork(
            detail: detail,
            initialProfilePath: initialProfilePath,
            forceFallback: Self.forceFallbackHero
        )
    }

    private var metadataLine: String? {
        TMDBPersonPresentationHelper.compactMetadataLine(
            detail: detail,
            initialKnownFor: initialKnownFor
        )
    }

    private var personSections: (knownFor: [TMDBPersonCredit], movies: [TMDBPersonCredit], series: [TMDBPersonCredit]) {
        TMDBPersonPresentationHelper.splitFilmographySections(from: works)
    }

    var body: some View {
        GeometryReader { geometry in
            let horizontalInset = AuraDesignMetrics.screenHorizontalInset
            let spacing = AuraDesignMetrics.catalogGridSpacing
            let totalWidth = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
            let availableWidth = max(totalWidth - (horizontalInset * 2), 320)
            let cardSize = AuraDesignMetrics.catalogGridCardSize(
                forAvailableWidth: availableWidth,
                spacing: spacing,
                columns: AuraDesignMetrics.catalogGridColumns
            )
            let gridColumns = Array(
                repeating: GridItem(.fixed(cardSize.width), spacing: spacing),
                count: AuraDesignMetrics.catalogGridColumns
            )
            let movieColumnCount = isPresentedOverPlayer ? AuraDesignMetrics.catalogGridColumns : 5
            let movieCardSize = AuraDesignMetrics.catalogGridCardSize(
                forAvailableWidth: availableWidth, spacing: spacing, columns: movieColumnCount
            )
            let movieColumns = Array(
                repeating: GridItem(.fixed(movieCardSize.width), spacing: spacing),
                count: movieColumnCount
            )

            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()

                personHeroArtworkLayer(geometry: geometry)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 36) {
                        headerSection(geometry: geometry)
                            .padding(.top, isPresentedOverPlayer ? 48 : 198)
                            .padding(.bottom, isPresentedOverPlayer ? 0 : 92)

                        if isLoading && works.isEmpty {
                            loadingGridPlaceholder(cardSize: cardSize, gridColumns: gridColumns)
                        } else if works.isEmpty {
                            Text("No filmography credits available.")
                                .font(.system(size: 22))
                                .foregroundStyle(AuraColorSystem.supportingLabel)
                                .padding(.horizontal, horizontalInset)
                        } else {
                            let sections = personSections
                            if !sections.knownFor.isEmpty {
                                personCreditGridSection(
                                    title: "Known For",
                                    credits: sections.knownFor,
                                    sectionIdPrefix: "knownfor",
                                    cardSize: cardSize,
                                    gridColumns: gridColumns
                                )
                            }

                            if !sections.movies.isEmpty {
                                personCreditGridSection(
                                    title: "Movies",
                                    credits: sections.movies,
                                    sectionIdPrefix: "movies",
                                    cardSize: movieCardSize,
                                    gridColumns: movieColumns
                                )
                            }

                            if !sections.series.isEmpty {
                                personCreditGridSection(
                                    title: "TV Shows",
                                    credits: sections.series,
                                    sectionIdPrefix: "series",
                                    cardSize: cardSize,
                                    gridColumns: gridColumns
                                )
                            }
                        }

                        if let bio = detail?.biography?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !bio.isEmpty {
                            biographySection(bio: bio)
                        }

                        Spacer().frame(height: AuraDesignMetrics.homeBottomMargin)
                    }
                }
                .scrollClipDisabled()
            }
            .overlay(alignment: .topLeading) {
                if !isPresentedOverPlayer {
                    AuraNativeCircleButton(
                        systemImage: "chevron.backward",
                        accessibilityTitle: "Back",
                        action: { dismiss() }
                    )
                    .controlSize(.small)
                    .accessibilityIdentifier("person-detail-back")
                    .padding(.leading, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.top, max(30, geometry.safeAreaInsets.top))
                }
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .horizontal])
        .onAppear {
            if !isPresentedOverPlayer {
                AuraNavigationMemory.shared.pushDetail(id: detailToken) {
                    dismiss()
                }
            }
            if let saved = lastFocusedCreditKey {
                Task { @MainActor in
                    await Task.yield()
                    focusedCreditKey = saved
                }
            }
        }
        .onChange(of: focusedCreditKey) { _, newValue in
            if let newValue {
                lastFocusedCreditKey = newValue
            }
        }
        .onDisappear {
            if !isPresentedOverPlayer {
                AuraNavigationMemory.shared.popDetail(id: detailToken)
            }
        }
        .onExitCommand {
            if let onClose {
                onClose()
            } else {
                dismiss()
            }
        }
        .task(id: personId) {
            await loadPerson()
        }
    }

    // MARK: - Editorial Hero Artwork (Landscape Preferred -> Proportional Portrait Fallback -> Neutral Silhouette)

    @ViewBuilder
    private func personHeroArtworkLayer(geometry: GeometryProxy) -> some View {
        let width = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
        let heroHeight: CGFloat = 560

        ZStack(alignment: .topTrailing) {
            Color.black

            if let ambientGlowColor {
                RadialGradient(
                    stops: [
                        .init(color: ambientGlowColor.opacity(0.18), location: 0.0),
                        .init(color: ambientGlowColor.opacity(0.05), location: 0.48),
                        .init(color: .clear, location: 0.85)
                    ],
                    center: UnitPoint(x: 0.78, y: 0.20),
                    startRadius: 20,
                    endRadius: 680
                )
                .allowsHitTesting(false)
            }

            switch heroArtwork {
            case .landscape(let path):
                let heroURLs = AuraArtworkURLBuilder.candidateURLs(paths: [path], role: .personHeroBackdrop)
                if let url = heroURLs.first {
                    AuraCachedImage(
                        url: url,
                        role: .personHeroBackdrop,
                        targetSize: CGSize(width: width * 0.72, height: heroHeight),
                        fallbackURLs: Array(heroURLs.dropFirst())
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: width * 0.72, height: heroHeight, alignment: .top)
                            .clipped()
                    } placeholder: {
                        neutralFallbackHeroBackdrop(width: width, height: heroHeight)
                    }
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: Color.black.opacity(0.68), location: 0.24),
                                .init(color: .clear, location: 0.62)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.42),
                                .init(color: Color.black.opacity(0.68), location: 0.76),
                                .init(color: .black, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                } else {
                    neutralFallbackHeroBackdrop(width: width, height: heroHeight)
                }

            case .portrait(let path):
                // Keeps native 2:3 vertical portrait proportions without horizontal stretching
                let portraitHeight: CGFloat = heroHeight
                let portraitWidth: CGFloat = portraitHeight * (2.0 / 3.0)
                let portraitURLs = AuraArtworkURLBuilder.candidateURLs(paths: [path], role: .personHeroPortrait)
                if let url = portraitURLs.first {
                    AuraCachedImage(
                        url: url,
                        role: .personHeroPortrait,
                        targetSize: CGSize(width: portraitWidth, height: portraitHeight),
                        fallbackURLs: Array(portraitURLs.dropFirst())
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: portraitWidth, height: portraitHeight, alignment: .top)
                    } placeholder: {
                        neutralFallbackHeroBackdrop(width: width, height: heroHeight)
                    }
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: Color.black.opacity(0.42), location: 0.26),
                                .init(color: .clear, location: 0.62)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.44),
                                .init(color: Color.black.opacity(0.72), location: 0.78),
                                .init(color: .black, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .padding(.trailing, 80)
                } else {
                    neutralFallbackHeroBackdrop(width: width, height: heroHeight)
                }

            case .fallback:
                neutralFallbackHeroBackdrop(width: width, height: heroHeight)
            }
        }
        .frame(width: width, height: heroHeight, alignment: .topTrailing)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func neutralFallbackHeroBackdrop(width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .trailing) {
            LinearGradient(
                stops: [
                    .init(color: Color.black, location: 0.0),
                    .init(color: AuraColorSystem.elevatedSurface, location: 0.65),
                    .init(color: AuraColorSystem.playerSurface, location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            Circle()
                .fill(Color.white.opacity(0.05))
                .frame(width: 240, height: 240)
                .overlay {
                    Image(systemName: "person.fill")
                        .font(.system(size: 88, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.18))
                }
                .padding(.trailing, 140)
                .padding(.bottom, 40)
        }
        .frame(width: width, height: height)
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.48),
                    .init(color: Color.black.opacity(0.78), location: 0.84),
                    .init(color: .black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .accessibilityIdentifier("person-hero-fallback-surface")
    }

    // MARK: - Header Identity (Margin-Aligned Person Name & Compact Metadata)

    @ViewBuilder
    private func headerSection(geometry: GeometryProxy) -> some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text(effectiveName)
                    .font(AuraTypography.heroFallbackTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityIdentifier("person-detail-name")

                if let metadataLine {
                    Text(metadataLine)
                        .modifier(AuraTypography.summaryMetadata)
                        .foregroundStyle(AuraColorSystem.supportingLabel)
                        .lineLimit(1)
                        .accessibilityIdentifier("person-detail-metadata")
                } else if isLoading {
                    ProgressView()
                        .tint(.white)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: geometry.size.width * 0.56, alignment: .leading)

            Spacer()

            if isPresentedOverPlayer, let onClose {
                AuraNativeCapsuleButton(
                    title: "Resume",
                    systemImage: AuraSymbols.dismiss,
                    action: onClose
                )
                .controlSize(.small)
                .focused($isCloseFocused)
            }
        }
        .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
    }

    // MARK: - 4-Column 16:9 Filmography Grid Section

    @ViewBuilder
    private func personCreditGridSection(
        title: String,
        credits: [TMDBPersonCredit],
        sectionIdPrefix: String,
        cardSize: CGSize,
        gridColumns: [GridItem]
    ) -> some View {
        VStack(alignment: .leading, spacing: AuraDesignMetrics.shelfHeaderSpacing) {
            Text(title)
                .modifier(AuraTypography.shelfHeading)
                .foregroundStyle(.primary)
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

            LazyVGrid(
                columns: gridColumns,
                alignment: .leading,
                spacing: AuraDesignMetrics.catalogRowVerticalSpacing
            ) {
                ForEach(Array(credits.enumerated()), id: \.element.uniqueCreditKey) { idx, credit in
                    let focusToken = "\(sectionIdPrefix)_\(credit.uniqueCreditKey)"
                    let accessibilityId = "card-person-\(sectionIdPrefix)-\(idx)"

                    Group {
                        if isPresentedOverPlayer, let onSelectCreditFromPlayer {
                            PersonPlayerGridCard(
                                credit: credit,
                                cardSize: cardSize,
                                accessibilityId: accessibilityId
                            ) {
                                onSelectCreditFromPlayer(
                                    credit.id,
                                    credit.isTVSeries ? "series" : "movie"
                                )
                            }
                        } else {
                            AuraDetailShelfRecommendationCard(
                                title: credit.displayTitle,
                                year: credit.releaseYear,
                                rating: credit.voteAverage,
                                genre: nil,
                                fallbackSubtitle: credit.isTVSeries ? "TV Series" : "Movie",
                                backdropPath: credit.backdropPath,
                                posterPath: credit.posterPath,
                                cardSize: cardSize,
                                artworkRole: .catalogCard,
                                accessibilityId: accessibilityId
                            ) {
                                if credit.isTVSeries {
                                    SeriesDetailView(
                                        tmdbId: credit.id,
                                        initialTitle: credit.displayTitle,
                                        initialOverview: credit.overview,
                                        initialPosterPath: credit.posterPath,
                                        initialBackdropPath: credit.backdropPath,
                                        initialYear: credit.releaseYear,
                                        initialVoteAverage: credit.voteAverage
                                    )
                                } else {
                                    MovieDetailView(
                                        tmdbId: credit.id,
                                        initialTitle: credit.displayTitle,
                                        initialOverview: credit.overview,
                                        initialPosterPath: credit.posterPath,
                                        initialBackdropPath: credit.backdropPath,
                                        initialYear: credit.releaseYear,
                                        initialVoteAverage: credit.voteAverage
                                    )
                                }
                            }
                        }
                    }
                    .id(focusToken)
                    .focused($focusedCreditKey, equals: focusToken)
                    .onAppear {
                        AuraImageCache.shared.prefetchWindow(
                            items: credits,
                            currentIndex: idx,
                            lookahead: 6,
                            role: .catalogCard
                        ) { candidate in
                            AuraArtworkURLBuilder.primaryURL(path: candidate.backdropPath ?? candidate.posterPath, role: .catalogCard)
                        }
                    }
                }
            }
            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
            .padding(.vertical, 8)
            .focusSection()
        }
    }

    private func loadingGridPlaceholder(cardSize: CGSize, gridColumns: [GridItem]) -> some View {
        VStack(alignment: .leading, spacing: AuraDesignMetrics.shelfHeaderSpacing) {
            Text("Known For")
                .modifier(AuraTypography.shelfHeading)
                .foregroundStyle(.primary)
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: AuraDesignMetrics.catalogRowVerticalSpacing) {
                ForEach(0..<4, id: \.self) { _ in
                    AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: "film")
                        .frame(width: cardSize.width, height: cardSize.height)
                }
            }
            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
        }
    }

    private func biographySection(bio: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Biography")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.primary)

            Button {
                bioExpanded.toggle()
            } label: {
                Text(bio)
                    .modifier(AuraTypography.compactBody)
                    .foregroundStyle(AuraColorSystem.supportingLabel)
                    .lineSpacing(5)
                    .lineLimit(bioExpanded ? nil : 4)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: 1120, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .focused($isBioFocused)
        }
        .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
    }

    // MARK: - Loading & Verified Offline Preview Seed

    private func loadPerson() async {
        isLoading = works.isEmpty
        if !Self.forceFallbackHero,
           let path = initialProfilePath,
           let url = AuraArtworkURLBuilder.primaryURL(path: path, role: .castAvatar) {
            ambientGlowColor = await AuraImageCache.shared.extractGlowColor(for: url)
        }
        do {
            let fetched = try await TMDBService.shared.fetchPersonDetails(id: personId)
            try Task.checkCancellation()
            detail = fetched
            works = TMDBPersonCreditMapper.sortedUniqueWorks(from: fetched.combinedCredits)
            if !Self.forceFallbackHero,
               ambientGlowColor == nil,
               let profile = fetched.profilePath,
               let url = AuraArtworkURLBuilder.primaryURL(path: profile, role: .castAvatar) {
                ambientGlowColor = await AuraImageCache.shared.extractGlowColor(for: url)
            }
        } catch {
            #if DEBUG
            if AuraTVApp.isIsolatedPreviewFixtureLaunch {
                applyOfflinePersonPreviewFixture()
            }
            #endif
        }
        isLoading = false
        if !isPresentedOverPlayer,
           !didApplyInitialFocus,
           let firstCredit = personSections.knownFor.first ?? works.first {
            didApplyInitialFocus = true
            await Task.yield()
            focusedCreditKey = "knownfor_\(firstCredit.uniqueCreditKey)"
        }
    }

    #if DEBUG
    @MainActor
    private func applyOfflinePersonPreviewFixture() {
        detail = TMDBPersonDetail(
            id: personId,
            name: initialName ?? "Daniel Craig",
            biography: "English actor known for portraying secret agent James Bond across five feature films.",
            birthday: "1968-03-02",
            deathday: nil,
            placeOfBirth: "Chester, Cheshire, England, UK",
            profilePath: Self.forceFallbackHero ? nil : (initialProfilePath ?? "/iFerDZUmC5Fu26i4qI8xnUVEHc7.jpg"),
            knownForDepartment: "Acting",
            combinedCredits: nil
        )
        works = [
            TMDBPersonCredit(
                id: 37724,
                mediaType: "movie",
                title: "Skyfall",
                name: nil,
                character: "James Bond",
                job: nil,
                overview: "James Bond investigates an attack on MI6.",
                posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg",
                backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
                releaseDate: "2012-10-25",
                firstAirDate: nil,
                voteAverage: 7.3,
                voteCount: 15000,
                popularity: 95.0,
                genreIds: [28, 12],
                originCountry: nil
            ),
            TMDBPersonCredit(
                id: 335984,
                mediaType: "movie",
                title: "Blade Runner 2049",
                name: nil,
                character: nil,
                job: nil,
                overview: "A young blade runner discovers a long-buried secret.",
                posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg",
                backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg",
                releaseDate: "2017-10-04",
                firstAirDate: nil,
                voteAverage: 7.6,
                voteCount: 13000,
                popularity: 90.0,
                genreIds: [878, 18],
                originCountry: nil
            ),
            TMDBPersonCredit(
                id: 157336,
                mediaType: "movie",
                title: "Interstellar",
                name: nil,
                character: nil,
                job: nil,
                overview: "Explorers travel through a wormhole in space.",
                posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg",
                backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg",
                releaseDate: "2014-11-05",
                firstAirDate: nil,
                voteAverage: 8.4,
                voteCount: 34000,
                popularity: 88.0,
                genreIds: [12, 18],
                originCountry: nil
            ),
            TMDBPersonCredit(
                id: 438631,
                mediaType: "movie",
                title: "Dune",
                name: nil,
                character: nil,
                job: nil,
                overview: "Paul Atreides travels to the most dangerous planet.",
                posterPath: "/v1tRXZ4JtD2Iv6fjkPvT4GiwslV.jpg",
                backdropPath: "/xS0g3s4blsiPmtpjjb7chFjI1ip.jpg",
                releaseDate: "2021-09-15",
                firstAirDate: nil,
                voteAverage: 7.8,
                voteCount: 24000,
                popularity: 86.0,
                genreIds: [878, 12],
                originCountry: nil
            ),
            TMDBPersonCredit(
                id: 1396,
                mediaType: "tv",
                title: nil,
                name: "Breaking Bad",
                character: nil,
                job: nil,
                overview: "A chemistry teacher turns to manufacturing.",
                posterPath: "/anFx9aTOOYqgS3v7x3R84Kz67ly.jpg",
                backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
                releaseDate: nil,
                firstAirDate: "2008-01-20",
                voteAverage: 8.9,
                voteCount: 14000,
                popularity: 84.0,
                genreIds: [18, 80],
                originCountry: ["US"]
            )
        ]
    }
    #endif
}

private struct PersonPlayerGridCard: View {
    let credit: TMDBPersonCredit
    let cardSize: CGSize
    let accessibilityId: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: AuraDesignMetrics.artworkTitleSpacing(cardSize.height)) {
                let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
                    paths: [credit.backdropPath, credit.posterPath],
                    role: .catalogCard
                )
                if let url = candidateURLs.first {
                    AuraCachedImage(
                        url: url,
                        role: .catalogCard,
                        targetSize: cardSize,
                        fallbackURLs: Array(candidateURLs.dropFirst())
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: cardSize.width, height: cardSize.height, alignment: .top)
                            .clipped()
                    } placeholder: {
                        AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: "film")
                            .frame(width: cardSize.width, height: cardSize.height)
                    }
                    .auraShelfArtwork(size: cardSize)
                } else {
                    AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: "film")
                        .auraShelfArtwork(size: cardSize)
                }

                AuraArtworkLabels(title: credit.displayTitle, width: cardSize.width) {
                    AuraMediaMetadataLineView(
                        year: credit.releaseYear,
                        rating: credit.voteAverage,
                        genre: nil,
                        fallbackText: credit.isTVSeries ? "TV Series" : "Movie",
                        placement: .afterYear,
                        foregroundColor: AuraColorSystem.supportingLabel
                    )
                }
            }
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier(accessibilityId)
        .accessibilityLabel(credit.displayTitle)
    }
}
