import Combine
import CoreData
import SwiftUI

struct ReaderView: View {
    private struct Passage: Identifiable {
        let id: UUID
        let text: String
    }

    let documentID: UUID
    let client: ReaderAPI

    @Environment(\.managedObjectContext) private var context
    @EnvironmentObject private var importer: ImportCoordinator
    @StateObject private var model = ReaderViewModel()
    @StateObject private var speech = ParagraphSpeech()

    @State private var helpPassage: Passage?
    @State private var cloudPassage: Passage?
    @State private var notice: String?
    @State private var isSchedulingReminder = false
    @State private var showsTOC = false
    @State private var showsRepaso = false
    @State private var showsScannedPages = false
    @State private var showsPDFPage = false

    var body: some View {
        Group {
            if let document = model.document {
                reader(document)
            } else if model.isLoading {
                ProgressView("Abriendo documento…")
            } else {
                ContentUnavailableView(
                    "No se pudo abrir el documento",
                    systemImage: "doc.questionmark",
                    description: Text(model.errorMessage ?? "Vuelve a la biblioteca e inténtalo de nuevo.")
                )
            }
        }
        .task {
            model.start(context: context, documentID: documentID)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { notification in
            guard let saved = notification.object as? NSManagedObjectContext, saved !== context else { return }
            Task { @MainActor in
                context.mergeChanges(fromContextDidSave: notification)
                try? await Task.sleep(for: .milliseconds(120))
                model.reloadDocument()
            }
        }
        .onChange(of: importer.job?.completed) { _, _ in
            model.reloadDocument()
        }
        .onDisappear { speech.stop() }
        .alert("Margen", isPresented: showsNotice) {
            Button("Aceptar", role: .cancel) { clearNotice() }
        } message: {
            Text(noticeText ?? "")
        }
        .confirmationDialog(
            "Escuchar con Deepgram",
            isPresented: showsCloudConsent,
            titleVisibility: .visible,
            presenting: cloudPassage
        ) { passage in
            Button("Enviar y escuchar") {
                speech.playDeepgram(id: passage.id, text: passage.text, client: client)
                cloudPassage = nil
            }
            Button("Cancelar", role: .cancel) { cloudPassage = nil }
        } message: { _ in
            Text("Se enviará solo este párrafo a Deepgram para generar el audio. Si es largo, se enviará en fragmentos consecutivos.")
        }
    }

    private func reader(_ document: ReadingDocument) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if model.hasMoreBefore {
                        Button("Cargar párrafos anteriores") { model.loadMoreBefore() }
                            .font(.footnote)
                            .frame(maxWidth: .infinity)
                    }

                    ForEach(model.paragraphs, id: \.id) { paragraph in
                        paragraphRow(paragraph)
                            .id(paragraph.id)
                    }

                    if model.hasMoreAfter {
                        Button("Cargar más") { model.loadMoreAfter() }
                            .font(.footnote)
                            .frame(maxWidth: .infinity)
                            .id("tail-\(model.tailVersion)")
                    }

                    footer(document)
                }
                .scrollTargetLayout()
                .frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
            }
            .scrollPosition(id: $model.currentParagraphID, anchor: .top)
            .onChange(of: model.currentParagraphID) { _, id in
                if let id { model.didScroll(to: id) }
            }
            .task(id: model.scrollTarget) {
                guard let id = model.scrollTarget else { return }
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(id, anchor: .top)
            }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Índice", systemImage: "list.bullet") { showsTOC = true }
                    .disabled(model.sections.isEmpty)
                Button("Repaso", systemImage: "checkmark.circle") { showsRepaso = true }
                    .disabled(model.currentParagraphID == nil)
                if model.format == .pdf {
                    Button("Página del PDF", systemImage: "doc.text.magnifyingglass") {
                        showsPDFPage = true
                    }
                    .disabled(model.sourceURL == nil)
                }
                Menu("Recordatorio", systemImage: "bell") {
                    Button("En 24 horas", systemImage: "bell.badge", action: scheduleReminder)
                        .disabled(isSchedulingReminder)
                    Button("Quitar recordatorio", systemImage: "bell.slash") {
                        ReadingReminder.cancel(for: document.id)
                        notice = "Recordatorio eliminado."
                    }
                    .disabled(isSchedulingReminder)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            playerBar
        }
        .sheet(item: $helpPassage) { passage in
            ParagraphHelpView(paragraph: passage.text, client: client)
        }
        .sheet(isPresented: $showsTOC) {
            tableOfContents
        }
        .sheet(isPresented: $showsRepaso) {
            RepasoView(
                documentID: document.id,
                client: client,
                currentParagraphID: model.currentParagraphID
            ) { paragraphID in
                model.jump(to: paragraphID, allowForeign: true)
                showsRepaso = false
            }
        }
        .sheet(isPresented: $showsScannedPages) {
            if let url = model.sourceURL {
                ScannedPagesView(
                    documentID: document.id,
                    pdfURL: url,
                    pages: ScannedPageOCR.nextGroup(from: model.missingPages)
                )
            }
        }
        .sheet(isPresented: $showsPDFPage) {
            if let url = model.sourceURL {
                PDFPageImageView(url: url, pageIndex: model.currentSectionIndex ?? 0)
            }
        }
    }

    private func paragraphRow(_ paragraph: ReadingParagraph) -> some View {
        let isSpeaking = speech.paragraphID == paragraph.id
        return VStack(alignment: .leading, spacing: 6) {
            Text(highlightedText(paragraph.text, range: isSpeaking ? speech.wordRange : nil))
                .font(font(for: paragraph))
                .lineSpacing(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                if isSpeaking {
                    Label(
                        speech.isLoading ? "Preparando audio" : (speech.isPlaying ? "En reproducción" : "En pausa"),
                        systemImage: "speaker.wave.2"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Menu("Opciones del párrafo", systemImage: "ellipsis.circle") {
                    Button("Entender este párrafo", systemImage: "text.bubble") {
                        savePosition(paragraph.id)
                        helpPassage = Passage(id: paragraph.id, text: paragraph.text)
                    }
                    Button("Escuchar con Deepgram", systemImage: "waveform") {
                        savePosition(paragraph.id)
                        cloudPassage = Passage(id: paragraph.id, text: paragraph.text)
                    }
                    Button("Escuchar en el iPhone", systemImage: "speaker.wave.2") {
                        savePosition(paragraph.id)
                        speech.playOnDevice(id: paragraph.id, text: paragraph.text)
                    }
                }
                .accessibilityLabel("Opciones del párrafo \(paragraph.position + 1)")
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            .font(.subheadline)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSpeaking ? Color.accentColor.opacity(0.08) : Color.clear)
        )
    }

    @ViewBuilder
    private func footer(_ document: ReadingDocument) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.paragraphs.isEmpty {
                if document.importState == .importing {
                    ProgressView("Preparando el primer tramo…")
                } else if model.format == .pdf && !model.missingPages.isEmpty {
                    ContentUnavailableView {
                        Label("Sin texto seleccionable", systemImage: "text.viewfinder")
                    } description: {
                        Text("Este PDF parece escaneado. Puedes reconocer unas pocas páginas a la vez en el dispositivo.")
                    }
                } else if document.importState == .failed {
                    Label(document.importError ?? "No se pudo preparar el texto.", systemImage: "exclamationmark.circle")
                        .font(.footnote)
                }
            }

            if document.importState == .importing {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: importFraction(document))
                    Text("Importando \(document.importCursor) de \(document.importTotal). Puedes seguir leyendo lo disponible.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if importer.job?.documentID == document.id {
                        Button("Cancelar importación", role: .destructive) { importer.cancel() }
                            .font(.footnote)
                    }
                }
            } else if document.importState == .partial || document.importState == .failed {
                VStack(alignment: .leading, spacing: 6) {
                    Text(document.importError ?? "La importación quedó incompleta.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Continuar importación") {
                        importer.resume(
                            documentID: document.id,
                            context: context,
                            title: document.title,
                            completed: Int(document.importCursor),
                            total: Int(document.importTotal)
                        )
                    }
                    .font(.footnote)
                }
            }

            if model.format == .pdf,
               document.importState != .importing,
               !model.missingPages.isEmpty,
               model.sourceURL != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Páginas sin texto reconocido", systemImage: "text.viewfinder")
                        .font(.subheadline.weight(.semibold))
                    Text("Páginas \(pageList(ScannedPageOCR.nextGroup(from: model.missingPages))). Se procesarán solo estas en el dispositivo.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Reconocer hasta \(ScannedPageOCR.maxPagesPerBatch) páginas") {
                        showsScannedPages = true
                    }
                    .font(.footnote)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var playerBar: some View {
        if speech.paragraphID != nil || speech.isLoading {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(speech.isLoading ? "Preparando audio…" : (speech.isPlaying ? "Reproduciendo" : "En pausa"))
                        .font(.subheadline.weight(.medium))
                    Text(speech.mode == .cloud ? "Deepgram" : "Voz del iPhone")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    speech.isPlaying ? speech.pause() : speech.resume()
                } label: {
                    Image(systemName: speech.isPlaying ? "pause.fill" : "play.fill")
                }
                .disabled(speech.isLoading)
                .accessibilityLabel(speech.isPlaying ? "Pausar" : "Reanudar")

                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5], id: \.self) { value in
                        Button(speedLabel(value)) { speech.setSpeed(value) }
                    }
                } label: {
                    Text(speedLabel(speech.speed))
                        .font(.subheadline)
                }
                .accessibilityLabel("Velocidad de reproducción")

                Button("Detener", systemImage: "stop.fill") { speech.stop() }
                    .labelStyle(.iconOnly)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }

    private var tableOfContents: some View {
        NavigationStack {
            List(model.sections) { section in
                Button {
                    model.jump(to: section)
                    showsTOC = false
                } label: {
                    HStack {
                        Text(section.title)
                            .foregroundStyle(.primary)
                        Spacer()
                        if section.index == model.currentSectionIndex {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .navigationTitle("Índice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { showsTOC = false }
                }
            }
        }
    }

    private func font(for paragraph: ReadingParagraph) -> Font {
        switch paragraph.kind {
        case .heading: .system(.title3, design: .serif).weight(.semibold)
        case .quote: .system(.body, design: .serif).italic()
        case .footnote: .system(.footnote, design: .serif)
        case .body: .system(.body, design: .serif)
        }
    }

    private func highlightedText(_ text: String, range: NSRange?) -> AttributedString {
        guard let range, let word = Range(range, in: text) else { return AttributedString(text) }
        var activeWord = AttributedString(String(text[word]))
        activeWord.backgroundColor = Color.accentColor.opacity(0.22)
        var passage = AttributedString(String(text[..<word.lowerBound]))
        passage.append(activeWord)
        passage.append(AttributedString(String(text[word.upperBound...])))
        return passage
    }

    private func savePosition(_ id: UUID) {
        guard let document = model.document else { return }
        do {
            try document.savePosition(id)
        } catch {
            notice = "No se pudo guardar el avance. \(error.localizedDescription)"
        }
    }

    private func scheduleReminder() {
        guard let document = model.document else { return }
        isSchedulingReminder = true
        Task {
            defer { isSchedulingReminder = false }
            do {
                try await ReadingReminder.schedule(for: document.id, title: document.title)
                notice = "Te recordaremos continuar la lectura en 24 horas."
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    private func importFraction(_ document: ReadingDocument) -> Double {
        guard document.importTotal > 0 else { return 0 }
        return min(1, Double(document.importCursor) / Double(document.importTotal))
    }

    private func pageList(_ pages: [Int]) -> String {
        pages.map { String($0 + 1) }.joined(separator: ", ")
    }

    private func speedLabel(_ value: Double) -> String {
        switch value {
        case 0.75: "0,75×"
        case 1.25: "1,25×"
        case 1.5: "1,5×"
        default: "1×"
        }
    }

    private var noticeText: String? {
        notice ?? model.errorMessage ?? speech.errorMessage
    }

    private var showsNotice: Binding<Bool> {
        Binding(
            get: { noticeText != nil },
            set: { if !$0 { clearNotice() } }
        )
    }

    private func clearNotice() {
        notice = nil
        model.clearError()
        speech.errorMessage = nil
    }

    private var showsCloudConsent: Binding<Bool> {
        Binding(get: { cloudPassage != nil }, set: { if !$0 { cloudPassage = nil } })
    }
}
