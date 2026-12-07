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

    enum ReaderDisplayMode: String {
        case scroll
        case page
    }

    /// Everything that changes the composed pages: the resident window and
    /// the page geometry.
    private struct PageSignature: Equatable {
        let first: UUID?
        let last: UUID?
        let count: Int
        let width: CGFloat
        let height: CGFloat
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

    @AppStorage("readerDisplayMode") private var displayModeRaw = ReaderDisplayMode.scroll.rawValue
    @State private var visibleBlockID: ReadingBlockID?
    @State private var selectedBlockID: ReadingBlockID?
    @State private var pages: [ReaderPage] = []
    @State private var visiblePageID: ReaderPageID?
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

    private var displayMode: ReaderDisplayMode {
        ReaderDisplayMode(rawValue: displayModeRaw) ?? .scroll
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
        Group {
            if displayMode == .page {
                pageReader
            } else {
                scrollReader
            }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    switchDisplayMode()
                } label: {
                    Label(
                        displayMode == .scroll ? "Modo páginas" : "Modo scroll",
                        systemImage: displayMode == .scroll ? "rectangle.split.2x1" : "text.justify.leading"
                    )
                }
                .accessibilityLabel(displayMode == .scroll
                    ? "Cambiar a lectura paginada"
                    : "Cambiar a lectura con scroll")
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
            bottomControls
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

    // MARK: - Scroll mode

    /// The default reading mode: one vertical scroll, like a book without
    /// page breaks. There are no paging buttons; the reader scrolls freely
    /// and taps a block when they want its actions.
    private var scrollReader: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if model.hasMoreBefore {
                        Color.clear
                            .frame(height: 1)
                            .onAppear { model.loadMoreBefore() }
                    }

                    ForEach(model.paragraphs, id: \.id) { paragraph in
                        ForEach(model.displayBlocks(for: paragraph)) { block in
                            blockCard(block, paragraph: paragraph)
                                .id(block.id)
                        }
                    }

                    if model.hasMoreAfter {
                        Color.clear
                            .frame(height: 1)
                            .id("tail-\(model.tailVersion)")
                            .onAppear { model.loadMoreAfter() }
                    }

                    if let document = model.document {
                        footer(document)
                    }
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
            .contentShape(Rectangle())
            .onTapGesture { selectedBlockID = nil }
        }
    }

    // MARK: - Page mode

    /// The paginated mode: horizontal swipes move one full page at a time,
    /// like Apple Books. Pages are composed from the resident blocks with
    /// estimated heights, so a page is always full and the swipe never
    /// reveals half-drawn text.
    private var pageReader: some View {
        GeometryReader { geo in
            let signature = pageSignature(size: geo.size)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(pages) { page in
                            pageView(page)
                                .containerRelativeFrame(.horizontal)
                                .id(page.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $visiblePageID, anchor: .leading)
                .task(id: signature) {
                    guard geo.size.width > 40, geo.size.height > 80 else { return }
                    let composed = ReaderPageLayout.pages(
                        for: model.displayItems(),
                        width: geo.size.width,
                        height: geo.size.height
                    )
                    withAnimation(.easeInOut(duration: 0.2)) { pages = composed }
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                    if let target = targetPageID(in: composed) {
                        proxy.scrollTo(target, anchor: .leading)
                        if visiblePageID != target { visiblePageID = target }
                    }
                }
                .onChange(of: visiblePageID) { _, id in
                    handlePageChange(id)
                }
            }
            .contentShape(Rectangle())
            .gesture(pageTapGesture(size: geo.size))
            .onAppear {
                if visiblePageID == nil, let first = model.currentBlockID {
                    visiblePageID = pages.first(where: { $0.items.contains { $0.id == first } })?.id
                }
            }
        }
    }

    private func pageSignature(size: CGSize) -> PageSignature {
        let items = model.displayItems()
        return PageSignature(
            first: items.first?.block.paragraphID,
            last: items.last?.block.paragraphID,
            count: items.count,
            width: size.width,
            height: size.height
        )
    }

    /// The page that holds the current block, so a mode switch or a window
    /// load lands exactly where the reader was.
    private func targetPageID(in candidates: [ReaderPage]) -> ReaderPageID? {
        guard let current = model.currentBlockID else { return candidates.first?.id }
        return candidates.first(where: { page in
            page.items.contains { $0.id == current }
        })?.id ?? candidates.first?.id
    }

    private func handlePageChange(_ id: ReaderPageID?) {
        guard let id,
              let index = pages.firstIndex(where: { $0.id == id }),
              let page = pages.first(where: { $0.id == id })
        else { return }
        model.didScroll(to: page.items[0].id)
        if index >= pages.count - 1 {
            model.loadMoreAfter()
        }
        if index == 0 {
            model.loadMoreBefore()
        }
    }

    private func pageView(_ page: ReaderPage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(page.items) { item in
                pageItem(item)
                    .padding(.top, item.leadingGap)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func pageItem(_ item: ReaderPageItem) -> some View {
        if item.kind == .image {
            StoredImageView(relativePath: item.block.text)
        } else {
            let isSpeaking = speech.activeBlockID == item.block.id
            VStack(alignment: .leading, spacing: 8) {
                ReaderBlockText(
                    text: item.block.text,
                    highlight: isSpeaking ? speech.wordRange : nil,
                    font: font(for: item.kind)
                )
                .equatable()
                .accessibilityAddTraits(headingTraits(item.kind))

                if isSpeaking {
                    speakingStatus
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, isSpeaking ? 10 : 2)
            .background {
                if isSpeaking {
                    RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                        .fill(MargenTheme.accent.opacity(0.14))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { selectBlock(item.block) }
        }
    }

    /// Apple Books-style tap zones: tapping near an edge flips the page,
    /// tapping the middle clears any selection.
    private func pageTapGesture(size: CGSize) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                let width = max(size.width, 1)
                if value.location.x < width * 0.28 {
                    flipPage(by: -1)
                } else if value.location.x > width * 0.72 {
                    flipPage(by: 1)
                } else {
                    selectedBlockID = nil
                }
            }
    }

    private func flipPage(by offset: Int) {
        guard let id = visiblePageID,
              let index = pages.firstIndex(where: { $0.id == id })
        else { return }
        let next = index + offset
        if pages.indices.contains(next) {
            visiblePageID = pages[next].id
        } else if offset > 0 {
            model.loadMoreAfter()
        } else {
            model.loadMoreBefore()
        }
    }

    private func switchDisplayMode() {
        selectedBlockID = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            displayModeRaw = displayMode == .scroll ? ReaderDisplayMode.page.rawValue : ReaderDisplayMode.scroll.rawValue
        }
        if displayMode == .scroll {
            model.revealCurrentBlock()
        }
    }

    private func selectBlock(_ block: ReadingBlock) {
        let isSelected = selectedBlockID == block.id
        selectedBlockID = isSelected ? nil : block.id
        if !isSelected {
            model.didScroll(to: block.id)
        }
    }

    // MARK: - Blocks

    /// One reading block. The actions stay invisible until the reader taps
    /// the block: reading is a quiet page of text, never a wall of buttons.
    private func blockCard(_ block: ReadingBlock, paragraph: ReadingParagraph) -> some View {
        let isSpeaking = speech.activeBlockID == block.id
        let isSelected = selectedBlockID == block.id
        return VStack(alignment: .leading, spacing: 8) {
            if paragraph.kind == .image {
                StoredImageView(relativePath: block.text)
            } else {
                ReaderBlockText(
                    text: block.text,
                    highlight: isSpeaking ? speech.wordRange : nil,
                    font: font(for: paragraph.kind)
                )
                .equatable()
                .accessibilityAddTraits(headingTraits(paragraph.kind))

                if isSelected {
                    blockActions(block, paragraph: paragraph)
                        .transition(.opacity)
                }
                if isSpeaking {
                    speakingStatus
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isSelected || isSpeaking ? 10 : 2)
        .background {
            if isSpeaking || isSelected {
                RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                    .fill(blockFill(isSpeaking: isSpeaking, isSelected: isSelected))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard paragraph.kind != .image else { return }
            selectBlock(block)
        }
    }

    private func blockFill(isSpeaking: Bool, isSelected: Bool) -> Color {
        if isSpeaking { return MargenTheme.accent.opacity(0.14) }
        return Color.primary.opacity(0.05)
    }

    @ViewBuilder
    private var speakingStatus: some View {
        Label(
            speechStateLabel,
            systemImage: speech.isLoading ? "hourglass" : (speech.isPlaying ? "speaker.wave.2.fill" : "speaker.pause")
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private var speechStateLabel: String {
        if speech.isLoading { return "Preparando audio" }
        return speech.isPlaying ? "En reproducción" : "En pausa"
    }

    private func blockActions(_ block: ReadingBlock, paragraph: ReadingParagraph) -> some View {
        HStack(spacing: 10) {
            listenMenu(block, paragraph: paragraph)
            understandButton(block, paragraph: paragraph)
            Spacer(minLength: 0)
        }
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

    /// The selected block's actions while reading in pages: they sit with the
    /// page indicator instead of pushing text out of the fixed page.
    @ViewBuilder
    private var pageSelectedActions: some View {
        if let id = selectedBlockID,
           let paragraph = model.paragraphs.first(where: { $0.id == id.paragraphID }),
           let block = model.displayBlocks(for: paragraph).first(where: { $0.id == id }) {
            HStack(spacing: 10) {
                listenMenu(block, paragraph: paragraph)
                understandButton(block, paragraph: paragraph)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .transition(.opacity)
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

    // MARK: - Bottom controls

    /// The single coherent bottom control area. It exists only when there is
    /// something to control: playback, an error, or the page indicator. The
    /// pager buttons are gone; scrolling and page swipes move the text.
    @ViewBuilder
    private var bottomControls: some View {
        let showsPlayback = speech.activeBlockID != nil || speech.isLoading
        let showsIndicator = displayMode == .page
        if showsPlayback || showsIndicator || speech.errorMessage != nil {
            VStack(spacing: 0) {
                if let error = speech.errorMessage {
                    speechErrorRow(error)
                    Divider()
                }
                if showsPlayback {
                    playerBar
                    Divider()
                }
                if showsIndicator {
                    pageSelectedActions
                    pageIndicator
                }
            }
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }

    /// Section cue and page position for the paginated mode.
    @ViewBuilder
    private var pageIndicator: some View {
        let index = visiblePageID.flatMap { id in
            pages.firstIndex(where: { $0.id == id })
        }
        HStack(spacing: 8) {
            if let context = model.sectionContextLabel {
                Image(systemName: model.format == .pdf ? "doc.text" : "text.book.closed")
                Text(context)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if let index {
                Text("Pág. \(index + 1)")
                    .monospacedDigit()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityValue(index.map { "Página \($0 + 1)" } ?? "")
    }

    /// Preparing, speaking, paused and stopped each read at a glance; a failed
    /// request moves to `speechErrorRow` with retry. The layout mirrors the
    /// Apple Books player: speed and elapsed time on the left, the transport
    /// controls in the middle, the remaining time on the right. Controls stay
    /// at or above 44 pt for larger text and one-hand reach.
    @ViewBuilder
    private var playerBar: some View {
        HStack(spacing: 10) {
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
                Text(speedLabel(speech.speed))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .frame(minWidth: 36, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Velocidad de reproducción")
            .accessibilityValue(speedLabel(speech.speed))

            Text(timeLabel(speech.elapsed))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36, alignment: .leading)

            Spacer(minLength: 4)

            Button {
                speech.skip(bySeconds: -ParagraphSpeech.skipSeconds)
            } label: {
                Image(systemName: "gobackward.15")
                    .font(.body)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(!speech.canSkipBack)
            .accessibilityLabel("Retroceder 15 segundos")

            Button {
                speech.isPlaying ? speech.pause() : speech.resume()
            } label: {
                Image(systemName: speech.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(MargenTheme.accent))
                    .contentShape(Circle())
            }
            .disabled(speech.isLoading)
            .accessibilityLabel(speech.isPlaying ? "Pausar" : "Reanudar")

            Button {
                speech.skip(bySeconds: ParagraphSpeech.skipSeconds)
            } label: {
                Image(systemName: "goforward.15")
                    .font(.body)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(!speech.canSkipForward)
            .accessibilityLabel("Avanzar 15 segundos")

            Spacer(minLength: 4)

            Group {
                if let remaining = speech.remaining {
                    Text("-" + timeLabel(remaining))
                } else {
                    Text(" ")
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(minWidth: 40, alignment: .trailing)

            Button {
                speech.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.body)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Detener")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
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

    private func font(for kind: ParagraphKind) -> Font {
        switch kind {
        case .heading: .system(.title3, design: .serif).weight(.semibold)
        case .quote: .system(.body, design: .serif).italic()
        case .footnote: .system(.footnote, design: .serif)
        case .body, .image: .system(.body, design: .serif)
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

    private func timeLabel(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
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
