import SwiftUI

/// Scroll view pinned to the screen width so long text and photos cannot spill past the edges.
struct ReadableScreen<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content()
                }
                .padding(16)
                .frame(width: proxy.size.width, alignment: .leading)
            }
        }
    }
}
