import SwiftUI

// MARK: - Media Row View (Reusable Horizontal Shelf — 5 Cards Across 1920pt Home Layout)

struct MediaRowView<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @ScaledMetric(relativeTo: .title3) private var headerFontSize: CGFloat = 25

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: headerFontSize, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

            // Horizontal Scrollable Cards (336x189 exact 16:9, spacing 28 -> ~5 visible cards on 1920pt)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: AuraDesignMetrics.homeShelfCardSpacing) {
                    content()
                }
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .padding(.vertical, 14)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }
}
