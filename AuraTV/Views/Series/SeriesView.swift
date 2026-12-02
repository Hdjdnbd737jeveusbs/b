import SwiftUI
import SwiftData

// MARK: - Series View (16:9 Title Cards Grid with Safe-Area Clearance)

struct SeriesView: View {
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]
    let viewModel: SeriesViewModel
    @State private var navMemory = AuraNavigationMemory.shared
    @SceneStorage("auratv.seriesCategoryRaw") private var storedCategoryRaw: String = SeriesCategory.popular.rawValue
    @State private var didRestoreSceneCategory: Bool = false

    init(viewModel: SeriesViewModel = SeriesViewModel()) {
        self.viewModel = viewModel
    }

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "OLED Black"
    }

    private var customBackdrops: [Int: String] {
        Dictionary(
            artworkOverrides.filter { $0.mediaType == "series" }.compactMap { item in
                item.customBackdropPath.map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let horizontalInset: CGFloat = 80
            let cardWidth: CGFloat = 400
            let spacing: CGFloat = 32
            let availableWidth = max(geometry.size.width - (horizontalInset * 2), cardWidth)
            let columnCount = max(1, Int((availableWidth + spacing) / (cardWidth + spacing)))
            let gridColumns = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: columnCount)
            let currentSeries = viewModel.series(for: viewModel.selectedCategory)

            ZStack {
                ambientBackdropView

                VStack(alignment: .leading, spacing: 28) {
                    categoryBar
                        .padding(.horizontal, horizontalInset)
                        .focusSection()

                    ScrollViewReader { scrollProxy in
                        let seriesURLs: [URL] = currentSeries.compactMap {
                            let path = customBackdrops[$0.id] ?? $0.backdropPath ?? $0.posterPath
                            return TMDBService.shared.imageURL(path: path, size: "w780")
                        }
                        ScrollView(.vertical, showsIndicators: false) {
                            Color.clear
                                .frame(height: 1)
                                .background(
                                    GeometryReader { geo in
                                        let y = geo.frame(in: .named("seriesScroll")).minY
                                        Color.clear
                                            .onChange(of: y) { _, newY in
                                                AuraNavigationMemory.shared.setTopNavHidden(newY < -30)
                                            }
                                    }
                                )

                            LazyVGrid(columns: gridColumns, spacing: 36) {
                                ForEach(Array(currentSeries.enumerated()), id: \.element.id) { index, series in
                                    SeriesCardView(
                                        series: series,
                                        overrideBackdropPath: customBackdrops[series.id],
                                        cardWidth: cardWidth,
                                        isFirstInRow: index % columnCount == 0,
                                        memoryTabKey: "Series"
                                    )
                                    .equatable()
                                    .id("series_\(series.id)")
                                    .onAppear {
                                        AuraImageCache.shared.prefetchWindow(
                                            urls: seriesURLs,
                                            currentIndex: index,
                                            lookahead: 6,
                                            targetSize: CGSize(width: cardWidth, height: (cardWidth * 9.0 / 16.0).rounded())
                                        )
                                    }
                                }
                            }
                            .padding(.horizontal, horizontalInset)
                            .padding(.top, 8)
                            .padding(.bottom, 60)

                            if !viewModel.addonSeriesCatalogs.isEmpty {
                                VStack(alignment: .leading, spacing: 26) {
                                    ForEach(viewModel.addonSeriesCatalogs) { catalog in
                                        AddonCatalogShelfView(
                                            catalog: catalog,
                                            memoryTabKey: "Series"
                                        )
                                    }
                                }
                                .padding(.bottom, 60)
                            }
                        }
                        .coordinateSpace(name: "seriesScroll")
                        .focusSection()
                        .auraSoftScrollEdge(.vertical)
                        .onChange(of: navMemory.restoreTick(for: "Series")) { _, _ in
                            if let scrollTarget = AuraNavigationMemory.shared.lastScrollId(for: "Series") {
                                var noAnim = Transaction()
                                noAnim.disablesAnimations = true
                                withTransaction(noAnim) {
                                    scrollProxy.scrollTo(scrollTarget, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            if !didRestoreSceneCategory {
                didRestoreSceneCategory = true
                if let saved = SeriesCategory(rawValue: storedCategoryRaw),
                   viewModel.selectedCategory != saved {
                    viewModel.selectedCategory = saved
                } else {
                    storedCategoryRaw = viewModel.selectedCategory.rawValue
                }
            }
        }
        .task {
            await viewModel.loadSeries()
            if let first = viewModel.series(for: viewModel.selectedCategory).first ?? viewModel.popularSeries.first {
                AppThemeCoordinator.shared.updateFocusedArtwork(
                    posterPath: first.posterPath,
                    backdropPath: customBackdrops[first.id] ?? first.backdropPath
                )
            }
        }
        .onChange(of: AIOStreamsService.shared.addonsRevision) { _, _ in
            Task {
                await viewModel.refreshAddonCatalogs(force: true)
            }
        }
        .onChange(of: viewModel.selectedCategory) { _, newCategory in
            storedCategoryRaw = newCategory.rawValue
            AuraNavigationMemory.shared.clearPendingRestoreFocus(tab: "Series")
            viewModel.prefetchSeries(Array(viewModel.series(for: newCategory).prefix(20)))
        }
        .onDisappear {
            viewModel.stopPrefetchingCurrent()
        }
    }

    // MARK: - Ambient Backdrop

    @ViewBuilder
    private var ambientBackdropView: some View {
        let targetSeries = viewModel.series(for: viewModel.selectedCategory).first ?? viewModel.popularSeries.first
        let fallbackPath = targetSeries.flatMap { customBackdrops[$0.id] ?? $0.backdropPath ?? $0.posterPath }
        AuraDynamicBackgroundView(
            styleSetting: backgroundStyle,
            fallbackBackdropURL: TMDBService.shared.imageURL(path: fallbackPath, size: "w780")
        )
    }

    // MARK: - Scaled 56pt Category Bar (Isolated Leaf Focus)

    @ViewBuilder
    private var categoryBar: some View {
        HStack(spacing: 20) {
            ForEach(SeriesCategory.allCases) { category in
                SeriesCategoryPillButton(
                    title: category.rawValue,
                    isSelected: viewModel.selectedCategory == category,
                    isFirst: category == SeriesCategory.allCases.first,
                    itemId: "series_cat_\(category.rawValue)"
                ) {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        viewModel.selectedCategory = category
                    }
                }
            }
        }
    }
}

private struct SeriesCategoryPillButton: View {
    let title: String
    let isSelected: Bool
    let isFirst: Bool
    let itemId: String
    let action: () -> Void

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .padding(.horizontal, 28)
                .frame(height: 56)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(isSelected ? Color.auraActiveDarkGlassTint : Color.auraDarkGlassTint)
        .focused($isFocused)
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Series", itemId: itemId)
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Series")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Series") == itemId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }
}
