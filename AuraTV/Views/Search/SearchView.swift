import SwiftUI
import SwiftData

// MARK: - Search View (Native tvOS Top Horizontal-Keyboard Search)

struct SearchView: View {
    let viewModel: SearchViewModel
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var jumpToFirstResultTick: Int = 0
    @SceneStorage("auratv.searchQuery") private var storedSearchQuery: String = ""
    @State private var didRestoreSceneQuery: Bool = false

    init(viewModel: SearchViewModel = SearchViewModel()) {
        self.viewModel = viewModel
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 32) {
                if viewModel.isSearching {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity, minHeight: 420)
                } else if viewModel.searchResults.isEmpty && viewModel.addonSearchResults.isEmpty {
                    emptyStateView
                } else {
                    resultsShelves
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 64)
        }
        .background(Color.black.ignoresSafeArea())
        .searchable(
            text: Binding(
                get: { viewModel.query },
                set: {
                    viewModel.query = $0
                    storedSearchQuery = $0
                }
            ),
            prompt: "Titles, networks, studios, franchises"
        )
        .onAppear {
            if !didRestoreSceneQuery {
                didRestoreSceneQuery = true
                if viewModel.query.isEmpty && !storedSearchQuery.isEmpty {
                    viewModel.query = storedSearchQuery
                } else if !viewModel.query.isEmpty {
                    storedSearchQuery = viewModel.query
                }
            }
        }
        .onChange(of: viewModel.query) { _, newQuery in
            storedSearchQuery = newQuery
        }
        .onSubmit(of: .search) {
            if !viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                viewModel.recordSelection(viewModel.query)
                if !viewModel.searchResults.isEmpty {
                    jumpToFirstResultTick += 1
                }
            }
        }
        .onDisappear {
            viewModel.stopPrefetching()
        }
    }

    // MARK: - Full-Width Results Shelves

    @ViewBuilder
    private var resultsShelves: some View {
        let movieResults = viewModel.searchResults.filter { $0.isMovie }
        let seriesResults = viewModel.searchResults.filter { !$0.isMovie }
        let firstOverall = movieResults.first ?? seriesResults.first

        if !movieResults.isEmpty {
            MediaRowView(title: "Movies") {
                ForEach(Array(movieResults.enumerated()), id: \.element.id) { index, result in
                    SearchResultCard(
                        result: result,
                        cardWidth: 400,
                        isFirstInRow: index == 0,
                        isFirstOverall: result.id == firstOverall?.id && result.mediaType == firstOverall?.mediaType,
                        jumpTick: jumpToFirstResultTick,
                        onSelect: { viewModel.recordSelection(viewModel.query) }
                    )
                    .equatable()
                    .id("search_\(result.mediaType ?? "m")_\(result.id)")
                }
            }
        }

        if !seriesResults.isEmpty {
            MediaRowView(title: "Series") {
                ForEach(Array(seriesResults.enumerated()), id: \.element.id) { index, result in
                    SearchResultCard(
                        result: result,
                        cardWidth: 400,
                        isFirstInRow: index == 0,
                        isFirstOverall: result.id == firstOverall?.id && result.mediaType == firstOverall?.mediaType,
                        jumpTick: jumpToFirstResultTick,
                        onSelect: { viewModel.recordSelection(viewModel.query) }
                    )
                    .equatable()
                    .id("search_\(result.mediaType ?? "tv")_\(result.id)")
                }
            }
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

    // MARK: - Empty State

    @ViewBuilder
    private var emptyStateView: some View {
        if viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(spacing: 26) {
                VStack(spacing: 10) {
                    Text("Find something to watch")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)

                    Text("Search for movies, TV shows, networks, studios, or franchises.")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(Color.auraSecondaryText)
                        .multilineTextAlignment(.center)
                }

                if !viewModel.recentSearches.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(viewModel.recentSearches, id: \.self) { term in
                                SearchHistoryActionButton(
                                    title: term,
                                    systemName: "clock.arrow.circlepath"
                                ) {
                                    viewModel.selectRecentSearch(term)
                                }
                            }

                            SearchHistoryActionButton(
                                title: "Clear Recent",
                                systemName: "trash"
                            ) {
                                viewModel.clearRecentSearches()
                            }
                        }
                        .padding(.horizontal, 80)
                        .padding(.vertical, 8)
                    }
                    .scrollClipDisabled()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 460)
        } else {
            ContentUnavailableView.search(text: viewModel.query)
                .frame(maxWidth: .infinity, minHeight: 460)
        }
    }
}

