import CoreData
import Foundation

/// Prepares Deepgram audio for a whole book that explicitly opted in, as a
/// bounded, cancellable queue of sentence-aware chunks. State is persisted
/// per chunk (pending/ready/failed), so a relaunch never duplicates completed
/// requests and playback can start from the chunks that are already ready.
///
/// The reader always keeps reading while this runs. Nothing is generated for
/// books without the recorded opt-in, and the opt-in is a separate consent
/// from the per-passage paragraph flow and from Repaso's bounded section.
///
/// Prepared audio lands in the cache's **prepared** store, which the
/// ephemeral passage LRU never evicts. That is what makes the queue finite:
/// every successfully stored chunk stays ready for the rest of the run, even
/// when the whole book's audio exceeds the ephemeral bound, so the pending
/// set only ever shrinks. A storage write failure marks the chunk failed,
/// the failure breaker stops the queue, and only the reader's explicit
/// retry re-requests failed chunks.
@MainActor
final class BookAudioPreparation: ObservableObject {
    struct PreparationProgress: Equatable {
        let documentID: UUID
        let total: Int
        let ready: Int
        let failed: Int
        let isRunning: Bool
        let lastError: String?

        var pending: Int { max(0, total - ready - failed) }
    }

    /// Stop the queue after this many consecutive failures so an unavailable
    /// service is never hammered; the remaining chunks stay pending.
    static let maxConsecutiveFailures = 5

    @Published private(set) var progress: PreparationProgress?
    private var task: Task<Void, Never>?
    private var runningDocumentID: UUID?

    var isRunning: Bool { task != nil }

    /// Records the opt-in timestamp on the document and starts (or resumes)
    /// the bounded queue. Safe to call again: ready chunks with a matching
    /// digest are never re-requested.
    func beginPreparation(
        documentID: UUID,
        context: NSManagedObjectContext,
        client: ReaderAPI
    ) {
        guard let document = fetchDocument(documentID, in: context) else { return }
        if document.audioOptInAt == nil {
            document.audioOptInAt = .now
            try? context.save()
        }
        startQueue(documentID: documentID, context: context, client: client)
    }

    /// Resumes a previously consented book from its persisted manifest
    /// (pending chunks). The caller presents the entry point; no network work
    /// starts on relaunch without this explicit action.
    func resumePreparation(documentID: UUID, context: NSManagedObjectContext, client: ReaderAPI) {
        startQueue(documentID: documentID, context: context, client: client)
    }

    /// Pauses the queue. Ready chunks stay ready; pending ones stay pending.
    func pause(documentID: UUID? = nil) {
        guard runningDocumentID == nil || documentID == nil || runningDocumentID == documentID else { return }
        task?.cancel()
        task = nil
        runningDocumentID = nil
        if let progress {
            self.progress = PreparationProgress(
                documentID: progress.documentID,
                total: progress.total,
                ready: progress.ready,
                failed: progress.failed,
                isRunning: false,
                lastError: progress.lastError
            )
        }
    }

    /// Marks every failed chunk pending again and restarts the queue.
    func retryFailed(documentID: UUID, context: NSManagedObjectContext, client: ReaderAPI) {
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        request.predicate = NSPredicate(
            format: "document.id == %@ AND stateRaw == %@",
            documentID as CVarArg,
            PreparedAudioChunk.State.failed.rawValue
        )
        let failed = (try? context.fetch(request)) ?? []
        for chunk in failed {
            chunk.stateRaw = PreparedAudioChunk.State.pending.rawValue
            chunk.errorText = nil
        }
        if !failed.isEmpty { try? context.save() }
        startQueue(documentID: documentID, context: context, client: client)
    }

