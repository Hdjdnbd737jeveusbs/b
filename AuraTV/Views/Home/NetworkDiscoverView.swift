import SwiftUI

// MARK: - Studio / Network Filtered TMDB Discover Grid

struct NetworkDiscoverView: View {
    let provider: StudioNetworkProvider

    @Environment(\.dismiss) private var dismiss
    @State private var detailToken = UUID()
    @State private var movies: [TMDBMovie] = []
    @State private var series: [TMDBSeries] = []
    @State private var currentPage: Int = 1
    @State private var isLoading: Bool = true
    @State private var isLoadingMore: Bool = false
    @State private var hasMorePages: Bool = true

    private let gridColumns = [
        GridItem(.adaptive(minimum: 340, maximum: 415), spacing: 36)
    ]

    var body: some View {
        ZStack {
            Color.auraBackground
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 36) {
                    VStack(alignment: .leading, spacing: 8) {
                        StudioLogoMarkView(provider: provider, large: true)

                        Text(provider.subtitle)
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(Color.auraSecondaryText)
                    }
                    .padding(.horizontal, 80)
                    .padding(.top, 72)

                    if isLoading && movies.isEmpty && series.isEmpty {
                        ProgressView()
                            .scaleEffect(1.4)
                            .tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 360)
                    } else if provider.filterKind == .movieCompany {
                        let urls: [URL] = movies.compactMap {
                            TMDBService.shared.imageURL(path: $0.posterPath ?? $0.backdropPath, size: "w500")
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 280), spacing: 36)], spacing: 44) {
                            ForEach(Array(movies.enumerated()), id: \.element.id) { idx, movie in
                                PosterCardView(
                                    movie: movie,
                                    posterWidth: 256,
                                    memoryTabKey: nil
                                )
                                .equatable()
                                .onAppear {
                                    AuraImageCache.shared.prefetchWindow(
                                        urls: urls,
                                        currentIndex: idx,
                                        lookahead: 6,
                                        targetSize: CGSize(width: 256, height: 384)
                                    )
                                    if idx >= max(0, movies.count - 6) {
                                        Task { await loadMoreIfNeeded() }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 80)
                    } else {
                        let urls: [URL] = series.compactMap {
                            TMDBService.shared.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
                        }
                        LazyVGrid(columns: gridColumns, spacing: 44) {
                            ForEach(Array(series.enumerated()), id: \.element.id) { idx, show in
                                SeriesCardView(
                                    series: show,
                                    cardWidth: 396,
                                    memoryTabKey: nil
                                )
                                .equatable()
                                .onAppear {
                                    AuraImageCache.shared.prefetchWindow(
                                        urls: urls,
                                        currentIndex: idx,
                                        lookahead: 6,
                                        targetSize: CGSize(width: 396, height: 223)
                                    )
                                    if idx >= max(0, series.count - 6) {
                                        Task { await loadMoreIfNeeded() }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 80)
                    }

                    if isLoadingMore {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    }
                }
                .padding(.bottom, 90)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            AuraNavigationMemory.shared.pushDetail(id: detailToken) {
                dismiss()
            }
        }
        .onDisappear {
            AuraNavigationMemory.shared.popDetail(id: detailToken)
        }
        .task(id: provider.id) {
            await loadInitial()
        }
    }

    private func loadInitial() async {
        isLoading = true
        currentPage = 1
        hasMorePages = true
        do {
            if provider.filterKind == .movieCompany {
                let page = try await Task.detached(priority: .userInitiated) { [provider] in
                    try await TMDBService.shared.discoverMoviesByStudio(provider, page: 1)
                }.value
                movies = page.results
                hasMorePages = 1 < page.totalPages
            } else {
                let page = try await Task.detached(priority: .userInitiated) { [provider] in
                    try await TMDBService.shared.discoverSeriesByNetwork(provider, page: 1)
                }.value
                series = page.results
                hasMorePages = 1 < page.totalPages
            }
        } catch {
            hasMorePages = false
        }
        isLoading = false
    }

    private func loadMoreIfNeeded() async {
        guard !isLoading, !isLoadingMore, hasMorePages else { return }
        isLoadingMore = true
        let nextPage = currentPage + 1
        defer { isLoadingMore = false }
        do {
            if provider.filterKind == .movieCompany {
                let page = try await Task.detached(priority: .userInitiated) { [provider, nextPage] in
                    try await TMDBService.shared.discoverMoviesByStudio(provider, page: nextPage)
                }.value
                let existing = Set(movies.map(\.id))
                let appended = page.results.filter { !existing.contains($0.id) }
                movies.append(contentsOf: appended)
                currentPage = nextPage
                hasMorePages = nextPage < page.totalPages
            } else {
                let page = try await Task.detached(priority: .userInitiated) { [provider, nextPage] in
                    try await TMDBService.shared.discoverSeriesByNetwork(provider, page: nextPage)
                }.value
                let existing = Set(series.map(\.id))
                let appended = page.results.filter { !existing.contains($0.id) }
                series.append(contentsOf: appended)
                currentPage = nextPage
                hasMorePages = nextPage < page.totalPages
            }
        } catch {
            hasMorePages = false
        }
    }
}

// MARK: - Crisp Monochrome White Studio Logos & Focusable Shelf Row

struct StudioLogoMarkView: View {
    let provider: StudioNetworkProvider
    var large: Bool = false

    var body: some View {
        let primarySize: CGFloat = large ? 48 : 34
        Group {
            switch provider.id {
            case "apple_tv_plus":
                HStack(spacing: large ? 10 : 7) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: primarySize, weight: .bold))
                    Text("tv+")
                        .font(.system(size: primarySize, weight: .bold, design: .rounded))
                        .tracking(-0.5)
                }
            case "hbo":
                Text("HBO")
                    .font(.system(size: primarySize + 2, weight: .black, design: .default))
                    .tracking(2.5)
            case "netflix":
                Text("NETFLIX")
                    .font(.system(size: primarySize - 3, weight: .black))
                    .tracking(3.2)
            case "a24":
                Text("A24")
                    .font(.system(size: primarySize + 2, weight: .heavy, design: .serif))
                    .tracking(4.5)
            case "fx":
                Text("FX")
                    .font(.system(size: primarySize + 4, weight: .black))
                    .italic()
                    .tracking(1.0)
            case "disney_plus":
                HStack(spacing: 4) {
                    Text("Disney")
                        .font(.system(size: primarySize - 1, weight: .bold, design: .serif))
                    Text("+")
                        .font(.system(size: primarySize, weight: .black))
                }
            default:
                Text(provider.badgeWordmark)
                    .font(.system(size: primarySize - 5, weight: .bold, design: .rounded))
                    .tracking(0.5)
            }
        }
        .foregroundStyle(.white)
    }
}

struct StudioNetworkCard: View, Equatable {
    let provider: StudioNetworkProvider
    var isFirstInRow: Bool = false

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared

    static func == (lhs: StudioNetworkCard, rhs: StudioNetworkCard) -> Bool {
        lhs.provider.id == rhs.provider.id && lhs.isFirstInRow == rhs.isFirstInRow
    }

    var body: some View {
        NavigationLink(destination: NetworkDiscoverView(provider: provider)) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isFocused ? 0.16 : 0.08),
                                Color.white.opacity(isFocused ? 0.09 : 0.04)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                StudioLogoMarkView(provider: provider, large: false)
            }
            .frame(width: 280, height: 140)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        isFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                        lineWidth: isFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                    )
            )
            .shadow(
                color: isFocused ? Color.black.opacity(0.45) : .clear,
                radius: isFocused ? 16 : 0,
                y: isFocused ? 10 : 0
            )
            .scaleEffect(isFocused ? AuraFocusStyle.cardScale : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .auraLeftEdgeSidebarTrigger(isFirstInRow)
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: "studio_\(provider.id)")
                AuraNavigationMemory.shared.setHomeScrolledPastHero(true)
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Home") == "studio_\(provider.id)" {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }
}
