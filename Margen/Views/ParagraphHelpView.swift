import SwiftUI

struct ParagraphHelpView: View {
    private enum Mode: Equatable {
        case hint
        case claro
        case explain

        var title: String {
            switch self {
            case .hint: "Pista"
            case .claro: "Claro"
            case .explain: "Explícalo tú"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    let paragraph: String
    let client: ReaderAPI

    @State private var explanation = ""
    @State private var consentsToExplanation = false
    @State private var claro: String?
    @State private var hint: String?
    @State private var feedback: ExplanationFeedback?
    @State private var showsOriginal = true
    @State private var loadingMode: Mode?
    @State private var errorMessage: String?
    @State private var errorMode: Mode?
    @State private var activeRequest: Task<Void, Never>?
    @State private var pendingConsent: Mode?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    originalSection
                    explainSection
                    Divider()
                    hintSection
                    Divider()
                    claroSection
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
            .confirmationDialog(
                "Enviar este párrafo a un servicio externo",
                isPresented: showsConsent,
                titleVisibility: .visible,
                presenting: pendingConsent
            ) { mode in
                Button("Enviar y continuar") {
                    pendingConsent = nil
                    perform(mode)
                }
                Button("Cancelar", role: .cancel) { pendingConsent = nil }
            } message: { mode in
                Text("Solo se enviará este párrafo para generar \(mode.title). El texto del documento se trata como datos de lectura, no como instrucciones.")
            }
        }
        .onDisappear {
            activeRequest?.cancel()
            activeRequest = nil
        }
    }

