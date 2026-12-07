import CoreData
import SwiftUI

struct HomeView: View {
    @FetchRequest private var documents: FetchedResults<ReadingDocument>

    @EnvironmentObject private var importer: ImportCoordinator
    @ObservedObject private var streak = ReadingStreak.shared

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
            VStack(alignment: .leading, spacing: MargenTheme.Spacing.xl) {
                streakCard

                // The large title owns the screen name; the content below
                // carries the purpose without repeating the wordmark.
                if let latest = documents.first {
                    continueReadingCard(latest)
                    Button {
                        onOpenLibrary()
                    } label: {
                        Label("Ir a Biblioteca", systemImage: "books.vertical")
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                } else {
                    emptyLibrary
                }

                if let job = importer.job, job.state == .importing {
                    importBanner(job)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, MargenTheme.contentMargin)
            .padding(.vertical, MargenTheme.Spacing.xl)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Inicio")
        .overlay {
            if let milestone = streak.celebration {
                StreakCelebrationView(milestone: milestone) {
                    streak.dismissCelebration()
                }
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var streakCard: some View {
        StreakCardView(streak: streak)
    }

    /// The dominant, reachable action: a real latest document with its title,
    /// the saved place when it is reliably known, and one clear Continuar
    /// label. State is named in words; no percentage is invented.
    private func continueReadingCard(_ document: ReadingDocument) -> some View {
        NavigationLink(value: HomeRoute.reader(document.id)) {
            VStack(alignment: .leading, spacing: MargenTheme.Spacing.m) {
                Label("Continuar leyendo", systemImage: "book")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(document.title)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(subtitle(for: document))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: MargenTheme.Spacing.s) {
                    Text("Continuar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MargenTheme.accent)
                    Image(systemName: "arrow.forward")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MargenTheme.accent)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(MargenTheme.Spacing.l)
            .background(
                RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                    .fill(MargenTheme.accent.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                    .strokeBorder(MargenTheme.accent.opacity(0.28), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Continuar leyendo: \(document.title). \(subtitle(for: document))")
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Tu biblioteca está vacía", systemImage: "books.vertical")
        } description: {
            Text("Importa un archivo desde Biblioteca para empezar a leer.")
        } actions: {
            Button("Ir a Biblioteca") {
                onOpenLibrary()
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
    }

    private func importBanner(_ job: ImportCoordinator.Job) -> some View {
        VStack(alignment: .leading, spacing: MargenTheme.Spacing.s) {
            Text(job.title)
                .font(.subheadline.weight(.semibold))
            if job.total > 0 {
                ProgressView(value: job.fraction)
                Text("Importando \(job.completed) de \(job.total)…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                Text("Preparando el archivo…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(MargenTheme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                .fill(.quaternary)
        )
        .accessibilityElement(children: .combine)
    }

    /// Distinguishes saved reading (with its place when known), a not-started
    /// document, and an incomplete import — without a fake percentage.
    private func subtitle(for document: ReadingDocument) -> String {
        if document.importState == .importing {
            return "Importando \(document.importCursor) de \(document.importTotal)"
        }
        if document.importState == .partial {
            return "Importación incompleta"
        }
        if document.importState == .failed {
            return "Importación con error"
        }
        if document.resumableParagraphID != nil {
            if let place = savedPlace(for: document) {
                return "Guardado · \(place)"
            }
            return "Guardado"
        }
        return "Sin empezar"
    }

    /// Chapter or page of the saved position, only when it is actually
    /// reachable from the saved paragraph.
    private func savedPlace(for document: ReadingDocument) -> String? {
        guard let id = document.resumableParagraphID,
              let context = document.managedObjectContext else { return nil }
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "id == %@ AND document == %@", id as CVarArg, document)
        request.fetchLimit = 1
        guard let paragraph = try? context.fetch(request).first else { return nil }
        if document.format == .pdf {
            return "Página \(paragraph.sectionIndex + 1)"
        }
        if let title = paragraph.sectionTitle, !title.isEmpty {
            return title
        }
        if document.format == .epub {
            return "Capítulo \(paragraph.sectionIndex + 1)"
        }
        return nil
    }
}
