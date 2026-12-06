import SwiftUI
import SwiftData

// MARK: - Collections View (User Watchlist)

struct CollectionsView: View {
    @Query(sort: \WatchlistItem.addedDate, order: .reverse) private var watchlist: [WatchlistItem]
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]
    @Environment(\.modelContext) private var modelContext
    @State private var navMemory = AuraNavigationMemory.shared
    @ScaledMetric(relativeTo: .largeTitle) private var headerTitleFontSize: CGFloat = 46
    @ScaledMetric(relativeTo: .title3) private var headerSubtitleFontSize: CGFloat = 22

    private var posterOverrideMap: [String: String] {
        Dictionary(
            artworkOverrides.compactMap { item in
                item.customPosterPath.map { (item.key, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let horizontalInset: CGFloat = AuraDesignMetrics.screenHorizontalMargin
            let cardWidth: CGFloat = 260
            let spacing: CGFloat = AuraDesignMetrics.shelfCardSpacing
            let availableWidth = max(geometry.size.width - (horizontalInset * 2), cardWidth)
            let columnCount = max(1, Int((availableWidth + spacing) / (cardWidth + spacing)))
            let gridColumns = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: columnCount)

            ZStack {
                AuraDynamicBackgroundView(styleSetting: settingsList.first?.backgroundStyle ?? "Soft Glow")

                VStack(alignment: .leading, spacing: 26) {
                    // Header
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Collections")
                                .font(.system(size: headerTitleFontSize, weight: .bold))
                                .foregroundStyle(.white)

                            Text("Watchlist (\(watchlist.count) items)")
                                .font(.system(size: headerSubtitleFontSize))
                                .foregroundStyle(Color.auraSecondaryText)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, horizontalInset)
                    .padding(.top, AuraDesignMetrics.catalogHeaderTopPadding)

                    // Content
                    if watchlist.isEmpty {
                        emptyWatchlistView
                            .focusSection()
                    } else {
                        ScrollViewReader { scrollProxy in
                            ScrollView(.vertical, showsIndicators: false) {
                                LazyVGrid(columns: gridColumns, spacing: 36) {
                                    ForEach(Array(watchlist.enumerated()), id: \.element.persistentModelID) { index, item in
                                        let key = CustomArtwork.makeKey(tmdbId: item.tmdbId, mediaType: item.mediaType)
                                        WatchlistCard(
                                            item: WatchlistCardSnapshot(item: item),
                                            overridePosterPath: posterOverrideMap[key],
                                            isFirstInRow: index % columnCount == 0
                                        )
                                        .equatable()
                                        .id("collection_\(key)")
                                    }
                                }
                                .padding(.horizontal, horizontalInset)
                                .padding(.bottom, 60)
                            }
                            .scrollClipDisabled()
                            .focusSection()
                            .onChange(of: navMemory.restoreTick(for: "Collections")) { _, _ in
                                if let scrollTarget = AuraNavigationMemory.shared.lastScrollId(for: "Collections") {
                                    scrollProxy.scrollTo(scrollTarget, anchor: .center)
                                }
                            }
                            .onChange(of: watchlist.map { "collection_\(CustomArtwork.makeKey(tmdbId: $0.tmdbId, mediaType: $0.mediaType))" }) { _, validIds in
                                if AuraNavigationMemory.shared.reconcileFocusedItem(tab: "Collections", prefix: "collection_", validIds: validIds) {
                                    AuraNavigationMemory.shared.requestRestoreFocus(for: "Collections")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyWatchlistView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "square.stack.3d.up.slash")
                .font(.system(size: 64))
                .foregroundStyle(Color.auraSecondaryText.opacity(0.5))

            Text("Your Watchlist is Empty")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)

            Text("Browse movies and series, then click the + button to save them here.")
                .font(.system(size: 17))
                .foregroundStyle(Color.auraSecondaryText)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
    }
}

// MARK: - Watchlist Card Snapshot & View

struct WatchlistCardSnapshot: Equatable, Sendable {
    let tmdbId: Int
    let mediaType: String
    let title: String
    let posterPath: String?
    let backdropPath: String?

    init(
        tmdbId: Int,
        mediaType: String,
        title: String,
        posterPath: String? = nil,
        backdropPath: String? = nil
    ) {
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.title = title
        self.posterPath = posterPath
        self.backdropPath = backdropPath
    }

    init(item: WatchlistItem) {
        self.init(
            tmdbId: item.tmdbId,
            mediaType: item.mediaType,
            title: item.title,
            posterPath: item.posterPath,
            backdropPath: item.backdropPath
        )
    }
}

private struct WatchlistCard: View, Equatable {
    let item: WatchlistCardSnapshot
    var overridePosterPath: String? = nil
    var isFirstInRow: Bool = false

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 20

    private var focusId: String {
        "collection_\(CustomArtwork.makeKey(tmdbId: item.tmdbId, mediaType: item.mediaType))"
    }

    static func == (lhs: WatchlistCard, rhs: WatchlistCard) -> Bool {
        lhs.item == rhs.item &&
        lhs.overridePosterPath == rhs.overridePosterPath &&
        lhs.isFirstInRow == rhs.isFirstInRow
    }

    var body: some View {
        NavigationLink(destination: destinationView) {
            VStack(alignment: .leading, spacing: 10) {
                // Poster
                ZStack(alignment: .topTrailing) {
                    if let path = overridePosterPath ?? item.posterPath ?? item.backdropPath,
                       let url = TMDBService.shared.imageURL(path: path, size: "w500") {
                        AuraCachedImage(url: url, targetSize: CGSize(width: 260, height: 390)) { image in
                            image
                                .resizable()
                                .aspectRatio(2/3, contentMode: .fill)
                                .frame(width: 260, height: 390)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        } placeholder: {
                            placeholder
                        }
                    } else {
                        placeholder
                    }

                    // Media badge
                    Text(item.mediaType == "series" ? "SERIES" : item.mediaType.uppercased())
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 5))
                        .padding(10)
                }
                .frame(width: 260, height: 390)
                .auraNativeArtworkFocusShape(cornerRadius: 14)

                // Title
                Text(item.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(width: 260, alignment: .leading)
            }
        }
        .buttonStyle(.borderless)
        .focused($isFocused)
        .accessibilityIdentifier("card-watchlist-\(item.mediaType)-\(item.tmdbId)")
        .accessibilityLabel(item.title)
        .accessibilityHint("Opens details")
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Collections", itemId: focusId)
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Collections")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Collections") == focusId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: item.tmdbId,
            mediaType: item.mediaType,
            title: item.title,
            posterPath: overridePosterPath ?? item.posterPath,
            backdropPath: item.backdropPath,
            initialWatched: false
        ))
    }

    @ViewBuilder
    private var destinationView: some View {
        if item.mediaType == "series" {
            SeriesDetailView(
                tmdbId: item.tmdbId,
                initialTitle: item.title,
                initialPosterPath: overridePosterPath ?? item.posterPath,
                initialBackdropPath: item.backdropPath
            )
        } else {
            MovieDetailView(
                tmdbId: item.tmdbId,
                initialTitle: item.title,
                initialPosterPath: overridePosterPath ?? item.posterPath,
                initialBackdropPath: item.backdropPath
            )
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Color.auraCardSurface)
            .frame(width: 260, height: 390)
            .overlay {
                Image(systemName: item.mediaType == "series" ? "tv" : "film")
                    .font(.system(size: 40))
                    .foregroundStyle(.white.opacity(0.25))
            }
    }
}
