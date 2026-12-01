import SwiftUI

// MARK: - Apple TV+ Style Bottom Info & InSight Drawer (Live Video Playing Above Scrim)

struct PlayerInsightDrawerView: View {
    @Bindable var viewModel: PlayerViewModel
    let onSelectPerson: (TMDBCastMember) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedElement: DrawerFocusTarget?

    private enum DrawerFocusTarget: Hashable {
        case tabInfo
        case tabInsight
        case castMember(Int)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: Color.black.opacity(0.68), location: 0.28),
                    .init(color: Color.black.opacity(0.94), location: 0.72),
                    .init(color: Color.black.opacity(0.98), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 540)
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 14) {
                    ForEach(PlayerDrawerTab.allCases, id: \.self) { tab in
                        let target: DrawerFocusTarget = tab == .info ? .tabInfo : .tabInsight
                        let isSelected = viewModel.activeDrawerTab == tab
                        let isFocused = focusedElement == target

                        Button {
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                viewModel.activeDrawerTab = tab
                            }
                            if tab == .insight {
                                viewModel.ensureCastAndMetadataLoaded()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: tab == .info ? "info.circle" : "person.2.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                Text(tab.rawValue)
                                    .font(.system(size: 21, weight: .semibold))
                            }
                            .foregroundStyle(isFocused ? Color.black : (isSelected ? Color.white : Color.white.opacity(0.76)))
                            .padding(.horizontal, 22)
                            .padding(.vertical, 10)
                            .background {
                                if isFocused {
                                    Capsule().fill(Color.white)
                                } else if isSelected {
                                    Capsule().fill(Color.white.opacity(0.22))
                                } else {
                                    Capsule().fill(Color.white.opacity(0.08))
                                }
                            }
                            .overlay(
                                Capsule()
                                    .stroke(
                                        isFocused ? Color.white : Color.white.opacity(isSelected ? 0.35 : 0.14),
                                        lineWidth: isFocused ? 2 : 1
                                    )
                            )
                            .scaleEffect(isFocused ? 1.06 : 1.0)
                            .animation(AuraFocusStyle.spring, value: isFocused)
                        }
                        .buttonStyle(PlayerPlainButtonStyle())
                        .focusEffectDisabled()
                        .focused($focusedElement, equals: target)
                    }

                    Spacer()

                    Text("Press Menu or Up to return")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .padding(.horizontal, 80)
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .up {
                        onDismiss()
                    }
                }

                if viewModel.activeDrawerTab == .info {
                    drawerInfoContent
                        .transition(.opacity)
                } else {
                    drawerInsightContent
                        .transition(.opacity)
                }
            }
            .padding(.bottom, 54)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
        .onAppear {
            viewModel.pauseHUDTimer()
            viewModel.ensureCastAndMetadataLoaded()
            let initial: DrawerFocusTarget = viewModel.activeDrawerTab == .info ? .tabInfo : .tabInsight
            focusedElement = initial
            DispatchQueue.main.async {
                focusedElement = initial
            }
        }
        .onExitCommand {
            onDismiss()
        }
    }

    // MARK: - Info Tab (Artwork Left + Title, Episode Line, Compact Pre-Phase-5 Badges, 3-Line Synopsis)

    @ViewBuilder
    private var drawerInfoContent: some View {
        HStack(alignment: .top, spacing: 36) {
            drawerArtwork
                .frame(
                    width: viewModel.mediaType == "series" ? 320 : 176,
                    height: viewModel.mediaType == "series" ? 180 : 264
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 18, y: 10)

            VStack(alignment: .leading, spacing: 12) {
                Text(viewModel.title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if viewModel.mediaType == "series",
                   let s = viewModel.seasonNumber,
                   let e = viewModel.episodeNumber {
                    let epName = (viewModel.episodeTitle?.isEmpty == false) ? " — \(viewModel.episodeTitle!)" : ""
                    Text("S\(s) • E\(e)\(epName)")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                }

                if let metaSummary = compactMetadataSummary {
                    Text(metaSummary)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Color.auraSecondaryText)
                        .lineLimit(1)
                }

                compactTechnicalBadgesRow

                if !viewModel.overview.isEmpty {
                    Text(viewModel.overview)
                        .font(.system(size: 21))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineSpacing(4)
                        .lineLimit(3)
                        .frame(maxWidth: 980, alignment: .leading)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 80)
        .frame(height: 296, alignment: .top)
    }

    @ViewBuilder
    private var drawerArtwork: some View {
        let artworkPath: String? = {
            if viewModel.mediaType == "series" {
                return viewModel.episodeStillPath ?? viewModel.backdropPath ?? viewModel.posterPath
            }
            return viewModel.posterPath ?? viewModel.backdropPath
        }()
        let targetSize = viewModel.mediaType == "series"
            ? CGSize(width: 320, height: 180)
            : CGSize(width: 176, height: 264)

        if let path = artworkPath,
           let url = TMDBService.shared.imageURL(path: path, size: "w500") {
            AuraCachedImage(url: url, targetSize: targetSize, cropToFill: true) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: targetSize.width, height: targetSize.height)
                    .clipped()
            } placeholder: {
                Rectangle().fill(Color.auraSurface)
            }
        } else {
            Rectangle().fill(Color.auraSurface)
        }
    }

    private var compactMetadataSummary: String? {
        var parts: [String] = []
        if let year = viewModel.releaseYear, !year.isEmpty {
            parts.append(year)
        }
        if let mins = viewModel.runtimeMinutes, mins > 0 {
            let h = mins / 60
            let m = mins % 60
            parts.append(h > 0 && m > 0 ? "\(h)h \(m)m" : (h > 0 ? "\(h)h" : "\(m)m"))
        } else if viewModel.totalDuration >= 60 {
            let mins = Int((viewModel.totalDuration / 60.0).rounded())
            let h = mins / 60
            let m = mins % 60
            parts.append(h > 0 && m > 0 ? "\(h)h \(m)m" : (h > 0 ? "\(h)h" : "\(m)m"))
        }
        if let genres = viewModel.genresSummary, !genres.isEmpty {
            parts.append(genres)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var compactTechnicalBadgesRow: some View {
        let resBadge: String = {
            let label = viewModel.streamResolutionLabel
            if label != "—" && !label.isEmpty { return label }
            return viewModel.activeTechBadges.first ?? "4K"
        }()
        let dynamicBadge = viewModel.videoDynamicRangeBadge ?? (viewModel.streamDynamicRangeLabel != "SDR" ? viewModel.streamDynamicRangeLabel : nil)
        let audioBadge = viewModel.selectedStream?.parsedInfo.audioCodec

        HStack(spacing: 10) {
            Text(resBadge)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color(red: 209 / 255, green: 209 / 255, blue: 214 / 255), in: RoundedRectangle(cornerRadius: 5))

            if dynamicBadge == "Dolby Vision" {
                DolbyVisionBadgeView()
            } else if let dynamicBadge {
                outlinedBadge(dynamicBadge)
            }

            if let audioBadge, !audioBadge.isEmpty {
                outlinedBadge(audioBadge)
            } else {
                outlinedBadge("5.1")
            }

            outlinedBadge("CC")
        }
    }

    private func outlinedBadge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color(red: 229 / 255, green: 229 / 255, blue: 234 / 255))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color(red: 174 / 255, green: 174 / 255, blue: 178 / 255), lineWidth: 1)
            )
    }

    // MARK: - InSight Tab (Horizontal 180x220 16pt-Radius Top-Aligned Cast Cards)

    @ViewBuilder
    private var drawerInsightContent: some View {
        if viewModel.isLoadingCastCredits && viewModel.cast.isEmpty {
            HStack(spacing: 24) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                            .frame(width: 180, height: 220)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 120, height: 18)
                    }
                }
            }
            .padding(.horizontal, 80)
            .frame(height: 296, alignment: .topLeading)
        } else if viewModel.cast.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cast & InSight unavailable for this stream.")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
            }
            .padding(.horizontal, 80)
            .frame(height: 296, alignment: .topLeading)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 24) {
                    ForEach(viewModel.cast.prefix(20)) { member in
                        InSightCastCard(
                            member: member,
                            isFocused: focusedElement == .castMember(member.id)
                        ) {
                            onSelectPerson(member)
                        }
                        .focused($focusedElement, equals: .castMember(member.id))
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 10)
            }
            .scrollClipDisabled()
            .frame(height: 296, alignment: .top)
            .focusSection()
        }
    }
}

private struct InSightCastCard: View {
    let member: TMDBCastMember
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let path = member.profilePath,
                       let url = TMDBService.shared.imageURL(path: path, size: "w342") {
                        AuraCachedImage(
                            url: url,
                            targetSize: CGSize(width: 180, height: 220),
                            cropToFill: true
                        ) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 180, height: 220, alignment: .top)
                                .clipped()
                        } placeholder: {
                            placeholderPortrait
                        }
                    } else {
                        placeholderPortrait
                    }
                }
                .frame(width: 180, height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(
                            isFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                            lineWidth: isFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                        )
                )
                .shadow(
                    color: isFocused ? Color.black.opacity(0.55) : .clear,
                    radius: isFocused ? 16 : 0,
                    y: isFocused ? 10 : 0
                )

                Text(member.name)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(width: 180, alignment: .leading)

                if let character = member.character, !character.isEmpty {
                    Text(character)
                        .font(.system(size: 16))
                        .foregroundStyle(Color.auraSecondaryText)
                        .lineLimit(1)
                        .frame(width: 180, alignment: .leading)
                }
            }
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
    }

    private var placeholderPortrait: some View {
        Rectangle()
            .fill(Color.auraSurface)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.white.opacity(0.28))
            }
    }
}
