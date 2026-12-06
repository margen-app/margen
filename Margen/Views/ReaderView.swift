import Combine
import CoreData
import SwiftUI

struct ReaderView: View {
    private struct Passage: Identifiable {
        let id: ReadingBlockID
        let text: String
    }

    /// The last playback the reader asked for, so a failed request can be
    /// retried on the exact same fragment and through the same consent.
    private struct SpeechRequest {
        let passage: Passage
        let cloud: Bool
    }

    let documentID: UUID
    let initialParagraphID: UUID?
    let client: ReaderAPI
    /// A citation reader opened above Repaso never offers the Repaso shortcut
    /// again, so the same result stays one Back away.
    let showsRepasoShortcut: Bool

    @Environment(\.managedObjectContext) private var context
    @EnvironmentObject private var importer: ImportCoordinator
    @StateObject private var model = ReaderViewModel()
    @StateObject private var speech = ParagraphSpeech()

    @State private var visibleBlockID: ReadingBlockID?
    @State private var helpPassage: Passage?
    @State private var cloudPassage: Passage?
    @State private var notice: String?
    @State private var isSchedulingReminder = false
    @State private var showsTOC = false
    @State private var showsRepaso = false
    @State private var showsScannedPages = false
    @State private var showsPDFPage = false
    @State private var citationTarget: RepasoCitation?
    @State private var helpReturnBlockID: ReadingBlockID?
    @State private var lastSpeechRequest: SpeechRequest?
    @AccessibilityFocusState private var helpReturnFocus: Bool

