import Combine
import CoreData
import Foundation

/// Owns the in-flight import so a background chapter/page job can continue
/// while the reader opens the first saved batch.
@MainActor
final class ImportCoordinator: ObservableObject {
    struct Job: Identifiable {
        let id = UUID()
        var documentID: UUID? = nil
        var title: String
        var completed: Int
        var total: Int
        var state: ImportState
        var errorMessage: String?
        /// Presentation-only: the job ended because the reader cancelled it,
        /// so the sheet can show Cancelado apart from a real interruption.
        var wasCancelled = false
        /// Structured fields for the opt-in import event. Never the file name.
        var format: ReadingFormat? = nil
        var origin: ImportOrigin = .manual
        var activityConsent: AnalyticsService.ActivityConsent?
        /// The reader opted in during import to prepare Deepgram audio for
        /// the whole book. Recorded before consent is acted on; audio work
        /// starts only after the import finishes successfully.
        var wantsBookAudio = false

        var fraction: Double {
            guard total > 0 else { return 0 }
            return min(1, Double(completed) / Double(total))
        }

    }

    @Published private(set) var job: Job?
    private var task: Task<Void, Never>?
    private var removingDocumentIDs: Set<UUID> = []

    /// Opt-in activity recording. Injected by the app shell; tests and
    /// unsigned-in readers leave it nil.
    var analytics: AnalyticsService?

    var hasActiveJob: Bool { task != nil }

    private var manualPresentationWaiters: [CheckedContinuation<Void, Never>] = []
    private var hasManualPresentation = false

    func beginManualPresentation() {
        hasManualPresentation = true
    }

    func endManualPresentation() {
        hasManualPresentation = false
        let waiters = manualPresentationWaiters
        manualPresentationWaiters = []
        for waiter in waiters {
            waiter.resume()
        }
    }

    func waitForAutomaticImportSlot() async {
        while hasManualPresentation || hasActiveJob {
            if hasManualPresentation {
                await withCheckedContinuation { manualPresentationWaiters.append($0) }
            } else {
                await waitForIdle()
            }
        }
    }

    /// True while the manual picker or its progress sheet holds the slot for
    /// an upcoming or running manual import.
    var hasManualPresentationHold: Bool { hasManualPresentation }

    /// Synchronous companion to `waitForAutomaticImportSlot`: true when no
    /// manual presentation holds the coordinator and no job runs. The
    /// automatic pass re-checks this right before `start`/`resume`; because
    /// nothing suspends in between on the main actor, the answer cannot go
    /// stale before the call lands.
    var isIdleForAutomaticImport: Bool {
        !hasManualPresentation && !hasActiveJob
    }

    /// Waits for the current job, including publication of its final state.
    func waitForIdle() async {
        await task?.value
    }

    func isRemovingDocument(_ documentID: UUID) -> Bool {
        removingDocumentIDs.contains(documentID)
    }

    /// Reserve an identity before waiting for its writer to finish, so its
    /// import cannot restart between cancellation and the committed removal.
    func beginDocumentRemoval(_ documentID: UUID) -> Bool {
        removingDocumentIDs.insert(documentID).inserted
    }

    func cancelImportForDocumentRemoval(_ documentID: UUID) async {
        guard job?.documentID == documentID, let task else { return }
        task.cancel()
        await task.value
    }

    func endDocumentRemoval(_ documentID: UUID, deleted: Bool) {
        if deleted, job?.documentID == documentID { clearFinished() }
        removingDocumentIDs.remove(documentID)
    }

