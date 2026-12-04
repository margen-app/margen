import SwiftUI

struct ParagraphHelpView: View {
    @Environment(\.dismiss) private var dismiss
    let paragraph: String
    let client: ReaderAPI

    @State private var clarification: String?
    @State private var showsOriginal = true
    @State private var request: Task<Void, Never>?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if clarification != nil {
                        Picker("Versión del párrafo", selection: $showsOriginal) {
                            Text("Original").tag(true)
                            Text("Claro").tag(false)
                        }
                        .pickerStyle(.segmented)
                    }

                    Text(showsOriginal ? "Original" : "Generado por IA")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)

                    Text(showsOriginal ? paragraph : (clarification ?? paragraph))
                        .font(.system(.body, design: .serif))
                        .lineSpacing(5)
                        .textSelection(.enabled)

                    if clarification == nil {
                        Text("Para generar Claro, enviaremos este párrafo a DeepSeek.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.circle")
                                .font(.subheadline)
                        }

                        if request != nil {
                            ProgressView("Preparando Claro…")
                        } else {
                            Button(errorMessage == nil ? "Enviar y ver Claro" : "Reintentar Claro", action: requestClaro)
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Ayuda del párrafo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onDisappear {
            request?.cancel()
            request = nil
        }
    }

    private func requestClaro() {
        guard request == nil else { return }
        errorMessage = nil
        request = Task { @MainActor in
            defer {
                if !Task.isCancelled { request = nil }
            }
            do {
                let result = try await client.clarify(paragraph)
                try Task.checkCancellation()
                clarification = result
                showsOriginal = false
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }
}
