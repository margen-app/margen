import SwiftUI

struct ParagraphHelpView: View {
    @Environment(\.dismiss) private var dismiss
    let paragraph: String
    let client: ReaderAPI

    @State private var clarification: String?
    @State private var showsOriginal = true
    @State private var requestID: UUID?
    @State private var isLoading = false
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

                        if isLoading {
                            ProgressView("Preparando Claro…")
                        } else {
                            Button(errorMessage == nil ? "Enviar y ver Claro" : "Reintentar Claro") {
                                errorMessage = nil
                                isLoading = true
                                requestID = UUID()
                            }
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
        .task(id: requestID) { [requestID] in
            guard let requestID else { return }
            defer {
                if self.requestID == requestID {
                    isLoading = false
                    self.requestID = nil
                }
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