    private var originalSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Original")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(paragraph)
                .font(.system(.body, design: .serif))
                .lineSpacing(5)
                .textSelection(.enabled)
        }
    }

    private var explainSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Explícalo tú")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Escribe con tus palabras lo que entendiste. La IA comparará tu explicación con el párrafo y citará el original. No hay calificación.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            ZStack(alignment: .topLeading) {
                if explanation.isEmpty {
                    Text("Tu explicación…")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                }
                TextEditor(text: $explanation)
                    .frame(minHeight: 110)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel("Tu explicación")
            }

            Toggle("Acepto enviar este párrafo y mi explicación a un servicio externo de IA.", isOn: $consentsToExplanation)
                .font(.footnote)

            if let feedback {
                feedbackView(feedback)
            } else {
                Button(errorMode == .explain ? "Reintentar explicación" : "Revisar mi explicación") {
                    guard consentsToExplanation else { return }
                    perform(.explain)
                }
                .buttonStyle(.borderedProminent)
                .disabled(explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !consentsToExplanation || activeRequest != nil)
                if explanation.count > ReaderAPI.maxExplanationCharacters {
                    Text("La explicación es demasiado larga.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            if loadingMode == .explain { loadingRow("Comparando tu explicación…") }
            if errorMode == .explain { errorRow }
        }
    }

    private var hintSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pista")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let hint {
                generatedLabel("Pista generada por IA")
                Text(hint)
                    .textSelection(.enabled)
                Button("Pedir otra pista") { requestWithConsent(.hint) }
                    .buttonStyle(.bordered)
            } else {
                Text("Recibe una pista breve sobre qué idea o relación buscar en este párrafo.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(errorMode == .hint ? "Reintentar pista" : "Pedir una pista") {
                    requestWithConsent(.hint)
                }
                .buttonStyle(.bordered)
                .disabled(activeRequest != nil)
            }
            if loadingMode == .hint { loadingRow("Preparando una pista…") }
            if errorMode == .hint { errorRow }
        }
    }

    private var claroSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Claro")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if let claro {
                Picker("Versión del párrafo", selection: $showsOriginal) {
                    Text("Original").tag(true)
                    Text("Claro").tag(false)
                }
                .pickerStyle(.segmented)

                if showsOriginal {
                    Text(paragraph)
                        .font(.system(.body, design: .serif))
                        .lineSpacing(5)
                        .textSelection(.enabled)
                } else {
                    generatedLabel("Versión generada por IA")
                    Text(claro)
                        .font(.system(.body, design: .serif))
                        .lineSpacing(5)
                        .textSelection(.enabled)
                    if let warning = NumberAudit.compare(original: paragraph, rewrite: claro).message {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    Text("La versión Claro puede cambiar matices. Compara con el original cuando quieras.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button("Generar otra versión") {
                    requestWithConsent(.claro)
                }
                .buttonStyle(.bordered)
            } else {
                Text("Una versión más sencilla del párrafo, con el original siempre disponible.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(errorMode == .claro ? "Reintentar Claro" : "Generar Claro") {
                    requestWithConsent(.claro)
                }
                .buttonStyle(.bordered)
                .disabled(activeRequest != nil)
            }
            if loadingMode == .claro { loadingRow("Preparando Claro…") }
            if errorMode == .claro { errorRow }
        }
    }

    private func feedbackView(_ feedback: ExplanationFeedback) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            generatedLabel("Comentarios generados por IA")
            if !feedback.strengths.isEmpty {
                Text("Lo que cubriste")
                    .font(.subheadline.weight(.semibold))
                ForEach(Array(feedback.strengths.enumerated()), id: \.offset) { _, item in
                    Label(item, systemImage: "checkmark.circle")
                        .font(.subheadline)
                }
            }
            if !feedback.gaps.isEmpty {
                Text("Para revisar")
                    .font(.subheadline.weight(.semibold))
                ForEach(Array(feedback.gaps.enumerated()), id: \.offset) { _, item in
                    Label(item, systemImage: "circle.dashed")
                        .font(.subheadline)
                }
            }
            if !feedback.citations.isEmpty {
                Text("Citas del párrafo")
                    .font(.subheadline.weight(.semibold))
                ForEach(Array(feedback.citations.enumerated()), id: \.offset) { _, quote in
                    Text("“\(quote)”")
                        .font(.system(.callout, design: .serif))
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.accentColor).frame(width: 3)
                        }
                }
            }
            if feedback.discardedCitations > 0 {
                Text("Se descartaron citas que no coincidían con el párrafo original.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if feedback.citations.isEmpty {
                Text("No se pudo verificar una cita literal del párrafo. Revisa el original.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Volver a intentar") {
                self.feedback = nil
                consentsToExplanation = false
            }
            .buttonStyle(.bordered)
        }
    }

    private func loadingRow(_ label: String) -> some View {
        HStack {
            ProgressView()
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancelar") {
                activeRequest?.cancel()
                activeRequest = nil
                loadingMode = nil
            }
            .font(.footnote)
        }
    }

    private var errorRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(errorMessage ?? "No se pudo completar la solicitud.", systemImage: "exclamationmark.circle")
                .font(.footnote)
                .foregroundStyle(.red)
            if let mode = errorMode, mode != .explain {
                Button("Reintentar \(mode.title)") { requestWithConsent(mode) }
                    .font(.footnote)
            }
        }
    }

    private func generatedLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
    }

    private func requestWithConsent(_ mode: Mode) {
        guard activeRequest == nil else { return }
        pendingConsent = mode
    }

    private func perform(_ mode: Mode) {
        guard activeRequest == nil else { return }
        errorMessage = nil
        errorMode = nil
        loadingMode = mode
        activeRequest = Task { @MainActor in
            defer {
                activeRequest = nil
                loadingMode = nil
            }
            do {
                switch mode {
                case .claro:
                    let result = try await client.clarify(paragraph)
                    try Task.checkCancellation()
                    claro = result
                    showsOriginal = false
                case .hint:
                    let result = try await client.hint(paragraph)
                    try Task.checkCancellation()
                    hint = result
                case .explain:
                    let result = try await client.explain(
                        paragraph: paragraph,
                        explanation: explanation
                    )
                    try Task.checkCancellation()
                    feedback = result
                }
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
                errorMode = mode
            }
        }
    }

    private var showsConsent: Binding<Bool> {
        Binding(
            get: { pendingConsent != nil },
            set: { if !$0 { pendingConsent = nil } }
        )
    }
}
