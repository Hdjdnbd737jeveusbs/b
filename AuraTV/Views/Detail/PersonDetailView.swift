import SwiftUI

// MARK: - Actor / Person Detail View (TMDB Bio + Filmography Credits)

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
    @State private var isLoading: Bool = true
    @State private var bioExpanded: Bool = false
    @State private var ambientGlowColor: Color? = nil
    @FocusState private var isBioFocused: Bool
    @FocusState private var isCloseFocused: Bool

    private var effectiveName: String {
        detail?.name ?? initialName ?? "Actor"
    }

    private var effectiveProfilePath: String? {
        detail?.profilePath ?? initialProfilePath
    }

    private var subtitleLine: String? {
        var parts: [String] = []
        if let dept = detail?.knownForDepartment ?? initialKnownFor, !dept.isEmpty {
            parts.append(dept)
        }
        if let birthday = detail?.birthday, birthday.count >= 4 {
            parts.append("Born \(birthday)")
        }
        if let place = detail?.placeOfBirth, !place.isEmpty {
            parts.append(place)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    var body: some View {
        ZStack {
            Color.auraBackground
                .ignoresSafeArea()

            if let ambientGlowColor {
                RadialGradient(
                    stops: [
                        .init(color: ambientGlowColor.opacity(0.28), location: 0.0),
                        .init(color: ambientGlowColor.opacity(0.08), location: 0.50),
                        .init(color: .clear, location: 0.88)
                    ],
                    center: UnitPoint(x: 0.25, y: 0.16),
                    startRadius: 20,
                    endRadius: 900
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 44) {
                    headerSection
                    filmographySection
                }
                .padding(.top, isPresentedOverPlayer ? 64 : 114)
                .padding(.bottom, 90)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if !isPresentedOverPlayer {
                AuraNavigationMemory.shared.pushDetail(id: detailToken) {
                    dismiss()
                }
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

    @ViewBuilder
    private var headerSection: some View {
        HStack(alignment: .top, spacing: 44) {
            Group {
                if let path = effectiveProfilePath,
                   let url = TMDBService.shared.imageURL(path: path, size: "h632") {
                    AuraCachedImage(
                        url: url,
                        targetSize: CGSize(width: 240, height: 320),
                        cropToFill: true
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 240, height: 320, alignment: .top)
                            .clipped()
                    } placeholder: {
                        portraitPlaceholder
                    }
                } else {
                    portraitPlaceholder
                }
            }
            .frame(width: 240, height: 320)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.45), radius: 24, y: 12)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 20) {
                    Text(effectiveName)
                        .font(.system(size: 52, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    Spacer()

                    if isPresentedOverPlayer, let onClose {
                        Button(action: onClose) {
                            Label("Resume", systemImage: "xmark")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(isCloseFocused ? Color.black : Color.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                                .background(
                                    isCloseFocused ? Color.white : Color.white.opacity(0.14),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(AuraButtonStyle())
                        .focusEffectDisabled()
                        .focused($isCloseFocused)
                        .scaleEffect(isCloseFocused ? 1.06 : 1.0)
                        .animation(AuraFocusStyle.spring, value: isCloseFocused)
                    }
                }

                if let subtitleLine {
                    Text(subtitleLine)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Color.auraSecondaryText)
                        .lineLimit(2)
                }

                if let bio = detail?.biography?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !bio.isEmpty {
                    Button {
                        withAnimation(AuraFocusStyle.spring) {
                            bioExpanded.toggle()
                        }
                    } label: {
                        Text(bio)
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineSpacing(5)
                            .lineLimit(bioExpanded ? nil : 4)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: 980, alignment: .leading)
                            .padding(.horizontal, isBioFocused ? 14 : 0)
                            .padding(.vertical, isBioFocused ? 10 : 0)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isBioFocused ? Color.white.opacity(0.08) : Color.clear)
                            )
                    }
                    .buttonStyle(AuraButtonStyle())
                    .focusEffectDisabled()
                    .focused($isBioFocused)
                } else if isLoading {
                    ProgressView()
                        .tint(.white)
                        .padding(.top, 8)
                }
            }
        }
        .padding(.horizontal, 80)
    }

    @ViewBuilder
    private var filmographySection: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Filmography")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 80)

            if isLoading && works.isEmpty {
                HStack(spacing: 24) {
                    ForEach(0..<5, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.auraSurface)
                            .frame(width: 240, height: 360)
                    }
                }
                .padding(.horizontal, 80)
            } else if works.isEmpty {
                Text("No filmography credits available.")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.auraSecondaryText)
                    .padding(.horizontal, 80)
            } else {
                let columns = [GridItem(.adaptive(minimum: 230, maximum: 268), spacing: 36)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: 44) {
                    ForEach(works, id: \.uniqueCreditKey) { credit in
                        if isPresentedOverPlayer, let onSelectCreditFromPlayer {
                            PersonPlayerCreditCard(credit: credit) {
                                onSelectCreditFromPlayer(
                                    credit.id,
                                    credit.isTVSeries ? "series" : "movie"
                                )
                            }
                        } else if credit.isTVSeries {
                            NavigationLink(
                                destination: SeriesDetailView(
                                    tmdbId: credit.id,
                                    initialTitle: credit.displayTitle,
                                    initialOverview: credit.overview,
                                    initialPosterPath: credit.posterPath,
                                    initialBackdropPath: credit.backdropPath,
                                    initialYear: credit.releaseYear,
                                    initialVoteAverage: credit.voteAverage
                                )
                            ) {
                                PersonCreditPosterTile(credit: credit)
                            }
                            .buttonStyle(AuraButtonStyle())
                        } else {
                            PosterCardView(
                                movie: credit.toTMDBMovie(),
                                posterWidth: 248,
                                memoryTabKey: nil
                            )
                            .equatable()
                        }
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 12)
            }
        }
    }

    private var portraitPlaceholder: some View {
        Rectangle()
            .fill(Color.auraSurface)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.white.opacity(0.25))
            }
    }

    private func loadPerson() async {
        isLoading = works.isEmpty
        if let path = initialProfilePath,
           let url = TMDBService.shared.imageURL(path: path, size: "w185") {
            ambientGlowColor = await AuraImageCache.shared.extractGlowColor(for: url)
        }
        do {
            let fetched = try await Task.detached(priority: .userInitiated) { [personId] in
                try await TMDBService.shared.fetchPersonDetails(id: personId)
            }.value
            detail = fetched
            works = TMDBPersonCreditMapper.sortedUniqueWorks(from: fetched.combinedCredits)
            if ambientGlowColor == nil,
               let profile = fetched.profilePath,
               let url = TMDBService.shared.imageURL(path: profile, size: "w185") {
                ambientGlowColor = await AuraImageCache.shared.extractGlowColor(for: url)
            }
        } catch {
            // Keep initial name/portrait gracefully
        }
        isLoading = false
    }
}