    /// Cancels the queue, deletes the document's manifest, and removes the
    /// document's cached audio files. Used by the reader's audio sheet and by
    /// document deletion.
    func deletePreparedAudio(documentID: UUID, context: NSManagedObjectContext) {
        pause(documentID: documentID)
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        request.predicate = NSPredicate(format: "document.id == %@", documentID as CVarArg)
        let records = (try? context.fetch(request)) ?? []
        let digests = records.map(\.digestHex).filter { !$0.isEmpty }
        for record in records { context.delete(record) }
        try? context.save()
        SpeechAudioCache.remove(digests: digests)
        progress = nil
    }

    /// Manifest counts for the audio sheet, computed from the store.
    func counts(documentID: UUID, context: NSManagedObjectContext) -> PreparationProgress? {
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        request.predicate = NSPredicate(format: "document.id == %@", documentID as CVarArg)
        let records = (try? context.fetch(request)) ?? []
        guard !records.isEmpty else { return nil }

        // Prepared files can disappear between queue runs (the reader
        // cleared the audio cache, for example). Reconcile here too,
        // because the audio sheet uses these counts to decide whether to
        // show Continue. Otherwise a chunk without its prepared file could
        // remain counted as ready with no action available to regenerate
        // it. Only the prepared store counts: the manifest describes
        // prepared audio, not an ephemeral replay copy.
        var didReconcile = false
        for record in records where record.state == .ready
            && !SpeechAudioCache.hasPreparedAudio(forDigest: record.digestHex) {
            record.stateRaw = PreparedAudioChunk.State.pending.rawValue
            record.byteCount = 0
            record.errorText = nil
            didReconcile = true
        }
        if didReconcile { try? context.save() }

        let ready = records.filter { $0.state == .ready }.count
        let failed = records.filter { $0.state == .failed }.count
        return PreparationProgress(
            documentID: documentID,
            total: records.count,
            ready: ready,
            failed: failed,
            isRunning: isRunning && runningDocumentID == documentID,
            lastError: records.last(where: { $0.errorText != nil })?.errorText
        )
    }

    // MARK: - Queue

    private func startQueue(
        documentID: UUID,
        context: NSManagedObjectContext,
        client: ReaderAPI
    ) {
        guard task == nil || runningDocumentID != documentID else { return }
        task?.cancel()

        guard let document = fetchDocument(documentID, in: context) else { return }
        let planned = Self.planChunks(for: document, in: context)
        syncManifest(planned: planned, document: document, context: context)

        task = Task { [weak self] in
            await self?.runQueue(
                documentID: documentID,
                planned: planned,
                context: context,
                client: client
            )
        }
    }

    private func runQueue(
        documentID: UUID,
        planned: [PlannedChunk],
        context: NSManagedObjectContext,
        client: ReaderAPI
    ) async {
        runningDocumentID = documentID
        defer {
            task = nil
            runningDocumentID = nil
        }

        var consecutiveFailures = 0
        while !Task.isCancelled {
            let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
            request.predicate = NSPredicate(
                format: "document.id == %@ AND stateRaw == %@",
                documentID as CVarArg,
                PreparedAudioChunk.State.pending.rawValue
            )
            request.sortDescriptors = [NSSortDescriptor(key: "chunkIndex", ascending: true)]
            request.fetchLimit = 1
            guard let record = (try? context.fetch(request))?.first,
                  planned.indices.contains(Int(record.chunkIndex))
            else {
                publishCounts(documentID: documentID, context: context)
                return
            }

            let index = Int(record.chunkIndex)
            let chunk = planned[index]
            let digest = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
            record.digestHex = digest
            do {
                let data = try await client.speech(chunk.text, language: chunk.language)
                try Task.checkCancellation()
                // The chunk becomes ready only if the audio actually landed
                // in the local cache; a failed write counts as a failure so
                // the queue pauses and the reader can retry.
                if applyFetchedChunk(record, data: data, digest: digest, context: context) {
                    consecutiveFailures = 0
                } else {
                    consecutiveFailures += 1
                    if consecutiveFailures >= Self.maxConsecutiveFailures {
                        publishCounts(
                            documentID: documentID,
                            context: context,
                            lastError: "Varios fragmentos seguidos fallaron. Reintenta más tarde."
                        )
                        return
                    }
                }
            } catch {
                if Task.isCancelled { return }
                record.stateRaw = PreparedAudioChunk.State.failed.rawValue
                record.errorText = error.localizedDescription
                record.updatedAt = .now
                try? context.save()
                consecutiveFailures += 1
                if consecutiveFailures >= Self.maxConsecutiveFailures {
                    publishCounts(
                        documentID: documentID,
                        context: context,
                        lastError: "Varios fragmentos seguidos fallaron. Reintenta más tarde."
                    )
                    return
                }
            }
            publishCounts(documentID: documentID, context: context)
        }
    }

