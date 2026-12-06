import SwiftUI

// MARK: - Cast Card View (Circular Actor Portrait)

struct CastCardView: View, Equatable {
    let member: TMDBCastMember
    var imageSize: CGFloat = 112
    var wrapInButton: Bool = true

    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            .buttonStyle(AuraCastCircleButtonStyle())
            .focusEffectDisabled()
            .accessibilityIdentifier("card-cast-\(member.id)")
            .accessibilityLabel(accessibilityText)
        } else {
            cardContent
        }
    }

    private var cardContent: some View {
        VStack(spacing: 10) {
            // Circular portrait contains all focus highlight & scale strictly to the avatar circle (no outer box halo)
            Group {
                if let path = member.profilePath,
                   let url = TMDBService.shared.imageURL(path: path, size: imageSize > 120 ? "w342" : "w185") {
                    AuraCachedImage(url: url, targetSize: CGSize(width: imageSize, height: imageSize)) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: imageSize, height: imageSize, alignment: .top)
                            .clipShape(Circle())
                    } placeholder: {
                        castPlaceholder
                    }
                } else {
                    castPlaceholder
                }
            }
            .frame(width: imageSize, height: imageSize)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(Color.white.opacity(isFocused ? 0.94 : 0.0), lineWidth: 3.5)
            }
            .scaleEffect(isFocused && !reduceMotion ? 1.09 : 1.0)
            .shadow(color: Color.black.opacity(isFocused ? 0.55 : 0.0), radius: 18, y: 8)
            .animation(AuraAccessibility.effectiveAnimation(AuraMotion.quickSpring, reduceMotion: reduceMotion), value: isFocused)

            // Actor Name
            Text(member.name)
                .font(.system(size: nameFontSize, weight: isFocused ? .bold : .semibold))
                .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.90))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(width: max(imageSize + 36, 176))

            // Character Name
            if let character = member.character, !character.isEmpty {
                Text(character)
                    .font(.system(size: characterFontSize, weight: .regular))
                    .foregroundStyle(isFocused ? Color.white.opacity(0.84) : AuraColorSystem.metadataGray)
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

struct AuraCastCircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
