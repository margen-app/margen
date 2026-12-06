import CoreData
import SwiftUI

struct HomeView: View {
    @FetchRequest private var documents: FetchedResults<ReadingDocument>

    @EnvironmentObject private var importer: ImportCoordinator

    private let onOpenLibrary: () -> Void

    init(onOpenLibrary: @escaping () -> Void) {
        self.onOpenLibrary = onOpenLibrary
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.sortDescriptors = [
            NSSortDescriptor(key: "lastOpenedAt", ascending: false),
            NSSortDescriptor(key: "importedAt", ascending: false),
        ]
        _documents = FetchRequest(fetchRequest: request)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                if let latest = documents.first {
                    LatestDocumentCard(document: latest)
                    Button {
                        onOpenLibrary()
                    } label: {
                        Label("Abrir Biblioteca", systemImage: "books.vertical")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    ContentUnavailableView {
                        Label("Tu biblioteca está vacía", systemImage: "books.vertical")
                    } description: {
                        Text("Importa un TXT, un EPUB refluible o un PDF digital para empezar.")
                    } actions: {
                        Button("Abrir Biblioteca") {
                            onOpenLibrary()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                }

                if let job = importer.job, job.state == .importing {
                    importBanner(job)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Inicio")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Margen")
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Retoma donde dejaste la lectura o elige un texto nuevo.")
                .foregroundStyle(.secondary)
        }
    }

    private func importBanner(_ job: ImportCoordinator.Job) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(job.title)
                .font(.headline)
            ProgressView(value: job.fraction)
            Text("Importando \(job.completed) de \(job.total)…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct LatestDocumentCard: View {
    @ObservedObject var document: ReadingDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Continuar leyendo", systemImage: "bookmark")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            NavigationLink(value: HomeRoute.reader(document.id)) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(document.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }

    private var subtitle: String {
        var parts = [document.format.displayName]
        if document.resumableParagraphID != nil {
            parts.append("Guardado")
        }
        if document.importState == .importing {
            parts.append("Importando \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .partial {
            parts.append("Importación incompleta")
        }
        return parts.joined(separator: " · ")
    }
}