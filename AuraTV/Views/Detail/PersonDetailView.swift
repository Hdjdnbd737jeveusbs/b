import SwiftUI

// MARK: - Actor / Person Detail View (Ambient Color-Matched Header, Liquid Glass Bio & 16:9 Shelves)

struct PersonDetailView: View {
    let personId: Int
    var initialName: String? = nil
    var initialProfilePath: String? = nil
    var initialKnownFor: String? = nil
    var isPresentedOverPlayer: Bool = false
    var onClose: (() -> Void)? = nil
    var onSelectCreditFromPlayer: ((_ tmdbId: Int, _ mediaType: String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.auraZoomNamespace) private var envZoomNamespace

    @State private var detailToken = UUID()
    @State private var detail: TMDBPersonDetail?
    @State private var works: [TMDBPersonCredit] = []
    @State private var isLoading: Bool = true
    @State private var bioExpanded: Bool = false
    @State private var ambientGlowColor: Color? = nil
    @State private var themeCoordinator = AppThemeCoordinator.shared
    @State private var scrollDimProgress: CGFloat = 0
    @State private var lastFocusedCreditKey: String? = nil
    @State private var didApplyInitialFocus: Bool = false
    @FocusState private var focusedCreditKey: String?
    @FocusState private var isBioFocused: Bool
    @FocusState private var isCloseFocused: Bool

    @ScaledMetric(relativeTo: .title3) private var sectionHeaderFontSize: CGFloat = 26

    private static let defaultAmbientTopColor = Color(red: 0.14, green: 0.30, blue: 0.42)
    private static let defaultAmbientBottomColor = Color(red: 0.10, green: 0.10, blue: 0.13)

    private static var forceFallbackHero: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-personFallback")
        #else
        false
        #endif
    }

    private var effectiveName: String {
        detail?.name ?? initialName ?? "Actor"
    }

    private var effectiveProfilePath: String? {
        guard !Self.forceFallbackHero else { return nil }
        return detail?.profilePath ?? initialProfilePath
    }

    private var metadataLine: String? {
        TMDBPersonPresentationHelper.compactMetadataLine(
            detail: detail,
            initialKnownFor: initialKnownFor
        )
    }

    private var effectiveBiography: String? {
        let trimmed = detail?.biography?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    private var movieCredits: [TMDBPersonCredit] {
        works.filter { !$0.isTVSeries }
    }

    private var showCredits: [TMDBPersonCredit] {
        works.filter { $0.isTVSeries }
    }

    private var resolvedAmbientTint: Color {
        if let ambientGlowColor, ambientGlowColor != .clear {
            return ambientGlowColor
        }
        let coordinated = themeCoordinator.focusedGlowColor
        if coordinated != .clear {
            return coordinated
        }
        return Self.defaultAmbientTopColor
    }

    var body: some View {
        let isReduceMotion = reduceMotion
        let cardSize = AuraDesignMetrics.detailShelfCardSize

        ZStack(alignment: .top) {
            ambientGradientBackdrop

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 44) {
                    personHeaderSection
                        .padding(.top, isPresentedOverPlayer ? 48 : 88)

                    if isLoading && works.isEmpty {
                        loadingShelfPlaceholder(cardSize: cardSize)
                    } else if works.isEmpty {
                        Text("No filmography credits available.")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.white.opacity(0.68))
                            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                    } else {
                        if !movieCredits.isEmpty {
                            personCreditShelfSection(
                                title: "Movies",
                                credits: movieCredits,
                                sectionIdPrefix: "movies",
                                cardSize: cardSize
                            )
                            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                content
                                    .opacity(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.80))
                                    .scaleEffect(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.985))
                            }
                        }

