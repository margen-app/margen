import CoreData
import SwiftUI

/// Root of the **Repaso** tab. It picks a real document and saved attempts;
/// generation, consent, and scoring stay in `RepasoView`. The next step sits
/// in one prominent card above the quieter chooser and history.
struct RepasoHomeView: View {
    @FetchRequest private var documents: FetchedResults<ReadingDocument>
    @FetchRequest private var sessions: FetchedResults<ReviewSession>

    private let onOpenLibrary: () -> Void
    private let onOpenRepaso: (RepasoRoute) -> Void
    private let onOpenReader: (UUID, UUID?) -> Void

    init(
        onOpenLibrary: @escaping () -> Void,
        onOpenRepaso: @escaping (RepasoRoute) -> Void,
        onOpenReader: @escaping (UUID, UUID?) -> Void
    ) {
        self.onOpenLibrary = onOpenLibrary
        self.onOpenRepaso = onOpenRepaso
        self.onOpenReader = onOpenReader
        _documents = FetchRequest(
            sortDescriptors: [SortDescriptor(\ReadingDocument.importedAt, order: .reverse)]
        )
        _sessions = FetchRequest(
            sortDescriptors: [SortDescriptor(\ReviewSession.createdAt, order: .reverse)]
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MargenTheme.Spacing.xl) {
                if documents.isEmpty {
                    emptyLibrary
                } else {
                    if let recent = mostRecentlyRead {
                        nextStepCard(recent)
                    } else {
                        noReadCard
                    }
                    documentList
                    savedAttempts
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, MargenTheme.contentMargin)
            .padding(.vertical, MargenTheme.Spacing.xl)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Repaso")
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Primero, una lectura", systemImage: "text.book.closed")
        } description: {
            Text("El repaso usa la sección de un texto que ya leíste. Importa un archivo en Biblioteca para empezar.")
        } actions: {
            Button("Ir a Biblioteca") { onOpenLibrary() }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
    }

    /// The next step, visually apart from the history below.
    private func nextStepCard(_ document: ReadingDocument) -> some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.m) {
            Label("Siguiente repaso", systemImage: "checkmark.circle")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(document.title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .multilineTextAlignment(.leading)
            Text(subtitle(document))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: MargenTheme.Spacing.s) {
                Button {
                    openRepaso(document, session: nil)
                } label: {
                    Label("Repasar una sección", systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    onOpenReader(document.id, document.resumableParagraphID)
                } label: {
                    Label("Continuar lectura", systemImage: "book")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(MargenTheme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                .fill(.quaternary)
        )
    }

    private var noReadCard: some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.m) {
            Label("Aún no hay una sección leída", systemImage: "text.book.closed")
                .font(.headline)
            Text("Abre un texto y lee un tramo. Después podrás repasar solo esa parte.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: MargenTheme.Spacing.s) {
                if let first = documents.first {
                    Button {
                        onOpenReader(first.id, nil)
                    } label: {
                        Label("Abrir \(first.title)", systemImage: "book")
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button {
                    onOpenLibrary()
                } label: {
                    Label("Ir a Biblioteca", systemImage: "books.vertical")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(MargenTheme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                .fill(.quaternary)
        )
    }

    private var documentList: some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.s) {
            Text("Elegir un texto")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(documents, id: \.objectID) { document in
                    HStack(spacing: MargenTheme.Spacing.m) {
                        Button {
                            openRepaso(document, session: nil)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(document.title)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Text(subtitle(document))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Repasar una sección de este texto")

                        Button {
                            onOpenReader(document.id, document.resumableParagraphID)
                        } label: {
                            Label("Leer", systemImage: "book")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .frame(minHeight: 44)
                    }
                    .padding(.vertical, 8)

                    if document.objectID != documents.last?.objectID {
                        Divider()
                    }
                }
            }
        }
    }

    private var savedAttempts: some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.s) {
            Text("Repasos guardados")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if sessions.isEmpty {
                Text("Todavía no hay repasos guardados. Completa uno y podrás abrirlo sin conexión.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(sessions, id: \.objectID) { session in
                        if let document = session.document {
                            Button {
                                openRepaso(document, session: session)
                            } label: {
                                HStack(spacing: MargenTheme.Spacing.m) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(document.title)
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)
                                        Text(session.sectionTitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(sessionDetail(session))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(minHeight: 44)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)

                            if session.objectID != sessions.last?.objectID {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func openRepaso(_ document: ReadingDocument, session: ReviewSession?) {
        onOpenRepaso(.repaso(
            documentID: document.id,
            currentParagraphID: document.resumableParagraphID ?? session?.lastParagraphID,
            initialSessionID: session?.id
        ))
    }

    private var mostRecentlyRead: ReadingDocument? {
        documents
            .filter { $0.lastOpenedAt != nil || $0.resumableParagraphID != nil }
            .max { left, right in
                (left.lastOpenedAt ?? .distantPast) < (right.lastOpenedAt ?? .distantPast)
            }
    }

    private func subtitle(_ document: ReadingDocument) -> String {
        var parts = [document.format.displayName]
        if document.resumableParagraphID != nil {
            parts.append("Guardado")
        }
        if document.importState == .importing {
            parts.append("Importando \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .partial {
            parts.append("Importación incompleta")
        } else if document.lastOpenedAt == nil {
            parts.append("Sin empezar")
        }
        return parts.joined(separator: " · ")
    }

    private func sessionDetail(_ session: ReviewSession) -> String {
        let date = session.createdAt.formatted(date: .abbreviated, time: .shortened)
        if session.isCompleted {
            return "\(date) · \(session.score) de \(session.questions.count)"
        }
        return "\(date) · Sin completar"
    }
}
