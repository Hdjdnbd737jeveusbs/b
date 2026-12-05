#if DEBUG
import SwiftUI

// MARK: - Debug-Only Native Controls Gallery (Phase 04 Design System Verification)

enum GalleryBackdropMode: String, CaseIterable, Identifiable {
    case darkMonochrome = "Dark Monochrome"
    case darkArtwork = "Dark Artwork"
    case brightArtwork = "Bright Artwork"

    var id: String { rawValue }

    static func initialFromProcessArguments() -> GalleryBackdropMode {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-galleryBackdrop"),
              args.indices.contains(idx + 1) else {
            return .darkMonochrome
        }
        switch args[idx + 1].lowercased() {
        case "darkartwork":
            return .darkArtwork
        case "brightartwork":
            return .brightArtwork
        default:
            return .darkMonochrome
        }
    }
}

private enum GalleryControlID: String, Hashable {
    case detailPlay = "gallery-detail-play"
    case detailResume = "gallery-detail-resume"
    case detailRewatch = "gallery-detail-rewatch"
    case detailTrailer = "gallery-detail-trailer"
    case detailWatchlist = "gallery-detail-watchlist"
    case detailWatched = "gallery-detail-watched"
    case detailArtwork = "gallery-detail-artwork"
    case detailMore = "gallery-detail-more"
    case styleAutomatic = "gallery-style-automatic"
    case styleBordered = "gallery-style-bordered"
    case styleBorderedProminent = "gallery-style-borderedProminent"
    case styleGlass = "gallery-style-glass"
    case styleGlassProminent = "gallery-style-glassProminent"
    case styleBorderless = "gallery-style-borderless"
    case styleCard = "gallery-style-card"
    case dialogueToggle = "gallery-dialogue-toggle"
    case alertTrigger = "gallery-show-alert"
    case mediaCardPlatter = "gallery-card-media-sample"
}

struct NativeControlGalleryView: View {
    @State private var backdropMode: GalleryBackdropMode = GalleryBackdropMode.initialFromProcessArguments()
    @State private var isInWatchlist: Bool = false
    @State private var isWatched: Bool = false
    @State private var dialogueBoostEnabled: Bool = true
    @State private var selectedSeason: Int = 1
    @State private var selectedStream: String = "4K HDR · Dolby Vision"
    @State private var segmentedFilter: String = "All"
    @State private var useExpandedDynamicType: Bool = false
    @State private var showAlert: Bool = false
    @State private var showConfirmation: Bool = false
    @State private var lastActionMessage: String = "Ready"
    @State private var measuredSizes: [GalleryControlID: CGSize] = [:]

