import SwiftUI

// MARK: - Cast Card View (Circular Actor Portrait)

struct CastCardView: View, Equatable {
    let member: TMDBCastMember
    var imageSize: CGFloat = 150
    var wrapInButton: Bool = true

    @ScaledMetric(relativeTo: .callout) private var nameFontSize: CGFloat = 18
    @ScaledMetric(relativeTo: .caption) private var characterFontSize: CGFloat = 15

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
        VStack(spacing: 24) {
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
            .clipShape(Circle())
            .contentShape(Circle())
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)

            VStack(spacing: 3) {
                // Bold Actor Name
                Text(member.name)
                    .font(.system(size: nameFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)

                // Lighter Character Name
                if let character = member.character, !character.isEmpty {
                    Text(character)
                        .font(.system(size: characterFontSize, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: max(imageSize + 40, 184))
        }
        .padding(.top, 14)
        .padding(.bottom, 8)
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
