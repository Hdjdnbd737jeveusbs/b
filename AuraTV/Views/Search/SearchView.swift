import SwiftUI

// MARK: - Search View (Native tvOS Horizontal Keyboard + 16:9 Results Grid)

struct SearchView: View {
    let viewModel: SearchViewModel

    @State private var navMemory = AuraNavigationMemory.shared
    @State private var selectedDetailResult: TMDBSearchResult?
    @State private var lastSelectedResultKey: String?
    @FocusState private var focusedItem: SearchFocusTarget?

    @ScaledMetric(relativeTo: .title3) private var sectionHeaderSize: CGFloat = 26
    @ScaledMetric(relativeTo: .title3) private var guidanceTitleSize: CGFloat = 28
    @ScaledMetric(relativeTo: .body) private var guidanceBodySize: CGFloat = 19

    enum SearchFocusTarget: Hashable {
        case clear
        case retry
        case recent(String)
        case result(String)
    }

    init(viewModel: SearchViewModel) {
        self.viewModel = viewModel
    }

    @MainActor
    init() {
        self.viewModel = SearchViewModel()
    }

    private var trimmedQuery: String {
        viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasAnyResults: Bool {
        !viewModel.searchResults.isEmpty || !viewModel.addonSearchResults.isEmpty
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

            ZStack {
                AuraColorSystem.charcoalCanvas.ignoresSafeArea()

                Group {
                    if trimmedQuery.isEmpty {
                        idleGuidanceContent(horizontalInset: horizontalInset)
                    } else if (viewModel.isSearching || viewModel.isDebouncePending) && !hasAnyResults {
                        loadingStateView
                    } else if let errorMessage = viewModel.error, !hasAnyResults {
                        failureStateView(message: errorMessage)
                    } else if viewModel.hasCompletedSearch && !hasAnyResults {
                        noResultsStateView
                    } else {
                        resultsContent(
                            gridColumns: gridColumns,
                            horizontalInset: horizontalInset,
                            cardSize: cardSize
                        )
                    }
                }
            }
        }
        .searchable(
            text: Binding(
                get: { viewModel.query },
                set: { viewModel.query = $0 }
            ),
            prompt: "Titles, networks, studios, franchises"
        )
        .onSubmit(of: .search) {
            viewModel.submitCurrentQueryImmediately()
            if let first = viewModel.searchResults.first {
                focusedItem = .result(first.uniqueKey)
            }
        }
        .navigationDestination(item: $selectedDetailResult) { result in
            detailDestination(for: result)
        }
        .onChange(of: selectedDetailResult) { oldValue, newValue in
            if oldValue != nil && newValue == nil, let restoreKey = lastSelectedResultKey {
                Task { @MainActor in
                    await Task.yield()
                    focusedItem = .result(restoreKey)
                }
            }
        }
        .onChange(of: focusedItem) { _, target in
            guard case .result(let key) = target else { return }
            AuraNavigationMemory.shared.recordFocus(tab: "Search", itemId: "search_\(key)")
            if let match = viewModel.searchResults.first(where: { $0.uniqueKey == key }) {
                AppThemeCoordinator.shared.updateFocusedArtwork(
                    posterPath: match.posterPath,
                    backdropPath: match.backdropPath ?? match.posterPath
                )
            }
        }
        .onAppear {
            viewModel.resumePendingSearchIfNeeded()
            if focusedItem == nil,
               let saved = AuraNavigationMemory.shared.lastFocusedId(for: "Search"),
               saved.hasPrefix("search_") {
                let key = String(saved.dropFirst("search_".count))
                if viewModel.searchResults.contains(where: { $0.uniqueKey == key }) {
                    focusedItem = .result(key)
                }
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Search")) { _, _ in
            if let saved = AuraNavigationMemory.shared.lastFocusedId(for: "Search"),
               saved.hasPrefix("search_") {
                let key = String(saved.dropFirst("search_".count))
                if viewModel.searchResults.contains(where: { $0.uniqueKey == key }) {
                    focusedItem = .result(key)
                }
            }
        }
        .onChange(of: viewModel.searchResults) { _, results in
            if let first = results.first {
                AppThemeCoordinator.shared.updateFocusedArtwork(
                    posterPath: first.posterPath,
                    backdropPath: first.backdropPath ?? first.posterPath
                )
            }
        }
        .onDisappear {
            viewModel.stopPrefetching()
        }
    }

    // MARK: - Initial Guidance (Approved Reference Layout Beneath Native Keyboard)

    @ViewBuilder
    private func idleGuidanceContent(horizontalInset: CGFloat) -> some View {
        VStack(spacing: 48) {
            Spacer(minLength: 36)

            HStack(alignment: .top, spacing: 20) {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(AuraColorSystem.metadataGray)
                    .padding(.top, 3)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Find something to watch")
                        .font(.system(size: guidanceTitleSize, weight: .bold))
                        .foregroundStyle(.white)

                    Text("Type a title, or a network (HBO, CBS), a studio (Pixar, A24) or a franchise (MCU, LOTR, ASOIAF).\nPick one to view details and available streams.")
                        .font(.system(size: guidanceBodySize, weight: .regular))
                        .foregroundStyle(AuraColorSystem.metadataGray)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 880, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("search-guidance-empty")

            if !viewModel.recentSearches.isEmpty {
                recentSearchesBar
                    .padding(.horizontal, horizontalInset)
                    .focusSection()
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var recentSearchesBar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Recent Searches")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.84))
                Spacer()
                AuraNativeCapsuleButton(title: "Clear", systemImage: "trash") {
                    viewModel.clearRecentSearches()
                }
                .controlSize(.small)
                .accessibilityIdentifier("search-clear-recent")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                AuraNativeGlassActionGroup(spacing: 14) {
                    ForEach(viewModel.recentSearches, id: \.self) { term in
                        AuraNativeCapsuleButton(
                            title: term,
                            systemImage: "clock.arrow.circlepath"
                        ) {
                            viewModel.selectRecentSearch(term)
                        }
                        .focused($focusedItem, equals: .recent(term))
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    // MARK: - Loading, Empty & Failure States

    private var loadingStateView: some View {
        VStack(spacing: 18) {
            Spacer()
            ProgressView()
                .scaleEffect(1.3)
                .tint(.white)
            Text("Searching…")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(AuraColorSystem.metadataGray)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search-loading-state")
    }

    private func failureStateView(message: String) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(AuraColorSystem.metadataGray)

            Text("Search Unavailable")
                .font(.system(size: guidanceTitleSize, weight: .bold))
                .foregroundStyle(.white)

            Text(message)
                .font(.system(size: guidanceBodySize))
                .foregroundStyle(AuraColorSystem.metadataGray)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 720)

            AuraNativeGlassActionGroup(spacing: 16) {
                AuraNativeCapsuleButton(title: "Try Again", systemImage: AuraSymbols.rewatch, prominent: true) {
                    viewModel.retrySearch()
                }
                .focused($focusedItem, equals: .retry)
                .accessibilityIdentifier("search-retry-button")

                AuraNativeCapsuleButton(title: "Clear Search", systemImage: AuraSymbols.dismiss) {
                    viewModel.clearSearch()
                }
                .focused($focusedItem, equals: .clear)
                .accessibilityIdentifier("search-clear-button")
            }
            .padding(.top, 8)
            .focusSection()

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-error-state")
    }

    private var noResultsStateView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(AuraColorSystem.metadataGray)

            Text("No Results for \"\(trimmedQuery)\"")
                .font(.system(size: guidanceTitleSize, weight: .bold))
                .foregroundStyle(.white)

            Text("Try a different title, network, studio, or franchise.")
                .font(.system(size: guidanceBodySize))
                .foregroundStyle(AuraColorSystem.metadataGray)

            AuraNativeCapsuleButton(title: "Clear Search", systemImage: AuraSymbols.dismiss) {
                viewModel.clearSearch()
            }
            .controlSize(.small)
            .focused($focusedItem, equals: .clear)
            .accessibilityIdentifier("search-clear-button")
            .padding(.top, 8)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-empty-state")
    }

    // MARK: - Results Grid (Unified 4-Column 16:9 Catalog Geometry)

    @ViewBuilder
    private func resultsContent(
        gridColumns: [GridItem],
        horizontalInset: CGFloat,
        cardSize: CGSize
    ) -> some View {
        let movieResults = viewModel.searchResults.filter { $0.isMovie }
        let seriesResults = viewModel.searchResults.filter { !$0.isMovie }

        ScrollViewReader { scrollProxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 36) {
                    HStack(spacing: 14) {
                        AuraNativeCapsuleButton(title: "Clear", systemImage: AuraSymbols.dismiss) {
                            viewModel.clearSearch()
                        }
                        .controlSize(.small)
                        .focused($focusedItem, equals: .clear)
                        .accessibilityIdentifier("search-clear-button")

                        if let banner = viewModel.matchedContextBanner {
                            Text(banner)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.10), in: Capsule(style: .continuous))
                                .accessibilityIdentifier("search-context-banner")
                        }

                        if viewModel.isSearching {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        }

                        Spacer()
                    }
                    .padding(.horizontal, horizontalInset)
                    .padding(.top, 12)
                    .focusSection()

                    if !movieResults.isEmpty {
                        resultSection(
                            title: "Movies",
                            items: movieResults,
                            gridColumns: gridColumns,
                            horizontalInset: horizontalInset,
                            cardSize: cardSize
                        )
                    }

                    if !seriesResults.isEmpty {
                        resultSection(
                            title: "Series",
                            items: seriesResults,
                            gridColumns: gridColumns,
                            horizontalInset: horizontalInset,
                            cardSize: cardSize
                        )
                    }

                    if !viewModel.addonSearchResults.isEmpty {
                        AddonCatalogShelfView(
                            catalog: LoadedAddonCatalog(
                                addonName: "Addon Catalogs",
                                addonURL: "search",
                                catalogId: "search",
                                catalogName: "From Installed Addons",
                                mediaType: "mixed",
                                items: viewModel.addonSearchResults
                            ),
                            memoryTabKey: "Search"
                        )
                    }
                }
                .padding(.bottom, 72)
            }
            .scrollClipDisabled()
            .onChange(of: focusedItem) { _, target in
                if case .result(let key) = target {
                    scrollProxy.scrollTo(key, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func resultSection(
        title: String,
        items: [TMDBSearchResult],
        gridColumns: [GridItem],
        horizontalInset: CGFloat,
        cardSize: CGSize
    ) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: sectionHeaderSize, weight: .bold))
                    .foregroundStyle(.white)

                Text("\(items.count)")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AuraColorSystem.metadataGray)
            }
            .padding(.horizontal, horizontalInset)

            LazyVGrid(columns: gridColumns, spacing: 36) {
                ForEach(items, id: \.uniqueKey) { result in
                    SearchResultCardView(
                        result: result,
                        cardSize: cardSize,
                        isFocused: focusedItem == .result(result.uniqueKey),
                        onActivate: {
                            viewModel.recordSelection(viewModel.query)
                            lastSelectedResultKey = result.uniqueKey
                            AuraNavigationMemory.shared.recordFocus(tab: "Search", itemId: "search_\(result.uniqueKey)")
                            selectedDetailResult = result
                        }
                    )
                    .equatable()
                    .focused($focusedItem, equals: .result(result.uniqueKey))
                    .id(result.uniqueKey)
                }
            }
            .padding(.horizontal, horizontalInset)
            .focusSection()
        }
    }