    /// Persists one fetched chunk. The manifest may claim a chunk ready only
    /// after the cache write succeeded: a failed write marks the chunk
    /// failed with its cause, so the reader sees the truth and a retry
    /// requests it again. Never records audio that is not on this device.
    @discardableResult
    func applyFetchedChunk(
        _ record: PreparedAudioChunk,
        data: Data,
        digest: String,
        context: NSManagedObjectContext
    ) -> Bool {
        guard !data.isEmpty else {
            record.stateRaw = PreparedAudioChunk.State.failed.rawValue
            record.errorText = "El servicio devolvió un fragmento de audio vacío."
            record.updatedAt = .now
            try? context.save()
            return false
        }
        do {
            // The prepared store never evicts: a stored chunk stays on the
            // device until the reader deletes it, clears the cache, or the
            // disk refuses the write.
            try SpeechAudioCache.store(data, digest: digest, retention: .prepared)
        } catch {
            record.stateRaw = PreparedAudioChunk.State.failed.rawValue
            record.errorText = "No se pudo guardar el audio en este iPhone."
            record.updatedAt = .now
            try? context.save()
            return false
        }
        record.digestHex = digest
        record.stateRaw = PreparedAudioChunk.State.ready.rawValue
        record.byteCount = Int64(data.count)
        record.errorText = nil
        record.updatedAt = .now
        try? context.save()
        return true
    }

    // MARK: - Planning

    struct PlannedChunk: Sendable {
        let text: String
        let language: String
    }

    /// Sentence-aware chunks over the document's readable paragraphs, in
    /// reading order, using the exact identity passage playback uses: the
    /// reader's display blocks (the pieces a block text view actually
    /// speaks) through `SpeechChunker.chunks`, with the language detected
    /// from the block text. Recomputed deterministically from the stored
    /// paragraphs, so chunk identity survives a relaunch without storing the
    /// text in the manifest, and a prepared book plays selected passages
    /// from the cache instead of requesting them again.
    static func planChunks(for document: ReadingDocument, in context: NSManagedObjectContext) -> [PlannedChunk] {
        document.orderedParagraphs
            .filter { $0.kind != .image }
            .flatMap { paragraph in
                playbackChunks(for: paragraph.text)
            }
    }

    /// The chunks one paragraph produces on the playback path: display
    /// blocks first, then sentence-aware chunks per block. Shared with
    /// `ParagraphSpeech.playDeepgram`'s chunking so preparation and passage
    /// playback can never disagree about a digest.
    nonisolated static func playbackChunks(for paragraphText: String) -> [PlannedChunk] {
        ReadingBlockSegmenter.blocks(for: paragraphText, paragraphID: UUID())
            .flatMap { block -> [PlannedChunk] in
                let language = SpeechLanguage.code(for: block.text)
                return SpeechChunker.chunks(block.text).map { chunk in
                    PlannedChunk(text: chunk, language: language)
                }
            }
    }

