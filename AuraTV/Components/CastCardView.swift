import SwiftUI

// MARK: - Cast Card View (Circular Actor Portrait)

struct CastCardView: View, Equatable {
    let member: TMDBCastMember
    var imageSize: CGFloat = 112
    var wrapInButton: Bool = true

    @FocusState private var isFocused: Bool

    static func == (lhs: CastCardView, rhs: CastCardView) -> Bool {
        lhs.member.id == rhs.member.id &&
        lhs.member.profilePath == rhs.member.profilePath &&
        lhs.imageSize == rhs.imageSize &&
        lhs.wrapInButton == rhs.wrapInButton
    }

    private var accessibilityMemberLabel: String {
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
            .accessibilityLabel(accessibilityMemberLabel)
            .focused($isFocused)
        } else {
            cardContent
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityMemberLabel)
                .focused($isFocused)
        }
    }

    private var cardContent: some View {
        VStack(spacing: 10) {
            // Circular profile image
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
            .overlay(
                Circle()
                    .stroke(AuraFocusStyle.unfocusedStrokeColor, lineWidth: 1)
            )

            // Actor Name
            Text(member.name)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: max(imageSize, 148))

            // Character Name
            if let character = member.character, !character.isEmpty {
                Text(character)
                    .font(.subheadline)
                    .foregroundStyle(Color.auraSecondaryText)
                    .lineLimit(1)
                    .frame(width: max(imageSize, 148))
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
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.25))
            }
    }
}
