import SwiftUI

// MARK: - Cast Card View (Circular Actor Portrait)

struct CastCardView: View {
    let member: TMDBCastMember
    var focusedMember: FocusState<Int?>.Binding? = nil
    var imageSize = AuraDesignMetrics.detailCastAvatarSize

    @ScaledMetric(relativeTo: .footnote) private var nameFontSize: CGFloat = 16
    @ScaledMetric(relativeTo: .caption2) private var characterFontSize: CGFloat = 14

    private var accessibilityText: String {
        if let character = member.character, !character.isEmpty {
            return "\(member.name) as \(character)"
        }
        return member.name
    }

    var body: some View {
        VStack(spacing: AuraDesignMetrics.artworkClearance(imageSize)) {
            let portrait = CastPortrait(profilePath: member.profilePath, imageSize: imageSize)
                .equatable()
            Group {
                if let focusedMember {
                    NavigationLink {
                        PersonDetailView(
                            personId: member.id,
                            initialName: member.name,
                            initialProfilePath: member.profilePath
                        )
                    } label: {
                        portrait
                    }
                    .focused(focusedMember, equals: member.id)
                } else {
                    Button(action: {}) { portrait }
                }
            }
            .buttonStyle(.card)
            .buttonBorderShape(.circle)
            .accessibilityIdentifier("card-cast-\(member.id)")
            .accessibilityLabel(accessibilityText)

            // Actor Name
            Text(member.name)
                .font(.system(size: nameFontSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(width: max(imageSize + 36, 176))
                .accessibilityIdentifier("cast-name-\(member.id)")

            // Character Name
            if let character = member.character, !character.isEmpty {
                Text(character)
                    .font(.system(size: characterFontSize, weight: .regular))
                    .foregroundStyle(AuraColorSystem.metadataGray)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .frame(width: max(imageSize + 36, 176))
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
    }
}

private struct CastPortrait: View, Equatable {
    let profilePath: String?
    let imageSize: CGFloat

    var body: some View {
        Group {
            let avatarURLs = AuraArtworkURLBuilder.candidateURLs(
                paths: [profilePath],
                role: .castAvatar
            )
            if let url = avatarURLs.first {
                AuraCachedImage(
                    url: url,
                    role: .castAvatar,
                    targetSize: CGSize(width: imageSize, height: imageSize),
                    fallbackURLs: Array(avatarURLs.dropFirst())
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: imageSize, height: imageSize, alignment: .top)
                        .clipped()
                } placeholder: {
                    castPlaceholder
                }
            } else {
                castPlaceholder
            }
        }
        .frame(width: imageSize, height: imageSize)
        .clipShape(Circle())
    }

    private var castPlaceholder: some View {
        Circle()
            .fill(Color.auraSurface)
            .frame(width: imageSize, height: imageSize)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: imageSize * 0.32))
                    .foregroundStyle(.white.opacity(0.25))
            }
    }
}
