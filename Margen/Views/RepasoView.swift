import Combine
import CoreData
import SwiftUI

struct RepasoView: View {
    let documentID: UUID
    let client: ReaderAPI
    let currentParagraphID: UUID?
    let initialSessionID: UUID?
    let showsCloseButton: Bool
    let onOpenCitation: (UUID) -> Void

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = RepasoViewModel()

    init(
        documentID: UUID,
        client: ReaderAPI,
        currentParagraphID: UUID?,
        initialSessionID: UUID? = nil,
        showsCloseButton: Bool = true,
        onOpenCitation: @escaping (UUID) -> Void
    ) {
        self.documentID = documentID
        self.client = client
        self.currentParagraphID = currentParagraphID
        self.initialSessionID = initialSessionID
        self.showsCloseButton = showsCloseButton
        self.onOpenCitation = onOpenCitation
    }

    var body: some View {
        Group {
            switch model.phase {
            case .choose:
                chooseView
            case .consent:
                consentView
            case .generating:
                generatingView
            case .quiz:
                quizView
            case .results:
                resultsView
            }
        }
        .navigationTitle("Repaso")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            if model.phase != .choose {
                ToolbarItem(placement: .primaryAction) {
                    Button("Nuevo") { model.reset() }
                }
            }
        }
        .task {
            model.start(
                context: context,
                documentID: documentID,
                currentParagraphID: currentParagraphID,
                client: client
            )
            if let initialSessionID {
                model.openSession(id: initialSessionID)
            }
        }
        .onDisappear { model.cancelGeneration() }
    }

    private var chooseView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Elige una sección que ya leíste. Se enviarán solo sus párrafos a un servicio externo de IA para generar tres preguntas. El repaso y tus respuestas se guardan en este iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if let error = model.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if model.readableSections.isEmpty {
                    ContentUnavailableView(
                        "Aún no hay una sección leída",
                        systemImage: "text.book.closed",
                        description: Text("Lee un tramo del documento y vuelve a Repaso.")
                    )
                } else {
                    Text("Secciones leídas")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(model.readableSections) { section in
                            Button {
                                model.prepare(section)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(section.title)
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)
                                        Text(sectionTitleDetail(section))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(minHeight: 44)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                            if section.index != model.readableSections.last?.index {
                                Divider()
                            }
                        }
                    }
                }

                if !model.savedSessions.isEmpty {
                    Divider()
                    Text("Repasos guardados")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(model.savedSessions, id: \.objectID) { session in
                            Button {
                                model.open(session)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(session.sectionTitle)
                                            .foregroundStyle(.primary)
                                        Text(sessionDetail(session))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(minHeight: 44)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
    }

    private var consentView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let section = model.selectedSection {
                    Text(section.title)
                        .font(.title3.weight(.semibold))
                }
                Text("Se enviarán \(model.sectionParagraphCount) párrafos (\(model.sectionCharacterCount) caracteres) de esta sección. Es una solicitud distinta de la ayuda por párrafo.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                DisclosureGroup("Ver el texto que se enviará") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.sectionParagraphs, id: \.id) { paragraph in
                            Text(paragraph.text)
                                .font(.system(.caption, design: .serif))
                        }
                    }
                    .padding(.top, 8)
                }

                if let problem = model.sectionProblem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                Toggle("Acepto enviar esta sección a un servicio externo de IA y guardar el repaso en este iPhone.", isOn: $model.consentGiven)
                    .font(.footnote)
                    .disabled(model.sectionProblem != nil)

                if let error = model.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                Button(model.errorMessage == nil ? "Generar 3 preguntas" : "Reintentar generación") {
                    model.generate()
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .disabled(!model.consentGiven || model.sectionProblem != nil)

                Button("Elegir otra sección") { model.backToSections() }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
    }

    private var generatingView: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Generando tres preguntas…")
                .font(.headline)
            Text("Solo se envía la sección elegida.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Cancelar", role: .destructive) { model.cancelGeneration() }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var quizView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(model.sectionTitle)
                    .font(.title3.weight(.semibold))
                Text("Responde sin volver al texto. Al final verás qué acertaste y podrás abrir el párrafo exacto.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                ForEach(Array(model.questions.enumerated()), id: \.element.id) { index, question in
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Pregunta \(index + 1) de \(model.questions.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(question.prompt)
                            .font(.headline)
                        ForEach(question.options.indices, id: \.self) { optionIndex in
                            quizOption(index: index, optionIndex: optionIndex, option: question.options[optionIndex])
                        }
                    }
                    .padding(.bottom, 6)
                    Divider()
                }

                Button("Comprobar respuestas") { model.submit() }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .disabled(model.answers.contains { $0 == nil })
                if model.answers.contains(where: { $0 == nil }) {
                    Text("Responde todas las preguntas para comprobar tus respuestas.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, MargenTheme.contentMargin)
            .padding(.vertical, MargenTheme.Spacing.xl)
            .frame(maxWidth: .infinity)
        }
    }

    /// One comfortably tappable option row. Selection shows as a filled radio
    /// and is exposed to VoiceOver, so it never relies on color alone.
    private func quizOption(index: Int, optionIndex: Int, option: String) -> some View {
        let isSelected = model.answers[index] == optionIndex
        return Button {
            model.answers[index] = optionIndex
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? MargenTheme.accent : Color.secondary)
                Text(option)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                    .fill(isSelected ? MargenTheme.accent.opacity(0.10) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                    .strokeBorder(isSelected ? MargenTheme.accent.opacity(0.4) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var resultsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(model.score) de \(model.questions.count)")
                        .font(.system(.largeTitle, design: .serif).weight(.semibold))
                    Text(model.sectionTitle)
                        .foregroundStyle(.secondary)
                }

                ForEach(Array(model.questions.enumerated()), id: \.element.id) { index, question in
                    let answer = index < model.answers.count ? model.answers[index] : nil
                    let correct = answer == question.correctIndex
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            correct ? "Correcta" : "Por revisar",
                            systemImage: correct ? "checkmark.circle.fill" : "xmark.circle"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(correct ? Color.green : Color.orange)

                        Text(question.prompt)
                            .font(.headline)

                        if let answer, question.options.indices.contains(answer) {
                            Text("Tu respuesta: \(question.options[answer])")
                                .font(.subheadline)
                        } else {
                            Text("Sin responder")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if !correct {
                            Text("Respuesta correcta: \(question.options[question.correctIndex])")
                                .font(.subheadline)
                        }

                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "text.quote")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text("“\(question.sourceQuote)”")
                                .font(.system(.callout, design: .serif))
                        }
                        .padding(MargenTheme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                                .fill(.quaternary)
                        )

                        if let explanation = question.explanation, !explanation.isEmpty {
                            Text(explanation)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        Button {
                            onOpenCitation(question.sourceParagraphID)
                        } label: {
                            Label("Ver párrafo", systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                    }
                    .padding(.bottom, 6)
                    Divider()
                }

                Button("Repetir este repaso") {
                    model.retryQuestions()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, MargenTheme.contentMargin)
            .padding(.vertical, MargenTheme.Spacing.xl)
            .frame(maxWidth: .infinity)
        }
    }

    private func sectionTitleDetail(_ section: DocumentSection) -> String {
        if section.index == model.currentSectionIndex {
            return "Incluye solo los párrafos que ya leíste"
        }
        return "Sección leída"
    }

    private func sessionDetail(_ session: ReviewSession) -> String {
        let date = session.createdAt.formatted(date: .abbreviated, time: .shortened)
        if session.isCompleted {
            return "\(date) · \(session.score) de \(session.questions.count)"
        }
        return "\(date) · Sin completar"
    }
}