    @FocusState private var focusedControl: GalleryControlID?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let streamOptions = [
        "4K HDR · Dolby Vision",
        "1080p REMUX · DTS-HD",
        "720p Web-DL · AAC"
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                backdropCanvas
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 36) {
                        diagnosticsHeader
                        detailActionBarSection
                        nativeButtonStylesSection
                        shapeAndSizeSection
                        systemSelectionControlsSection
                        mediaCardsGallerySection
                    }
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.vertical, 52)
                }
                .scrollClipDisabled()
                .dynamicTypeSize(useExpandedDynamicType ? .xxLarge : .large)
            }
        }
        .defaultFocus($focusedControl, .detailResume)
        .onAppear {
            if focusedControl == nil {
                focusedControl = .detailResume
            }
        }
        .alert("Monochrome System Alert", isPresented: $showAlert) {
            Button("Done", role: .none) {
                lastActionMessage = "Alert Done"
            }
            Button("Cancel", role: .cancel) {
                lastActionMessage = "Alert Cancelled"
            }
        } message: {
            Text("Verifies AccentColor and adaptive ink contrast without indigo/purple cast.")
        }
        .confirmationDialog("Select Action", isPresented: $showConfirmation, titleVisibility: .visible) {
            Button("Switch Artwork") {
                backdropMode = .darkArtwork
                lastActionMessage = "Switched to Dark Artwork"
            }
            Button("Mark Unwatched", role: .destructive) {
                isWatched = false
                lastActionMessage = "Marked Unwatched"
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - 3-State Background Surface Selector (100% Offline Deterministic)

    @ViewBuilder
    private var backdropCanvas: some View {
        switch backdropMode {
        case .darkMonochrome:
            LinearGradient(
                colors: [Color.black, AuraColorSystem.elevatedSurface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

        case .darkArtwork:
            ZStack(alignment: .trailing) {
                Color.black
                RadialGradient(
                    colors: [
                        Color(white: 0.34),
                        Color(white: 0.14),
                        Color.black
                    ],
                    center: UnitPoint(x: 0.78, y: 0.28),
                    startRadius: 30,
                    endRadius: 680
                )
                Image(systemName: "figure.stand")
                    .font(.system(size: 560, weight: .ultraLight))
                    .foregroundStyle(Color.white.opacity(0.18))
                    .offset(x: -140, y: 80)
                AuraCinematicScrim.detailLeftScrim
            }

        case .brightArtwork:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(white: 0.86),
                        Color(white: 0.72),
                        Color(white: 0.56)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color.white.opacity(0.85), Color.clear],
                    center: UnitPoint(x: 0.72, y: 0.22),
                    startRadius: 40,
                    endRadius: 620
                )
                LinearGradient(
                    colors: [Color.black.opacity(0.45), Color.clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
    }

    // MARK: - Live Inspection & Backdrop Selector Header

    private var diagnosticsHeader: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AuraTV · Native tvOS 27.2 Control Gallery")
                        .font(AuraTypography.sectionTitle)
                        .foregroundStyle(.primary)
                    Text("Focus: \(focusedControl?.rawValue ?? "none") \(focusedSizeReadout) · Action: \(lastActionMessage) · ReduceTransparency: \(reduceTransparency ? "On" : "Off") · ReduceMotion: \(reduceMotion ? "On" : "Off")")
                        .font(AuraTypography.tabularMetric)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("gallery-status-readout")
                }

                Spacer()

                Picker("Backdrop", selection: $backdropMode) {
                    ForEach(GalleryBackdropMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 580)
                .accessibilityIdentifier("gallery-backdrop-picker")
            }
        }
        .padding(24)
        .background(.ultraThinMaterial.opacity(backdropMode == .brightArtwork ? 0.55 : 0.35), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var focusedSizeReadout: String {
        guard let focusedControl, let size = measuredSizes[focusedControl] else {
            return "(measuring)"
        }
        return "(\(Int(size.width.rounded()))x\(Int(size.height.rounded()))pt)"
    }

    // MARK: - Section 1: Skyfall Reference Detail Action Bar Mock

    private var detailActionBarSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("1. Media Detail Action Bar Mock (GlassEffectContainer + Native Capsules & Circles)")
                .font(AuraTypography.sectionTitle)

            AuraNativeGlassActionGroup(spacing: AuraDesignMetrics.detailActionSpacing) {
                AuraNativeCapsuleButton(title: "Play", systemImage: AuraSymbols.play) {
                    lastActionMessage = "Play Tapped"
                }
                .focused($focusedControl, equals: .detailPlay)
                .measureControlFrame(.detailPlay, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailPlay.rawValue)

                AuraNativePlayCapsuleButton(title: "1h 43m", progress: 0.42) {
                    lastActionMessage = "Resume 1h 43m"
                }
                .focused($focusedControl, equals: .detailResume)
                .measureControlFrame(.detailResume, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailResume.rawValue)

                AuraNativeCapsuleButton(title: "Rewatch", systemImage: AuraSymbols.rewatch) {
                    lastActionMessage = "Rewatch"
                }
                .focused($focusedControl, equals: .detailRewatch)
                .measureControlFrame(.detailRewatch, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailRewatch.rawValue)

                AuraNativeCapsuleButton(title: "Trailer", systemImage: AuraSymbols.trailer) {
                    lastActionMessage = "Trailer"
                }
                .focused($focusedControl, equals: .detailTrailer)
                .measureControlFrame(.detailTrailer, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailTrailer.rawValue)

                AuraNativeCapsuleButton(
                    title: isInWatchlist ? "In Watchlist" : "Watchlist",
                    systemImage: isInWatchlist ? AuraSymbols.checkmark : AuraSymbols.add,
                    isSelected: isInWatchlist
                ) {
                    isInWatchlist.toggle()
                    lastActionMessage = isInWatchlist ? "Added to Watchlist" : "Removed from Watchlist"
                }
                .focused($focusedControl, equals: .detailWatchlist)
                .measureControlFrame(.detailWatchlist, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailWatchlist.rawValue)

                AuraNativeCircleButton(
                    systemImage: isWatched ? AuraSymbols.watchedFill : AuraSymbols.checkmark,
                    accessibilityTitle: isWatched ? "Marked as Watched" : "Mark as Watched",
                    isSelected: isWatched
                ) {
                    isWatched.toggle()
                    lastActionMessage = isWatched ? "Marked Watched" : "Marked Unwatched"
                }
                .focused($focusedControl, equals: .detailWatched)
                .measureControlFrame(.detailWatched, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailWatched.rawValue)

                AuraNativeCircleButton(systemImage: AuraSymbols.artwork, accessibilityTitle: "Change Artwork") {
                    let all = GalleryBackdropMode.allCases
                    if let idx = all.firstIndex(of: backdropMode) {
                        backdropMode = all[(idx + 1) % all.count]
                    }
                    lastActionMessage = "Backdrop: \(backdropMode.rawValue)"
                }
                .focused($focusedControl, equals: .detailArtwork)
                .measureControlFrame(.detailArtwork, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailArtwork.rawValue)

                AuraNativeMoreMenu {
                    Button {
                        lastActionMessage = "Play with Stream Picker"
                    } label: {
                        Label("Play with Stream Picker...", systemImage: "list.bullet.rectangle")
                    }
                    Button {
                        showConfirmation = true
                    } label: {
                        Label("Open Confirmation Dialog...", systemImage: AuraSymbols.info)
                    }
                }
                .focused($focusedControl, equals: .detailMore)
                .measureControlFrame(.detailMore, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.detailMore.rawValue)
            }
        }
    }

    // MARK: - Section 2: Native Button Styles Side-by-Side

    private var nativeButtonStylesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("2. Native tvOS ButtonStyle Comparison (.automatic, .bordered, .borderedProminent, .glass, .glassProminent, .borderless, .card)")
                .font(AuraTypography.sectionTitle)

            HStack(spacing: 20) {
                Button("Automatic") { lastActionMessage = ".automatic" }
                    .buttonStyle(.automatic)
                    .focused($focusedControl, equals: .styleAutomatic)
                    .measureControlFrame(.styleAutomatic, into: $measuredSizes)
                    .accessibilityIdentifier(GalleryControlID.styleAutomatic.rawValue)

                Button("Bordered") { lastActionMessage = ".bordered" }
                    .buttonStyle(.bordered)
                    .focused($focusedControl, equals: .styleBordered)
                    .measureControlFrame(.styleBordered, into: $measuredSizes)
                    .accessibilityIdentifier(GalleryControlID.styleBordered.rawValue)

                Button("Bordered Prominent") { lastActionMessage = ".borderedProminent" }
                    .buttonStyle(.borderedProminent)
                    .focused($focusedControl, equals: .styleBorderedProminent)
                    .measureControlFrame(.styleBorderedProminent, into: $measuredSizes)
                    .accessibilityIdentifier(GalleryControlID.styleBorderedProminent.rawValue)

                Button("Glass") { lastActionMessage = ".glass" }
                    .buttonStyle(.glass)
                    .focused($focusedControl, equals: .styleGlass)
                    .measureControlFrame(.styleGlass, into: $measuredSizes)
                    .accessibilityIdentifier(GalleryControlID.styleGlass.rawValue)

                Button("Glass Prominent") { lastActionMessage = ".glassProminent" }
                    .buttonStyle(.glassProminent)
                    .focused($focusedControl, equals: .styleGlassProminent)
                    .measureControlFrame(.styleGlassProminent, into: $measuredSizes)
                    .accessibilityIdentifier(GalleryControlID.styleGlassProminent.rawValue)

                Button("Borderless") { lastActionMessage = ".borderless" }
                    .buttonStyle(.borderless)
                    .focused($focusedControl, equals: .styleBorderless)
                    .measureControlFrame(.styleBorderless, into: $measuredSizes)
                    .accessibilityIdentifier(GalleryControlID.styleBorderless.rawValue)

                Button {
                    lastActionMessage = ".card"
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: AuraSymbols.movies)
                            .font(.title3)
                        Text(".card Style")
                            .font(AuraTypography.cardSubtitle)
                    }
                    .frame(width: 180, height: 100)
                    .background(AuraColorSystem.cardSurface)
                }
                .buttonStyle(.card)
                .focused($focusedControl, equals: .styleCard)
                .measureControlFrame(.styleCard, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.styleCard.rawValue)
            }
        }
    }

    // MARK: - Section 3: Shapes, Control Sizes & Disabled / Cancel States

    private var shapeAndSizeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("3. Native Border Shapes, Control Sizes & Semantic Roles")
                .font(AuraTypography.sectionTitle)

            HStack(spacing: 20) {
                Button("Capsule · Regular") {}
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)

                Button("RoundedRect · Large") {}
                    .buttonStyle(.glass)
                    .buttonBorderShape(.roundedRectangle)
                    .controlSize(.large)

                Button {
                } label: {
                    Image(systemName: AuraSymbols.subtitles)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .accessibilityLabel("Circle Subtitles")

                Button("Disabled Glass") {}
                    .buttonStyle(.glass)
                    .disabled(true)

                Button("Done") { lastActionMessage = "Done" }
                    .buttonStyle(.glassProminent)

                Button("Cancel", role: .cancel) { lastActionMessage = "Cancelled" }
                    .buttonStyle(.glass)
            }
        }
    }

    // MARK: - Section 4: Pickers, Toggles, Progress, Menus & ContextMenu

    private var systemSelectionControlsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("4. System Selection, Toggles, Progress & Modal Triggers")
                .font(AuraTypography.sectionTitle)

            HStack(alignment: .top, spacing: 36) {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Season", selection: $selectedSeason) {
                        Text("Season 1").tag(1)
                        Text("Season 2").tag(2)
                        Text("Season 3").tag(3)
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("gallery-season-picker")

                    Picker("Filter", selection: $segmentedFilter) {
                        Text("All").tag("All")
                        Text("4K").tag("4K")
                        Text("HDR").tag("HDR")
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 420)

                    Menu {
                        ForEach(streamOptions, id: \.self) { option in
                            Button(option) {
                                selectedStream = option
                                lastActionMessage = option
                            }
                        }
                    } label: {
                        Label("Stream: \(selectedStream)", systemImage: "play.square.stack")
                    }
                    .buttonStyle(.glass)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Enhance Dialogue (Boost)", isOn: $dialogueBoostEnabled)
                        .focused($focusedControl, equals: .dialogueToggle)
                        .measureControlFrame(.dialogueToggle, into: $measuredSizes)
                        .accessibilityIdentifier(GalleryControlID.dialogueToggle.rawValue)

                    Toggle("Preview .xxLarge Dynamic Type", isOn: $useExpandedDynamicType)

                    HStack(spacing: 24) {
                        ProgressView()
                        ProgressView(value: 0.65)
                            .frame(width: 240)
                    }
                }
                .frame(maxWidth: 500)

                VStack(alignment: .leading, spacing: 14) {
                    Button("Show System Alert") {
                        showAlert = true
                    }
                    .buttonStyle(.borderedProminent)
                    .focused($focusedControl, equals: .alertTrigger)
                    .measureControlFrame(.alertTrigger, into: $measuredSizes)
                    .accessibilityIdentifier(GalleryControlID.alertTrigger.rawValue)

                    Button("Long-Press / Context Menu Row") {
                        lastActionMessage = "Context Trigger Selected"
                    }
                    .buttonStyle(.glass)
                    .contextMenu {
                        Button("Resume from Start", systemImage: AuraSymbols.play) {
                            lastActionMessage = "Context: Resume"
                        }
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            lastActionMessage = "Context: Remove"
                        }
                    }
                }
            }
        }
    }

    // MARK: - Section 5: Native Media Card Lockups (.borderless vs .card)

    private var mediaCardsGallerySection: some View {
        let previewMovie = TMDBMovie(
            id: 37724,
            title: "Skyfall",
            overview: "James Bond investigates an attack on MI6.",
            posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg",
            backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
            releaseDate: "2012-10-25",
            voteAverage: 7.3,
            genreIds: [28, 12],
            adult: false,
            popularity: 80.0
        )
        let previewSeries = TMDBSeries(
            id: 1396,
            name: "Breaking Bad",
            overview: "A chemistry teacher turns to manufacturing.",
            posterPath: "/ggFHVNu6YYI5L9pCfOacjizRGt.jpg",
            backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
            firstAirDate: "2008-01-20",
            voteAverage: 8.9,
            genreIds: [18, 80],
            popularity: 95.0,
            originCountry: ["US"]
        )
        let previewCast = TMDBCastMember(
            id: 8784,
            name: "Daniel Craig",
            character: "James Bond",
            profilePath: "/iFerDZUmC5Fu26i4qI8xnUVEHc7.jpg",
            order: 0
        )

        return VStack(alignment: .leading, spacing: 18) {
            Text("5. Production Media Cards (.borderless Lockups vs .card Row)")
                .font(AuraTypography.sectionTitle)

            HStack(alignment: .top, spacing: 40) {
                PosterCardView(movie: previewMovie, isWatched: true, posterWidth: 200, memoryTabKey: nil)
                SeriesCardView(series: previewSeries, cardWidth: 340, memoryTabKey: nil)
                CastCardView(member: previewCast, imageSize: 132, wrapInButton: true)

                Button {
                    lastActionMessage = ".card Information Row"
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Information-Dense Row (.buttonStyle(.card))")
                            .font(AuraTypography.cardTitle)
                        Text("Native tvOS card platter for dense list rows without manual scale/borders.")
                            .font(AuraTypography.cardSubtitle)
                            .foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .frame(width: 340, alignment: .leading)
                }
                .buttonStyle(.card)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                .focused($focusedControl, equals: .mediaCardPlatter)
                .measureControlFrame(.mediaCardPlatter, into: $measuredSizes)
                .accessibilityIdentifier(GalleryControlID.mediaCardPlatter.rawValue)
            }
            .padding(.vertical, 12)
            .focusSection()
        }
    }
}

private extension View {
    func measureControlFrame(
        _ id: GalleryControlID,
        into sizes: Binding<[GalleryControlID: CGSize]>
    ) -> some View {
        onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            if sizes.wrappedValue[id] != newSize {
                sizes.wrappedValue[id] = newSize
            }
        }
    }
}
#endif