private struct SearchHistoryActionButton: View {
    let title: String
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemName)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 20)
            .frame(height: 46)
        }
        .buttonStyle(AuraDarkGlassButtonStyle(shape: Capsule()))
    }
}

// MARK: - Search Result Card (16:9 Landscape Card + Unboxed Text Underneath)

private struct SearchResultCard: View, Equatable {
    let result: TMDBSearchResult
    var cardWidth: CGFloat = 400
    var isFirstInRow: Bool = false
    var isFirstOverall: Bool = false
    var jumpTick: Int = 0
    var onSelect: (() -> Void)? = nil

    @FocusState private var isFocused: Bool
    @Namespace private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var navMemory = AuraNavigationMemory.shared

    private var cardHeight: CGFloat { (cardWidth * 9.0 / 16.0).rounded() }
    private var focusId: String { "search_\(result.mediaType ?? "m")_\(result.id)" }

    static func == (lhs: SearchResultCard, rhs: SearchResultCard) -> Bool {
        lhs.result.id == rhs.result.id &&
        lhs.result.mediaType == rhs.result.mediaType &&
        lhs.cardWidth == rhs.cardWidth &&
        lhs.isFirstInRow == rhs.isFirstInRow &&
        lhs.isFirstOverall == rhs.isFirstOverall &&
        lhs.jumpTick == rhs.jumpTick
    }

    private var subtitleLine: String {
        var parts: [String] = [result.isMovie ? "Movie" : "Series"]
        if result.displayDate.count >= 4 {
            parts.append(String(result.displayDate.prefix(4)))
        }
        if let vote = result.voteAverage, vote > 0 {
            parts.append("★ \(String(format: "%.1f", vote))")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let isReduceMotion = reduceMotion
        NavigationLink(
            destination: destinationView
                .navigationTransition(.zoom(sourceID: focusId, in: zoomNamespace))
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    if let path = result.backdropPath ?? result.posterPath,
                       let url = TMDBService.shared.imageURL(path: path, size: "w780") {
                        AuraCachedImage(url: url, targetSize: CGSize(width: cardWidth, height: cardHeight)) { image in
                            image
                                .resizable()
                                .aspectRatio(16/9, contentMode: .fill)
                                .frame(width: cardWidth, height: cardHeight)
                                .clipped()
                        } placeholder: {
                            placeholder
                        }
                    } else {
                        placeholder
                    }
                }
                .frame(width: cardWidth, height: cardHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isFocused ? Color.white : AuraFocusStyle.unfocusedStrokeColor, lineWidth: isFocused ? 2.5 : 1)
                )
                .scaleEffect(isFocused ? 1.04 : 1.0)
                .shadow(color: isFocused ? Color.black.opacity(0.45) : .clear, radius: 16, y: 8)
                .hoverEffect(.highlight)
                .animation(AuraMotion.adaptive(AuraMotion.smooth, reduceMotion: isReduceMotion), value: isFocused)

                VStack(alignment: .leading, spacing: 4) {
                    Text(result.displayTitle)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleLine)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.auraSecondaryText)
                        .lineLimit(1)
                }
                .frame(width: cardWidth, alignment: .leading)
            }
        }
        .matchedTransitionSource(id: focusId, in: zoomNamespace)
        .scrollTransition { content, phase in
            content
                .opacity(phase.isIdentity || isReduceMotion ? 1.0 : 0.86)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(result.displayTitle), \(subtitleLine)")
        .focused($isFocused)
        .onPlayPauseCommand {
            AuraNavigationMemory.shared.triggerContextNavigation(
                AuraContextNavigationTarget(
                    tmdbId: result.id,
                    mediaType: result.isMovie ? "movie" : "series",
                    autoPlay: true,
                    forcePicker: false,
                    title: result.displayTitle,
                    posterPath: result.posterPath,
                    backdropPath: result.backdropPath
                ),
                tabKey: "Search"
            )
        }
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Search", itemId: focusId)
            }
        }
        .onChange(of: jumpTick) { _, _ in
            if isFirstOverall {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Search")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Search") == focusId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
        .simultaneousGesture(TapGesture().onEnded { onSelect?() })
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: result.id,
            mediaType: result.isMovie ? "movie" : "series",
            title: result.displayTitle,
            posterPath: result.posterPath,
            backdropPath: result.backdropPath,
            initialWatched: false
        ))
    }

    @ViewBuilder
    private var destinationView: some View {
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

    private var placeholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: 14, iconName: result.isMovie ? "film" : "tv")
            .frame(width: cardWidth, height: cardHeight)
    }
}
