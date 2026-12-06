import SwiftUI

// MARK: - Media Row View (Reusable Horizontal Shelf)

struct MediaRowView<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @ScaledMetric(relativeTo: .title3) private var headerFontSize: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: headerFontSize, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalMargin)

            // Horizontal Scrollable Cards (400x225 16:9, spacing 32)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: AuraDesignMetrics.shelfCardSpacing) {
                    content()
                }
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalMargin)
                .padding(.vertical, 14)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }
}