                        if !showCredits.isEmpty {
                            personCreditShelfSection(
                                title: "Shows",
                                credits: showCredits,
                                sectionIdPrefix: "shows",
                                cardSize: cardSize
                            )
                            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                content
                                    .opacity(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.80))
                                    .scaleEffect(isReduceMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.985))
                            }
                        }
                    }

                    Spacer().frame(height: AuraDesignMetrics.homeBottomMargin)
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { scrollGeo in
                let offset = max(0, scrollGeo.contentOffset.y + scrollGeo.contentInsets.top)
                let normalized = min(max(offset / 380.0, 0.0), 1.0)
                return (normalized * 50.0).rounded() / 50.0
            } action: { _, newProgress in
                scrollDimProgress = newProgress
            }
            .scrollClipDisabled()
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

    // MARK: - Ambient Color-Matched Gradient Backdrop (Luminous Atmospheric Gradient, Not Flat Black)

    private var ambientGradientBackdrop: some View {
        let baseTint = resolvedAmbientTint
        let scrollDim = min(max(scrollDimProgress, 0), 1)

        return ZStack {
            LinearGradient(
                stops: [
                    .init(color: reduceTransparency ? Color(red: 0.12, green: 0.14, blue: 0.18) : baseTint.opacity(0.68), location: 0.0),
                    .init(color: reduceTransparency ? Color(red: 0.09, green: 0.10, blue: 0.13) : baseTint.opacity(0.32), location: 0.36),
                    .init(color: Self.defaultAmbientBottomColor, location: 0.72),
                    .init(color: Color(red: 0.07, green: 0.07, blue: 0.09), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            if !reduceTransparency {
                RadialGradient(
                    stops: [
                        .init(color: baseTint.opacity(0.42), location: 0.0),
                        .init(color: baseTint.opacity(0.14), location: 0.48),
                        .init(color: .clear, location: 0.85)
                    ],
                    center: UnitPoint(x: 0.45, y: 0.08),
                    startRadius: 40,
                    endRadius: 960
                )
            }

            Color.black.opacity(0.18 + (scrollDim * 0.34))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(reduceMotion ? nil : AuraMotion.atmosphericTransition, value: baseTint)
    }

    // MARK: - Top Header (Large Circular Portrait + Bold Name + Liquid Glass Bio Card)

    private var personHeaderSection: some View {
        HStack(alignment: .center, spacing: 48) {
            personPortraitView

            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(effectiveName)
                            .font(.system(size: 56, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .accessibilityIdentifier("person-detail-name")

                        if let metadataLine {
                            Text(metadataLine)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.72))
                                .lineLimit(1)
                                .accessibilityIdentifier("person-detail-metadata")
                        }
                    }

                    Spacer(minLength: 16)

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

                if let bio = effectiveBiography {
                    liquidGlassBioCard(bio: bio)
                } else if isLoading {
                    ProgressView()
                        .tint(.white.opacity(0.75))
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: 1080, alignment: .leading)
        }
        .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
        .focusSection()
    }

    @ViewBuilder
    private var personPortraitView: some View {
        let portraitSize: CGFloat = 236
        let avatarURLs = AuraArtworkURLBuilder.candidateURLs(
            paths: [effectiveProfilePath],
            role: .castAvatar
        )

        Group {
            if let url = avatarURLs.first {
                AuraCachedImage(
                    url: url,
                    role: .castAvatar,
                    targetSize: CGSize(width: portraitSize, height: portraitSize),
                    fallbackURLs: Array(avatarURLs.dropFirst())
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: portraitSize, height: portraitSize, alignment: .top)
                        .clipped()
                } placeholder: {
                    portraitFallbackCircle(size: portraitSize)
                }
            } else {
                portraitFallbackCircle(size: portraitSize)
                    .accessibilityIdentifier("person-hero-fallback-surface")
            }
        }
        .frame(width: portraitSize, height: portraitSize)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1.5)
        )
    }

    private func portraitFallbackCircle(size: CGFloat) -> some View {
        Circle()
            .fill(Color.white.opacity(0.10))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.36, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.42))
            }
    }

    private func liquidGlassBioCard(bio: String) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return Button {
            if reduceMotion {
                bioExpanded.toggle()
            } else {
                withAnimation(.spring(duration: 0.38, bounce: 0)) {
                    bioExpanded.toggle()
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(bio)
                    .font(.system(size: 21, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.90))
                    .lineSpacing(5)
                    .lineLimit(bioExpanded ? nil : 3)
                    .multilineTextAlignment(.leading)

                HStack {
                    Spacer()
                    Text(bioExpanded ? "LESS" : "... MORE")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Color.white.opacity(0.82))
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: 960, alignment: .leading)
            .modifier(PersonGlassBioSurfaceModifier(shape: cardShape, reduceTransparency: reduceTransparency))
            .contentShape(cardShape)
            .contentShape(.hoverEffect, cardShape)
            .hoverEffect(.highlight)
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(.roundedRectangle(radius: 22))
        .focused($isBioFocused)
        .accessibilityIdentifier("person-detail-bio-card")
        .accessibilityLabel(bio)
        .accessibilityHint(bioExpanded ? "Collapses biography" : "Expands full biography")
    }

    // MARK: - Horizontal 16:9 Filmography Shelves (Movies & Shows — Zero Vertical Posters, Zero Artwork Badges)

    @ViewBuilder
    private func personCreditShelfSection(
        title: String,
        credits: [TMDBPersonCredit],
        sectionIdPrefix: String,
        cardSize: CGSize
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.system(size: sectionHeaderFontSize, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: AuraDesignMetrics.detailShelfCardSpacing) {
                    ForEach(Array(credits.enumerated()), id: \.element.uniqueCreditKey) { idx, credit in
                        let focusToken = "\(sectionIdPrefix)_\(credit.uniqueCreditKey)"
                        let accessibilityId = "card-person-\(sectionIdPrefix)-\(idx)"
                        let zoomId = "zoom_person_\(personId)_\(sectionIdPrefix)_\(credit.id)"

                        Group {
                            if isPresentedOverPlayer, let onSelectCreditFromPlayer {
                                PersonLandscapeCreditCard(
                                    credit: credit,
                                    cardSize: cardSize,
                                    accessibilityId: accessibilityId,
                                    zoomSourceID: nil,
                                    onTap: {
                                        onSelectCreditFromPlayer(
                                            credit.id,
                                            credit.isTVSeries ? "series" : "movie"
                                        )
                                    }
                                )
                            } else {
                                PersonLandscapeCreditNavigationCard(
                                    credit: credit,
                                    cardSize: cardSize,
                                    accessibilityId: accessibilityId,
                                    zoomSourceID: zoomId
                                ) {
                                    destinationView(for: credit, zoomSourceID: zoomId)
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
            .focusSection()
        }
    }

    @ViewBuilder
    private func destinationView(for credit: TMDBPersonCredit, zoomSourceID: String) -> some View {
        if credit.isTVSeries {
            SeriesDetailView(
                tmdbId: credit.id,
                initialTitle: credit.displayTitle,
                initialOverview: credit.overview,
                initialPosterPath: credit.posterPath,
                initialBackdropPath: credit.backdropPath,
                initialYear: credit.releaseYear,
                initialVoteAverage: credit.voteAverage,
                zoomSourceID: zoomSourceID
            )
        } else {
            MovieDetailView(
                tmdbId: credit.id,
                initialTitle: credit.displayTitle,
                initialOverview: credit.overview,
                initialPosterPath: credit.posterPath,
                initialBackdropPath: credit.backdropPath,
                initialYear: credit.releaseYear,
                initialVoteAverage: credit.voteAverage,
                zoomSourceID: zoomSourceID
            )
        }
    }

    private func loadingShelfPlaceholder(cardSize: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Movies")
                .font(.system(size: sectionHeaderFontSize, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

            HStack(spacing: AuraDesignMetrics.detailShelfCardSpacing) {
                ForEach(0..<4, id: \.self) { _ in
                    AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: "film")
                        .frame(width: cardSize.width, height: cardSize.height)
                }
            }
            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
        }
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
        if !isPresentedOverPlayer, !didApplyInitialFocus {
            if let firstMovie = movieCredits.first {
                didApplyInitialFocus = true
                await Task.yield()
                focusedCreditKey = "movies_\(firstMovie.uniqueCreditKey)"
            } else if let firstShow = showCredits.first {
                didApplyInitialFocus = true
                await Task.yield()
                focusedCreditKey = "shows_\(firstShow.uniqueCreditKey)"
            }
        }
    }

    #if DEBUG
    @MainActor
    private func applyOfflinePersonPreviewFixture() {
        detail = TMDBPersonDetail(
            id: personId,
            name: initialName ?? "Daniel Craig",
            biography: "English actor known for portraying secret agent James Bond across five feature films, earning international acclaim for his dramatic range across cinema and stage.",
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

// MARK: - Translucent Liquid Glass Bio Surface Helper

private struct PersonGlassBioSurfaceModifier: ViewModifier {
    let shape: RoundedRectangle
    let reduceTransparency: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(AuraColorSystem.reducedTransparencySurface, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        } else {
            content
                .glassEffect(.regular, in: shape)
        }
    }
}

// MARK: - Clean 16:9 Landscape Filmography Card (Zero Artwork Overlays / Badges)

private struct PersonLandscapeCreditArtworkBody: View, Equatable {
    let credit: TMDBPersonCredit
    let cardSize: CGSize

    static func == (lhs: PersonLandscapeCreditArtworkBody, rhs: PersonLandscapeCreditArtworkBody) -> Bool {
        lhs.credit == rhs.credit && lhs.cardSize == rhs.cardSize
    }

    var body: some View {
        let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
            paths: [credit.backdropPath, credit.posterPath],
            role: .shelfCard
        )
        AuraParallaxArtworkView(
            candidateURLs: candidateURLs,
            role: .shelfCard,
            cardSize: cardSize,
            cornerRadius: AuraDesignMetrics.cardCornerRadius,
            cropAlignment: .top,
            placeholderIcon: credit.isTVSeries ? "tv" : "film"
        )
    }
}

private struct PersonLandscapeCreditCard: View {
    let credit: TMDBPersonCredit
    let cardSize: CGSize
    let accessibilityId: String
    let zoomSourceID: String?
    let onTap: () -> Void

    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 15

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onTap) {
                PersonLandscapeCreditArtworkBody(credit: credit, cardSize: cardSize)
                    .equatable()
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .focused($isFocused)
            .auraMatchedZoomSource(id: zoomSourceID ?? "", in: zoomSourceID != nil ? envZoomNamespace : nil)
            .accessibilityIdentifier(accessibilityId)
            .accessibilityLabel(credit.displayTitle)

            VStack(alignment: .leading, spacing: 3) {
                Text(credit.displayTitle)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                if let year = credit.releaseYear, !year.isEmpty {
                    Text(year)
                        .font(.system(size: subtitleFontSize, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.66))
                        .lineLimit(1)
                }
            }
            .frame(width: cardSize.width, alignment: .leading)
            .offset(y: isFocused ? 14 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
            .allowsHitTesting(false)
        }
    }
}

private struct PersonLandscapeCreditNavigationCard<Destination: View>: View {
    let credit: TMDBPersonCredit
    let cardSize: CGSize
    let accessibilityId: String
    let zoomSourceID: String?
    @ViewBuilder let destination: () -> Destination

    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 15

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(destination: destination()) {
                PersonLandscapeCreditArtworkBody(credit: credit, cardSize: cardSize)
                    .equatable()
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .focused($isFocused)
            .auraMatchedZoomSource(id: zoomSourceID ?? "", in: zoomSourceID != nil ? envZoomNamespace : nil)
            .accessibilityIdentifier(accessibilityId)
            .accessibilityLabel(credit.displayTitle)
            .accessibilityHint("Opens \(credit.isTVSeries ? "series" : "movie") details")

            VStack(alignment: .leading, spacing: 3) {
                Text(credit.displayTitle)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                if let year = credit.releaseYear, !year.isEmpty {
                    Text(year)
                        .font(.system(size: subtitleFontSize, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.66))
                        .lineLimit(1)
                }
            }
            .frame(width: cardSize.width, alignment: .leading)
            .offset(y: isFocused ? 14 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
            .allowsHitTesting(false)
        }
    }
}