    @ViewBuilder
    private func detailDestination(for result: TMDBSearchResult) -> some View {
        let year = result.displayDate.count >= 4 ? String(result.displayDate.prefix(4)) : nil
        if result.isMovie {
            MovieDetailView(
                tmdbId: result.id,
                initialTitle: result.displayTitle,
                initialOverview: result.overview,
                initialPosterPath: result.posterPath,
                initialBackdropPath: result.backdropPath,
                initialYear: year,
                initialVoteAverage: result.voteAverage
            )
        } else {
            SeriesDetailView(
                tmdbId: result.id,
                initialTitle: result.displayTitle,
                initialOverview: result.overview,
                initialPosterPath: result.posterPath,
                initialBackdropPath: result.backdropPath,
                initialYear: year,
                initialVoteAverage: result.voteAverage
            )
        }
    }
}

// MARK: - Unified 16:9 Search Result Card (Consistent Catalog Geometry & Native Focus)

private struct SearchResultCardView: View, Equatable {
    let result: TMDBSearchResult
    let cardSize: CGSize
    let isFocused: Bool
    let onActivate: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 20

    static func == (lhs: SearchResultCardView, rhs: SearchResultCardView) -> Bool {
        lhs.result == rhs.result &&
        lhs.cardSize == rhs.cardSize &&
        lhs.isFocused == rhs.isFocused
    }