@MainActor
final class RepasoViewModel: ObservableObject {
    enum Phase: Equatable {
        case choose
        case consent
        case generating
        case quiz
        case results
    }

    @Published private(set) var phase: Phase = .choose
    @Published private(set) var readableSections: [DocumentSection] = []
    @Published private(set) var savedSessions: [ReviewSession] = []
    @Published private(set) var selectedSection: DocumentSection?
    @Published private(set) var sectionParagraphs: [ReviewRequestParagraph] = []
    @Published private(set) var sectionProblem: String?
    @Published private(set) var sectionTitle = ""
    @Published private(set) var questions: [ReviewQuestion] = []
    @Published var answers: [Int?] = []
    @Published var consentGiven = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var currentSectionIndex = 0

    private weak var context: NSManagedObjectContext?
    private var document: ReadingDocument?
    private var client: ReaderAPI?
    private var currentPosition: Int64?
    private var generationTask: Task<Void, Never>?
    private var started = false
    private var openedInitialSession = false

    var sectionParagraphCount: Int { sectionParagraphs.count }
    var sectionCharacterCount: Int { sectionParagraphs.reduce(0) { $0 + $1.text.count } }
    var score: Int {
        guard questions.count == answers.count else { return 0 }
        return zip(questions, answers).reduce(0) { result, pair in
            result + (pair.1 == pair.0.correctIndex ? 1 : 0)
        }
    }

