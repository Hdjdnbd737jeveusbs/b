import SwiftUI

// MARK: - Cast Card View (Circular Actor Portrait)

struct CastCardView: View, Equatable {
    let member: TMDBCastMember
    var imageSize: CGFloat = 112
    var wrapInButton: Bool = true

    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .footnote) private var nameFontSize: CGFloat = 16
    @ScaledMetric(relativeTo: .caption2) private var characterFontSize: CGFloat = 14

    static func == (lhs: CastCardView, rhs: CastCardView) -> Bool {
        lhs.member.id == rhs.member.id &&
        lhs.member.profilePath == rhs.member.profilePath &&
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
            .buttonStyle(AuraButtonStyle())
            .focusEffectDisabled()
            .focused($isFocused)
            .accessibilityLabel(accessibilityText)
        } else {
            cardContent
                .focused($isFocused)
                .accessibilityLabel(accessibilityText)
        }
    }

    private var cardContent: some View {
        VStack(spacing: 10) {
            // Circular profile image (focus scale applied strictly to image circle)
            Group {
                if let path = member.profilePath,
                   let url = TMDBService.shared.imageURL(path: path, size: imageSize > 120 ? "w342" : "w185") {
                    AuraCachedImage(url: url, targetSize: CGSize(width: imageSize, height: imageSize)) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: imageSize, height: imageSize)
                            .clipShape(Circle())
                    } placeholder: {
                        castPlaceholder
                    }
                } else {
                    castPlaceholder
                }
            }
            .shadow(
                color: isFocused ? Color.black.opacity(0.45) : .clear,
                radius: isFocused ? 14 : 0,
                y: isFocused ? 8 : 0
            )
            .scaleEffect(isFocused ? AuraFocusStyle.cardScale : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)

            // Actor Name
            Text(member.name)
                .font(.system(size: nameFontSize, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(width: max(imageSize + 36, 176))

            // Character Name
            if let character = member.character, !character.isEmpty {
                Text(character)
                    .font(.system(size: characterFontSize, weight: .regular))
                    .foregroundStyle(Color.auraSecondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .frame(width: max(imageSize + 36, 176))
            }
        }
        .padding(6)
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
