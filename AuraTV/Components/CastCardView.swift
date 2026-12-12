import SwiftUI

// MARK: - Cast Card View (Circular Actor Portrait)

struct CastCardView: View, Equatable {
    let member: TMDBCastMember
    var imageSize: CGFloat = 112
    var wrapInButton: Bool = true

    @ScaledMetric(relativeTo: .footnote) private var nameFontSize: CGFloat = 16
    @ScaledMetric(relativeTo: .caption2) private var characterFontSize: CGFloat = 14

    static func == (lhs: CastCardView, rhs: CastCardView) -> Bool {
        lhs.member == rhs.member &&
        lhs.imageSize == rhs.imageSize &&
        lhs.wrapInButton == rhs.wrapInButton
    }

    private var accessibilityText: String {
        if let character = member.character, !character.isEmpty {
            return "\(member.name) as \(character)"
        }
        return member.name
    }

    var body: some View {
        if wrapInButton {
            Button(action: {}) {
                cardContent
            }
            .buttonStyle(.borderless)
            .buttonBorderShape(.circle)
            .accessibilityIdentifier("card-cast-\(member.id)")
            .accessibilityLabel(accessibilityText)
        } else {
            cardContent
        }
    }

    private var cardContent: some View {
        VStack(spacing: 10) {
            // Native tvOS borderless circular focus containment strictly on the portrait avatar
            // Note: Public tvOS SwiftUI `.borderless` derives overall focus geometry from the control, while
            // `.contentShape(.hoverEffect, Circle())` + `.hoverEffect(.highlight)` contour the highlight cleanly to the circle.
            Group {
                let avatarURLs = AuraArtworkURLBuilder.candidateURLs(
                    paths: [member.profilePath],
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
            .auraNativeCircularArtworkFocusShape()

            // Actor Name
            Text(member.name)
                .font(.system(size: nameFontSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(width: max(imageSize + 36, 176))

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
