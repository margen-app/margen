import CoreData
import PDFKit
import SwiftUI
import UIKit

struct ScannedPagesView: View {
    private enum Phase {
        case ready
        case working(done: Int, total: Int)
        case preview([Int: [String]])
        case saving
        case failed(String)
    }

    let documentID: UUID
    let pdfURL: URL
    let pages: [Int]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @State private var phase: Phase = .ready
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch phase {
                    case .ready:
                        readyView
                    case let .working(done, total):
                        workingView(done: done, total: total)
                    case let .preview(results):
                        previewView(results)
                    case .saving:
                        HStack { ProgressView(); Text("Guardando el texto reconocido…") }
                    case let .failed(message):
                        failedView(message)
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(22)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Reconocer páginas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") {
                        task?.cancel()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
        .onDisappear { task?.cancel() }
    }

    private var readyView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Reconocimiento en el dispositivo", systemImage: "text.viewfinder")
                .font(.headline)
            Text("Se procesarán \(pages.count) página(s): \(pageList(pages)). El OCR usa Vision sin conexión y no envía imágenes a un servidor. Puedes cancelar o detenerte después de este grupo.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Reconocer texto") { recognize() }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
            Text("El texto reconocido puede tener errores. Revísalo antes de guardarlo.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func workingView(done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ProgressView(value: Double(done), total: Double(max(total, 1)))
            Text("Página \(min(done + 1, total)) de \(total)…")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Cancelar", role: .destructive) {
                task?.cancel()
                task = nil
                phase = .ready
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
        }
    }

    private func previewView(_ results: [Int: [String]]) -> some View {
        let silentPages = pages.filter { page in
            (results[page] ?? []).isEmpty
        }
        return VStack(alignment: .leading, spacing: 16) {
            Label("Texto reconocido", systemImage: "checkmark.circle")
                .font(.headline)
            ForEach(results.keys.sorted(), id: \.self) { page in
                VStack(alignment: .leading, spacing: 6) {
                    Text("Página \(page + 1)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(Array((results[page] ?? []).enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                            .font(.system(.callout, design: .serif))
                    }
                }
            }
            if !silentPages.isEmpty {
                Label("Páginas sin texto reconocido: \(pageList(silentPages))", systemImage: "text.viewfinder")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Guardar texto") { save(results) }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                Button("Descartar", role: .destructive) {
                    phase = .ready
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }
        }
    }

    private func failedView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(.red)
            Button("Reintentar") { recognize() }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            Button("Cerrar") { dismiss() }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
        }
    }

    private func recognize() {
        task?.cancel()
        guard !pages.isEmpty else { return }
        task = Task { @MainActor in
            phase = .working(done: 0, total: pages.count)
            let progress: @Sendable (Int, Int) async -> Void = { done, total in
                await MainActor.run { phase = .working(done: done, total: total) }
            }
            do {
                let results = try await ScannedPageOCR.recognize(
                    pdfURL: pdfURL,
                    pages: pages,
                    progress: progress
                )
                try Task.checkCancellation()
                if results.isEmpty {
                    phase = .failed("No se reconoció texto en estas páginas.")
                } else {
                    phase = .preview(results)
                }
            } catch is CancellationError {
                phase = .ready
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func save(_ results: [Int: [String]]) {
        task?.cancel()
        phase = .saving
        task = Task { @MainActor in
            let background = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            background.persistentStoreCoordinator = context.persistentStoreCoordinator
            background.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
            do {
                try await ScannedPageOCR.save(results, documentID: documentID, into: background)
                dismiss()
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func pageList(_ pages: [Int]) -> String {
        pages.map { String($0 + 1) }.joined(separator: ", ")
    }
}

struct PDFPageImageView: View {
    let url: URL
    let pageIndex: Int

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Página \(pageIndex + 1) del PDF")
                    }
                } else if let errorMessage {
                    ContentUnavailableView("No se pudo abrir la página", systemImage: "doc.questionmark", description: Text(errorMessage))
                } else {
                    ProgressView("Preparando página…")
                }
            }
            .navigationTitle("Página \(pageIndex + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }
                        .accessibilityLabel("Cerrar vista previa")
                }
            }
        }
        .task(id: pageIndex) { await load() }
        .onDisappear { image = nil }
    }

    private func load() async {
        let index = pageIndex
        let source = url
        let rendered = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let pdf = PDFDocument(url: source),
                  !pdf.isLocked,
                  let page = pdf.page(at: index)
            else { return nil }
            return page.thumbnail(of: CGSize(width: 1_400, height: 1_800), for: .cropBox)
        }.value
        if let rendered {
            image = rendered
        } else {
            errorMessage = "La página no está disponible o el PDF está protegido."
        }
    }
}
