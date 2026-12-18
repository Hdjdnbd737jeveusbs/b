import SwiftUI
import UIKit

// MARK: - Person identity and works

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
    @State private var isLoading = true
    @State private var showBiography = false
    @State private var lastFocusedCreditKey: String?
    @State private var didApplyInitialFocus = false
    @FocusState private var focusedCreditKey: String?
    @FocusState private var isBiographyFocused: Bool
    @FocusState private var isBiographyCloseFocused: Bool

    private static var forceFallbackHero: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-personFallback")
        #else
        false
        #endif
    }

    private var effectiveName: String { detail?.name ?? initialName ?? "Actor" }

    private var biography: String? {
        guard let text = detail?.biography?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }

    private var metadataLine: String? {
        TMDBPersonPresentationHelper.compactMetadataLine(detail: detail, initialKnownFor: initialKnownFor)
    }

    private var profilePath: String? {
        Self.forceFallbackHero ? nil : (detail?.profilePath ?? initialProfilePath)
    }

    private var movies: [TMDBPersonCredit] { works.filter { !$0.isTVSeries } }
    private var shows: [TMDBPersonCredit] { works.filter(\.isTVSeries) }

    private var firstCreditToken: String? {
        if let movie = movies.first { return "movies_\(movie.uniqueCreditKey)" }
        if let show = shows.first { return "shows_\(show.uniqueCreditKey)" }
        return nil
    }

    var body: some View {
        GeometryReader { geometry in
            let inset = AuraDesignMetrics.screenHorizontalInset
            let width = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
            let gap: CGFloat = 30
            let posterWidth = min(256, max(150, (width - 2 * inset - 5 * gap) / 6))
            let posterSize = CGSize(width: posterWidth, height: posterWidth * 1.5)

            ZStack(alignment: .topLeading) {
                pageBackground
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 32) {
                        personIdentity
                            .padding(.top, isPresentedOverPlayer ? 90 : 126)
                            .padding(.horizontal, inset)

                        if isLoading && works.isEmpty {
                            ProgressView()
                                .tint(.white)
                                .frame(maxWidth: .infinity, minHeight: posterSize.height)
                        } else if works.isEmpty {
                            Text("No filmography credits available.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, inset)
                        } else {
                            if !movies.isEmpty {
                                worksShelf("Movies", prefix: "movies", credits: movies, posterSize: posterSize, gap: gap)
                            }
                            if !shows.isEmpty {
                                worksShelf("Shows", prefix: "shows", credits: shows, posterSize: posterSize, gap: gap)
                            }
                        }
                    }
                    .padding(.bottom, AuraDesignMetrics.homeBottomMargin)
                }
                .scrollClipDisabled()
                .defaultFocus($focusedCreditKey, lastFocusedCreditKey ?? firstCreditToken)
                .task(id: firstCreditToken) { @MainActor in
                    guard !isPresentedOverPlayer, !didApplyInitialFocus,
                          let target = firstCreditToken else { return }
                    // Keep native focus if a title or biography already acquired it as data arrived.
                    await Task.yield()
                    guard !Task.isCancelled, !didApplyInitialFocus else { return }
                    didApplyInitialFocus = true
                    if focusedCreditKey == nil, !isBiographyFocused, !showBiography {
                        focusedCreditKey = target
                    }
                }

                AuraNativeCircleButton(
                    systemImage: isPresentedOverPlayer ? AuraSymbols.dismiss : "chevron.backward",
                    accessibilityTitle: isPresentedOverPlayer ? "Resume" : "Back",
                    action: closePerson
                )
                .controlSize(.small)
                .accessibilityIdentifier("person-detail-back")
                .padding(.leading, inset)
                .padding(.top, max(30, geometry.safeAreaInsets.top))
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .horizontal])
        .onAppear {
            if !isPresentedOverPlayer {
                AuraNavigationMemory.shared.pushDetail(id: detailToken, dismiss: closePerson)
            }
            if let saved = lastFocusedCreditKey {
                Task { @MainActor in
                    await Task.yield()
                    focusedCreditKey = saved
                }
            }
        }
        .onChange(of: focusedCreditKey) { _, newValue in
            if let newValue { lastFocusedCreditKey = newValue }
        }
        .onDisappear {
            if !isPresentedOverPlayer { AuraNavigationMemory.shared.popDetail(id: detailToken) }
        }
        .onExitCommand(perform: closePerson)
        .sheet(isPresented: $showBiography, onDismiss: { isBiographyFocused = true }) {
            if let biography { biographySheet(biography) }
        }
        .task(id: personId) { await loadPerson() }
    }

    private func closePerson() {
        if let onClose { onClose() } else { dismiss() }
    }

    private var pageBackground: some View {
        LinearGradient(
            colors: [Color(red: 0.13, green: 0.14, blue: 0.16), Color(red: 0.09, green: 0.10, blue: 0.12), .black],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay {
            RadialGradient(
                colors: [Color(red: 0.09, green: 0.20, blue: 0.34).opacity(0.58), .clear],
                center: UnitPoint(x: 0.76, y: 0.05),
                startRadius: 0, endRadius: 760
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var personIdentity: some View {
        HStack(alignment: .center, spacing: 38) {
            profileAvatar
            VStack(alignment: .leading, spacing: 13) {
                Text(effectiveName)
                    .font(AuraTypography.heroFallbackTitle)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .accessibilityIdentifier("person-detail-name")

                if let biography {
                    Button {
                        showBiography = true
                    } label: {
                        HStack(alignment: .bottom, spacing: 12) {
                            Text(biography)
                                .font(.callout)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("More")
                                .font(.caption.weight(.semibold))
                                .fixedSize()
                        }
                    }
                    .buttonStyle(.plain)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .focused($isBiographyFocused)
                    .accessibilityLabel("More about \(effectiveName)")
                    .accessibilityHint("Opens the full biography")
                    .accessibilityIdentifier("person-detail-biography")
                } else if let metadataLine {
                    Text(metadataLine)
                        .modifier(AuraTypography.summaryMetadata)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("person-detail-metadata")
                }
            }
            .frame(width: 810, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .focusSection()
    }

    private var profileAvatar: some View {
        let size = CGSize(width: 248, height: 248)
        let urls = AuraArtworkURLBuilder.candidateURLs(paths: [profilePath], role: .castAvatar)
        let label = profilePath == nil
            ? String(localized: "Profile image unavailable")
            : String(localized: "Profile photo of \(effectiveName)")

        return ZStack {
            avatarPlaceholder
                .frame(width: size.width, height: size.height)
                .overlay {
                    if let url = urls.first {
                        AuraCachedImage(url: url, role: .castAvatar, targetSize: size, fallbackURLs: Array(urls.dropFirst())) { image in
                            image
                                .resizable()
                                .scaledToFill()
                                .frame(width: size.width, height: size.height)
                                .clipped()
                        } placeholder: {
                            Color.clear
                        }
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    }
                }
                .clipShape(Circle())
                .accessibilityHidden(true)

            // The native AX object uses this square's layout rather than the
            // underlying image's uncropped 2:3 SwiftUI accessibility frame.
            PersonAvatarAccessibility(label: label)
                .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
    }

    private var avatarPlaceholder: some View {
        Color.white.opacity(0.10)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: 86))
                    .foregroundStyle(.white.opacity(0.32))
            }
    }

    @ViewBuilder
    private func worksShelf(_ title: LocalizedStringKey, prefix: String, credits: [TMDBPersonCredit], posterSize: CGSize, gap: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(title)
                .modifier(AuraTypography.shelfHeading)
                .foregroundStyle(.white)
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .accessibilityIdentifier("person-shelf-\(prefix)")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .center, spacing: gap) {
                    ForEach(Array(credits.enumerated()), id: \.element.uniqueCreditKey) { index, credit in
                        let token = "\(prefix)_\(credit.uniqueCreditKey)"
                        let metadata = creditMetadata(credit)
                        Group {
                            if isPresentedOverPlayer, let onSelectCreditFromPlayer {
                                Button {
                                    onSelectCreditFromPlayer(credit.id, credit.isTVSeries ? "series" : "movie")
                                } label: {
                                    PersonWorkPoster(credit: credit, size: posterSize, metadata: metadata, isFocused: focusedCreditKey == token)
                                }
                            } else {
                                NavigationLink {
                                    creditDestination(credit)
                                } label: {
                                    PersonWorkPoster(credit: credit, size: posterSize, metadata: metadata, isFocused: focusedCreditKey == token)
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCreditKey, equals: token)
                        .accessibilityIdentifier("card-person-\(prefix)-\(index)")
                        .accessibilityLabel(credit.displayTitle)
                        .accessibilityValue(metadata)
                        .onAppear {
                            AuraImageCache.shared.prefetchWindow(
                                items: credits, currentIndex: index, lookahead: 6, role: .posterCard
                            ) { candidate in
                                AuraArtworkURLBuilder.primaryURL(path: candidate.posterPath ?? candidate.backdropPath, role: .posterCard)
                            }
                        }
                    }
                }
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .padding(.vertical, 13)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func creditMetadata(_ credit: TMDBPersonCredit) -> String {
        let isSeries = credit.isTVSeries
        let genres = isSeries ? TMDBGenres.tvGenreNames(for: credit.genreIds) : TMDBGenres.movieGenreNames(for: credit.genreIds)
        let type = isSeries ? String(localized: "Show") : String(localized: "Movie")
        guard let genre = genres.first else { return type }
        return "\(type) · \(genre)"
    }

    @ViewBuilder
    private func creditDestination(_ credit: TMDBPersonCredit) -> some View {
        if credit.isTVSeries {
            SeriesDetailView(
                tmdbId: credit.id, initialTitle: credit.displayTitle,
                initialOverview: credit.overview, initialPosterPath: credit.posterPath,
                initialBackdropPath: credit.backdropPath, initialYear: credit.releaseYear, initialVoteAverage: credit.voteAverage
            )
        } else {
            MovieDetailView(
                tmdbId: credit.id, initialTitle: credit.displayTitle,
                initialOverview: credit.overview, initialPosterPath: credit.posterPath,
                initialBackdropPath: credit.backdropPath, initialYear: credit.releaseYear, initialVoteAverage: credit.voteAverage
            )
        }
    }

    private func biographySheet(_ biography: String) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack {
                Text(effectiveName)
                    .font(AuraTypography.heroFallbackTitle)
                Spacer()
                AuraNativeCircleButton(systemImage: AuraSymbols.dismiss, accessibilityTitle: "Close biography") {
                    showBiography = false
                }
                .focused($isBiographyCloseFocused)
                .accessibilityIdentifier("person-biography-close")
            }
            ScrollView {
                Text(biography)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(64)
        .defaultFocus($isBiographyCloseFocused, true)
        .onExitCommand { showBiography = false }
    }

    private func loadPerson() async {
        isLoading = works.isEmpty
        do {
            let fetched = try await TMDBService.shared.fetchPersonDetails(id: personId)
            try Task.checkCancellation()
            detail = fetched
            works = TMDBPersonCreditMapper.sortedUniqueWorks(
                from: fetched.combinedCredits, limit: .max, includeAllRoutableWorks: true
            )
        } catch {
            guard !Task.isCancelled else { return }
            #if DEBUG
            if AuraTVApp.isIsolatedPreviewFixtureLaunch {
                applyOfflinePersonPreviewFixture()
            }
            #endif
        }
        isLoading = false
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

private struct PersonAvatarAccessibility: UIViewRepresentable {
    let label: String

    func makeUIView(context: Context) -> PersonAvatarAccessibilityContainer {
        let view = PersonAvatarAccessibilityContainer()
        view.configure(label: label)
        return view
    }

    func updateUIView(_ uiView: PersonAvatarAccessibilityContainer, context: Context) {
        uiView.configure(label: label)
    }
}

private final class PersonAvatarAccessibilityContainer: UIView {
    private lazy var avatar = UIAccessibilityElement(accessibilityContainer: self)

    func configure(label: String) {
        backgroundColor = .clear
        isAccessibilityElement = false
        avatar.isAccessibilityElement = true
        avatar.accessibilityIdentifier = "person-detail-avatar"
        avatar.accessibilityTraits = .image
        avatar.accessibilityLabel = label
        avatar.accessibilityFrameInContainerSpace = bounds
        accessibilityElements = [avatar]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        avatar.accessibilityFrameInContainerSpace = bounds
    }

    override var canBecomeFocused: Bool { false }
}

private struct PersonWorkPoster: View {
    let credit: TMDBPersonCredit
    let size: CGSize
    let metadata: String
    let isFocused: Bool

    var body: some View {
        let urls = AuraArtworkURLBuilder.candidateURLs(paths: [credit.posterPath, credit.backdropPath], role: .posterCard)
        ZStack(alignment: .bottom) {
            if let url = urls.first {
                AuraCachedImage(url: url, role: .posterCard, targetSize: size, fallbackURLs: Array(urls.dropFirst())) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    posterPlaceholder
                }
                .frame(width: size.width, height: size.height)
                .clipped()
            } else {
                posterPlaceholder
                    .frame(width: size.width, height: size.height)
            }

            if isFocused {
                Text(metadata)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background {
                        LinearGradient(colors: [.clear, .black.opacity(0.94)], startPoint: .top, endPoint: .bottom)
                    }
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
        .auraNativeArtworkFocusShape(cornerRadius: 16)
    }

    private var posterPlaceholder: some View {
        VStack(spacing: 15) {
            Image(systemName: credit.isTVSeries ? "tv" : "film")
                .font(.title2)
            Text(credit.displayTitle)
                .font(.callout)
                .multilineTextAlignment(.center)
                .lineLimit(4)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white.opacity(0.72))
        .background(Color.white.opacity(0.08))
    }
}
