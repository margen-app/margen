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

    private enum Pane: Hashable {
        case hint
        case claro
        case explain
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let paragraph: String
    let client: ReaderAPI

    @State private var explanation = ""
    @State private var consentsToExplanation = false
    @State private var claro: String?
    @State private var hint: String?
    @State private var feedback: ExplanationFeedback?
    @State private var showsOriginal = false
    @State private var showsFullFragment = false
    @State private var loadingMode: Mode?
    @State private var errorMessage: String?
    @State private var errorMode: Mode?
    @State private var activeRequest: Task<Void, Never>?
    @State private var pendingConsent: Mode?
    @State private var detent: PresentationDetent = .medium
    @State private var scrollTarget: Pane?
    @State private var scrollNonce = 0
    @FocusState private var isExplanationFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: MargenTheme.Spacing.l) {
                        fragmentHeader
                        actionRow
                        Divider()
                        hintSection.id(Pane.hint)
                        Divider()
                        claroSection.id(Pane.claro)
                        Divider()
                        explainSection.id(Pane.explain)
                    }
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(.horizontal, MargenTheme.contentMargin)
                    .padding(.vertical, MargenTheme.Spacing.xl)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: scrollNonce) { _, _ in
                    guard let target = scrollTarget else { return }
                    withAnimation { proxy.scrollTo(target, anchor: .top) }
                }
                .onChange(of: isExplanationFocused) { _, focused in
                    // Writing needs the expanded sheet, not a compact half sheet.
                    if focused { detent = .large }
                }
            }
            .navigationTitle("Ayuda del fragmento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .confirmationDialog(
                "Enviar este fragmento a un servicio externo",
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
                Text("Solo se enviará este fragmento del párrafo para generar \(mode.title). El texto del documento se trata como datos de lectura, no como instrucciones.")
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
        .onAppear {
            // Prefer the expanded sheet when the text needs the room.
            if dynamicTypeSize.isAccessibilitySize {
                detent = .large
            }
        }
        .onDisappear {
            activeRequest?.cancel()
            activeRequest = nil
        }
    }

    // MARK: - Scoped fragment and top actions

    /// First glance: which fragment this sheet acts on, and what help exists.
    private var fragmentHeader: some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.s) {
            Label("Fragmento seleccionado", systemImage: "text.quote")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Text(paragraph)
                .font(.system(.body, design: .serif))
                .lineSpacing(4)
                .lineLimit(showsFullFragment ? nil : 3)
                .textSelection(.enabled)
            Button(showsFullFragment ? "Mostrar menos" : "Ver el fragmento completo") {
                showsFullFragment.toggle()
            }
            .font(.footnote)
            .frame(minHeight: 44)
        }
    }

    /// The single place to ask for each kind of help. The labels carry the
    /// state ("Otra pista" once a hint exists), and all three stay reachable
    /// even after one result is shown.
    private var actionRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                hintAction
                claroAction
                explainAction
            }
            VStack(alignment: .leading, spacing: 10) {
                hintAction
                claroAction
                explainAction
            }
        }
    }

    private var hintAction: some View {
        Button {
            requestWithConsent(.hint)
        } label: {
            Label(hint == nil ? "Pista" : "Otra pista", systemImage: "lightbulb")
                .font(.callout)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(activeRequest != nil)
    }

    private var claroAction: some View {
        Button {
            requestWithConsent(.claro)
        } label: {
            Label(claro == nil ? "Claro" : "Otro Claro", systemImage: "text.append")
                .font(.callout)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(activeRequest != nil)
    }

    private var explainAction: some View {
        Button {
            detent = .large
            reveal(.explain)
        } label: {
            Label("Explícalo tú", systemImage: "square.and.pencil")
                .font(.callout)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.bordered)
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
            } else if loadingMode != .hint {
                Text("Recibe una pista breve sobre qué idea o relación buscar en este fragmento.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
                Picker("Versión del fragmento", selection: $showsOriginal) {
                    Text("Original").tag(true)
                    Text("Claro").tag(false)
                }
                .pickerStyle(.segmented)
                .accessibilityValue(showsOriginal ? "Original" : "Claro")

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
            } else if loadingMode != .claro {
                Text("Una versión más sencilla del fragmento, con el original siempre disponible.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if loadingMode == .claro { loadingRow("Preparando Claro…") }
            if errorMode == .claro { errorRow }
        }
    }

    private var explainSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Explícalo tú")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Escribe con tus palabras lo que entendiste. La IA comparará tu explicación con el fragmento y citará el original. No hay calificación.")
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
                    .focused($isExplanationFocused)
                    .accessibilityLabel("Tu explicación")
            }

            Toggle("Acepto enviar este fragmento y mi explicación a un servicio externo de IA.", isOn: $consentsToExplanation)
                .font(.footnote)

            if let feedback {
                feedbackView(feedback)
            } else {
                Button(errorMode == .explain ? "Reintentar explicación" : "Revisar mi explicación") {
                    guard consentsToExplanation else { return }
                    perform(.explain)
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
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
                Text("Citas del fragmento")
                    .font(.subheadline.weight(.semibold))
                ForEach(Array(feedback.citations.enumerated()), id: \.offset) { _, quote in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "text.quote")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text("“\(quote)”")
                            .font(.system(.callout, design: .serif))
                    }
                    .padding(MargenTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                            .fill(.quaternary)
                    )
                }
            }
            if feedback.discardedCitations > 0 {
                Text("Se descartaron citas que no coincidían con el fragmento original.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if feedback.citations.isEmpty {
                Text("No se pudo verificar una cita literal del fragmento. Revisa el original.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Escribir otra explicación") {
                self.feedback = nil
                consentsToExplanation = false
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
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
            .frame(minHeight: 44)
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
                    .frame(minHeight: 44)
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

    private func reveal(_ pane: Pane) {
        scrollTarget = pane
        scrollNonce += 1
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

    /// The original is always reachable; it starts collapsed so the three
    /// actions stay near the top of a compact sheet.
    private var showsConsent: Binding<Bool> {
        Binding(
            get: { pendingConsent != nil },
            set: { if !$0 { pendingConsent = nil } }
        )
    }
}