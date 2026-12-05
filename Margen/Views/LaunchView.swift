import SwiftUI

/// A short, static-friendly transition. Reduce Motion shortens it to a brief
/// static mark in `AppRootView` instead of an animated reveal.
struct LaunchView: View {
    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "book.closed")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(Color.accentColor)
                Text("Margen")
                    .font(.system(size: 34, weight: .semibold, design: .serif))
                Text("Lee con ayuda")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Margen. Abriendo Inicio.")
        }
    }
}