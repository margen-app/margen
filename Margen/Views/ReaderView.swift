import CoreData
import SwiftUI

struct ReaderView: View {
    private struct Passage: Identifiable {
        let id: UUID
        let text: String
    }

    @Environment(\.managedObjectContext) private var context
    @ObservedObject var document: ReadingDocument
    let client: ReaderAPI

    @StateObject private var speech = ParagraphSpeech()
    @State private var readingPosition: UUID?
    @State private var helpPassage: Passage?
    @State private var cloudPassage: Passage?
    @State private var notice: String?
    @State private var isSchedulingReminder = false

    init(document: ReadingDocument, client: ReaderAPI) {
        self.document = document
        self.client = client
        _readingPosition = State(initialValue: document.lastParagraphID)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(document.orderedParagraphs, id: \.id) { paragraph in
                    paragraphView(paragraph)
                        .id(paragraph.id)
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 620)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition(id: $readingPosition, anchor: .top)
        .onChange(of: readingPosition) { _, id in
            if let id { savePosition(id) }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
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
            if speech.paragraphID != nil {
                HStack {
                    if speech.isLoading {
                        ProgressView()
                        Text("Preparando audio…")
                    } else {
                        Label("Reproduciendo", systemImage: "speaker.wave.2")
                    }
                    Spacer()
                    Button("Detener", action: speech.stop)
                }
                .padding()
                .background(.background)
                .overlay(alignment: .top) { Divider() }
            }
        }
        .sheet(item: $helpPassage) { passage in
            ParagraphHelpView(paragraph: passage.text, client: client)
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
            Text("Se enviará este párrafo a Deepgram para generar audio.")
        }
        .alert("Margen", isPresented: showsNotice) {
            Button("Aceptar", role: .cancel) { clearNotice() }
        } message: {
            Text(notice ?? speech.errorMessage ?? "")
        }
        .onDisappear { speech.stop() }
    }

    private func paragraphView(_ paragraph: ReadingParagraph) -> some View {
        let isSpeaking = speech.paragraphID == paragraph.id
        return VStack(alignment: .leading, spacing: 8) {
            Text(highlightedText(paragraph.text, range: isSpeaking ? speech.wordRange : nil))
                .font(.system(.body, design: .serif))
                .lineSpacing(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                if isSpeaking {
                    Label(speech.isLoading ? "Preparando audio" : "En reproducción", systemImage: "speaker.wave.2")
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
        guard document.lastParagraphID != id else { return }
        document.lastParagraphID = id
        do {
            try context.save()
        } catch {
            context.rollback()
            notice = "No se pudo guardar el avance. \(error.localizedDescription)"
        }
    }

    private func scheduleReminder() {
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

    private var showsCloudConsent: Binding<Bool> {
        Binding(get: { cloudPassage != nil }, set: { if !$0 { cloudPassage = nil } })
    }

    private var showsNotice: Binding<Bool> {
        Binding(
            get: { notice != nil || speech.errorMessage != nil },
            set: { if !$0 { clearNotice() } }
        )
    }

    private func clearNotice() {
        notice = nil
        speech.errorMessage = nil
    }
}