    /// Aligns the persisted manifest with the recomputed plan: keeps ready
    /// chunks whose digest still matches and whose prepared audio is still
    /// on disk, resets anything stale or whose prepared file is gone to
    /// pending, and drops records beyond the plan. Internal for tests.
    func syncManifest(
        planned: [PlannedChunk],
        document: ReadingDocument,
        context: NSManagedObjectContext
    ) {
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        request.predicate = NSPredicate(format: "document == %@", document)
        request.sortDescriptors = [NSSortDescriptor(key: "chunkIndex", ascending: true)]
        let existing = (try? context.fetch(request)) ?? []

        for (index, chunk) in planned.enumerated() {
            let digest = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
            let record: PreparedAudioChunk
            if index < existing.count {
                record = existing[index]
            } else {
                record = PreparedAudioChunk(context: context)
                record.id = UUID()
                record.chunkIndex = Int64(index)
                record.document = document
            }
            // A stale digest (text changed, e.g. after OCR) can no longer
            // claim a ready chunk: recompute it from scratch.
            if record.digestHex != digest {
                record.stateRaw = PreparedAudioChunk.State.pending.rawValue
                record.byteCount = 0
                record.errorText = nil
                record.digestHex = digest
            }
            // A removed or cleared prepared file must not keep its ready
            // record. The record goes back to pending and the
            // already-consented queue re-requests it on the next run; no
            // new consent is asked and nothing is re-requested outside
            // that queue. (The prepared store is never evicted by the
            // ephemeral LRU, so during a normal run this branch stays
            // silent and every stored chunk remains ready.)
            if record.stateRaw == PreparedAudioChunk.State.ready.rawValue,
               !SpeechAudioCache.hasPreparedAudio(forDigest: digest) {
                record.stateRaw = PreparedAudioChunk.State.pending.rawValue
                record.byteCount = 0
                record.errorText = nil
            }
        }
        for stale in existing.dropFirst(planned.count) {
            context.delete(stale)
        }
        try? context.save()
    }

    /// The sheet offers Continue exactly while stopped preparation still has
    /// pending chunks: after an explicit pause and after a relaunch restored
    /// a pending manifest.
    static func offersContinue(_ progress: PreparationProgress?) -> Bool {
        guard let progress else { return false }
        return progress.pending > 0 && !progress.isRunning
    }

    /// Reconciles manifests after prepared cache files are removed — by the
    /// reader's clear-cache action or by a document deletion that removed a
    /// shared entry. No ready record may point at audio that is not in the
    /// prepared store. Every ready chunk whose prepared file is gone goes
    /// back to pending; the audio is requested again only through that
    /// document's already-consented preparation queue or a per-passage
    /// consent. The opt-in itself is untouched.
    nonisolated static func reconcileMissingCachedAudio(
        context: NSManagedObjectContext,
        digests: ArraySlice<String>?
    ) throws -> [NSManagedObjectID] {
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        let ready = NSPredicate(format: "stateRaw == %@", PreparedAudioChunk.State.ready.rawValue)
        if let digests {
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                ready,
                NSPredicate(format: "digestHex IN %@", Array(digests)),
            ])
        } else {
            request.predicate = ready
        }
        let records = try context.fetch(request)
        let stale = records.filter { !SpeechAudioCache.hasPreparedAudio(forDigest: $0.digestHex) }
        guard !stale.isEmpty else { return [] }
        for record in stale {
            record.stateRaw = PreparedAudioChunk.State.pending.rawValue
            record.byteCount = 0
            record.errorText = nil
        }
        try context.save()
        return stale.map(\.objectID)
    }

    static func reconcileMissingCachedAudio(context: NSManagedObjectContext) {
        _ = try? reconcileMissingCachedAudio(context: context, digests: nil)
    }

    private func publishCounts(
        documentID: UUID,
        context: NSManagedObjectContext,
        lastError: String? = nil
    ) {
        var updated = counts(documentID: documentID, context: context)
        if let fetched = updated {
            updated = PreparationProgress(
                documentID: fetched.documentID,
                total: fetched.total,
                ready: fetched.ready,
                failed: fetched.failed,
                isRunning: true,
                lastError: lastError ?? fetched.lastError
            )
        }
        progress = updated
    }

    private func fetchDocument(_ id: UUID, in context: NSManagedObjectContext) -> ReadingDocument? {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }
}
