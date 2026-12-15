import SwiftUI

// MARK: - Cast Card View (Circular Actor Portrait)

struct CastCardView: View {
    let member: TMDBCastMember
    var focusedMember: FocusState<Int?>.Binding? = nil
    var onSelect: () -> Void = {}
    var restoreFocus = false
    var onFocusRestored: () -> Void = {}
    @State private var portraitVisible = false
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
            let button = Button(action: onSelect) {
                CastPortrait(profilePath: member.profilePath, imageSize: imageSize)
                    .equatable()
                    .modifier(CastFocusConfirmation(pending: restoreFocus, confirm: onFocusRestored))
            }
            Group {
                if let focusedMember {
                    button
                        .focused(focusedMember, equals: member.id)
                        .onScrollVisibilityChange(threshold: 0.95) { visible in
                            Task { @MainActor in portraitVisible = visible }
                        }
                        .onChange(of: restoreFocus && portraitVisible, initial: true) { _, ready in
                            if ready { focusedMember.wrappedValue = member.id }
                        }
                } else {
                    button
                }
            }
            .buttonStyle(.card)
            .buttonBorderShape(.circle)
            .accessibilityIdentifier("card-cast-\(member.id)")
            .accessibilityLabel(accessibilityText)
            // At 150 pt the native card extends 20 pt below its layout frame.
            // Add 16 to the existing 12 pt gap, leaving 8 pt clear at full lift.
            .padding(.bottom, focusedMember == nil ? 0 : 16)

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

// The label inherits actual system focus from its button. A FocusState write
// alone is only a request and must not consume the pending return ID.
private struct CastFocusConfirmation: ViewModifier {
    @Environment(\.isFocused) private var isFocused
    let pending: Bool
    let confirm: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: pending && isFocused, initial: true) { _, restored in
            if restored { confirm() }
        }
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