    private var yearString: String? {
        result.displayDate.count >= 4 ? String(result.displayDate.prefix(4)) : nil
    }

    private var mediaKindLabel: String {
        result.isMovie ? "Movie" : "Series"
    }

    private var accessibleSubtitle: String {
        AuraMediaMetadataLineView.accessibleText(
            year: yearString,
            rating: result.voteAverage,
            genre: mediaKindLabel,
            fallbackText: mediaKindLabel,
            placement: .afterYear
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onActivate) {
                let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
                    paths: [result.backdropPath, result.posterPath],
                    role: .catalogCard
                )

                Group {
                    if let primaryURL = candidateURLs.first {
                        AuraCachedImage(
                            url: primaryURL,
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
                            placeholder
                        }
                    } else {
                        placeholder
                    }
                }
                .frame(width: cardSize.width, height: cardSize.height)
                .auraNativeArtworkFocusShape(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .accessibilityIdentifier("card-search-\(result.mediaType ?? "m")-\(result.id)")
            .accessibilityLabel("\(result.displayTitle), \(accessibleSubtitle)")
            .accessibilityHint("Opens details for \(result.displayTitle)")
            .modifier(MediaPosterContextMenuModifier(
                tmdbId: result.id,
                mediaType: result.isMovie ? "movie" : "series",
                title: result.displayTitle,
                posterPath: result.posterPath,
                backdropPath: result.backdropPath,
                initialWatched: false
            ))

            VStack(alignment: .leading, spacing: 4) {
                Text(result.displayTitle)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                AuraMediaMetadataLineView(
                    year: yearString,
                    rating: result.voteAverage,
                    genre: mediaKindLabel,
                    fallbackText: mediaKindLabel,
                    placement: .afterYear,
                    fontSize: 16,
                    foregroundColor: AuraColorSystem.metadataGray,
                    starColor: AuraColorSystem.metadataGray
                )
            }
            .frame(width: cardSize.width, alignment: .leading)
            .offset(y: isFocused ? 12 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
            .allowsHitTesting(false)
        }
    }

    private var placeholder: some View {
        AuraShimmerPlaceholderView(
            cornerRadius: AuraDesignMetrics.cardCornerRadius,
            iconName: result.isMovie ? "film" : "tv"
        )
        .frame(width: cardSize.width, height: cardSize.height)
    }
}
