import CoreData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.managedObjectContext) private var context
    @FetchRequest(sortDescriptors: [SortDescriptor(\ReadingDocument.importedAt, order: .reverse)])
    private var documents: FetchedResults<ReadingDocument>

    let client: ReaderAPI
    @State private var isChoosingFile = false
    @State private var isImporting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if documents.isEmpty {
                    ContentUnavailableView {
                        Label("Tu biblioteca está vacía", systemImage: "books.vertical")
                    } description: {
                        Text("Importa un archivo TXT o un PDF con texto seleccionable.")
                    } actions: {
                        Button("Importar archivo") { isChoosingFile = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(isImporting)
                    }
                } else {
                    List(documents, id: \.objectID) { document in
                        NavigationLink {
                            ReaderView(document: document, client: client)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(document.title)
                                    .font(.headline)
                                if document.resumableParagraphID != nil {
                                    Text("Continuar lectura")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Biblioteca")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if isImporting {
                        ProgressView().accessibilityLabel("Importando archivo")
                    } else {
                        Button("Importar", systemImage: "plus") { isChoosingFile = true }
                    }
                }
            }
            .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.plainText, .pdf]) { result in
                importFile(result)
            }
            .alert("No se pudo importar", isPresented: showsError) {
                Button("Aceptar", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var showsError: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func importFile(_ result: Result<URL, Error>) {
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let url = try result.get()
                let imported = try await Task.detached(priority: .userInitiated) {
                    try DocumentImporter.read(url)
                }.value
                try imported.save(to: context)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
