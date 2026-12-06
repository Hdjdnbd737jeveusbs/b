import SwiftUI
import SwiftData

// MARK: - Series View (16:9 Title Cards Grid with Safe-Area Clearance)

struct SeriesView: View {
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]
    let viewModel: SeriesViewModel
    @State private var navMemory = AuraNavigationMemory.shared

    init(viewModel: SeriesViewModel) {
        self.viewModel = viewModel
    }

    @MainActor
    init() {
        self.viewModel = SeriesViewModel()
    }

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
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
            let horizontalInset: CGFloat = AuraDesignMetrics.screenHorizontalMargin
            let cardWidth: CGFloat = AuraDesignMetrics.landscapeCardSize.width
            let spacing: CGFloat = AuraDesignMetrics.shelfCardSpacing
            let availableWidth = max(geometry.size.width - (horizontalInset * 2), cardWidth)
            let columnCount = max(1, Int((availableWidth + spacing) / (cardWidth + spacing)))
            let gridColumns = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: columnCount)
            let currentSeries = viewModel.series(for: viewModel.selectedCategory)

            ZStack {
                ambientBackdropView

                // Content clears the collapsed tvOS .sidebarAdaptable pill cleanly atop the native top safe area
                VStack(alignment: .leading, spacing: 26) {
                    categoryBar
                        .padding(.horizontal, horizontalInset)
                        .padding(.top, AuraDesignMetrics.catalogHeaderTopPadding)
                        .focusSection()

                    ScrollViewReader { scrollProxy in
                        let seriesURLs: [URL] = currentSeries.compactMap {
                            let path = customBackdrops[$0.id] ?? $0.backdropPath ?? $0.posterPath
                            return TMDBService.shared.imageURL(path: path, size: "w780")
                        }
                        ScrollView(.vertical, showsIndicators: false) {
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
                        .scrollClipDisabled()
                        .focusSection()
                        .onChange(of: navMemory.restoreTick(for: "Series")) { _, _ in
                            if let scrollTarget = AuraNavigationMemory.shared.lastScrollId(for: "Series") {
                                scrollProxy.scrollTo(scrollTarget, anchor: .center)
                            }
                        }
                    }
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
        Picker("Category", selection: Binding(
            get: { viewModel.selectedCategory },
            set: { newCategory in
                withAnimation(AuraMotion.quickSpring) {
                    viewModel.selectedCategory = newCategory
                }
            }
        )) {
            ForEach(SeriesCategory.allCases) { category in
                Text(category.rawValue).tag(category)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(maxWidth: 820)
        .accessibilityIdentifier("series-category-picker")
    }
}
