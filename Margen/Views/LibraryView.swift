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
                ContentUnavailableView {
                    Label("Tu biblioteca está vacía", systemImage: "books.vertical")
                } description: {
                    Text("Importa un TXT, un EPUB refluible sin DRM o un PDF digital.")
                } actions: {
                    Button("Importar archivo") { isChoosingFile = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(importer.hasActiveJob)
                }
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
                            .swipeActions(edge: .trailing) {
                                Button("Eliminar", role: .destructive) { delete(document) }
                            }
                            .contextMenu {
                                if canResume(document) {
                                    Button("Continuar importación") { resume(document) }
                                }
                                Button("Eliminar", role: .destructive) { delete(document) }
                            }
                    }
                }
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
    }

    private func documentRow(_ document: ReadingDocument) -> some View {
        NavigationLink(value: LibraryRoute.reader(document.id)) {
            VStack(alignment: .leading, spacing: 5) {
                Text(document.title)
                    .font(.headline)
                Text(subtitle(for: document))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if canResume(document) {
                    Text("Desliza o mantén pulsado para continuar la importación.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 3)
        }
    }

    private func subtitle(for document: ReadingDocument) -> String {
        var parts = [document.format.displayName]
        if document.importState == .importing {
            parts.append("Importando \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .partial {
            parts.append("Importación incompleta")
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
        importer.resume(
            documentID: document.id,
            context: context,
            title: document.title,
            completed: Int(document.importCursor),
            total: Int(document.importTotal)
        )
        showsImport = true
    }

    private func delete(_ document: ReadingDocument) {
        if importer.job?.documentID == document.id {
            importer.cancel()
        }
        ReadingReminder.cancel(for: document.id)
        DocumentStorage.deleteSource(relativePath: document.sourceRelativePath)
        context.delete(document)
        do {
            try context.save()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct ImportProgressView: View {
    @EnvironmentObject private var importer: ImportCoordinator
    @Environment(\.dismiss) private var dismiss
    let onOpen: (UUID) -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                if let job = importer.job {
                    Text(job.title)
                        .font(.title3.weight(.semibold))
                    content(job)
                } else {
                    Text("No hay ninguna importación en curso.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
            .navigationTitle("Importar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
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
                ProgressView("Preparando archivo…")
            }
            Text("La primera parte aparece en Biblioteca mientras continúa la importación.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack {
                if let id = job.documentID {
                    Button("Abrir ahora") {
                        onOpen(id)
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
                Button("Cancelar", role: .destructive) { importer.cancel() }
                    .buttonStyle(.bordered)
            }
        case .ready:
            Label("Documento importado", systemImage: "checkmark.circle")
            if let id = job.documentID {
                Button("Abrir documento") {
                    onOpen(id)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            Button("Cerrar") { dismiss() }
        case .partial:
            Label("Importación incompleta", systemImage: "pause.circle")
                .foregroundStyle(.secondary)
            if let message = job.errorMessage {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if let id = job.documentID {
                Button("Abrir lo importado") {
                    onOpen(id)
                    dismiss()
                }
                .buttonStyle(.bordered)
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
            }
        case .failed:
            Label("No se pudo completar la importación", systemImage: "exclamationmark.circle")
                .foregroundStyle(.red)
            if let message = job.errorMessage {
                Text(message).font(.footnote)
            }
            if let id = job.documentID, importerContext != nil {
                Button("Abrir lo importado") {
                    onOpen(id)
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            Button("Cerrar") { dismiss() }
        }
    }

    @Environment(\.managedObjectContext) private var context
    private var importerContext: NSManagedObjectContext? { context }
}