    @discardableResult
    func start(
        url: URL,
        context: NSManagedObjectContext,
        preferredDocumentID: UUID? = nil,
        origin: ImportOrigin = .manual,
        wantsBookAudio: Bool = false
    ) -> Bool {
        guard !hasActiveJob else { return false }
        if let preferredDocumentID, isRemovingDocument(preferredDocumentID) { return false }
        guard let format = DocumentImporter.format(for: url) else {
            job = Job(
                title: url.lastPathComponent,
                completed: 0,
                total: 0,
                state: .failed,
                errorMessage: DocumentImporter.ImportError.unsupportedFile.localizedDescription,
                format: nil,
                origin: origin
            )
            return false
        }

        let background = backgroundContext(from: context)
        job = Job(
            documentID: preferredDocumentID,
            title: url.deletingPathExtension().lastPathComponent,
            completed: 0,
            total: 0,
            state: .importing,
            errorMessage: nil,
            format: format,
            origin: origin,
            activityConsent: analytics?.activityConsent,
            wantsBookAudio: wantsBookAudio
        )

        task = Task.detached(priority: .userInitiated) { [weak self] in
            let progress: @Sendable (ImportUpdate) async -> Void = { update in
                await MainActor.run { self?.apply(update) }
            }
            do {
                let documentID = try await ImportEngine.importDocument(
                    from: url,
                    format: format,
                    into: background,
                    preferredDocumentID: preferredDocumentID,
                    progress: progress
                )
                await MainActor.run { self?.finishTask(error: nil, cancelled: false, documentID: documentID) }
            } catch is CancellationError {
                await MainActor.run {
                    self?.finishTask(error: DocumentImporter.ImportError.cancelled.localizedDescription, cancelled: true)
                }
            } catch {
                await MainActor.run {
                    self?.finishTask(error: error.localizedDescription, cancelled: false)
                }
            }
        }
        return true
    }

    func resume(
        documentID: UUID,
        context: NSManagedObjectContext,
        title: String,
        completed: Int,
        total: Int,
        origin: ImportOrigin = .manual
    ) {
        guard !hasActiveJob, !isRemovingDocument(documentID) else { return }
        let background = backgroundContext(from: context)
        job = Job(
            documentID: documentID,
            title: title,
            completed: completed,
            total: total,
            state: .importing,
            errorMessage: nil,
            format: Self.format(of: documentID, in: context),
            origin: origin,
            activityConsent: analytics?.activityConsent
        )

        task = Task.detached(priority: .userInitiated) { [weak self] in
            let progress: @Sendable (ImportUpdate) async -> Void = { update in
                await MainActor.run { self?.apply(update) }
            }
            do {
                try await ImportEngine.resume(
                    documentID: documentID,
                    into: background,
                    progress: progress
                )
                await MainActor.run { self?.finishTask(error: nil, cancelled: false) }
            } catch is CancellationError {
                await MainActor.run {
                    self?.finishTask(error: DocumentImporter.ImportError.cancelled.localizedDescription, cancelled: true)
                }
            } catch {
                await MainActor.run {
                    self?.finishTask(error: error.localizedDescription, cancelled: false)
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
    }

    func clearFinished() {
        guard !hasActiveJob else { return }
        job = nil
    }

    func isImporting(documentID: UUID) -> Bool {
        job?.documentID == documentID && job?.state == .importing
    }

    func progress(documentID: UUID) -> Job? {
        guard job?.documentID == documentID else { return nil }
        return job
    }

    private func apply(_ update: ImportUpdate) {
        guard var job else { return }
        job.documentID = update.documentID
        job.title = update.title
        job.completed = update.completed
        job.total = update.total
        job.state = update.state
        job.errorMessage = update.error
        self.job = job
    }

    private func finishTask(error: String?, cancelled: Bool, documentID: UUID? = nil) {
        task = nil
        guard var job else { return }
        if let documentID { job.documentID = documentID }
        if let error {
            job.state = cancelled ? .partial : .failed
            job.errorMessage = error
            job.wasCancelled = cancelled
        } else if job.state != .ready {
            job.state = .ready
            job.errorMessage = nil
            job.wasCancelled = false
        }
        self.job = job
        recordImportOutcome(job)
    }

    /// One terminal event per import attempt: format and origin only, never
    /// the file name or document title.
    private func recordImportOutcome(_ job: Job) {
        guard let format = job.format else { return }
        let result: ImportOutcome
        if job.wasCancelled {
            result = .cancelled
        } else if job.state == .failed {
            result = .failed
        } else if job.state == .ready {
            result = .completed
        } else {
            return
        }
        analytics?.recordImportFinished(
            operationID: job.id,
            format: format,
            origin: job.origin,
            result: result,
            documentID: job.documentID,
            startedWith: job.activityConsent
        )
    }

    private static func format(of documentID: UUID, in context: NSManagedObjectContext) -> ReadingFormat? {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
        request.fetchLimit = 1
        return (try? context.fetch(request).first)?.format
    }

    private func backgroundContext(from context: NSManagedObjectContext) -> NSManagedObjectContext {
        let background = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        background.persistentStoreCoordinator = context.persistentStoreCoordinator
        background.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        return background
    }
}