private struct PersonCreditPosterTile: View {
    let credit: TMDBPersonCredit
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                if let path = credit.posterPath ?? credit.backdropPath,
                   let url = TMDBService.shared.imageURL(path: path, size: "w500") {
                    AuraCachedImage(url: url, targetSize: CGSize(width: 248, height: 372)) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 248, height: 372)
                            .clipped()
                    } placeholder: {
                        Rectangle().fill(Color.auraSurface)
                    }
                } else {
                    Rectangle().fill(Color.auraSurface)
                }
            }
            .frame(width: 248, height: 372)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(
                        isFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                        lineWidth: isFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                    )
            )
            .shadow(
                color: isFocused ? Color.black.opacity(0.48) : .clear,
                radius: isFocused ? 14 : 0,
                y: isFocused ? 10 : 0
            )
            .scaleEffect(isFocused ? AuraFocusStyle.cardScale : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)

            Text(credit.displayTitle)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: 248, alignment: .leading)

            if let role = credit.character ?? credit.releaseYear, !role.isEmpty {
                Text(role)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.auraSecondaryText)
                    .lineLimit(1)
                    .frame(width: 248, alignment: .leading)
            }
        }
        .focused($isFocused)
    }
}

private struct PersonPlayerCreditCard: View {
    let credit: TMDBPersonCredit
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            PersonCreditPosterTile(credit: credit)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
    }
}