    init(
        documentID: UUID,
        initialParagraphID: UUID? = nil,
        client: ReaderAPI,
        showsRepasoShortcut: Bool = true
    ) {
        self.documentID = documentID
        self.initialParagraphID = initialParagraphID
        self.client = client
        self.showsRepasoShortcut = showsRepasoShortcut
    }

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
            model.start(
                context: context,
                documentID: documentID,
                initialParagraphID: initialParagraphID
            )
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
        .toolbar(.hidden, for: .tabBar)
        .alert("Aviso", isPresented: showsNotice) {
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
            Text("Se enviará solo este fragmento a Deepgram para generar el audio.")
        }
    }

    private func reader(_ document: ReadingDocument) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if model.hasMoreBefore {
                        Button("Cargar párrafos anteriores") { model.loadMoreBefore() }
                            .font(.footnote)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }

                    ForEach(model.paragraphs, id: \.id) { paragraph in
                        ForEach(model.displayBlocks(for: paragraph)) { block in
                            blockView(block, paragraph: paragraph)
                                .id(block.id)
                        }
                    }

                    if model.hasMoreAfter {
                        Button("Cargar más") { model.loadMoreAfter() }
                            .font(.footnote)
                            .frame(maxWidth: .infinity, minHeight: 44)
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
                .scrollPosition(id: $visibleBlockID, anchor: .top)
                .onChange(of: visibleBlockID) { _, id in
                    if let id { model.didScroll(to: id) }
                }
                .task(id: model.blockScrollRequest) {
                    guard let scrollRequest = model.blockScrollRequest else { return }
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(scrollRequest.blockID, anchor: .top)
                }
            }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Índice", systemImage: "list.bullet") { showsTOC = true }
                    .disabled(model.sections.isEmpty)
                if showsRepasoShortcut {
                    Button("Repaso", systemImage: "checkmark.circle") { showsRepaso = true }
                        .disabled(model.currentParagraphID == nil)
                }
                // Secondary actions live in one labeled overflow so the top
                // bar stays calm at narrow widths.
                Menu {
                    if model.format == .pdf {
                        Button("Ver página del PDF", systemImage: "doc.text.magnifyingglass") {
                            showsPDFPage = true
                        }
                        .disabled(model.sourceURL == nil)
                        Divider()
                    }
                    Section("Recordatorio") {
                        Button("En 24 horas", systemImage: "bell.badge", action: scheduleReminder)
                            .disabled(isSchedulingReminder)
                        Button("Quitar recordatorio", systemImage: "bell.slash") {
                            ReadingReminder.cancel(for: document.id)
                            notice = "Recordatorio eliminado."
                        }
                        .disabled(isSchedulingReminder)
                    }
                } label: {
                    Label("Más opciones", systemImage: "ellipsis.circle")
                }
                .accessibilityLabel("Más opciones")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            readerControls
        }
        .sheet(item: $helpPassage, onDismiss: restoreHelpFocus) { passage in
            ParagraphHelpView(paragraph: passage.text, client: client)
        }
        .sheet(isPresented: $showsTOC) {
            tableOfContents
        }
        .sheet(isPresented: $showsRepaso, onDismiss: { citationTarget = nil }) {
            NavigationStack {
                RepasoView(
                    documentID: document.id,
                    client: client,
                    currentParagraphID: model.currentParagraphID
                ) { paragraphID in
                    citationTarget = RepasoRouting.citation(
                        documentID: document.id,
                        sourceParagraphID: paragraphID
                    )
                }
                .navigationDestination(item: $citationTarget) { citation in
                    ReaderView(
                        documentID: citation.documentID,
                        initialParagraphID: citation.paragraphID,
                        client: client,
                        showsRepasoShortcut: false
                    )
                }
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

    /// One reading block with its text and its two actions. Text extraction
    /// lives in the equatable child so a spoken word only rebuilds the block
    /// that is actually speaking, not every loaded block on screen.
    private func blockView(_ block: ReadingBlock, paragraph: ReadingParagraph) -> some View {
        let isSpeaking = speech.activeBlockID == block.id
        let isCurrent = model.currentBlockID == block.id
        return VStack(alignment: .leading, spacing: 6) {
            ReaderBlockText(
                text: block.text,
                highlight: isSpeaking ? speech.wordRange : nil,
                font: font(for: paragraph)
            )
            .equatable()
            .accessibilityAddTraits(headingTraits(paragraph.kind))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    blockStatus(isCurrent: isCurrent, isSpeaking: isSpeaking)
                    Spacer(minLength: 8)
                    listenMenu(block, paragraph: paragraph)
                    understandButton(block, paragraph: paragraph)
                }
                VStack(alignment: .leading, spacing: 8) {
                    blockStatus(isCurrent: isCurrent, isSpeaking: isSpeaking)
                    listenMenu(block, paragraph: paragraph)
                    understandButton(block, paragraph: paragraph)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        // The current fragment keeps a quiet neutral fill plus its text label;
        // the speaking block keeps a clearly stronger accent fill, a status
        // label and the word highlight. State never relies on color alone and
        // no one-sided stripe stands in for the treatment.
        .background(
            RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                .fill(blockFill(isCurrent: isCurrent, isSpeaking: isSpeaking))
        )
    }

    private func blockFill(isCurrent: Bool, isSpeaking: Bool) -> Color {
        if isSpeaking { return MargenTheme.accent.opacity(0.14) }
        if isCurrent { return Color.primary.opacity(0.05) }
        return .clear
    }

    @ViewBuilder
    private func blockStatus(isCurrent: Bool, isSpeaking: Bool) -> some View {
        if isCurrent || isSpeaking {
            HStack(spacing: 8) {
                if isSpeaking {
                    Label(
                        speechStateLabel,
                        systemImage: speech.isLoading ? "hourglass" : (speech.isPlaying ? "speaker.wave.2.fill" : "speaker.pause")
                    )
                }
                if isCurrent {
                    Label("Fragmento actual", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    private var speechStateLabel: String {
        if speech.isLoading { return "Preparando audio" }
        return speech.isPlaying ? "En reproducción" : "En pausa"
    }

    private func listenMenu(_ block: ReadingBlock, paragraph: ReadingParagraph) -> some View {
        Menu {
            Button("Voz del iPhone", systemImage: "speaker.wave.2") {
                savePosition(paragraph.id)
                lastSpeechRequest = SpeechRequest(passage: Passage(id: block.id, text: block.text), cloud: false)
                speech.playOnDevice(id: block.id, text: block.text)
            }
            Button("Deepgram (nube)", systemImage: "waveform") {
                savePosition(paragraph.id)
                lastSpeechRequest = SpeechRequest(passage: Passage(id: block.id, text: block.text), cloud: true)
                cloudPassage = Passage(id: block.id, text: block.text)
            }
        } label: {
            Label("Escuchar", systemImage: "speaker.wave.2")
                .font(.callout)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .accessibilityLabel("Escuchar este fragmento")
        .accessibilityHint("Elige la voz del iPhone o Deepgram")
    }

    @ViewBuilder
    private func understandButton(_ block: ReadingBlock, paragraph: ReadingParagraph) -> some View {
        let button = Button {
            savePosition(paragraph.id)
            helpReturnFocus = false
            helpReturnBlockID = block.id
            helpPassage = Passage(id: block.id, text: block.text)
        } label: {
            Label("Entender", systemImage: "text.bubble")
                .font(.callout)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Entender este fragmento")

        if block.id == helpReturnBlockID {
            button.accessibilityFocused($helpReturnFocus)
        } else {
            button
        }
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
                            .frame(minHeight: 44)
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
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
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
                    .frame(minHeight: 44)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    /// The single coherent bottom control area: one surface, one divider per
    /// row. Audio errors appear here instead of a global alert so the failed,
    /// preparing, playing and paused states stay easy to tell apart, and the
    /// pager keeps Anterior/Siguiente reachable without gestures. It sits
    /// inside `safeAreaInset`, so neither the home indicator, the keyboard,
    /// nor the player can cover text or the last fragment.
    @ViewBuilder
    private var readerControls: some View {
        VStack(spacing: 0) {
            if let error = speech.errorMessage {
                speechErrorRow(error)
                Divider()
            }
            if speech.activeBlockID != nil || speech.isLoading {
                playerBar
                if model.currentBlockID != nil {
                    Divider()
                }
            }
            if model.currentBlockID != nil {
                fragmentPager
            }
        }
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    /// Chapter or page cue for orientation, without repeating the document
    /// title already shown inline in the navigation bar.
    @ViewBuilder
    private var sectionCue: some View {
        if let context = model.sectionContextLabel {
            HStack(spacing: 6) {
                Image(systemName: model.format == .pdf ? "doc.text" : "text.book.closed")
                Text(context)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .accessibilityElement(children: .combine)
        }
    }

    private var fragmentPager: some View {
        VStack(spacing: 0) {
            sectionCue
            HStack(spacing: 10) {
                Button {
                    model.moveToPreviousBlock()
                } label: {
                    Label("Anterior", systemImage: "chevron.up")
                        .font(.callout)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .disabled(!model.canMoveToPreviousBlock)
                .accessibilityLabel("Fragmento anterior")
                .accessibilityHint(model.canMoveToPreviousBlock
                    ? "Retrocede un fragmento"
                    : "Inicio del documento")

                Button {
                    model.moveToNextBlock()
                } label: {
                    Label("Siguiente", systemImage: "chevron.down")
                        .font(.callout)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .disabled(!model.canMoveToNextBlock)
                .accessibilityLabel("Fragmento siguiente")
                .accessibilityHint(model.canMoveToNextBlock
                    ? "Avanza un fragmento"
                    : "Final del documento")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    /// Preparing, speaking, paused and stopped each read at a glance; a failed
    /// request moves to `speechErrorRow` with retry. Controls stay at or above
    /// 44 pt for larger text and one-hand reach.
    @ViewBuilder
    private var playerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(speechStateTitle)
                    .font(.subheadline.weight(.semibold))
                Text(speech.mode == .cloud ? "Deepgram" : "Voz del iPhone")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)

            Button {
                speech.isPlaying ? speech.pause() : speech.resume()
            } label: {
                Image(systemName: speech.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
            }
            .disabled(speech.isLoading)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(speech.isPlaying ? "Pausar" : "Reanudar")

            Menu {
                ForEach([0.75, 1.0, 1.25, 1.5], id: \.self) { value in
                    Button {
                        speech.setSpeed(value)
                    } label: {
                        if speech.speed == value {
                            Label(speedLabel(value), systemImage: "checkmark")
                        } else {
                            Text(speedLabel(value))
                        }
                    }
                }
            } label: {
                Label(speedLabel(speech.speed), systemImage: "speedometer")
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Velocidad de reproducción")
            .accessibilityValue(speedLabel(speech.speed))

            Button {
                speech.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.title3)
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel("Detener")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// A failed request is its own state: what failed, the cause, and the
    /// next action. Cloud retries pass through the same explicit consent.
    private func speechErrorRow(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("No se pudo reproducir el audio", systemImage: "exclamationmark.triangle")
                .font(.footnote.weight(.semibold))
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: MargenTheme.Spacing.l) {
                if let request = lastSpeechRequest {
                    Button("Reintentar") { retrySpeech(request) }
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                }
                Button("Cerrar") { speech.errorMessage = nil }
                    .font(.footnote)
                    .frame(minHeight: 44)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func retrySpeech(_ request: SpeechRequest) {
        speech.errorMessage = nil
        if request.cloud {
            cloudPassage = request.passage
        } else {
            speech.playOnDevice(id: request.passage.id, text: request.passage.text)
        }
    }

    private var speechStateTitle: String {
        if speech.isLoading { return "Preparando audio…" }
        return speech.isPlaying ? "Reproduciendo" : "En pausa"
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
                            .multilineTextAlignment(.leading)
                        Spacer()
                        if section.index == model.currentSectionIndex {
                            Label("Actual", systemImage: "bookmark.fill")
                                .labelStyle(.iconOnly)
                                .foregroundStyle(MargenTheme.accent)
                                .accessibilityLabel("Sección actual")
                        }
                    }
                    .frame(minHeight: 44)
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

    private func headingTraits(_ kind: ParagraphKind) -> AccessibilityTraits {
        kind == .heading ? .isHeader : []
    }

    private func savePosition(_ id: UUID) {
        guard let document = model.document else { return }
        do {
            try document.savePosition(id)
        } catch {
            notice = "No se pudo guardar el avance. \(error.localizedDescription)"
        }
    }

    /// Returns VoiceOver to the action that opened the help sheet, on the same
    /// active block, once the sheet has finished dismissing.
    private func restoreHelpFocus() {
        guard helpReturnBlockID != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            helpReturnFocus = true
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
        notice ?? model.errorMessage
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
    }

    private var showsCloudConsent: Binding<Bool> {
        Binding(get: { cloudPassage != nil }, set: { if !$0 { cloudPassage = nil } })
    }
}

/// The exact text of one reading block, with the spoken-word highlight only
/// while that block is speaking. Marking it `Equatable` lets SwiftUI skip the
/// unchanged blocks on each word boundary, so scrolling stays smooth while a
/// long passage is being read aloud.
private struct ReaderBlockText: View, Equatable {
    let text: String
    let highlight: NSRange?
    let font: Font

    static func == (lhs: ReaderBlockText, rhs: ReaderBlockText) -> Bool {
        lhs.text == rhs.text && lhs.highlight == rhs.highlight && lhs.font == rhs.font
    }

    var body: some View {
        Text(attributed)
            .font(font)
            .lineSpacing(5)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var attributed: AttributedString {
        guard let highlight, let word = Range(highlight, in: text) else {
            return AttributedString(text)
        }
        var activeWord = AttributedString(String(text[word]))
        activeWord.backgroundColor = MargenTheme.accent.opacity(0.22)
        var passage = AttributedString(String(text[..<word.lowerBound]))
        passage.append(activeWord)
        passage.append(AttributedString(String(text[word.upperBound...])))
        return passage
    }
}
