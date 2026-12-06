import CoreData
import SwiftUI

/// Root of the **Repaso** tab. It picks a real document and saved attempts;
/// generation, consent, and scoring stay in `RepasoView`.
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
            VStack(alignment: .leading, spacing: 24) {
                header

                if documents.isEmpty {
                    emptyLibrary
                } else {
                    if let recent = mostRecentlyRead {
                        recentCard(recent)
                    } else {
                        noReadCard
                    }
                    documentList
                    savedAttempts
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Repaso")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("¿Qué te llevas de la lectura?")
                .font(.system(.title2, design: .serif).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Elige una sección que ya leíste. El repaso tiene su propio consentimiento y se guarda en este iPhone.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Primero, una lectura", systemImage: "text.book.closed")
        } description: {
            Text("El repaso usa la sección de un texto. Importa un archivo en Biblioteca para empezar.")
        } actions: {
            Button("Ir a Biblioteca") { onOpenLibrary() }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
    }

    private func recentCard(_ document: ReadingDocument) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Continuar con", systemImage: "bookmark")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(document.title)
                .font(.title3.weight(.semibold))
            Text(subtitle(document))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    openRepaso(document, session: nil)
                } label: {
                    Label("Repasar una sección", systemImage: "checkmark.circle")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    onOpenReader(document.id, document.resumableParagraphID)
                } label: {
                    Label("Continuar lectura", systemImage: "book")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var noReadCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Aún no hay una sección leída", systemImage: "text.book.closed")
                .font(.headline)
            Text("Abre un texto y lee un tramo. Después podrás repasar solo esa parte.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if let first = documents.first {
                    Button("Abrir \(first.title)") {
                        onOpenReader(first.id, nil)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Ir a Biblioteca") { onOpenLibrary() }
                    .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var documentList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Elegir un texto")
                .font(.headline)
            VStack(spacing: 0) {
                ForEach(documents, id: \.objectID) { document in
                    HStack(spacing: 12) {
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
                        }
                        .buttonStyle(.plain)

                        Button("Leer") {
                            onOpenReader(document.id, document.resumableParagraphID)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 10)

                    if document.objectID != documents.last?.objectID {
                        Divider()
                    }
                }
            }
        }
    }

    private var savedAttempts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Repasos guardados")
                .font(.headline)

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
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(document.title)
                                            .foregroundStyle(.primary)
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
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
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