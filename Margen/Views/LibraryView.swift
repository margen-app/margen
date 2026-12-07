import CoreData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.managedObjectContext) private var context
    @EnvironmentObject private var importer: ImportCoordinator
    @FetchRequest(sortDescriptors: [SortDescriptor(\ReadingDocument.importedAt, order: .reverse)])
    private var documents: FetchedResults<ReadingDocument>

    let client: ReaderAPI
    @Binding var path: [LibraryRoute]
    @State private var isChoosingFile = false
    @State private var showsImport = false
    @State private var errorMessage: String?
    @State private var documentPendingDeletion: ReadingDocument?

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.plainText, .pdf]
        if let epub = UTType(filenameExtension: "epub") {
            types.append(epub)
        }
        return types
    }

    var body: some View {
        Group {
            if documents.isEmpty {
                emptyLibrary
            } else {
                List {
                    ForEach(documents, id: \.objectID) { document in
                        documentRow(document)
                            .swipeActions(edge: .leading) {
                                if canResume(document) {
                                    Button("Continuar") { resume(document) }
                                        .tint(.accentColor)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Eliminar", role: .destructive) {
                                    documentPendingDeletion = document
                                }
                            }
                            .contextMenu {
                                if canResume(document) {
                                    Button("Continuar importación") { resume(document) }
                                }
                                Button("Eliminar", role: .destructive) {
                                    documentPendingDeletion = document
                                }
                            }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Biblioteca")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if importer.hasActiveJob {
                    ProgressView()
                        .accessibilityLabel("Importando archivo")
                } else {
                    Button("Importar", systemImage: "plus") { isChoosingFile = true }
                        .accessibilityLabel("Importar archivo")
                }
            }
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: allowedTypes) { result in
            importFile(result)
        }
        .sheet(isPresented: $showsImport) {
            ImportProgressView(onOpen: { id in
                path.append(.reader(id))
                showsImport = false
            })
        }
        .alert("No se pudo importar", isPresented: showsError) {
            Button("Aceptar", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog(
            "¿Eliminar este documento?",
            isPresented: showsDeletionConfirmation,
            titleVisibility: .visible,
            presenting: documentPendingDeletion
        ) { document in
            Button("Eliminar documento", role: .destructive) {
                performDeletion(document)
            }
            Button("Cancelar", role: .cancel) { documentPendingDeletion = nil }
        } message: { document in
            Text(
                "Se eliminará «\(document.title)» de este iPhone, con su avance de lectura y sus repasos guardados. Esta acción no se puede deshacer."
            )
        }
    }

    // Biblioteca owns the onboarding copy; Inicio only points here.
    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Tu biblioteca está vacía", systemImage: "books.vertical")
        } description: {
            Text("Importa un TXT, un EPUB refluible sin DRM o un PDF digital para empezar.")
        } actions: {
            Button("Importar archivo") { isChoosingFile = true }
                .buttonStyle(.borderedProminent)
                .disabled(importer.hasActiveJob)
        }
    }

    /// Title first, then the real format and reading or import state, with one
    /// restrained format icon. A recoverable import names what remains and
    /// keeps an obvious resume action on the row.
    private func documentRow(_ document: ReadingDocument) -> some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.xs) {
            NavigationLink(value: LibraryRoute.reader(document.id)) {
                HStack(spacing: MargenTheme.Spacing.m) {
                    Image(systemName: icon(for: document.format))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(document.title)
                            .font(.headline)
                            .multilineTextAlignment(.leading)
                        Text(subtitle(for: document))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(minHeight: 44)
                }
            }
            if canResume(document) {
                Button {
                    resume(document)
                } label: {
                    Text("Continuar importación")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(importer.hasActiveJob)
                .accessibilityLabel("Continuar importación de \(document.title)")
                .padding(.leading, 28 + MargenTheme.Spacing.m)
            }
        }
        .padding(.vertical, 4)
    }

    private func icon(for format: ReadingFormat) -> String {
        switch format {
        case .txt: "doc.plaintext"
        case .epub: "book.closed"
        case .pdf: "doc.richtext"
        }
    }

    private func subtitle(for document: ReadingDocument) -> String {
        var parts = [document.format.displayName]
        if document.importState == .importing {
            parts.append("Importando \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .partial {
            parts.append("Importación incompleta · \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .failed {
            parts.append("Importación con error")
        } else if document.resumableParagraphID != nil {
            parts.append("Continuar lectura")
        } else {
            parts.append("Sin empezar")
        }
        return parts.joined(separator: " · ")
    }

    private func canResume(_ document: ReadingDocument) -> Bool {
        (document.importState == .partial || document.importState == .failed)
            && document.storedSourceURL != nil
    }

    private var showsError: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private var showsDeletionConfirmation: Binding<Bool> {
        Binding(
            get: { documentPendingDeletion != nil },
            set: { if !$0 { documentPendingDeletion = nil } }
        )
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            if importer.start(url: url, context: context) {
                showsImport = true
            } else if let message = importer.job?.errorMessage {
                errorMessage = message
            } else {
                errorMessage = "Ya hay una importación en curso."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resume(_ document: ReadingDocument) {
        guard !importer.hasActiveJob else { return }
        importer.resume(
            documentID: document.id,
            context: context,
            title: document.title,
            completed: Int(document.importCursor),
            total: Int(document.importTotal)
        )
        showsImport = true
    }

    /// Deletion never races an active writer for the same document, and the
    /// Core Data removal commits before the irreversible source or reminder
    /// cleanup. A failed save rolls the context back and keeps every asset.
    private func performDeletion(_ document: ReadingDocument) {
        documentPendingDeletion = nil
        if importer.job?.documentID == document.id, importer.hasActiveJob {
            importer.cancel()
            errorMessage = "Se canceló la importación. Espera un momento y vuelve a eliminarlo."
            return
        }
        switch DocumentRemoval.perform(document, in: context) {
        case .deleted:
            break
        case let .failed(message):
            errorMessage = message
        }
    }
}

/// The safe local deletion sequence for one document, kept beside the library
/// flow and unit-tested: commit the removal first, then drop the retained
/// source file and any pending reminder.
enum DocumentRemoval {
    enum Outcome: Equatable {
        case deleted
        case failed(String)
    }

    @MainActor
    static func perform(
        _ document: ReadingDocument,
        in context: NSManagedObjectContext
    ) -> Outcome {
        let relativePath = document.sourceRelativePath
        let documentID = document.id
        context.delete(document)
        do {
            try context.save()
        } catch {
            context.rollback()
            return .failed("No se pudo eliminar el documento. \(error.localizedDescription)")
        }
        // Irreversible cleanup only after the removal is committed.
        ReadingReminder.cancel(for: documentID)
        DocumentStorage.deleteSource(relativePath: relativePath)
        DocumentStorage.deleteImages(documentID: documentID)
        return .deleted
    }
}

struct ImportProgressView: View {
    @EnvironmentObject private var importer: ImportCoordinator
    @Environment(\.dismiss) private var dismiss
    let onOpen: (UUID) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: MargenTheme.Spacing.l) {
                    if let job = importer.job {
                        stateHeader(job)
                        Text(job.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        content(job)
                    } else {
                        Text("No hay ninguna importación en curso.")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(.horizontal, MargenTheme.contentMargin)
                .padding(.vertical, MargenTheme.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Importar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Importando, Listo, Incompleto, Cancelado and Error each get their own
    /// heading, symbol and primary action.
    @ViewBuilder
    private func stateHeader(_ job: ImportCoordinator.Job) -> some View {
        switch job.state {
        case .importing:
            Label("Importando", systemImage: "arrow.down.circle")
                .font(.title3.weight(.semibold))
        case .ready:
            Label("Listo", systemImage: "checkmark.circle.fill")
                .font(.title3.weight(.semibold))
        case .partial:
            if job.wasCancelled {
                Label("Cancelado", systemImage: "exclamationmark.arrow.circlepath")
                    .font(.title3.weight(.semibold))
            } else {
                Label("Importación incompleta", systemImage: "pause.circle")
                    .font(.title3.weight(.semibold))
            }
        case .failed:
            Label("No se pudo completar la importación", systemImage: "exclamationmark.triangle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private func content(_ job: ImportCoordinator.Job) -> some View {
        switch job.state {
        case .importing:
            if job.total > 0 {
                ProgressView(value: job.fraction)
                Text("Procesando \(job.completed) de \(job.total)…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                Text("Preparando el archivo…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("La primera parte aparece en Biblioteca mientras continúa la importación.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let id = job.documentID {
                Button("Abrir ahora") {
                    onOpen(id)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
            }
            Button("Cancelar importación", role: .destructive) { importer.cancel() }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)

        case .ready:
            Text("El documento quedó guardado en Biblioteca.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let id = job.documentID {
                Button("Abrir documento") {
                    onOpen(id)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
            }
            Button("Cerrar") { dismiss() }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)

        case .partial:
            if job.wasCancelled {
                Text("La importación se canceló donde quedó. El texto ya importado sigue disponible.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                if let message = job.errorMessage {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let id = job.documentID {
                Button("Continuar importación") {
                    if let context = importerContext {
                        importer.resume(
                            documentID: id,
                            context: context,
                            title: job.title,
                            completed: job.completed,
                            total: job.total
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                Button("Leer lo importado") {
                    onOpen(id)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }

        case .failed:
            if let message = job.errorMessage {
                Text(message).font(.footnote)
            }
            Text("El archivo original no se modificó; puedes intentarlo de nuevo.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let id = job.documentID, importerContext != nil {
                Button("Leer lo importado") {
                    onOpen(id)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }
            Button("Cerrar") { dismiss() }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
        }
    }

    @Environment(\.managedObjectContext) private var context
    private var importerContext: NSManagedObjectContext? { context }
}