    func start(
        context: NSManagedObjectContext,
        documentID: UUID,
        currentParagraphID: UUID?,
        client: ReaderAPI
    ) {
        guard !started else { return }
        started = true
        self.context = context
        self.client = client
        guard let document = fetchDocument(context: context, id: documentID) else {
            errorMessage = "No se encontró el documento."
            return
        }
        self.document = document

        var sections = document.sections
        if sections.isEmpty {
            sections = [DocumentSection(index: 0, title: document.title)]
        }

        if let currentParagraphID {
            let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
            request.predicate = NSPredicate(
                format: "id == %@ AND document == %@",
                currentParagraphID as CVarArg,
                document
            )
            request.fetchLimit = 1
            if let paragraph = try? context.fetch(request).first {
                currentSectionIndex = Int(paragraph.sectionIndex)
                currentPosition = paragraph.position
            }
        }
        if currentPosition != nil {
            readableSections = sections.filter { $0.index <= currentSectionIndex }
        }
        refreshSavedSessions()
    }

    func prepare(_ section: DocumentSection) {
        guard let context, let document, let currentPosition,
              readableSections.contains(where: { $0.index == section.index })
        else { return }
        selectedSection = section
        sectionTitle = section.title
        sectionProblem = nil
        errorMessage = nil
        consentGiven = false

        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(
            format: "document == %@ AND sectionIndex == %lld AND position <= %lld",
            document,
            Int64(section.index),
            currentPosition
        )
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: false)]
        request.fetchLimit = ReaderAPI.maxReviewParagraphs
        do {
            let paragraphs = try context.fetch(request)
            var remaining = ReaderAPI.maxReviewCharacters
            var selected: [ReviewRequestParagraph] = []
            for paragraph in paragraphs {
                let size = paragraph.text.utf16.count
                // Image paragraphs store a file path, not readable text, so
                // they never become review material.
                if paragraph.kind == .image { continue }
                if paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                guard size <= remaining, size <= ReaderAPI.maxParagraphCharacters else { break }
                remaining -= size
                selected.append(ReviewRequestParagraph(id: paragraph.id, text: paragraph.text))
            }
            sectionParagraphs = Array(selected.reversed())
            if sectionParagraphs.count < 2 || sectionCharacterCount < 300 {
                sectionProblem = "Esta sección todavía tiene muy poco texto leído para un repaso."
            }
        } catch {
            sectionParagraphs = []
            sectionProblem = error.localizedDescription
        }
        phase = .consent
    }

    func generate() {
        guard phase == .consent,
              consentGiven,
              let context,
              let document,
              let client,
              let section = selectedSection,
              sectionProblem == nil,
              !sectionParagraphs.isEmpty,
              generationTask == nil
        else { return }

        phase = .generating
        errorMessage = nil
        let requestParagraphs = sectionParagraphs
        generationTask = Task { @MainActor in
            defer { generationTask = nil }
            do {
                let generated = try await client.review(
                    title: "Sección de lectura",
                    paragraphs: requestParagraphs
                )
                try Task.checkCancellation()
                let session = ReviewSession(context: context)
                session.id = UUID()
                session.createdAt = .now
                session.sectionIndex = Int64(section.index)
                session.sectionTitle = section.title
                session.firstParagraphID = requestParagraphs.first?.id ?? UUID()
                session.lastParagraphID = requestParagraphs.last?.id ?? UUID()
                session.questionsData = try ReviewPayloadCodec.encodeQuestions(generated)
                session.document = document
                try context.save()

                activeSession = session
                sectionTitle = section.title
                questions = generated
                answers = Array(repeating: nil, count: generated.count)
                phase = .quiz
                refreshSavedSessions()
            } catch {
                if !Task.isCancelled, phase == .generating {
                    phase = .consent
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    func submit() {
        guard let context, let session = activeSession, !answers.contains(where: { $0 == nil }) else { return }
        do {
            session.answersData = try ReviewPayloadCodec.encodeAnswers(answers)
            session.completedAt = .now
            try context.save()
            phase = .results
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func open(_ session: ReviewSession) {
        guard let context, let document else { return }
        errorMessage = nil
        guard session.document?.id == document.id else {
            errorMessage = "Este repaso no pertenece al documento abierto."
            return
        }
        let stored = session.questions
        guard stored.count == ReviewValidator.questionCount else {
            errorMessage = ReviewValidationError.unreadablePayload.localizedDescription
            return
        }
        guard SavedReviewValidator.validate(
            questions: stored,
            document: document,
            sectionIndex: session.sectionIndex,
            context: context
        ) else {
            errorMessage = "El repaso guardado ya no coincide con este documento."
            return
        }

        activeSession = session
        sectionTitle = session.sectionTitle
        questions = stored
        let savedAnswers = session.answers
        answers = savedAnswers.count == stored.count
            ? savedAnswers
            : Array(repeating: nil, count: stored.count)
        phase = session.isCompleted && answers.count == stored.count ? .results : .quiz
    }

    func openSession(id: UUID) {
        guard !openedInitialSession, let context, let document else { return }
        openedInitialSession = true
        let request = NSFetchRequest<ReviewSession>(entityName: "ReviewSession")
        request.predicate = NSPredicate(
            format: "id == %@ AND document == %@",
            id as CVarArg,
            document
        )
        request.fetchLimit = 1
        guard let session = try? context.fetch(request).first else { return }
        open(session)
    }

    func cancelGeneration() {
        generationTask?.cancel()
        if phase == .generating { phase = .consent }
    }

    func backToSections() {
        cancelGeneration()
        phase = .choose
        selectedSection = nil
        sectionParagraphs = []
        sectionProblem = nil
        errorMessage = nil
        consentGiven = false
    }

    func reset() {
        backToSections()
        activeSession = nil
        questions = []
        answers = []
        sectionTitle = ""
        refreshSavedSessions()
    }

    func retryQuestions() {
        answers = Array(repeating: nil, count: questions.count)
        phase = .quiz
    }

    private var activeSession: ReviewSession?

    private func refreshSavedSessions() {
        guard let context, let document else { return }
        let request = NSFetchRequest<ReviewSession>(entityName: "ReviewSession")
        request.predicate = NSPredicate(format: "document == %@", document)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        savedSessions = (try? context.fetch(request)) ?? []
    }

    private func fetchDocument(context: NSManagedObjectContext, id: UUID) -> ReadingDocument? {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }
}
