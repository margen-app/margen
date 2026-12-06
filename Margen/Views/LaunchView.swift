import SwiftUI

/// A short, static-friendly transition. Reduce Motion shortens it to a brief
/// static mark in `AppRootView` instead of an animated reveal. The wordmark
/// registers once; secondary promotional copy stays out of the launch.
struct LaunchView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var markSize: CGFloat = 40

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()
            VStack(spacing: MargenTheme.Spacing.m) {
                Image(systemName: "book.closed")
                    .font(.system(size: markSize, weight: .light))
                    .foregroundStyle(MargenTheme.accent)
                Text("Margen")
                    .font(.system(.largeTitle, design: .serif).weight(.semibold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Margen. Abriendo Inicio.")
        }
    }
}
