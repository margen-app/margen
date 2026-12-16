import AVFoundation
import Combine
import CoreData
import PDFKit
import QuartzCore
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Margen

@MainActor
final class TabGeometryTests: XCTestCase {
    private let widths: [CGFloat] = [320, 375, 390, 393, 402, 430, 700]
    private let categories: [UIContentSizeCategory] = [.large, .accessibilityExtraExtraExtraLarge]

    func testImportOptionsStartsOffAndReturnsOneDecision() async throws {
        _ = try XCTUnwrap(Bundle.main.url(forResource: "Importacion", withExtension: "storyboardc"))
        let host = UIViewController()
        try await withCaptureWindow(root: host) { window in
            let decisions: [Bool?] = [false, true, nil]
            for choice in decisions {
                let options = ImportOptionsViewController.instantiate(fileName: "Ejemplo.epub")
                var confirmed: [Bool] = []
                var cancelled = 0
                options.onConfirm = { confirmed.append($0) }
                options.onCancel = { cancelled += 1 }
                let navigation = UINavigationController(rootViewController: options)
                host.present(navigation, animated: false)
                try await waitForCapture("Import options presented") {
                    options.viewIfLoaded?.window === window && !navigation.isBeingPresented
                }
                XCTAssertNotNil(options.storyboard)
                let title = try XCTUnwrap(view("Importacion.Opciones.Archivo", in: options.view) as? UILabel)
                XCTAssertEqual(title.text, "Ejemplo.epub")
                let toggle = try XCTUnwrap(view("Importacion.Opciones.Audio", in: options.view) as? UISwitch)
                XCTAssertFalse(toggle.isOn)

                let action: String
                if let choice {
                    toggle.setOn(choice, animated: false)
                    action = "Importacion.Opciones.Confirmar"
                } else {
                    action = "Importacion.Opciones.Cancelar"
                }
                let button = try XCTUnwrap(view(action, in: options.view) as? UIButton)
                button.sendActions(for: .primaryActionTriggered)
                try await waitForCapture("Import option dismissed") {
                    host.presentedViewController == nil && (!confirmed.isEmpty || cancelled > 0)
                }

                XCTAssertEqual(confirmed, choice.map { [$0] } ?? [])
                XCTAssertEqual(cancelled, choice == nil ? 1 : 0)
            }
        }
    }

    func testLibraryImportStoryboardPreservesConsentAndOpensTheImportedDocument() async throws {
        let container = try await store(populated: false)
        let context = container.viewContext
        context.automaticallyMergesChangesFromParent = true
        let importer = ImportCoordinator()
        var opened: [UUID] = []
        let library: LibraryViewController = UIStoryboard(name: "Biblioteca", bundle: nil)
            .instantiateViewController(identifier: "LibraryViewController") { coder in
                LibraryViewController(coder: coder, context: context, importer: importer,
                                      client: ReaderAPI(configuredURL: nil, token: nil), onOpenReader: { opened.append($0) })
            }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let examples: [(Bool?, String)] = [(nil, "Selección cancelada"), (false, "Sin audio"), (true, "Con audio")]
        for (_, name) in examples {
            try Data("Primera línea.\n\nSegunda línea.".utf8).write(to: folder.appendingPathComponent("\(name).txt"))
        }
        var importedIDs: [UUID] = []
        defer {
            for id in importedIDs { DocumentStorage.deleteSource(relativePath: "\(id.uuidString).txt") }
        }

        try await withCaptureWindow(root: UINavigationController(rootViewController: library)) { window in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText], asCopy: true)
            for (choice, name) in examples {
                let source = folder.appendingPathComponent("\(name).txt")
                importer.beginManualPresentation()
                library.documentPicker(picker, didPickDocumentsAt: [source])
                try await waitForCapture("Biblioteca presented storyboard import options") {
                    guard let navigation = library.presentedViewController as? UINavigationController else { return false }
                    return navigation.topViewController is ImportOptionsViewController && !navigation.isBeingPresented
                }
                let options = try XCTUnwrap((library.presentedViewController as? UINavigationController)?
                    .topViewController as? ImportOptionsViewController)
                XCTAssertNotNil(options.storyboard)
                let toggle = try XCTUnwrap(view("Importacion.Opciones.Audio", in: options.view) as? UISwitch)
                XCTAssertFalse(toggle.isOn)
                guard let choice else {
                    let cancel = try XCTUnwrap(view("Importacion.Opciones.Cancelar", in: options.view) as? UIButton)
                    cancel.sendActions(for: .primaryActionTriggered)
                    try await waitForCapture("Cancelled import releases the picker slot") {
                        library.presentedViewController == nil && !importer.hasManualPresentationHold
                    }
                    XCTAssertNil(importer.job)
                    XCTAssertTrue(opened.isEmpty)
                    continue
                }

                toggle.setOn(choice, animated: false)
                let confirm = try XCTUnwrap(view("Importacion.Opciones.Confirmar", in: options.view) as? UIButton)
                confirm.sendActions(for: .primaryActionTriggered)
                try await waitForCapture("Biblioteca presented storyboard import progress") {
                    guard let navigation = library.presentedViewController as? UINavigationController else { return false }
                    return navigation.topViewController is ImportProgressViewController && !navigation.isBeingPresented
                }
                let progress = try XCTUnwrap((library.presentedViewController as? UINavigationController)?
                    .topViewController as? ImportProgressViewController)
                XCTAssertNotNil(progress.storyboard)
                XCTAssertTrue(progress.view.window === window)
                await importer.waitForIdle()
                let job = try XCTUnwrap(importer.job)
                let id = try XCTUnwrap(job.documentID)
                importedIDs.append(id)
                XCTAssertEqual(job.wantsBookAudio, choice)
                XCTAssertEqual(job.state, .ready)
                let open = try XCTUnwrap(view("Importacion.Progreso.AccionPrincipal", in: progress.view) as? UIButton)
                try await waitForCapture("Ready import has an open action") { open.configuration?.title == "Abrir documento" }
                open.sendActions(for: .primaryActionTriggered)
                try await waitForCapture("Reader received finished import identity") {
                    opened.last == id && library.presentedViewController == nil
                }
                XCTAssertEqual(opened, importedIDs)
                XCTAssertFalse(importer.hasActiveJob)
                XCTAssertFalse(importer.hasManualPresentationHold)
            }
        }
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        XCTAssertEqual(Set(try context.fetch(request).map(\.id)), Set(importedIDs))
        XCTAssertEqual(importedIDs.count, 2)
    }

    func testImportProgressStoryboardCancelsAndResumesTheSameDocument() async throws {
        let container = try await store(populated: false)
        let context = container.viewContext
        context.automaticallyMergesChangesFromParent = true
        let importer = ImportCoordinator()
        let id = UUID()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(id.uuidString).txt")
        let text = "Primer párrafo.\n\nSegundo párrafo."
        try Data(text.utf8).write(to: source)
        defer {
            try? FileManager.default.removeItem(at: source)
            DocumentStorage.deleteSource(relativePath: "\(id.uuidString).txt")
        }
        let progress = ImportProgressViewController.instantiate(importer: importer, context: context) { _ in
            XCTFail("Cancellation and resumption must not open the reader automatically")
        }
        XCTAssertNotNil(progress.storyboard)
        try await withCaptureWindow(root: UINavigationController(rootViewController: progress)) { _ in
            let cancel = try XCTUnwrap(view("Importacion.Progreso.Cancelar", in: progress.view) as? UIButton)
            let resume = try XCTUnwrap(view("Importacion.Progreso.AccionPrincipal", in: progress.view) as? UIButton)
            let state = try XCTUnwrap(view("Importacion.Progreso.Estado", in: progress.view) as? UILabel)
            var cancelledAtFirstSavedBatch = false
            let observation = importer.$job.sink { job in
                // TXT publishes its saved document before writing the first paragraph batch.
                guard job?.documentID == id, job?.state == .importing, job?.total == 1,
                      !cancelledAtFirstSavedBatch else { return }
                cancelledAtFirstSavedBatch = true
                cancel.sendActions(for: .primaryActionTriggered)
            }
            XCTAssertTrue(importer.start(url: source, context: context, preferredDocumentID: id))
            await importer.waitForIdle()
            observation.cancel()
            XCTAssertTrue(cancelledAtFirstSavedBatch)
            XCTAssertEqual(importer.job?.documentID, id)
            XCTAssertEqual(importer.job?.state, .partial)
            XCTAssertEqual(importer.job?.wasCancelled, true)
            try await waitForCapture("Cancelled import exposes recovery") {
                state.text == "Cancelado" && resume.configuration?.title == "Continuar importación"
            }

            resume.sendActions(for: .primaryActionTriggered)
            await importer.waitForIdle()
            try await waitForCapture("Resumed import finishes") { state.text == "Listo" }
            XCTAssertEqual(importer.job?.documentID, id)
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            let documents = try context.fetch(request)
            XCTAssertEqual(documents.map(\.id), [id])
            XCTAssertEqual(documents.first?.originalText, text)
            XCTAssertEqual(documents.first?.orderedParagraphs.map(\.text), ["Primer párrafo.", "Segundo párrafo."])
        }
    }

    func testInicioColumnAndShortcutsFitBothConstructionPaths() async throws {
        let savedPlace = "THE FULL PROJECT GUTENBERG LICENSE"
        for hasDocuments in [false, true] {
            let container = try await store(populated: hasDocuments)
            if hasDocuments {
                let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
                let paragraph = try XCTUnwrap(container.viewContext.fetch(request).first)
                paragraph.sectionTitle = savedPlace
                try container.viewContext.save()
            }
            let streak = try makeStreak()
            for storyboard in [true, false] {
                for width in widths {
                    for category in categories {
                        let home = makeHome(container.viewContext, streak: streak, storyboard: storyboard)
                        home.traitOverrides.preferredContentSizeCategory = category
                        try withWindow(root: home, width: width) { window in
                            let column = try view("Inicio.Contenido", in: home.view)
                            let scroll = try XCTUnwrap(column.superview as? UIScrollView)
                            assertColumn(column, in: home.view, width: width)
                            XCTAssertEqual(scroll.contentSize.width, width, accuracy: 1)
                            let card = try view(hasDocuments ? "Inicio.Continuar" : "Inicio.PrimeraLectura", in: column)
                            XCTAssertFalse(card.isHidden)
                            XCTAssertEqual(card.bounds.width, column.bounds.width, accuracy: 1)
                            XCTAssertFalse(card.hasAmbiguousLayout)
                            let title = try XCTUnwrap(view("Inicio.Título", in: column) as? UILabel)
                            XCTAssertFalse(title.hasAmbiguousLayout)
                            XCTAssertEqual(title.text, hasDocuments ? "Vuelve a tu historia" : "Tu primera historia")
                            let intro = try XCTUnwrap(view("Inicio.Descripción", in: column) as? UILabel)
                            XCTAssertEqual(intro.text, hasDocuments ? "Continúa donde lo dejaste." : "Tu biblioteca empieza con un libro.")
                            let importButton = try view("Inicio.Importar", in: column)
                            let library = try view("Inicio.Biblioteca", in: column)
                            let review = try view("Inicio.Repaso", in: column)
                            let importFrame = importButton.convert(importButton.bounds, to: column)
                            let libraryFrame = library.convert(library.bounds, to: column)
                            let reviewFrame = review.convert(review.bounds, to: column)
                            XCTAssertEqual(library.isHidden, !hasDocuments)
                            for frame in [importFrame, reviewFrame] + (hasDocuments ? [libraryFrame] : []) {
                                XCTAssertGreaterThanOrEqual(frame.width, 44)
                                XCTAssertGreaterThanOrEqual(frame.height, 44)
                                XCTAssertTrue(column.bounds.insetBy(dx: -1, dy: -1).contains(frame))
                            }
                            let margi = try view("Inicio.Margi", in: column)
                            XCTAssertTrue(margi.accessibilityElementsHidden)
                            XCTAssertFalse(margi.hasAmbiguousLayout)
                            XCTAssertEqual((margi as? MargiView)?.context, .reading)
                            if hasDocuments {
                                let cover = try view("Inicio.Portada", in: card)
                                let position = try XCTUnwrap(view("Inicio.PosiciónGuardada", in: card) as? UILabel)
                                let state = try XCTUnwrap(view("Inicio.EstadoLectura", in: card) as? UILabel)
                                XCTAssertEqual(state.text, "EPUB · Guardado")
                                XCTAssertEqual(position.text, savedPlace.capitalized)
                                XCTAssertEqual(position.numberOfLines, category.isAccessibilityCategory ? 0 : 1)
                                XCTAssertTrue(card.accessibilityLabel?.contains(savedPlace) == true)
                                XCTAssertGreaterThanOrEqual(cover.bounds.height, 116)
                                XCTAssertGreaterThanOrEqual(libraryFrame.minY + 1, max(importFrame.maxY, reviewFrame.maxY))
                            }
                            let readingFrame = card.convert(card.bounds, to: column)
                            XCTAssertGreaterThanOrEqual(min(importFrame.minY, reviewFrame.minY) + 1, readingFrame.maxY)
                            if category.isAccessibilityCategory {
                                XCTAssertGreaterThanOrEqual(reviewFrame.minY + 1, importFrame.maxY)
                            } else {
                                XCTAssertEqual(importFrame.minY, reviewFrame.minY, accuracy: 1)
                                XCTAssertGreaterThanOrEqual(reviewFrame.minX + 1, importFrame.maxX)
                            }
                            let week = try XCTUnwrap(view("Inicio.Semana", in: column) as? UIStackView)
                            XCTAssertEqual(week.arrangedSubviews.count, 7)
                            let heatmap = try XCTUnwrap(view("Inicio.Calendario", in: column) as? UIStackView)
                            XCTAssertEqual(heatmap.arrangedSubviews.count, 13)
                            let historyButton = try XCTUnwrap(view("Inicio.Historial", in: column) as? UIButton)
                            let history = try XCTUnwrap(heatmap.superview?.superview)
                            XCTAssertTrue(history.isHidden)
                            historyButton.sendActions(for: .primaryActionTriggered)
                            window.layoutIfNeeded()
                            XCTAssertFalse(history.isHidden)
                            XCTAssertEqual(heatmap.arrangedSubviews.count, 13)
                            XCTAssertLessThan(week.convert(week.bounds, to: column).maxY, heatmap.convert(heatmap.bounds, to: column).minY)
                            XCTAssertLessThanOrEqual(heatmap.convert(heatmap.bounds, to: column).maxX, column.bounds.maxX + 1)
                            historyButton.sendActions(for: .primaryActionTriggered)
                            window.layoutIfNeeded()
                            XCTAssertTrue(history.isHidden)
                            let action = try view("Inicio.AcciónLectura", in: card)
                            let actionFrame = action.convert(action.bounds, to: scroll)
                            scroll.scrollRectToVisible(actionFrame, animated: false)
                            XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(actionFrame))
                            for control in [review, importButton] {
                                let frame = control.convert(control.bounds, to: scroll)
                                scroll.scrollRectToVisible(frame, animated: false)
                                XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(frame))
                            }
                        }
                    }
                }
            }
        }
    }

    func testBibliotecaHeaderEmptyStateAndRowsFitTheViewport() async throws {
        for hasDocuments in [false, true] {
            let container = try await store(populated: hasDocuments)
            for storyboard in [true, false] {
                for width in widths {
                    for category in categories {
                        let library = makeLibrary(container.viewContext, storyboard: storyboard)
                        library.traitOverrides.preferredContentSizeCategory = category
                        try withWindow(root: library, width: width) { _ in
                            let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                            let heading = try view("Biblioteca.Título", in: table)
                            assertColumn(heading, in: library.view, width: width)
                            XCTAssertGreaterThanOrEqual(try view("Biblioteca.Importar", in: table).bounds.height, 44)
                            let empty = try view("Biblioteca.Vacía", in: table)
                            XCTAssertEqual(empty.isHidden, hasDocuments)
                            let usesSpread = width >= 390 && !category.isAccessibilityCategory
                            XCTAssertEqual(table.numberOfRows(inSection: 0), hasDocuments ? (usesSpread ? 3 : 5) : 0)
                            XCTAssertLessThanOrEqual(table.contentSize.width, width + 1)
                            if hasDocuments {
                                let cell = try XCTUnwrap(table.visibleCells.first)
                                let card = try view("Biblioteca.Tarjeta", in: cell)
                                assertColumn(card, in: library.view, width: width)
                            } else {
                                assertColumn(empty, in: library.view, width: width)
                                XCTAssertGreaterThanOrEqual(try view("Biblioteca.PrimeraImportación", in: empty).bounds.height, 44)
                            }
                        }
                    }
                }
            }
        }
    }

    func testBibliotecaEditorialSpreadKeepsEveryWorkAndItsOwnActions() async throws {
        for count in [1, 3, 5, 17] {
            let container = try await store(populated: true)
            let context = container.viewContext
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.sortDescriptors = [NSSortDescriptor(key: "importedAt", ascending: false)]
            let original = try context.fetch(request)
            for extra in original.dropFirst(count) { context.delete(extra) }
            let entity = try XCTUnwrap(original.first?.entity)
            for index in original.count..<max(count, original.count) {
                let extra = ReadingDocument(entity: entity, insertInto: context)
                extra.id = UUID()
                extra.title = "Cuaderno de lectura \(index)"
                extra.importedAt = Date(timeIntervalSince1970: -Double(index))
                extra.originalText = "Texto de prueba."
                extra.formatRaw = ReadingFormat.txt.rawValue
                extra.importStateRaw = ImportState.ready.rawValue
            }
            try context.save()
            let all = try context.fetch(request)
            var opened = Set<UUID>()
            let library = LibraryViewController(
                context: context, importer: ImportCoordinator(), client: ReaderAPI(configuredURL: nil, token: nil),
                onOpenReader: { _ = opened.insert($0) }
            )
            try withWindow(root: library, width: 700) { window in
                let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                let rowCount = 1 + count / 2
                XCTAssertEqual(table.numberOfRows(inSection: 0), rowCount)
                for row in 0..<rowCount {
                    let index = IndexPath(row: row, section: 0)
                    table.scrollToRow(at: index, at: .middle, animated: false)
                    window.layoutIfNeeded()
                    let cell = try XCTUnwrap(table.cellForRow(at: index))
                    if row == 0 {
                        library.tableView(table, didSelectRowAt: index)
                    } else {
                        let tiles = descendants(of: cell).compactMap { $0 as? UIButton }.filter {
                            $0.accessibilityIdentifier == "Biblioteca.AbrirObra" && $0.accessibilityLabel != nil
                        }
                        let actions = descendants(of: cell).compactMap { $0 as? UIButton }.filter {
                            $0.accessibilityIdentifier == "Biblioteca.AccionesObra" && $0.menu != nil
                        }
                        XCTAssertEqual(tiles.count, min(2, count - (2 * row - 1)))
                        XCTAssertEqual(actions.count, tiles.count)
                        for action in actions {
                            XCTAssertGreaterThanOrEqual(action.bounds.width, 44)
                            XCTAssertGreaterThanOrEqual(action.bounds.height, 44)
                            XCTAssertTrue(action.menu?.children.contains { $0.title == "Eliminar" } == true)
                        }
                        for tile in tiles { tile.sendActions(for: .primaryActionTriggered) }
                    }
                }
                XCTAssertEqual(opened, Set(all.map(\.id)))
                library.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                window.layoutIfNeeded()
                XCTAssertEqual(table.numberOfRows(inSection: 0), count)
            }
        }
    }

    func testSpeechPlayerKeepsStatusTimesAndControlsReadable() throws {
        for width in widths {
            for category in [.large, .accessibilityMedium, .accessibilityExtraExtraExtraLarge] as [UIContentSizeCategory] {
                let root = UIViewController()
                root.traitOverrides.preferredContentSizeCategory = category
                let readingSurface = UIView()
                readingSurface.translatesAutoresizingMaskIntoConstraints = false
                let bar = ReaderBottomBarView()
                root.view.addSubview(readingSurface)
                root.view.addSubview(bar)
                let safe = root.view.safeAreaLayoutGuide
                NSLayoutConstraint.activate([
                    readingSurface.topAnchor.constraint(equalTo: safe.topAnchor),
                    readingSurface.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                    readingSurface.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                    readingSurface.bottomAnchor.constraint(equalTo: bar.topAnchor),
                    bar.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                    bar.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                    bar.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
                ])

                try withWindow(root: root, width: width) { window in
                    for (loading, playing, expected) in [
                        (true, false, "Preparando audio…"),
                        (false, true, "Reproduciendo fragmento"),
                        (false, false, "Fragmento en pausa"),
                    ] {
                        var state = ReaderBottomBarState.hidden
                        state.player = .init(
                            speed: 1.25, speedOptions: [0.75, 1, 1.25, 1.5],
                            elapsed: loading ? 0 : 3_601, remaining: loading ? nil : 3_780,
                            isLoading: loading, isPlaying: playing, isFinished: false,
                            canSkipBack: !loading, canSkipForward: !loading,
                            onSpeed: { _ in }, onSkipBack: {}, onPlayPause: {}, onSkipForward: {}, onStop: {}
                        )
                        bar.configure(state: state)
                        window.layoutIfNeeded()
                        let status = try assertReadableAudioLabel("reader.audio.status", in: bar)
                        XCTAssertEqual(status.text, expected)
                        XCTAssertGreaterThan(status.bounds.width, bar.bounds.width * 0.55)
                        let geometry = "\(category.rawValue) · viewport \(width) · \(expected) · status \(status.bounds.size)"
                        if !category.isAccessibilityCategory {
                            XCTAssertLessThanOrEqual(status.bounds.height, status.font.lineHeight + 2)
                            XCTAssertLessThanOrEqual(bar.bounds.height, 120)
                        } else {
                            XCTAssertLessThanOrEqual(bar.bounds.height, 250, geometry)
                        }
                        let elapsed = try assertReadableAudioLabel("reader.audio.elapsed", in: bar)
                        XCTAssertEqual(elapsed.text, loading ? "0:00" : "60:01")
                        let remaining = try view("reader.audio.remaining", in: bar)
                        XCTAssertEqual(remaining.isHidden, loading)
                        if !loading {
                            XCTAssertEqual(try assertReadableAudioLabel("reader.audio.remaining", in: bar).text, "-63:00")
                            XCTAssertFalse(elapsed.convert(elapsed.bounds, to: bar)
                                .intersects(remaining.convert(remaining.bounds, to: bar)))
                        }
                        let speed = try assertAudioControl("Velocidad de reproducción", in: bar)
                        XCTAssertEqual(speed.currentTitle, "1,25×")
                        XCTAssertGreaterThan(speed.convert(speed.bounds, to: bar).midX, bar.bounds.midX)
                        XCTAssertLessThan(speed.bounds.width, max(44, ceil(speed.intrinsicContentSize.width)) + 1)
                        let play = try assertAudioControl(playing ? "Pausar" : "Reanudar", in: bar)
                        XCTAssertFalse(speed.convert(speed.bounds, to: bar).intersects(play.convert(play.bounds, to: bar)))
                        XCTAssertEqual(play.isEnabled, !loading)
                        XCTAssertEqual(try assertAudioControl("Retroceder 15 segundos", in: bar).isEnabled, !loading)
                        XCTAssertEqual(try assertAudioControl("Avanzar 15 segundos", in: bar).isEnabled, !loading)
                        XCTAssertTrue(try assertAudioControl("Detener", in: bar).isEnabled)
                        XCTAssertGreaterThan(readingSurface.bounds.height, root.view.bounds.height / 2)
                        XCTAssertEqual(readingSurface.frame.maxY, bar.frame.minY, accuracy: 1)
                    }

                    let message = "No se pudo acceder al audio. Comprueba tu conexión e inténtalo nuevamente."
                    var state = ReaderBottomBarState.hidden
                    var retried = false
                    var closed = false
                    state.speechError = .init(message: message, onRetry: { retried = true }, onClose: { closed = true })
                    bar.configure(state: state)
                    window.layoutIfNeeded()
                    let title = try assertReadableAudioLabel("reader.audio.error.title", in: bar)
                    XCTAssertEqual(title.text, "No se pudo reproducir el audio")
                    let detail = try assertReadableAudioLabel("reader.audio.error.message", in: bar)
                    XCTAssertEqual(detail.text, message)
                    XCTAssertGreaterThan(detail.bounds.width, bar.bounds.width * 0.72)
                    let retry = try assertAudioControl("Reintentar", in: bar)
                    retry.sendActions(for: .primaryActionTriggered)
                    XCTAssertTrue(retried)

                    state.speechError = .init(message: message, onRetry: nil, onClose: { closed = true })
                    bar.configure(state: state)
                    window.layoutIfNeeded()
                    XCTAssertTrue(retry.isHidden)
                    try assertAudioControl("Cerrar", in: bar).sendActions(for: .primaryActionTriggered)
                    XCTAssertTrue(closed)
                    XCTAssertGreaterThan(readingSurface.bounds.height, root.view.bounds.height * 0.30)
                    XCTAssertEqual(readingSurface.frame.maxY, bar.frame.minY, accuracy: 1)
                }
            }
        }
    }

    private func assertReadableAudioLabel(_ identifier: String, in bar: UIView) throws -> UILabel {
        let label = try XCTUnwrap(view(identifier, in: bar) as? UILabel)
        let string = try XCTUnwrap(label.text)
        let geometry = "\(identifier) · viewport \(bar.bounds.width) · \(label.traitCollection.preferredContentSizeCategory.rawValue) · \(label.bounds.size)"
        XCTAssertFalse(label.hasAmbiguousLayout, geometry)
        XCTAssertFalse(label.adjustsFontSizeToFitWidth, identifier)
        let frame = label.convert(label.bounds, to: bar)
        XCTAssertTrue(bar.bounds.insetBy(dx: -1, dy: -1).contains(frame), identifier)
        let font = try XCTUnwrap(label.font)
        for word in string.split(whereSeparator: \.isWhitespace) {
            let width = (String(word) as NSString).size(withAttributes: [.font: font]).width
            XCTAssertGreaterThanOrEqual(label.bounds.width + 1, width, "\(geometry) · \(word)")
        }
        let fittedHeight = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude)).height
        XCTAssertGreaterThanOrEqual(label.bounds.height + 1, fittedHeight, identifier)
        return label
    }

    private func assertAudioControl(_ label: String, in bar: UIView) throws -> UIButton {
        let button = try XCTUnwrap(findSubview(in: bar) {
            guard let button = $0 as? UIButton else { return false }
            return button.accessibilityLabel == label || button.currentTitle == label
        } as? UIButton)
        XCTAssertGreaterThanOrEqual(button.bounds.width + 0.5, 44, label)
        XCTAssertGreaterThanOrEqual(button.bounds.height + 0.5, 44, label)
        XCTAssertTrue(bar.bounds.insetBy(dx: -1, dy: -1).contains(button.convert(button.bounds, to: bar)), label)
        return button
    }

    func testLaunchUsesTransparentMargiAndKeepsTheOfficialSource() throws {
        XCTAssertNotNil(UIImage(named: "MargiOfficial"))
        let opening = LaunchOverlayView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let artwork = try XCTUnwrap(view("Margen.MargiArtwork", in: opening) as? UIImageView)
        let image = try XCTUnwrap(artwork.image?.cgImage)
        let pixel = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                            bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let point = CGRect(x: 0, y: 0, width: 1, height: 1)
        let corner = try XCTUnwrap(image.cropping(to: point))
        pixel.draw(corner, in: point)
        let rgba = try XCTUnwrap(pixel.data?.assumingMemoryBound(to: UInt8.self))
        XCTAssertEqual(rgba[3], 0)
        let centerPoint = CGRect(x: CGFloat(image.width / 2), y: CGFloat(image.height / 2), width: 1, height: 1)
        let center = try XCTUnwrap(image.cropping(to: centerPoint))
        pixel.draw(center, in: point)
        XCTAssertEqual(rgba[3], 255)
    }

    func testBundledTypographyLoadsAllFourFaces() {
        for (weight, face) in [
            (UIFont.Weight.regular, "Regular"), (.medium, "Medium"), (.semibold, "SemiBold"), (.bold, "Bold"),
        ] {
            let font = MargenTheme.TabContent.unscaledFont(16, weight: weight)
            XCTAssertEqual(font.fontName, "PlusJakartaSans-\(face)")
        }
    }

    func testBibliotecaOmitsProgressWhenTheImportTotalIsUnknown() async throws {
        for (state, expected) in [
            (ImportState.partial, "EPUB · Importación incompleta"), (.importing, "EPUB · Importando"),
        ] {
            let container = try await store(populated: true)
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "title == %@", "Mapa de lecturas")
            let document = try XCTUnwrap(try container.viewContext.fetch(request).first)
            document.importStateRaw = state.rawValue
            document.importCursor = 0
            document.importTotal = 0
            try container.viewContext.save()

            for width in [CGFloat(320), 393] {
                let library = makeLibrary(container.viewContext, storyboard: true)
                try withWindow(root: library, width: width) { window in
                    let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                    let indexPath = IndexPath(row: width == 320 ? 3 : 2, section: 0)
                    table.scrollToRow(at: indexPath, at: .middle, animated: false)
                    window.layoutIfNeeded()
                    let cell = try XCTUnwrap(table.cellForRow(at: indexPath))
                    let labels = descendants(of: cell).compactMap { $0 as? UILabel }
                    let metadata = labels.filter { $0.accessibilityIdentifier == "Biblioteca.Metadatos" }
                    XCTAssertEqual(metadata.filter { $0.text == expected }.count, 1)
                    XCTAssertFalse(metadata.contains { $0.text?.contains("0 de 0") == true })
                }
            }
        }
    }

    func testNativeTabsKeepTheirCapsuleInsideTheSafeAreaAndHideWithTheReader() async throws {
        let container = try await store(populated: true)
        let home = makeHome(container.viewContext, streak: try makeStreak(), storyboard: true)
        let library = makeLibrary(container.viewContext, storyboard: true)
        let repaso = RepasoHomeViewController.instantiate(
            context: container.viewContext, onOpenLibrary: {}, onOpenRepaso: { _ in }, onOpenReader: { _, _ in }
        )
        let tabs = makeTabs(home: home, library: library, repaso: repaso)
        tabs.traitOverrides.verticalSizeClass = .regular
        tabs.traitOverrides.horizontalSizeClass = .compact

        try withWindow(root: tabs, width: 393) { window in
            let bar = tabs.tabBar
            let legacyPresentation: (capsule: UIVisualEffectView, selection: UIView)?
            if #available(iOS 26.0, *) {
                XCTAssertNil(findSubview(in: bar) { $0.accessibilityIdentifier == "Margen.TabCapsule" })
                XCTAssertNil(findSubview(in: bar) { $0.accessibilityIdentifier == "Margen.TabSelection" })
                legacyPresentation = nil
            } else {
                let capsule = try XCTUnwrap(view("Margen.TabCapsule", in: bar) as? UIVisualEffectView)
                tabs.updateCapsuleMaterial(reduceTransparency: false)
                XCTAssertTrue(capsule.effect is UIBlurEffect)
                tabs.updateCapsuleMaterial(reduceTransparency: true)
                XCTAssertNil(capsule.effect)
                tabs.updateCapsuleMaterial()
                let selection = try view("Margen.TabSelection", in: capsule)
                XCTAssertFalse(capsule.isUserInteractionEnabled)
                XCTAssertTrue(capsule.accessibilityElementsHidden)
                XCTAssertNotNil(bar.standardAppearance.selectionIndicatorImage)
                tabs.traitOverrides.accessibilityContrast = .high
                tabs.updateCapsuleMaterial(reduceTransparency: false)
                XCTAssertNil(capsule.effect)
                XCTAssertGreaterThanOrEqual(selection.layer.borderWidth, 1)
                let border = UIColor(cgColor: try XCTUnwrap(selection.layer.borderColor))
                let fill = try XCTUnwrap(selection.backgroundColor)
                let borderLight = luminance(border)
                let fillLight = luminance(fill.resolvedColor(with: tabs.traitCollection))
                XCTAssertGreaterThanOrEqual((max(borderLight, fillLight) + 0.05) / (min(borderLight, fillLight) + 0.05), 3)
                tabs.traitOverrides.accessibilityContrast = .normal
                tabs.updateCapsuleMaterial()
                assertCapsuleFits(capsule, selection: selection, in: bar)
                legacyPresentation = (capsule, selection)
            }
            XCTAssertEqual(bar.items?.compactMap(\.title), AppTab.allCases.map(\.title))
            XCTAssertGreaterThanOrEqual(bar.bounds.height - bar.safeAreaInsets.bottom, 44)
            XCTAssertGreaterThanOrEqual((bar.bounds.width - bar.safeAreaInsets.left - bar.safeAreaInsets.right) / 3, 44)
            let tabPresentation = legacyPresentation.map { $0.capsule as UIView } ?? bar
            XCTAssertFalse(visibleFrame(of: tabPresentation, in: window).isEmpty)

            var previousPosition: CGFloat?
            for tab in AppTab.allCases {
                tabs.selectedIndex = tab.index
                window.layoutIfNeeded()
                bar.layoutIfNeeded()
                XCTAssertEqual(bar.selectedItem?.title, tab.title)
                if #available(iOS 26.0, *) {
                    let navigation = try XCTUnwrap(tabs.selectedViewController as? UINavigationController)
                    let root = try XCTUnwrap(navigation.topViewController?.view)
                    let scroll = try XCTUnwrap(findSubview(in: root) { $0 is UIScrollView } as? UIScrollView)
                    assertViewportExtendsUnderTabBar(scroll, in: root)
                }
                if let selection = legacyPresentation?.selection {
                    if let previousPosition {
                        XCTAssertGreaterThan(selection.frame.midX, previousPosition)
                    }
                    previousPosition = selection.frame.midX
                    try assertNativeTabTitleIsCentered(on: selection, in: bar, window: window)
                }
            }

            tabs.selectedIndex = AppTab.biblioteca.index
            let navigation = try XCTUnwrap(tabs.selectedViewController as? UINavigationController)
            let readerPlaceholder = UIViewController()
            readerPlaceholder.hidesBottomBarWhenPushed = true
            navigation.pushViewController(readerPlaceholder, animated: false)
            window.layoutIfNeeded()
            XCTAssertTrue(visibleFrame(of: tabPresentation, in: window).isEmpty)

            navigation.popViewController(animated: false)
            window.frame.size = CGSize(width: 852, height: 393)
            tabs.traitOverrides.verticalSizeClass = .compact
            tabs.traitOverrides.horizontalSizeClass = .regular
            tabs.view.setNeedsLayout()
            window.layoutIfNeeded()
            tabs.view.layoutIfNeeded()
            XCTAssertEqual(bar.selectedItem?.title, AppTab.biblioteca.title)
            if let legacyPresentation {
                assertCapsuleFits(legacyPresentation.capsule, selection: legacyPresentation.selection, in: bar)
            }
            let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
            if #available(iOS 26.0, *) {
                assertViewportExtendsUnderTabBar(table, in: library.view)
            } else {
                let contentBottom = table.convert(table.bounds, to: window).maxY
                let tabTop = try tabContentBoundary(of: tabs, in: window)
                XCTAssertLessThanOrEqual(contentBottom, tabTop + 1)
            }
        }
    }

    private func assertViewportExtendsUnderTabBar(_ scroll: UIScrollView, in root: UIView) {
        let frame = scroll.convert(scroll.bounds, to: root)
        let safe = root.safeAreaLayoutGuide.layoutFrame
        XCTAssertEqual(frame.maxY, root.bounds.maxY, accuracy: 1)
        XCTAssertEqual(frame.minY, safe.minY, accuracy: 1)
        XCTAssertEqual(
            scroll.adjustedContentInset.bottom - scroll.contentInset.bottom,
            frame.maxY - safe.maxY,
            accuracy: 1,
            "The native tab bar's safe area must be added once."
        )
        XCTAssertEqual(scroll.adjustedContentInset.top, scroll.contentInset.top, accuracy: 1)
    }

    private func assertNativeTabTitleIsCentered(on selection: UIView, in bar: UITabBar, window: UIWindow) throws {
        let title = try XCTUnwrap(bar.selectedItem?.title)
        let label = try XCTUnwrap(
            descendants(of: bar).compactMap { $0 as? UILabel }.first {
                $0.text == title && !visibleFrame(of: $0, in: window).isEmpty
            },
            "The selected tab \(title) did not render its UIKit title."
        )
        let titleCenter = label.convert(label.bounds, to: bar).midX
        let selectionCenter = selection.convert(selection.bounds, to: bar).midX
        XCTAssertEqual(titleCenter, selectionCenter, accuracy: 3, "The capsule did not align with \(title).")
    }

    private func visibleFrame(of view: UIView, in window: UIWindow) -> CGRect {
        var frame = view.convert(view.bounds, to: window).intersection(window.bounds)
        var current: UIView? = view
        while let ancestor = current {
            if ancestor.isHidden || ancestor.alpha == 0 { return .null }
            if ancestor.clipsToBounds {
                frame = frame.intersection(ancestor.convert(ancestor.bounds, to: window))
            }
            current = ancestor.superview
        }
        return frame
    }

    private func assertCapsuleFits(_ capsule: UIView, selection: UIView, in bar: UITabBar, file: StaticString = #filePath, line: UInt = #line) {
        let safe = bar.safeAreaInsets
        XCTAssertFalse(capsule.isHidden, file: file, line: line)
        XCTAssertFalse(selection.isHidden, file: file, line: line)
        let usableWidth = bar.bounds.width - safe.left - safe.right
        XCTAssertEqual(capsule.frame.width, min(floor(usableWidth * 0.88), 484), accuracy: 1, file: file, line: line)
        XCTAssertEqual(capsule.frame.midX, safe.left + usableWidth / 2, accuracy: 1, file: file, line: line)
        XCTAssertGreaterThanOrEqual(capsule.frame.height, 50, file: file, line: line)
        XCTAssertGreaterThanOrEqual(selection.frame.width, (capsule.bounds.width - 8) * 0.30, file: file, line: line)
        XCTAssertLessThanOrEqual(capsule.frame.maxY, bar.bounds.maxY - safe.bottom + 1, file: file, line: line)
        XCTAssertEqual(selection.frame.midY, capsule.bounds.midY, accuracy: 0.5, file: file, line: line)
        XCTAssertTrue(capsule.bounds.contains(selection.frame), file: file, line: line)
    }

    func testScannedPagesReadyScreenLoadsAndFits() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("scanned-pages-layout.pdf")
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        let cases: [(CGFloat, UIUserInterfaceStyle, [Int], String)] = [
            (320, .light, [0], "Página pendiente: 1"),
            (393, .dark, [0, 2], "Páginas pendientes: 1, 3"),
        ]
        for (width, style, pages, pending) in cases {
            let controller = ScannedPagesViewController.instantiate(documentID: UUID(), pdfURL: source, pages: pages, context: context)
            controller.overrideUserInterfaceStyle = style
            controller.loadViewIfNeeded()

            try withWindow(root: UINavigationController(rootViewController: controller), width: width) { window in
                let content = try XCTUnwrap(controller.viewIfLoaded)
                let heading = try XCTUnwrap(findSubview(in: content) {
                    ($0 as? UILabel)?.text == "Reconocimiento en el dispositivo"
                })
                let recognize = try XCTUnwrap(findSubview(in: content, matching: {
                    ($0 as? UIButton)?.configuration?.title == "Reconocer texto"
                }) as? UIButton)
                let pendingLabel = try XCTUnwrap(findSubview(in: content) { ($0 as? UILabel)?.text == pending })
                XCTAssertTrue(pendingLabel.window === window)
                XCTAssertTrue(heading.window === window)
                XCTAssertTrue(recognize.window === window)
                XCTAssertTrue(recognize.isEnabled)
                XCTAssertGreaterThanOrEqual(recognize.bounds.height, 44)
                let frame = heading.convert(heading.bounds, to: content)
                XCTAssertGreaterThan(frame.width, 0)
                XCTAssertTrue(content.bounds.contains(frame))
            }
        }
    }

    func testContentsFitsLongTitlesAndAccessibleDestinations() throws {
        let title = String(repeating: "Una sección con un título real largo. ", count: 6)
        let controller = ReaderContentsViewController(
            sections: [DocumentSection(index: 0, title: title)], currentIndex: 0,
            bookmarks: [], annotations: []
        )
        controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        try withWindow(root: UINavigationController(rootViewController: controller), width: 320) { window in
            let table = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UITableView }.first)
            let row = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 0, section: 0)))
            let content = try XCTUnwrap(row.contentConfiguration as? UIListContentConfiguration)
            XCTAssertEqual(content.text, title)
            XCTAssertEqual(content.textProperties.numberOfLines, 0)
            XCTAssertTrue(row.accessibilityTraits.contains(.selected))
            XCTAssertLessThanOrEqual(row.bounds.width, table.bounds.width + 1)
            let bookmarks = try XCTUnwrap(view("reader.contents.segment.1", in: controller.view) as? UIButton)
            XCTAssertGreaterThanOrEqual(bookmarks.bounds.height, 44)
            bookmarks.sendActions(for: .primaryActionTriggered)
            window.layoutIfNeeded()
            XCTAssertTrue(bookmarks.accessibilityTraits.contains(.selected))
            XCTAssertEqual(table.numberOfRows(inSection: 0), 0)
        }
    }

    func testDiscreteReaderSettingsUpdateTheLiveSampleAndSelectedControl() throws {
        let suite = "MargenSettingsLayout-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            _ = ReaderSettings.load()
        }
        let settings = ReaderSettingsViewController.instantiate(settings: ReaderSettings(), defaults: defaults)
        settings.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        try withWindow(root: UINavigationController(rootViewController: settings), width: 320) { window in
            let table = try XCTUnwrap(view("reader.settings", in: settings.view) as? UITableView)
            let themeRow = IndexPath(row: 0, section: 1)
            table.scrollToRow(at: themeRow, at: .top, animated: false)
            window.layoutIfNeeded()
            let sepia = try XCTUnwrap(view("reader.settings.theme.3", in: table) as? UIButton)
            XCTAssertGreaterThanOrEqual(sepia.bounds.height, 44)
            XCTAssertLessThanOrEqual(sepia.bounds.width, table.bounds.width)
            sepia.sendActions(for: .primaryActionTriggered)
            XCTAssertEqual(ReaderSettings.load(defaults: defaults).theme, .sepia)
            table.scrollToRow(at: themeRow, at: .top, animated: false)
            window.layoutIfNeeded()
            let selection = try view("reader.settings.theme.3", in: table)
            XCTAssertTrue(selection.accessibilityTraits.contains(.selected))
            table.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: false)
            window.layoutIfNeeded()
            let preview = try view("reader.settings.preview", in: table)
            XCTAssertEqual(preview.superview?.backgroundColor, ReaderSettings.load(defaults: defaults).backgroundOverride)
        }
    }

    func testMarginsUseReadableFullWidthControlsAt320Points() throws {
        let settings = ReaderSettingsViewController.instantiate(settings: ReaderSettings())
        try withWindow(root: UINavigationController(rootViewController: settings), width: 320) { window in
            let table = try XCTUnwrap(view("reader.settings", in: settings.view) as? UITableView)
            table.scrollToRow(at: IndexPath(row: 1, section: 1), at: .top, animated: false)
            window.layoutIfNeeded()
            let normal = try XCTUnwrap(view("reader.settings.margins.1", in: table) as? UIButton)
            XCTAssertEqual(normal.configuration?.title, "Normales")
            XCTAssertGreaterThan(normal.bounds.width, 190)
            XCTAssertGreaterThanOrEqual(normal.bounds.height, 44)
            XCTAssertTrue(normal.accessibilityTraits.contains(.selected))
        }
    }

    func testEditorialTextContrastInBothAppearances() {
        typealias Palette = MargenTheme.TabContent
        typealias Interface = MargenTheme.Interface
        let pairs: [(UIColor, UIColor)] = [
            (Palette.secondaryText, Palette.canvas), (Palette.secondaryText, Palette.surface),
            (Palette.secondaryText, Palette.raisedSurface), (Palette.secondaryText, Interface.selection),
            (Palette.ink, Palette.peach), (Palette.ink, Palette.lavender), (Palette.ink, Palette.rose),
            (Palette.ink, Palette.orange), (Interface.playerSecondary, Interface.player),
            (Interface.destructiveText, Interface.warning), (Interface.destructiveText, Palette.raisedSurface),
        ]
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            for (foreground, background) in pairs {
                let first = luminance(foreground.resolvedColor(with: traits))
                let second = luminance(background.resolvedColor(with: traits))
                XCTAssertGreaterThanOrEqual((max(first, second) + 0.05) / (min(first, second) + 0.05), 4.5)
            }
        }
    }

    private func luminance(_ color: UIColor) -> CGFloat {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func testHelpToolSelectionUsesAnOpaqueReadablePairAndAnOutline() throws {
        let help = ParagraphHelpViewController.instantiate(
            paragraph: "Fragmento para comparar herramientas.", client: ReaderAPI(configuredURL: nil)
        )
        let tools = ["hint", "claro", "explain"]
        try withWindow(root: help, width: 320) { window in
            var regularFontSize: CGFloat?
            for appearance in [UIUserInterfaceStyle.light, .dark] {
                help.overrideUserInterfaceStyle = appearance
                for contrast in [UIAccessibilityContrast.normal, .high] {
                    help.traitOverrides.accessibilityContrast = contrast
                    for category in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
                        help.traitOverrides.preferredContentSizeCategory = category
                        for selected in tools {
                            try selectHelpTool(selected, in: help)
                            window.layoutIfNeeded()
                            for tool in tools {
                                let scope = "\(tool), selected=\(selected), \(appearance.rawValue)/\(contrast.rawValue)/\(category.rawValue)"
                                let button = try XCTUnwrap(view("paragraphHelp.\(tool)", in: help.view) as? UIButton, scope)
                                let configuration = try XCTUnwrap(button.configuration, scope)
                                let title = try XCTUnwrap(configuration.attributedTitle, scope)
                                let foreground = try XCTUnwrap(title.uiKit.foregroundColor, scope)
                                let background = try XCTUnwrap(configuration.background.backgroundColor, scope)
                                let traits = button.traitCollection
                                XCTAssertEqual(traits.userInterfaceStyle, appearance, scope)
                                XCTAssertEqual(traits.accessibilityContrast, contrast, scope)
                                XCTAssertEqual(traits.preferredContentSizeCategory, category, scope)
                                XCTAssertEqual(configuration.baseForegroundColor, foreground, scope)
                                XCTAssertEqual(button.accessibilityTraits.contains(.selected), tool == selected, scope)
                                if tool == selected {
                                    XCTAssertEqual(background.cgColor.alpha, 1, scope)
                                    XCTAssertGreaterThan(configuration.background.strokeWidth, 0, scope)
                                    XCTAssertEqual(configuration.background.strokeColor, foreground, scope)
                                } else {
                                    XCTAssertEqual(background.cgColor.alpha, 0, scope)
                                    XCTAssertEqual(configuration.background.strokeWidth, 0, scope)
                                }
                                let surface = tool == selected ? background : MargenTheme.Companion.canvas.resolvedColor(with: traits)
                                let fg = luminance(foreground)
                                let bg = luminance(surface)
                                XCTAssertGreaterThanOrEqual((max(fg, bg) + 0.05) / (min(fg, bg) + 0.05), 4.5, scope)
                                let fontSize = try XCTUnwrap(title.uiKit.font, scope).pointSize
                                if category == .large {
                                    regularFontSize = fontSize
                                } else {
                                    XCTAssertGreaterThan(fontSize, try XCTUnwrap(regularFontSize), scope)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func testExplanationConsentFitsAtCompactAndAccessibleWidths() throws {
        let original = "Este es el fragmento original."
        let draft = "Mi interpretación todavía no se ha enviado."
        for width in [320, 375, 390, 393, 402, 430] as [CGFloat] {
            for category in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
                let help = ParagraphHelpViewController.instantiate(
                    paragraph: original, client: ReaderAPI(configuredURL: nil),
                    results: .init(explanation: draft), reduceMotionEnabled: { false }
                )
                help.traitOverrides.preferredContentSizeCategory = category
                try withWindow(root: help, width: width) { window in
                    let scope = "root requestedWidth=\(width) actualWidth=\(help.view.bounds.width) category=\(category.rawValue)"
                    let consent = try explanationConsent(in: help)
                    let initialDetent = help.sheetPresentationController?.selectedDetentIdentifier
                    logConsentGeometry("before-selection", scope: scope, help: help, consent: consent)
                    try selectHelpTool("explain", in: help)
                    window.layoutIfNeeded()
                    XCTAssertEqual(help.sheetPresentationController?.selectedDetentIdentifier, initialDetent, scope)
                    assertExplanationReveal(consent, scope: scope)
                    revealConsentControl(consent.toggle, in: consent, help: help, window: window, scope: scope)
                    assertConsentRow(consent, width: width, stacked: width < 375 || category.isAccessibilityCategory, scope: scope)

                    XCTAssertFalse(consent.toggle.isOn, scope)
                    XCTAssertFalse(consent.submit.isEnabled, scope)
                    let offValue = try XCTUnwrap(consent.toggle.accessibilityValue, scope)
                    XCTAssertTrue(consent.toggle.accessibilityActivate(), scope)
                    XCTAssertTrue(consent.toggle.isOn, scope)
                    let onValue = try XCTUnwrap(consent.toggle.accessibilityValue, scope)
                    XCTAssertNotEqual(onValue, offValue, scope)
                    XCTAssertTrue(consent.submit.isEnabled, scope)
                    XCTAssertTrue(consent.toggle.accessibilityActivate(), scope)
                    XCTAssertFalse(consent.toggle.isOn, scope)
                    XCTAssertEqual(consent.toggle.accessibilityValue, offValue, scope)
                    XCTAssertFalse(consent.submit.isEnabled, scope)

                    try selectHelpTool("hint", in: help)
                    try selectHelpTool("claro", in: help)
                    XCTAssertTrue(consent.section.isHidden, scope)
                    try selectHelpTool("explain", in: help)
                    window.layoutIfNeeded()
                    assertExplanationReveal(consent, scope: scope)
                    XCTAssertEqual(consent.original.text, original, scope)
                    XCTAssertEqual(consent.editor.text, draft, scope)
                    XCTAssertFalse(consent.toggle.isOn, scope)
                    XCTAssertFalse(consent.submit.isEnabled, scope)
                }
            }
        }
    }

    func testExplanationConsentIsReachableInPresentedSheetWithAndWithoutKeyboard() async throws {
        let configurations: [(UIContentSizeCategory, Bool, Bool)] = [
            (.large, false, false), (.accessibilityExtraExtraExtraLarge, true, false),
            (.large, true, true), (.accessibilityExtraExtraExtraLarge, false, true),
        ]
        for (category, reducesMotion, wrappedInNavigation) in configurations {
            let host = UIViewController()
            let help = ParagraphHelpViewController.instantiate(
                paragraph: "Este es el fragmento original.", client: ReaderAPI(configuredURL: nil),
                reduceMotionEnabled: { reducesMotion }
            )
            help.traitOverrides.preferredContentSizeCategory = category
            let presented: UIViewController = wrappedInNavigation
                ? UINavigationController(rootViewController: help) : help
            presented.modalPresentationStyle = .pageSheet
            let sheet = try XCTUnwrap(presented.sheetPresentationController)
            sheet.detents = [.medium(), .large()]
            sheet.selectedDetentIdentifier = .medium
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true

            try await withPresentedConsentSheet(presented, from: host) { window in
                let scope = "sheet mediumWidth=\(help.view.bounds.width) category=\(category.rawValue) reduceMotionOverride=\(reducesMotion) navigation=\(wrappedInNavigation)"
                XCTAssertTrue(host.presentedViewController === presented, scope)
                XCTAssertTrue(help.view.window === window, scope)
                XCTAssertEqual(sheet.selectedDetentIdentifier, .medium, scope)
                let consent = try explanationConsent(in: help)
                logConsentGeometry("before-selection", scope: scope, help: help, consent: consent)
                try selectHelpTool("explain", in: help)
                try await waitForPresentedConsentGeometry(
                    consent.toggle, in: consent, help: help, window: window, stage: "large detent", scope: scope
                ) { sheet.selectedDetentIdentifier == .large }

                let width = help.view.bounds.width
                logConsentGeometry("settled-large", scope: scope, help: help, consent: consent)
                assertExplanationReveal(consent, scope: scope)
                assertConsentRow(consent, width: width, stacked: width < 375 || category.isAccessibilityCategory, scope: scope)
                try await revealPresentedConsentControl(consent.toggle, in: consent, help: help, window: window, scope: scope)
                XCTAssertFalse(consent.toggle.isOn, scope)
                XCTAssertFalse(consent.submit.isEnabled, scope)
                let targetOffset = try await revealPresentedConsentControl(consent.target, in: consent, help: help, window: window, scope: scope)
                assertConsentPaddingReceivesTouch(consent, help: help, window: window, offsetBefore: targetOffset, scope: scope)
                consent.target.sendActions(for: .touchUpInside)
                XCTAssertTrue(consent.toggle.isOn, scope)
                XCTAssertFalse(consent.submit.isEnabled, "\(scope): an empty draft cannot be sent")

                let heightWithoutKeyboard = consent.scroll.bounds.height
                try await revealPresentedConsentControl(consent.editor, in: consent, help: help, window: window, scope: scope)
                XCTAssertTrue(consent.editor.becomeFirstResponder(), scope)
                try await waitForPresentedConsentGeometry(
                    consent.editor, in: consent, help: help, window: window, stage: "keyboard open", scope: scope
                ) {
                    consent.editor.isFirstResponder && consent.scroll.bounds.height < heightWithoutKeyboard - 1
                }

                consent.editor.text = String(repeating: "a", count: ReaderAPI.maxExplanationCharacters + 1)
                consent.editor.delegate?.textViewDidChange?(consent.editor)
                XCTAssertFalse(consent.submit.isEnabled, "\(scope): an oversized draft cannot be sent")
                let draft = "Mi interpretación se conserva al cambiar el consentimiento."
                consent.editor.text = draft
                consent.editor.delegate?.textViewDidChange?(consent.editor)
                XCTAssertTrue(consent.submit.isEnabled, scope)
                try await revealPresentedConsentControl(consent.toggle, in: consent, help: help, window: window, scope: "\(scope) keyboard-open")
                try await revealPresentedConsentControl(consent.submit, in: consent, help: help, window: window, scope: "\(scope) keyboard-open")

                XCTAssertTrue(consent.editor.resignFirstResponder(), scope)
                try await waitForPresentedConsentGeometry(
                    consent.submit, in: consent, help: help, window: window, stage: "keyboard closed", scope: scope
                ) {
                    !consent.editor.isFirstResponder && consent.scroll.bounds.height >= heightWithoutKeyboard - 1
                }
                try await revealPresentedConsentControl(consent.submit, in: consent, help: help, window: window, scope: "\(scope) keyboard-closed")
                try await revealPresentedConsentControl(consent.toggle, in: consent, help: help, window: window, scope: scope)
                XCTAssertTrue(consent.toggle.accessibilityActivate(), scope)
                XCTAssertFalse(consent.toggle.isOn, scope)
                XCTAssertFalse(consent.submit.isEnabled, scope)
                XCTAssertEqual(consent.editor.text, draft, scope)
                XCTAssertEqual(consent.original.text, help.paragraph, scope)
            }
        }
    }

    private func withPresentedConsentSheet(
        _ presented: UIViewController, from host: UIViewController,
        _ body: @MainActor (UIWindow) async throws -> Void
    ) async throws {
        try await withCaptureWindow(root: host, name: "Explanation consent sheet") { window in
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                host.present(presented, animated: false) { continuation.resume() }
            }

            var failure: Error?
            do {
                try await body(window)
            } catch {
                failure = error
            }

            presented.view.endEditing(true)
            if host.presentedViewController === presented {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    host.dismiss(animated: false) { continuation.resume() }
                }
            }
            if let failure { throw failure }
        }
    }

    private struct ExplanationConsentViews {
        let scroll: UIScrollView
        let section: HelpSectionView
        let row: UIStackView
        let label: UILabel
        let target: UIControl
        let toggle: UISwitch
        let original: UITextView
        let editor: UITextView
        let submit: UIButton
    }

    private func explanationConsent(in help: ParagraphHelpViewController) throws -> ExplanationConsentViews {
        let toggle = try XCTUnwrap(view("paragraphHelp.consent", in: help.view) as? UISwitch)
        let target = try XCTUnwrap(view("paragraphHelp.consentTarget", in: help.view) as? UIControl)
        let row = try XCTUnwrap(target.superview as? UIStackView)
        return try ExplanationConsentViews(
            scroll: XCTUnwrap(help.view.subviews.compactMap { $0 as? UIScrollView }.first),
            section: XCTUnwrap(view("paragraphHelp.explanationSection", in: help.view) as? HelpSectionView),
            row: row,
            label: XCTUnwrap(row.arrangedSubviews.first as? UILabel),
            target: target,
            toggle: toggle,
            original: XCTUnwrap(view("paragraphHelp.original", in: help.view) as? UITextView),
            editor: XCTUnwrap(view("paragraphHelp.explanation", in: help.view) as? UITextView),
            submit: XCTUnwrap(view("paragraphHelp.submit", in: help.view) as? UIButton)
        )
    }

    private func selectHelpTool(_ tool: String, in help: ParagraphHelpViewController) throws {
        let button = try XCTUnwrap(view("paragraphHelp.\(tool)", in: help.view) as? UIButton)
        button.sendActions(for: .primaryActionTriggered)
    }

    private func assertExplanationReveal(_ consent: ExplanationConsentViews, scope: String) {
        let start = CGRect(x: 0, y: 0, width: consent.section.bounds.width, height: 32)
        let frame = consent.section.convert(start, to: consent.scroll)
        let viewport = consent.scroll.bounds.inset(by: consent.scroll.adjustedContentInset)
        XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(frame), scope)
        if #available(iOS 17.4, *) {
            XCTAssertFalse(consent.scroll.isScrollAnimating, scope)
        }
    }

    private func assertConsentPaddingReceivesTouch(
        _ consent: ExplanationConsentViews, help: ParagraphHelpViewController, window: UIWindow,
        offsetBefore: CGPoint, scope: String
    ) {
        let bounds = consent.target.bounds
        let switchFrame = consent.toggle.convert(consent.toggle.bounds, to: consent.target)
        let topPadding = switchFrame.minY - bounds.minY
        guard topPadding > 1 else {
            // A native switch can fill a 44 pt target on a different runtime.
            XCTAssertGreaterThanOrEqual(switchFrame.height, 44 - 1, scope)
            return
        }
        let point = CGPoint(x: bounds.midX, y: bounds.minY + topPadding / 2)
        let windowPoint = consent.target.convert(point, to: window)
        let hit = window.hitTest(windowPoint, with: nil)
        let reached = hit === consent.target || hit === consent.toggle || hit?.isDescendant(of: consent.toggle) == true
        if !reached {
            logConsentHit("padding", control: consent.target, windowPoint: windowPoint, hit: hit, in: consent,
                          help: help, window: window, offsetBefore: offsetBefore, scope: scope)
        }
        XCTAssertTrue(reached, "\(scope): padding at \(windowPoint) hit \(describeConsentView(hit))")
    }

    private func assertConsentRow(
        _ consent: ExplanationConsentViews, width: CGFloat, stacked: Bool, scope: String
    ) {
        let switchBounds = consent.toggle.convert(consent.toggle.bounds, to: consent.row)
        let labelBounds = consent.label.convert(consent.label.bounds, to: consent.row)
        XCTAssertEqual(consent.scroll.bounds.width, width, accuracy: 1, scope)
        XCTAssertEqual(consent.row.axis, stacked ? .vertical : .horizontal, scope)
        XCTAssertEqual(consent.toggle.accessibilityLabel, consent.label.text, scope)
        XCTAssertEqual(consent.toggle.accessibilityLabel, "Acepto enviar este fragmento y mi explicación a un servicio externo de IA.", scope)
        let exposed = consent.row.accessibilityElements as? [UIView]
        XCTAssertEqual(exposed?.count, 1, scope)
        XCTAssertTrue(exposed?.first === consent.toggle, scope)
        XCTAssertFalse(consent.target.isAccessibilityElement, scope)
        XCTAssertFalse(consent.label.isAccessibilityElement, scope)
        XCTAssertTrue(consent.toggle.accessibilityTraits.contains([.button, .toggleButton]), scope)
        let controls = consent.section.contentStack.arrangedSubviews
        let editor = controls.firstIndex { consent.editor.isDescendant(of: $0) }
        let row = controls.firstIndex(of: consent.row)
        let send = controls.firstIndex(of: consent.submit)
        if let editor, let row, let send {
            XCTAssertLessThan(editor, row, scope)
            XCTAssertLessThan(row, send, scope)
        } else {
            XCTFail("\(scope): editor, consent and submit must be in reading order")
        }
        let targetBounds = consent.target.convert(consent.target.bounds, to: consent.row)
        XCTAssertGreaterThanOrEqual(targetBounds.width, 44, scope)
        XCTAssertGreaterThanOrEqual(targetBounds.height, 44, scope)
        XCTAssertTrue(consent.row.bounds.insetBy(dx: -1, dy: -1).contains(targetBounds), scope)
        XCTAssertTrue(targetBounds.insetBy(dx: -1, dy: -1).contains(switchBounds), scope)
        let aligned = consent.toggle.alignmentRect(forFrame: consent.toggle.frame).size
        XCTAssertEqual(aligned.width, consent.toggle.intrinsicContentSize.width, accuracy: 1, scope)
        XCTAssertEqual(aligned.height, consent.toggle.intrinsicContentSize.height, accuracy: 1, scope)
        XCTAssertGreaterThan(switchBounds.width, 0, scope)
        XCTAssertGreaterThan(labelBounds.width, 0, scope)
        XCTAssertTrue(consent.row.bounds.insetBy(dx: -1, dy: -1).contains(switchBounds), scope)
        XCTAssertTrue(consent.row.bounds.insetBy(dx: -1, dy: -1).contains(labelBounds), scope)
        XCTAssertFalse(consent.row.hasAmbiguousLayout, scope)
        XCTAssertFalse(consent.toggle.hasAmbiguousLayout, scope)
        XCTAssertTrue(consent.toggle.isAccessibilityElement, scope)
        XCTAssertEqual(consent.label.numberOfLines, 0, scope)
        let fittedLabel = consent.label.sizeThatFits(CGSize(width: labelBounds.width, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertGreaterThanOrEqual(labelBounds.height + 1, fittedLabel.height, scope)
    }

    private func revealConsentControl(
        _ control: UIView, in consent: ExplanationConsentViews, help: ParagraphHelpViewController, window: UIWindow,
        scope: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let offsetBefore = scrollToConsentControl(control, in: consent, help: help, window: window, scope: scope)
        window.layoutIfNeeded()
        help.view.layoutIfNeeded()
        consent.scroll.layoutIfNeeded()
        assertRevealedConsentControl(control, in: consent, help: help, window: window, offsetBefore: offsetBefore,
                                     scope: scope, file: file, line: line)
    }

    @discardableResult
    private func revealPresentedConsentControl(
        _ control: UIView, in consent: ExplanationConsentViews, help: ParagraphHelpViewController, window: UIWindow,
        scope: String, file: StaticString = #filePath, line: UInt = #line
    ) async throws -> CGPoint {
        let offsetBefore = scrollToConsentControl(control, in: consent, help: help, window: window, scope: scope)
        try await waitForPresentedConsentGeometry(
            control, in: consent, help: help, window: window, stage: "after scroll",
            offsetBefore: offsetBefore, scope: scope
        )
        assertRevealedConsentControl(control, in: consent, help: help, window: window, offsetBefore: offsetBefore,
                                     scope: scope, file: file, line: line)
        return offsetBefore
    }

    private func scrollToConsentControl(
        _ control: UIView, in consent: ExplanationConsentViews, help: ParagraphHelpViewController, window: UIWindow,
        scope: String
    ) -> CGPoint {
        let scroll = consent.scroll
        let name = control.accessibilityIdentifier ?? "control"
        logConsentGeometry("before-scroll target=\(name)", scope: scope, help: help, consent: consent)
        window.layoutIfNeeded()
        help.view.layoutIfNeeded()
        scroll.layoutIfNeeded()
        let target = control.convert(control.bounds, to: scroll)
        let offsetBefore = scroll.contentOffset
        scroll.scrollRectToVisible(target, animated: false)
        let legacyVisible = scroll.bounds.insetBy(dx: -1, dy: -1).contains(target)
        logConsentGeometry("immediate legacyVisible=\(legacyVisible)", scope: scope, help: help, consent: consent)
        return offsetBefore
    }

    private func assertRevealedConsentControl(
        _ control: UIView, in consent: ExplanationConsentViews, help: ParagraphHelpViewController, window: UIWindow,
        offsetBefore: CGPoint, scope: String, file: StaticString, line: UInt
    ) {
        let scroll = consent.scroll
        let name = control.accessibilityIdentifier ?? "control"
        let resolvedFrame = control.convert(control.bounds, to: scroll)
        let viewport = scroll.bounds.inset(by: scroll.adjustedContentInset)
        let visible = viewport.insetBy(dx: -1, dy: -1).contains(resolvedFrame)
        logConsentGeometry("laid-out visible=\(visible)", scope: scope, help: help, consent: consent)
        XCTAssertTrue(visible, "\(scope): \(name) bounds=\(resolvedFrame) viewport=\(viewport)", file: file, line: line)

        let point = consentControlCenter(control, in: window)
        let hit = window.hitTest(point, with: nil)
        let reached = hit === control || hit?.isDescendant(of: control) == true
        if !visible || !reached {
            logConsentHit("center", control: control, windowPoint: point, hit: hit, in: consent, help: help,
                          window: window, offsetBefore: offsetBefore, scope: scope)
        }
        XCTAssertTrue(control.isUserInteractionEnabled, scope, file: file, line: line)
        if let control = control as? UIControl {
            XCTAssertTrue(control.isEnabled, scope, file: file, line: line)
        }
        XCTAssertTrue(reached, "\(scope): center at \(point) must reach \(name), hit \(describeConsentView(hit))",
                      file: file, line: line)
    }

    private func waitForPresentedConsentGeometry(
        _ control: UIView, in consent: ExplanationConsentViews, help: ParagraphHelpViewController, window: UIWindow,
        stage: String, offsetBefore: CGPoint? = nil, scope: String, until ready: @MainActor () -> Bool = { true }
    ) async throws {
        let presented = (help.navigationController as UIViewController?) ?? help
        let scroll = consent.scroll
        let initialOffset = offsetBefore ?? scroll.contentOffset
        let name = control.accessibilityIdentifier ?? "control"
        var previousGeometry: [CGRect]?
        do {
            try await waitForCapture("\(scope) \(stage) \(name)") {
                window.layoutIfNeeded()
                help.view.layoutIfNeeded()
                scroll.layoutIfNeeded()
                guard let container = presented.presentationController?.containerView,
                      control.window === window, container.window === window,
                      presented.transitionCoordinator == nil, help.transitionCoordinator == nil,
                      ready(),
                      !consentGeometryLayers(control, container: container, window: window)
                          .contains(where: { hasPendingConsentGeometry($0) }) else {
                    previousGeometry = nil
                    return false
                }
                if #available(iOS 17.4, *), scroll.isScrollAnimating {
                    previousGeometry = nil
                    return false
                }
                let geometry = [
                    window.bounds, container.convert(container.bounds, to: window),
                    control.convert(control.bounds, to: window), scroll.convert(scroll.bounds, to: window),
                    CGRect(origin: scroll.contentOffset, size: scroll.contentSize),
                    help.view.keyboardLayoutGuide.layoutFrame,
                ]
                // Sample again after UIKit has had a chance to commit a layout or scroll change.
                let stable = previousGeometry == geometry
                previousGeometry = geometry
                return stable
            }
        } catch {
            let point = control.window === window ? consentControlCenter(control, in: window) : nil
            let hit = point.flatMap { window.hitTest($0, with: nil) }
            logConsentHit("timeout \(stage)", control: control, windowPoint: point, hit: hit,
                          in: consent, help: help, window: window, offsetBefore: initialOffset, scope: scope)
            throw error
        }
    }

    private func consentGeometryLayers(_ control: UIView, container: UIView?, window: UIWindow) -> [CALayer] {
        var seen = Set<ObjectIdentifier>()
        var layers: [CALayer] = []
        let starts: [CALayer?] = [control.layer, container?.layer]
        for start in starts.compactMap({ $0 }) {
            var current: CALayer? = start
            while let layer = current, seen.insert(ObjectIdentifier(layer)).inserted {
                layers.append(layer)
                if layer === window.layer { break }
                current = layer.superlayer
            }
        }
        return layers
    }

    private func hasPendingConsentGeometry(_ layer: CALayer) -> Bool {
        let paths = ["bounds", "frame", "position", "transform", "sublayerTransform", "anchorPoint", "zPosition"]
        let geometryAnimation = layer.animationKeys()?.contains { key in
            let path = (layer.animation(forKey: key) as? CAPropertyAnimation)?.keyPath ?? key
            return paths.contains { path == $0 || path.hasPrefix($0 + ".") }
        } ?? false
        if geometryAnimation { return true }
        guard let presentation = layer.presentation() else { return false }
        return presentation.bounds != layer.bounds || presentation.position != layer.position
            || presentation.anchorPoint != layer.anchorPoint
            || !CATransform3DEqualToTransform(presentation.transform, layer.transform)
            || !CATransform3DEqualToTransform(presentation.sublayerTransform, layer.sublayerTransform)
    }

    private func consentControlCenter(_ control: UIView, in window: UIWindow) -> CGPoint {
        control.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), to: window)
    }

    private func describeConsentView(_ view: UIView?) -> String {
        guard let view else { return "nil" }
        return "\(type(of: view)) id=\(view.accessibilityIdentifier ?? "none")"
    }

    private func logConsentHit(
        _ stage: String, control: UIView, windowPoint: CGPoint?, hit: UIView?, in consent: ExplanationConsentViews,
        help: ParagraphHelpViewController, window: UIWindow, offsetBefore: CGPoint, scope: String
    ) {
        let presented = (help.navigationController as UIViewController?) ?? help
        let container = presented.presentationController?.containerView
        let modalPoint = windowPoint.flatMap { point in
            container.flatMap { $0.window === window ? $0.convert(point, from: window) : nil }
        }
        let coordinator = presented.transitionCoordinator ?? help.transitionCoordinator
        let transition = coordinator.map {
            "animated=\($0.isAnimated) interactive=\($0.isInteractive) progress=\($0.percentComplete) duration=\($0.transitionDuration)"
        } ?? "none"
        logConsentGeometry(stage, scope: scope, help: help, consent: consent)
        captureLog("[ConsentHit] \(stage) expected=\(describeConsentView(control)) hit=\(describeConsentView(hit)) "
            + "windowPoint=\(String(describing: windowPoint)) modalPoint=\(String(describing: modalPoint)) windowBounds=\(window.bounds) "
            + "key=\(window.isKeyWindow) containerBounds=\(String(describing: container?.bounds)) "
            + "transition=\(transition) offsetBefore=\(offsetBefore) offsetAfter=\(consent.scroll.contentOffset)")
        for layer in consentGeometryLayers(control, container: container, window: window) {
            let visible = layer.presentation()
            let owner = (layer.delegate as? UIView).map { describeConsentView($0) } ?? String(describing: type(of: layer))
            captureLog("[ConsentHit] layer=\(owner) keys=\(layer.animationKeys() ?? []) "
                + "modelFrame=\(layer.frame) modelBounds=\(layer.bounds) modelPosition=\(layer.position) modelTransform=\(layer.transform) "
                + "presentationFrame=\(String(describing: visible?.frame)) presentationBounds=\(String(describing: visible?.bounds)) "
                + "presentationPosition=\(String(describing: visible?.position)) presentationTransform=\(String(describing: visible?.transform))")
        }
    }

    private func logConsentGeometry(
        _ stage: String, scope: String, help: ParagraphHelpViewController, consent: ExplanationConsentViews
    ) {
        let scroll = consent.scroll
        let presented = (help.navigationController as UIViewController?) ?? help
        let sheet = presented.sheetPresentationController
        let selected = sheet?.selectedDetentIdentifier?.rawValue ?? "none"
        let detents = sheet?.detents.map { $0.identifier.rawValue } ?? []
        let animations = [help.view.layer, scroll.layer, consent.row.layer, consent.toggle.layer]
            .map { "\($0.animationKeys() ?? []) pending=\(hasPendingConsentGeometry($0))" }
        let ambiguous = [scroll, consent.row, consent.label, consent.toggle].map(\.hasAmbiguousLayout)
        let rect = consent.toggle.convert(consent.toggle.bounds, to: scroll)
        let label = consent.label.convert(consent.label.bounds, to: consent.row)
        let rowFrame = consent.row.convert(consent.row.bounds, to: scroll)
        let horizontal = consent.toggle.constraintsAffectingLayout(for: .horizontal).filter { $0.priority == .required }.count
        let vertical = consent.toggle.constraintsAffectingLayout(for: .vertical).filter { $0.priority == .required }.count
        var scrollAnimating = "unavailable"
        if #available(iOS 17.4, *) { scrollAnimating = String(scroll.isScrollAnimating) }
        let message = [
            "[ConsentGeometry] \(scope) \(stage) category=\(help.traitCollection.preferredContentSizeCategory.rawValue)",
            "width=\(help.view.bounds.width) presented=\(presented.presentingViewController != nil) detent=\(selected) detents=\(detents)",
            "frame=\(scroll.frame) bounds=\(scroll.bounds) size=\(scroll.contentSize) offset=\(scroll.contentOffset)",
            "inset=\(scroll.adjustedContentInset) keyboard=\(help.view.keyboardLayoutGuide.layoutFrame)",
            "row=\(rowFrame) label=\(label) switchFrame=\(consent.toggle.frame) switchInScroll=\(rect)",
            "ambiguous=\(ambiguous) requiredConstraints=[\(horizontal),\(vertical)]",
            "animationsEnabled=\(UIView.areAnimationsEnabled) reduceMotion=\(UIAccessibility.isReduceMotionEnabled)",
            "tracking=\(scroll.isTracking) dragging=\(scroll.isDragging) decelerating=\(scroll.isDecelerating) scrollAnimating=\(scrollAnimating)",
            "animations=\(animations)\n",
        ].joined(separator: " ")
        FileHandle.standardError.write(Data(message.utf8))
    }

    func testCompanionContrastAcrossSurfaces() {
        let palette = MargenTheme.Companion.self
        for (appearance, contrast) in [(UIUserInterfaceStyle.light, UIAccessibilityContrast.normal),
                                       (.dark, .normal), (.light, .high), (.dark, .high)] {
            let traits = UITraitCollection(traitsFrom: [UITraitCollection(userInterfaceStyle: appearance),
                                                       UITraitCollection(accessibilityContrast: contrast)])
            for (foreground, background) in [
                (palette.text, palette.canvas), (palette.muted, palette.canvas),
                (palette.text, palette.lilac), (palette.muted, palette.lilac),
                (palette.olive, palette.journal), (palette.ink, palette.marker),
                (palette.muted, palette.tabMaterial), (palette.text, palette.tabSelection),
                (palette.text, palette.surface), (palette.muted, palette.inset),
                (palette.text, palette.selection), (palette.muted, palette.selection),
                (palette.successText, palette.successFill), (palette.warningText, palette.warningFill),
                (palette.destructiveText, palette.errorFill), (palette.disabledText, palette.disabledFill),
                (palette.transportText, palette.transport), (palette.transportDetail, palette.transport),
                (palette.marker, palette.transport),
            ] {
                let fg = luminance(foreground.resolvedColor(with: traits))
                let bg = luminance(background.resolvedColor(with: traits))
                XCTAssertGreaterThanOrEqual((max(fg, bg) + 0.05) / (min(fg, bg) + 0.05), 4.5,
                                            "\(appearance.rawValue)/\(contrast.rawValue), \(foreground) on \(background)")
            }
        }
    }

    func testRasterFigureShowsNoVectorNoticeWhileDecoding() async throws {
        let document = UUID()
        defer { DocumentStorage.deleteImages(documentID: document) }
        let bitmap = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 24)).image { context in
            UIColor.orange.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 20, height: 24))
        }
        let bytes = try XCTUnwrap(bitmap.jpegData(compressionQuality: 0.9))
        let rasterPath = try DocumentStorage.storeImage(bytes, documentID: document, fileExtension: "jpg")
        let raster = StoredImageView(relativePath: rasterPath)
        let rasterNotice = try view("reader.figure.status", in: raster)
        XCTAssertTrue(rasterNotice.isHidden)
        try await waitForCapture("Local raster decoding") { raster.image != nil }
        XCTAssertTrue(rasterNotice.isHidden)

        let vector = StoredImageView(relativePath: "fixture.svg")
        let vectorNotice = try view("reader.figure.status", in: vector)
        XCTAssertFalse(vectorNotice.isHidden)
        XCTAssertEqual(vector.accessibilityLabel, "Figura vectorial del documento")
    }

    func testInicioKeepsImportAndLibraryAsDistinctActions() async throws {
        for hasDocuments in [false, true] {
            let container = try await store(populated: hasDocuments)
            let streak = try makeStreak()
            var opened: [String] = []
            let controller = UIStoryboard(name: "Inicio", bundle: nil).instantiateViewController(
                identifier: "HomeViewController"
            ) { coder in
                HomeViewController(
                    coder: coder, context: container.viewContext, importer: ImportCoordinator(), streak: streak,
                    onOpenLibrary: { opened.append("library") }, onOpenReader: { _ in opened.append("continue") },
                    onOpenRepaso: { opened.append("review") }, onOpenAccount: { opened.append("account") },
                    onImport: { opened.append("import") }
                )
            }
            try withWindow(root: controller, width: 320) { _ in
                let ids = [hasDocuments ? "Inicio.Biblioteca" : "Inicio.PrimeraLectura", "Inicio.Importar",
                           "Inicio.Repaso", "Inicio.Cuenta"] + (hasDocuments ? ["Inicio.Continuar"] : [])
                for id in ids {
                    let button = try XCTUnwrap(view(id, in: controller.view) as? UIButton)
                    XCTAssertFalse(button.isHidden)
                    button.sendActions(for: id == "Inicio.Cuenta" ? .primaryActionTriggered : .touchUpInside)
                }
                XCTAssertEqual(opened, ["library", "import", "review", "account"] + (hasDocuments ? ["continue"] : []))
            }
        }
    }

    func testCompanionReviewUsesSavedPositionForTheNextStep() async throws {
        let container = try await store(populated: true)
        let context = container.viewContext
        let documents = try context.fetch(NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument"))
        let book = try XCTUnwrap(documents.first { $0.resumableParagraphID != nil })
        let position = try XCTUnwrap(book.resumableParagraphID)
        for document in documents {
            document.lastParagraphID = nil
        }
        try context.save()

        let review = RepasoHomeViewController.instantiate(
            context: context, onOpenLibrary: {}, onOpenRepaso: { _ in }, onOpenReader: { _, _ in }
        )
        review.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        try withWindow(root: review, width: 320) { window in
            let column = try view("Repaso.Contenido", in: review.view)
            XCTAssertFalse(try view("Repaso.SinAvance", in: column).hasAmbiguousLayout)
            try book.savePosition(position)
            context.processPendingChanges()
            window.layoutIfNeeded()
            let opportunity = try view("Repaso.Avance", in: column)
            XCTAssertEqual(opportunity.bounds.width, column.bounds.width, accuracy: 1)
            XCTAssertFalse(opportunity.hasAmbiguousLayout)
            XCTAssertNotNil(try view("Repaso.Guardados", in: column))
        }
    }

    func testReviewHistoryClearsTheFloatingCapsuleAtTheEndOfTheScroll() async throws {
        let container = try await store(populated: true, compactTitles: true)
        let context = container.viewContext
        let documents = try context.fetch(NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument"))
        let book = try XCTUnwrap(documents.first { $0.resumableParagraphID != nil })
        let position = try XCTUnwrap(book.resumableParagraphID)
        for index in 0..<4 {
            let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: "ReviewSession", in: context))
            let attempt = ReviewSession(entity: entity, insertInto: context)
            attempt.id = UUID()
            attempt.document = book
            attempt.sectionIndex = 0
            attempt.sectionTitle = "Sección \(index + 1)"
            attempt.createdAt = Date(timeIntervalSince1970: Double(index))
            attempt.firstParagraphID = position
            attempt.lastParagraphID = position
            attempt.questionsData = try ReviewPayloadCodec.encodeQuestions([])
        }
        try context.save()
        for category in categories {
            let repaso = RepasoHomeViewController.instantiate(
                context: context, onOpenLibrary: {}, onOpenRepaso: { _ in }, onOpenReader: { _, _ in }
            )
            repaso.traitOverrides.preferredContentSizeCategory = category
            let tabs = makeTabs(home: UIViewController(), library: UIViewController(), repaso: repaso)
            tabs.selectedIndex = AppTab.repaso.index
            try withWindow(root: tabs, width: 320) { window in
                let scroll = try XCTUnwrap(view("Repaso.Desplazamiento", in: repaso.view) as? UIScrollView)
                let entries = descendants(of: scroll).filter { $0.accessibilityIdentifier == "Repaso.IntentoGuardado" }
                XCTAssertEqual(entries.count, 4)
                let last = try XCTUnwrap(entries.last)
                try assertReviewFooterVisible(last, in: scroll, tabs: tabs, window: window)
            }
        }
    }

    func testCaptureVisualHandoff() async throws {
        for hasDocuments in [false, true] {
            let container = try await store(populated: hasDocuments, compactTitles: true)
            let home = makeHome(container.viewContext, streak: try makeStreak(), storyboard: true)
            let library = makeLibrary(container.viewContext, storyboard: true)
            let tabs = makeTabs(home: home, library: library)
            try await withCaptureWindow(root: tabs) { window in
                for (style, appearance) in [(UIUserInterfaceStyle.light, "claro"), (.dark, "oscuro")] {
                    window.overrideUserInterfaceStyle = style
                    for (index, screen) in ["inicio", "biblioteca"].enumerated() {
                        tabs.selectedIndex = index
                        let state = hasDocuments ? "documentos" : "vacio"
                        try await capture("MargenVisual-\(screen)-\(appearance)-\(state)", window: window)

                        if hasDocuments && index == AppTab.inicio.index && style == .light {
                            let column = try view("Inicio.Contenido", in: home.view)
                            let scroll = try XCTUnwrap(column.superview as? UIScrollView)
                            let insets = scroll.adjustedContentInset
                            let bottom = max(-insets.top, scroll.contentSize.height - scroll.bounds.height + insets.bottom)
                            scroll.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
                            let streak = try view("Inicio.Racha", in: home.view)
                            let cardFrame = streak.convert(streak.bounds, to: scroll)
                            XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(cardFrame))
                            let tabTop = try tabContentBoundary(of: tabs, in: window)
                            let streakBottom = streak.convert(streak.bounds, to: window).maxY
                            XCTAssertGreaterThanOrEqual(tabTop - streakBottom, 39)
                            try await capture("MargenVisual-inicio-claro-racha", window: window)
                            scroll.setContentOffset(CGPoint(x: 0, y: -insets.top), animated: false)
                        }
                    }
                }
            }
        }
    }

    private func withWindow(
        root: UIViewController, width: CGFloat, _ body: (UIWindow) throws -> Void
    ) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        for _ in 0..<3 {
            window.setNeedsLayout()
            window.layoutIfNeeded()
            if let rootView = root.viewIfLoaded, rootView.window === window {
                rootView.setNeedsLayout()
                rootView.layoutIfNeeded()
            }
        }
        try body(window)
    }

    private func assertColumn(_ view: UIView, in root: UIView, width: CGFloat) {
        let frame = view.convert(view.bounds, to: root)
        let expected = min(600, width - 40)
        XCTAssertEqual(frame.width, expected, accuracy: 1)
        XCTAssertEqual(frame.midX, width / 2, accuracy: 1)
        XCTAssertFalse(view.hasAmbiguousLayout)
    }

    private func makeStreak() throws -> ReadingStreak {
        let suite = "MargenVisual-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let calendar = Calendar(identifier: .gregorian)
        let today = Date()
        let streak = ReadingStreak(defaults: defaults, calendar: calendar, now: { today })
        for offset in [-24, -19, -10, -5, -1, 0] {
            if let day = calendar.date(byAdding: .day, value: offset, to: today) {
                streak.recordOpen(on: day)
            }
        }
        return streak
    }

    private func store(populated: Bool, compactTitles: Bool = false) async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        guard populated else { return container }

        let context = container.viewContext
        let examples: [(String, ReadingFormat, ImportState)] = [
            (compactTitles ? "Islas de calor en Lima" : "Un documento con un título largo para comprobar cómo fluye el texto con accesibilidad", .epub, .ready),
            ("Cuaderno de campo", .pdf, .ready),
            ("Apuntes sobre el agua", .txt, .ready),
            ("Mapa de lecturas", .epub, .partial),
            ("Crónicas de la costa", .epub, .ready),
        ]
        let documentEntity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: "ReadingDocument", in: context))
        let paragraphEntity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: "ReadingParagraph", in: context))
        for (index, example) in examples.enumerated() {
            let (title, format, state) = example
            let document = ReadingDocument(entity: documentEntity, insertInto: context)
            document.id = UUID()
            document.title = title
            document.importedAt = Date(timeIntervalSince1970: Double(100 - index))
            document.originalText = "Texto de prueba."
            document.formatRaw = format.rawValue
            document.importStateRaw = state.rawValue
            if index == 0 {
                let paragraph = ReadingParagraph(entity: paragraphEntity, insertInto: context)
                paragraph.id = UUID()
                paragraph.position = 0
                paragraph.sectionIndex = 0
                paragraph.orderInSection = 0
                paragraph.sectionTitle = "Introducción"
                paragraph.kindRaw = ParagraphKind.body.rawValue
                paragraph.text = document.originalText
                paragraph.document = document
                document.paragraphCount = 1
                document.lastOpenedAt = document.importedAt
                document.lastParagraphID = paragraph.id
            }
        }
        try context.save()
        return container
    }
}

@MainActor
private func makeTabs(
    home: UIViewController, library: UIViewController, repaso: UIViewController? = nil
) -> MargenTabBarController {
    let thirdTab = repaso ?? UIViewController()
    if repaso == nil { thirdTab.view.backgroundColor = .systemBackground }
    let tabs = MargenTabBarController()
    tabs.viewControllers = [home, library, thirdTab].enumerated().map { index, root in
        let navigation = UINavigationController(rootViewController: root)
        let tab = AppTab.allCases[index]
        navigation.setNavigationBarHidden(true, animated: false)
        navigation.tabBarItem = tab.makeTabBarItem()
        return navigation
    }
    return tabs
}

@MainActor
private func makeHome(
    _ context: NSManagedObjectContext, streak: ReadingStreak, storyboard: Bool,
    onOpenAccount: (() -> Void)? = nil
) -> HomeViewController {
    if storyboard {
        return UIStoryboard(name: "Inicio", bundle: nil).instantiateViewController(identifier: "HomeViewController") { coder in
            HomeViewController(coder: coder, context: context, importer: ImportCoordinator(), streak: streak,
                               onOpenLibrary: {}, onOpenReader: { _ in }, onOpenRepaso: {},
                               onOpenAccount: onOpenAccount)
        }
    }
    return HomeViewController(context: context, importer: ImportCoordinator(), streak: streak,
                              onOpenLibrary: {}, onOpenReader: { _ in }, onOpenRepaso: {},
                              onOpenAccount: onOpenAccount)
}

@MainActor
private func makeLibrary(_ context: NSManagedObjectContext, storyboard: Bool) -> LibraryViewController {
    let client = ReaderAPI(configuredURL: nil, token: nil)
    if storyboard {
        return UIStoryboard(name: "Biblioteca", bundle: nil).instantiateViewController(identifier: "LibraryViewController") { coder in
            LibraryViewController(coder: coder, context: context, importer: ImportCoordinator(), client: client, onOpenReader: { _ in })
        }
    }
    return LibraryViewController(context: context, importer: ImportCoordinator(), client: client, onOpenReader: { _ in })
}

@MainActor
private func view(_ id: String, in root: UIView) throws -> UIView {
    try XCTUnwrap(findSubview(in: root) { $0.accessibilityIdentifier == id }, "Missing \(id)")
}

@MainActor
final class IntegratedOfflineCaptureTests: XCTestCase {
    private let client = ReaderAPI(configuredURL: nil, token: nil)

    func testCaptureLaunchHomeLibraryAndAccount() async {
        await runGroup("launch-home-library-account") {
            let opening = UIViewController()
            opening.view = LaunchOverlayView(frame: .zero)
            let logo = try XCTUnwrap(view("Margen.MargiArtwork", in: opening.view) as? UIImageView)
            XCTAssertNotNil(logo.image)
            try await self.capture("MargenOffline-apertura-componente", root: opening)
            try await self.capture("MargenOffline-apertura-oscuro", root: opening, style: .dark)

            try await self.withLibrary([.txt, .pdf, .epub]) { context, defaults, books, scratch in
                var requestedAccount = false
                let home = makeHome(context, streak: ReadingStreak(defaults: defaults), storyboard: true) {
                    requestedAccount = true
                }
                let library = makeLibrary(context, storyboard: true)
                let tabs = makeTabs(home: home, library: library)

                try await withCaptureWindow(root: tabs) { window in
                    try await self.capture("MargenOffline-inicio-biblioteca-predeterminada", window: window)
                    let button = try XCTUnwrap(view("Inicio.Cuenta", in: home.view) as? UIButton)
                    XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
                    XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
                    let icon = try XCTUnwrap(view("Inicio.Cuenta.Icono", in: button) as? UIImageView)
                    XCTAssertNotNil(icon.image)
                    XCTAssertFalse(icon.bounds.isEmpty)
                    XCTAssertTrue(button.bounds.contains(icon.frame))
                    button.sendActions(for: .primaryActionTriggered)
                    XCTAssertTrue(requestedAccount)

                    let auth = SupabaseAuthController(configuration: nil)
                    let analytics = AnalyticsService(
                        auth: auth, consent: AnalyticsConsentStore(defaults: defaults),
                        outbox: AnalyticsOutbox(fileURL: scratch.appendingPathComponent("outbox.json")),
                        defaults: defaults
                    )
                    let account = UINavigationController(
                        rootViewController: AccountViewController.instantiate(auth: auth, analytics: analytics)
                    )
                    account.modalPresentationStyle = .pageSheet
                    tabs.present(account, animated: false)
                    var captureError: Error?
                    do {
                        try await waitForCapture("Account presentation") {
                            account.viewIfLoaded?.window === window && !account.isBeingPresented
                        }
                        try await self.capture("MargenOffline-cuenta-sin-configurar", window: window)
                        window.overrideUserInterfaceStyle = .dark
                        try await self.capture("MargenOffline-cuenta-oscuro", window: window)
                        window.overrideUserInterfaceStyle = .light
                    } catch {
                        captureError = error
                    }
                    if captureError == nil {
                        let close = try XCTUnwrap(account.topViewController?.navigationItem.rightBarButtonItem)
                        let action = try XCTUnwrap(close.action)
                        let target = try XCTUnwrap(close.target)
                        XCTAssertTrue(UIApplication.shared.sendAction(action, to: target, from: close, for: nil))
                    } else if account.presentingViewController != nil {
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            account.dismiss(animated: false) { continuation.resume() }
                        }
                    }
                    try await waitForCapture("Account dismissal") {
                        tabs.presentedViewController == nil && account.viewIfLoaded?.window == nil
                    }
                    if let captureError { throw captureError }

                    tabs.selectedIndex = AppTab.biblioteca.index
                    try await waitForCapture("Biblioteca selected and mounted") {
                        let stack = tabs.selectedViewController as? UINavigationController
                        return stack?.visibleViewController === library && library.viewIfLoaded?.window === window
                    }
                    let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                    let verifyLibrary: @MainActor () throws -> Void = {
                        let stack = tabs.selectedViewController as? UINavigationController
                        guard tabs.presentedViewController == nil, stack?.presentedViewController == nil,
                              stack?.visibleViewController === library, table.window === window,
                              !table.visibleCells.isEmpty else {
                            throw CaptureError.notReady("Biblioteca mounted with the bundled documents")
                        }
                        let origin = table.contentOffset
                        defer {
                            table.setContentOffset(origin, animated: false)
                            window.layoutIfNeeded()
                        }
                        var discovered = Set<String>()
                        for row in 0..<table.numberOfRows(inSection: 0) {
                            let index = IndexPath(row: row, section: 0)
                            table.scrollToRow(at: index, at: .middle, animated: false)
                            window.layoutIfNeeded()
                            let cell = try XCTUnwrap(table.cellForRow(at: index))
                            discovered.formUnion(books.values.compactMap { book in
                                findSubview(in: cell) { ($0 as? UILabel)?.text == book.title } != nil
                                    ? book.title : nil
                            })
                        }
                        XCTAssertEqual(discovered, Set(books.values.map(\.title)))
                    }
                    try await self.capture("MargenOffline-biblioteca-epub-pdf-txt", window: window, validate: verifyLibrary)
                }
            }
        }
    }

    func testCaptureCompanionPhaseOne() async {
        await runGroup("v6-companion") {
            try await self.withLibrary([.epub, .pdf, .txt]) { context, defaults, books, _ in
                let book = try XCTUnwrap(books[.epub])
                let session = try self.savedRepasoFixture(book: book, context: context)
                try book.savePosition(session.lastParagraphID)
                book.lastOpenedAt = Date()
                try context.save()

                let streak = ReadingStreak(defaults: defaults)
                let today = Date()
                for offset in [-2, -1, 0] {
                    if let day = Calendar.current.date(byAdding: .day, value: offset, to: today) {
                        streak.recordOpen(on: day)
                    }
                }
                streak.dismissCelebration()
                let home = makeHome(context, streak: streak, storyboard: true, onOpenAccount: {})
                let library = makeLibrary(context, storyboard: true)
                let repaso = RepasoHomeViewController.instantiate(
                    context: context, onOpenLibrary: {}, onOpenRepaso: { _ in }, onOpenReader: { _, _ in }
                )
                let tabs = makeTabs(home: home, library: library, repaso: repaso)
                try await withCaptureWindow(root: tabs) { window in
                    for (style, appearance) in [(UIUserInterfaceStyle.light, "claro"), (.dark, "oscuro")] {
                        window.overrideUserInterfaceStyle = style
                        tabs.selectedIndex = AppTab.inicio.index
                        try await waitForCapture("Real EPUB cover in Inicio") {
                            guard let card = findSubview(in: home.view, matching: {
                                $0.accessibilityIdentifier == "Inicio.Continuar"
                            }),
                            let cover = findSubview(in: card, matching: { $0 is CompanionDocumentArtworkView })
                                as? CompanionDocumentArtworkView else { return false }
                            return cover.hasPreview
                        }
                        try await self.capture("MargenOffline-v6-inicio-\(appearance)", window: window) {
                            let account = try view("Inicio.Cuenta", in: home.view)
                            guard !account.isHidden, account.window === window else {
                                throw CaptureError.notReady("Cuenta in the phase-one Inicio fixture")
                            }
                        }

                        tabs.selectedIndex = AppTab.biblioteca.index
                        let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                        try await waitForCapture("Real EPUB and PDF previews plus the TXT jacket") {
                            let artwork = table.visibleCells.flatMap { cell in
                                descendants(of: cell).compactMap { $0 as? CompanionDocumentArtworkView }
                            }
                            return artwork.count == books.count && artwork.filter { $0.hasPreview }.count == 2
                        }
                        try await self.capture("MargenOffline-v6-biblioteca-\(appearance)", window: window) {
                            let title = try XCTUnwrap(books[.txt]?.title)
                            let jacket = try XCTUnwrap(descendants(of: table).compactMap { $0 as? UILabel }.first {
                                $0.accessibilityIdentifier == "Companion.TítuloCubierta" && $0.text == title
                            })
                            XCTAssertEqual(jacket.superview?.isHidden, false)
                            XCTAssertGreaterThan(jacket.bounds.height, jacket.font.lineHeight)
                        }

                        tabs.selectedIndex = AppTab.repaso.index
                        try await waitForCapture("Repaso opportunity and saved attempts") {
                            findSubview(in: repaso.view) { $0.accessibilityIdentifier == "Repaso.Avance" } != nil
                                && findSubview(in: repaso.view) { $0.accessibilityIdentifier == "Repaso.Guardados" } != nil
                        }
                        try await self.capture("MargenOffline-v6-repaso-\(appearance)", window: window)
                        let scroll = try XCTUnwrap(view("Repaso.Desplazamiento", in: repaso.view) as? UIScrollView)
                        let last = try view("Repaso.IntentoGuardado", in: scroll)
                        try assertReviewFooterVisible(last, in: scroll, tabs: tabs, window: window)
                        try await self.capture("MargenOffline-v61-repaso-final-\(appearance)", window: window)
                        scroll.setContentOffset(.zero, animated: false)
                    }
                    window.overrideUserInterfaceStyle = .light
                    tabs.selectedIndex = AppTab.inicio.index
                    home.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                    try await self.capture("MargenOffline-v6-inicio-texto-grande", window: window)
                    let column = try view("Inicio.Contenido", in: home.view)
                    let scroll = try XCTUnwrap(column.superview as? UIScrollView)
                    let inset = scroll.adjustedContentInset
                    let end = scroll.contentSize.height - scroll.bounds.height + inset.bottom
                    XCTAssertGreaterThan(end, -inset.top)
                    scroll.setContentOffset(CGPoint(x: 0, y: max(-inset.top, end)), animated: false)
                    try await self.capture("MargenOffline-v62-inicio-final-texto-grande", window: window) {
                        let tabTop = try tabContentBoundary(of: tabs, in: window)
                        for id in ["Inicio.Repaso", "Inicio.Importar"] {
                            let control = try view(id, in: scroll)
                            let frame = control.convert(control.bounds, to: scroll)
                            scroll.scrollRectToVisible(frame.insetBy(dx: 0, dy: -12), animated: false)
                            window.layoutIfNeeded()
                            XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(frame), id)
                            XCTAssertGreaterThanOrEqual(frame.height, 44, id)
                            XCTAssertLessThanOrEqual(control.convert(control.bounds, to: window).maxY, tabTop, id)
                        }
                    }
                    window.overrideUserInterfaceStyle = .dark
                    home.traitOverrides.accessibilityContrast = .high
                    home.traitOverrides.preferredContentSizeCategory = .accessibilityMedium
                    scroll.setContentOffset(.zero, animated: false)
                    try await self.capture("MargenOffline-v8-2-inicio-oscuro-contraste-fixture", window: window) {
                        let account = try view("Inicio.Cuenta", in: home.view)
                        XCTAssertEqual(account.traitCollection.accessibilityContrast, .high)
                        XCTAssertEqual(account.traitCollection.preferredContentSizeCategory, .accessibilityMedium)
                        XCTAssertGreaterThanOrEqual(account.bounds.width, 44)
                        XCTAssertGreaterThanOrEqual(account.bounds.height, 44)
                    }
                }
            }
        }
    }

    func testCaptureCraftedExperience() async {
        await runGroup("v83-native-crafted-experience") {
            try await self.withLibrary([.epub, .pdf, .txt]) { context, defaults, books, _ in
                let book = try XCTUnwrap(books[.epub])
                let session = try self.savedRepasoFixture(book: book, context: context)
                try book.savePosition(session.lastParagraphID)
                book.lastOpenedAt = .now
                try context.save()
                let streak = ReadingStreak(defaults: defaults)
                streak.recordOpen()
                let home = makeHome(context, streak: streak, storyboard: true, onOpenAccount: {})
                let library = makeLibrary(context, storyboard: true)
                let repaso = RepasoHomeViewController.instantiate(
                    context: context, onOpenLibrary: {}, onOpenRepaso: { _ in }, onOpenReader: { _, _ in }
                )
                let tabs = makeTabs(home: home, library: library, repaso: repaso)

                try await withCaptureWindow(root: tabs) { window in
                    for (style, suffix) in [(UIUserInterfaceStyle.light, "claro"), (.dark, "oscuro")] {
                        window.overrideUserInterfaceStyle = style
                        tabs.selectedIndex = AppTab.inicio.index
                        try await waitForCapture("Umbral cálido with its cover and static pose") {
                            let artwork = findSubview(in: home.view) { $0 is CompanionDocumentArtworkView }
                                as? CompanionDocumentArtworkView
                            let margi = findSubview(in: home.view) { $0.accessibilityIdentifier == "Inicio.Margi" }
                                as? MargiView
                            return artwork?.hasPreview == true && margi?.activeGesture == nil
                        }
                        let scroll = try XCTUnwrap(view("Inicio.Contenido", in: home.view).superview as? UIScrollView)
                        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: false)
                        try await self.capture("MargenOffline-v8-3-umbral-\(suffix)", window: window)

                        let history = try XCTUnwrap(view("Inicio.Historial", in: home.view) as? UIButton)
                        history.sendActions(for: .primaryActionTriggered)
                        window.layoutIfNeeded()
                        let calendar = try view("Inicio.Calendario", in: home.view)
                        scroll.scrollRectToVisible(calendar.convert(calendar.bounds, to: scroll).insetBy(dx: 0, dy: -12), animated: false)
                        try await self.capture("MargenOffline-v8-3-historial-\(suffix)", window: window)
                        history.sendActions(for: .primaryActionTriggered)

                        tabs.selectedIndex = AppTab.biblioteca.index
                        let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                        try await waitForCapture("Actual books are mounted in Biblioteca") {
                            !table.visibleCells.isEmpty
                        }
                        if table.numberOfRows(inSection: 0) > 1 {
                            table.scrollToRow(at: IndexPath(row: 1, section: 0), at: .bottom, animated: false)
                        }
                        try await self.capture("MargenOffline-v8-3-estante-\(suffix)", window: window)

                        tabs.selectedIndex = AppTab.repaso.index
                        try await waitForCapture("Mi repaso visible for Signature") { repaso.viewIfLoaded?.window === window }
                        try await self.capture("MargenOffline-v8-3-navegacion-\(suffix)", window: window)
                    }
                }

                for (style, suffix) in [(UIUserInterfaceStyle.light, "claro"), (.dark, "oscuro")] {
                    let folio = ReaderFolioViewController(document: book, onFollowChange: { _ in })
                    var state = ReaderBottomBarState.hidden
                    state.player = .init(
                        speed: 1, speedOptions: [0.75, 1, 1.25], elapsed: 6, remaining: nil,
                        isLoading: false, isPlaying: style == .light, isFinished: false,
                        canSkipBack: false, canSkipForward: false, onSpeed: { _ in },
                        onSkipBack: {}, onPlayPause: {}, onSkipForward: {}, onStop: {},
                        supportsSeeking: false, sourceLabel: "Voz del iPhone", isNarrating: true
                    )
                    folio.configure(state: state, section: nil, followsNarration: style == .light)
                    try await self.capture("MargenOffline-v8-3-folio-\(suffix)",
                                           root: UINavigationController(rootViewController: folio), style: style)
                }
            }
        }
    }

    func testCaptureReaderModes() async {
        await runGroup("reader-modes") {
            try await self.withLibrary([.txt]) { context, defaults, books, _ in
                let book = try XCTUnwrap(books[.txt])
                let excerpt = try self.readingExcerpt(from: book, in: context)
                let fixtureText = "Este párrafo de prueba conserva el texto original del documento mientras se verifica la lectura con desplazamiento y las acciones del fragmento."
                let paragraphRequest = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
                paragraphRequest.predicate = NSPredicate(format: "document == %@", book)
                let allParagraphs = try context.fetch(paragraphRequest)
                for paragraph in allParagraphs where paragraph.id != excerpt.id {
                    context.delete(paragraph)
                }
                excerpt.position = 0
                excerpt.sectionIndex = 0
                excerpt.orderInSection = 0
                excerpt.text = fixtureText
                book.originalText = fixtureText
                book.paragraphCount = 1
                book.lastParagraphID = excerpt.id
                try context.save()
                var tabsReference: MargenTabBarController?
                let home = UIStoryboard(name: "Inicio", bundle: nil).instantiateViewController(identifier: "HomeViewController") { coder in
                    HomeViewController(coder: coder, context: context, importer: ImportCoordinator(),
                                       streak: ReadingStreak(defaults: defaults), onOpenLibrary: {},
                                       onOpenReader: { documentID in
                        guard let navigation = tabsReference?.viewControllers?.first as? UINavigationController else { return }
                        let reader = ReaderViewController.instantiate(documentID: documentID, client: self.client)
                        reader.hidesBottomBarWhenPushed = true
                        navigation.setNavigationBarHidden(false, animated: false)
                        navigation.pushViewController(reader, animated: false)
                    }, onOpenRepaso: {})
                }
                let library = makeLibrary(context, storyboard: true)
                let repaso = RepasoHomeViewController.instantiate(context: context, onOpenLibrary: {}, onOpenRepaso: { _ in },
                                                      onOpenReader: { _, _ in })
                let tabs = makeTabs(home: home, library: library, repaso: repaso)
                tabsReference = tabs
                try await self.withReaderState(in: context) {
                    try await withCaptureWindow(root: tabs) { window in
                        let navigation = try XCTUnwrap(tabs.viewControllers?.first as? UINavigationController)
                        try await waitForCapture("Home resumes the fixture book") {
                            findSubview(in: home.view) { $0.accessibilityIdentifier == "Inicio.Continuar" }?.isHidden == false
                        }
                        let continueButton = try XCTUnwrap(findSubview(in: home.view) {
                            $0.accessibilityIdentifier == "Inicio.Continuar"
                        } as? UIButton)
                        continueButton.sendActions(for: .touchUpInside)
                        try await waitForCapture("Home routes to the reader") {
                            navigation.topViewController is ReaderViewController
                        }
                        let reader = try XCTUnwrap(navigation.topViewController as? ReaderViewController)
                        try await waitForCapture("Main route reader transition completes") {
                            navigation.transitionCoordinator == nil && reader.viewIfLoaded?.window === window
                        }
                        let verifyNavigation: @MainActor () throws -> Void = {
                            guard navigation.navigationBar.backItem === home.navigationItem else {
                                throw CaptureError.notReady("Reader shows native Back")
                            }
                            try self.verifyReaderTitle(book.title, reader: reader, window: window)
                        }
                        let table = try XCTUnwrap(findSubview(in: reader.view) { $0 is UITableView } as? UITableView)
                        try await waitForCapture("Reader text visible before scroll capture") {
                            table.layoutIfNeeded()
                            return table.visibleCells.compactMap { $0 as? ReaderBlockCell }.contains { cell in
                                guard let text = cell.content.readingTextView, text.hasText,
                                      text.bounds.width > 0, text.bounds.height > 0 else { return false }
                                return text.convert(text.bounds, to: table).intersects(table.bounds)
                            }
                        }
                        let bodyCell = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }
                            .first { $0.content.kind == .body && $0.content.block?.paragraphID == excerpt.id })
                        let textView = try XCTUnwrap(bodyCell.content.readingTextView)
                        XCTAssertEqual(textView.text, bodyCell.content.block?.text)
                        let textRect = textView.convert(textView.bounds, to: table)
                            .intersection(table.bounds)
                        XCTAssertGreaterThan(textRect.width, 0)
                        XCTAssertGreaterThan(textRect.height, 0,
                                             "The saved body paragraph must intersect the reader viewport")
                        await waitForStableReaderViewport(table: table, textView: textView, window: window)
                        let firstScroll = try await capturePNG(
                            named: "MargenOffline-lector-scroll", in: window, validate: verifyNavigation
                        )
                        try assertReaderPixels(firstScroll.png, textView: textView, in: window, viewport: table)
                        self.attachCapture(firstScroll, named: "MargenOffline-lector-scroll")
                        let cell = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }
                            .first { $0.content.kind == .body && $0.content.onSelect != nil })
                        cell.content.onSelect?()
                        try await self.capture("MargenOffline-lector-acciones-fragmento", window: window) {
                            try verifyNavigation()
                            let actions = try XCTUnwrap(findSubview(in: reader.view) { $0 is ReaderSelectedActionsRow })
                            XCTAssertFalse(actions.isHidden)
                            for label in ["Escuchar este fragmento", "Entender este fragmento"] {
                                let button = try XCTUnwrap(findSubview(in: actions) { $0.accessibilityLabel == label })
                                XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
                                XCTAssertTrue(button.window === window)
                            }
                        }

                        let visibleBlock = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }
                            .first { $0.content.kind == .body && $0.content.onSelectParagraph != nil })
                        let anchorBeforeSelection = book.lastParagraphID
                        let offsetBeforeSelection = table.contentOffset
                        visibleBlock.content.onSelectParagraph?()
                        try await self.capture("MargenOffline-v8-lector-parrafo-explicito-fixture", window: window) {
                            let actions = try view("reader.textSelection.actions", in: reader.view)
                            XCTAssertFalse(actions.isHidden)
                            XCTAssertNotNil(findSubview(in: actions) { $0.accessibilityLabel == "Escuchar" })
                            XCTAssertEqual(book.lastParagraphID, anchorBeforeSelection)
                            XCTAssertEqual(table.contentOffset.y, offsetBeforeSelection.y, accuracy: 1)
                        }

                        let modeButton = try XCTUnwrap(reader.navigationItem.rightBarButtonItems?.first)
                        XCTAssertEqual(modeButton.accessibilityLabel, "Cambiar a lectura paginada")
                        let target = try XCTUnwrap(modeButton.target)
                        _ = target.perform(try XCTUnwrap(modeButton.action), with: nil)
                        XCTAssertEqual(reader.navigationItem.rightBarButtonItems?.first?.accessibilityLabel,
                                       "Cambiar a lectura con scroll")
                        try await self.capture("MargenOffline-lector-paginas", window: window, validate: verifyNavigation)
                        window.overrideUserInterfaceStyle = .dark
                        try await self.capture("MargenOffline-lector-paginas-oscuro", window: window, validate: verifyNavigation)
                        XCTAssertTrue(navigation.popViewController(animated: false) === reader)
                        XCTAssertTrue(navigation.visibleViewController === home)
                        XCTAssertEqual(tabs.selectedIndex, AppTab.inicio.index)
                    }
                }
                tabsReference = nil
            }
        }
    }

    func testCaptureV52ReaderAndTabStates() async {
        await runGroup("v52-reader-and-tabs") {
            try await self.withLibrary([.epub]) { context, defaults, books, _ in
                let book = try XCTUnwrap(books[.epub])
                let excerpt = try self.readingExcerpt(from: book, in: context)
                let home = makeHome(context, streak: ReadingStreak(defaults: defaults), storyboard: true)
                let library = makeLibrary(context, storyboard: true)
                let repaso = RepasoHomeViewController.instantiate(context: context, onOpenLibrary: {}, onOpenRepaso: { _ in },
                                                     onOpenReader: { _, _ in })
                let tabs = makeTabs(home: home, library: library, repaso: repaso)
                try await self.withReaderState(in: context) {
                    try await withCaptureWindow(root: tabs) { window in
                        tabs.selectedIndex = AppTab.biblioteca.index
                        try await self.capture("MargenOffline-v8-2-navegacion-claro", window: window) {
                            XCTAssertEqual(tabs.tabBar.selectedItem?.title, AppTab.biblioteca.title)
                            XCTAssertEqual(tabs.viewControllers?.count, 3)
                        }
                        window.overrideUserInterfaceStyle = .dark
                        tabs.traitOverrides.accessibilityContrast = .high
                        try await self.capture("MargenOffline-v8-2-navegacion-oscuro-contraste", window: window) {
                            XCTAssertEqual(tabs.tabBar.selectedItem?.title, AppTab.biblioteca.title)
                            XCTAssertEqual(tabs.tabBar.traitCollection.accessibilityContrast, .high)
                            if #available(iOS 26.0, *) {
                                XCTAssertNil(findSubview(in: tabs.tabBar) { $0.accessibilityIdentifier == "Margen.TabCapsule" })
                            } else {
                                let material = try XCTUnwrap(view("Margen.TabCapsule", in: tabs.tabBar) as? UIVisualEffectView)
                                XCTAssertNil(material.effect)
                            }
                        }
                        tabs.traitOverrides.accessibilityContrast = .normal
                        tabs.selectedIndex = AppTab.repaso.index
                        window.overrideUserInterfaceStyle = .dark
                        try await self.capture("MargenOffline-navegacion-repaso-oscuro", window: window) {
                            let nav = tabs.selectedViewController as? UINavigationController
                            XCTAssertTrue(nav?.visibleViewController === repaso)
                            XCTAssertEqual(tabs.tabBar.selectedItem?.title, "Repaso")
                        }
                        tabs.selectedIndex = AppTab.biblioteca.index
                        let fixtureReduceTransparency: Bool?
                        if #available(iOS 26.0, *) {
                            fixtureReduceTransparency = nil
                        } else {
                            tabs.updateCapsuleMaterial(reduceTransparency: true)
                            fixtureReduceTransparency = true
                        }
                        try await self.capture(
                            "MargenOffline-navegacion-opaca", window: window, traitSource: tabs.tabBar,
                            fixtureReduceTransparency: fixtureReduceTransparency
                        ) {
                            if #available(iOS 26.0, *) {
                                XCTAssertNil(findSubview(in: tabs.tabBar) { $0.accessibilityIdentifier == "Margen.TabCapsule" })
                                captureLog("Native tab material follows system Reduce Transparency: \(UIAccessibility.isReduceTransparencyEnabled)")
                            } else {
                                let material = try XCTUnwrap(view("Margen.TabCapsule", in: tabs.tabBar) as? UIVisualEffectView)
                                XCTAssertNil(material.effect)
                            }
                            XCTAssertEqual(tabs.tabBar.selectedItem?.title, "Biblioteca")
                        }
                        tabs.selectedIndex = AppTab.inicio.index
                        home.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                        tabs.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                        try await self.capture("MargenOffline-navegacion-dynamic-type", window: window) {
                            XCTAssertEqual(tabs.tabBar.selectedItem?.title, "Inicio")
                        }
                        tabs.traitOverrides.preferredContentSizeCategory = .large
                        home.traitOverrides.preferredContentSizeCategory = .large
                        window.overrideUserInterfaceStyle = .light

                        tabs.selectedIndex = AppTab.biblioteca.index
                        let nav = try XCTUnwrap(tabs.selectedViewController as? UINavigationController)
                        nav.setNavigationBarHidden(false, animated: false)
                        UserDefaults.standard.set("sepia", forKey: "readerTheme")
                        let reader = ReaderViewController.instantiate(documentID: book.id, initialParagraphID: excerpt.id, client: self.client)
                        nav.pushViewController(reader, animated: false)
                        try await self.capture("MargenOffline-lector-sepia", window: window) {
                            try self.verifyReaderTitle(book.title, reader: reader, window: window)
                            var settings = ReaderSettings()
                            settings.theme = .sepia
                            XCTAssertEqual(reader.view.backgroundColor, settings.backgroundOverride)
                            let tools = try XCTUnwrap(reader.navigationItem.rightBarButtonItems?.last?.menu)
                            XCTAssertEqual(tools.children.count, 3)
                        }

                        let table = try XCTUnwrap(findSubview(in: reader.view) { $0 is UITableView } as? UITableView)
                        let cell = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }
                            .first { $0.content.kind == .body && $0.content.block != nil })
                        let text = try XCTUnwrap(findSubview(in: cell.content) { $0 is BlockTextView } as? BlockTextView)
                        let paragraph = try XCTUnwrap(cell.content.block)
                        let range = NSRange(location: 0, length: min(30, paragraph.text.utf16.count))
                        text.selectedRange = range
                        cell.content.textViewDidChangeSelection(text)
                        try await self.capture("MargenOffline-lector-seleccion-contextual", window: window) {
                            try self.verifyReaderTitle(book.title, reader: reader, window: window)
                            let actions = try view("reader.textSelection.actions", in: reader.view)
                            XCTAssertFalse(actions.isHidden)
                            XCTAssertEqual(text.selectedRange, range)
                            let more = try XCTUnwrap(findSubview(in: actions) {
                                $0.accessibilityLabel == "Más acciones para la selección"
                            } as? UIButton)
                            XCTAssertEqual(more.menu?.children.map(\.title), ["Buscar en el libro", "Copiar", "Compartir"])
                        }

                        let bottom = try XCTUnwrap(findSubview(in: reader.view) { $0 is ReaderBottomBarView } as? ReaderBottomBarView)
                        text.selectedRange = NSRange(location: 0, length: 0)
                        cell.content.textViewDidChangeSelection(text)
                        try await self.capturePlayerFixtures(bottom: bottom, window: window) {
                            try self.verifyReaderTitle(book.title, reader: reader, window: window)
                        }
                        XCTAssertTrue(nav.popViewController(animated: false) === reader)

                        UserDefaults.standard.set(true, forKey: "readerLineGuide")
                        for (theme, suffix, style) in [
                            (ReaderSettings.Theme.sepia, "sepia", UIUserInterfaceStyle.light),
                            (.light, "claro", .light),
                            (.dark, "oscuro", .dark),
                        ] {
                            UserDefaults.standard.set(theme.rawValue, forKey: "readerTheme")
                            window.overrideUserInterfaceStyle = style
                            let guided = ReaderViewController.instantiate(
                                documentID: book.id, initialParagraphID: excerpt.id, client: self.client
                            )
                            nav.pushViewController(guided, animated: false)
                            try await self.capture("MargenOffline-lector-guia-linea-\(suffix)", window: window) {
                                try self.verifyReaderTitle(book.title, reader: guided, window: window)
                                let handle = try XCTUnwrap(findSubview(in: guided.view) {
                                    $0 is LineGuideHandleView
                                } as? LineGuideHandleView)
                                XCTAssertFalse(handle.isHidden)
                                XCTAssertTrue(handle.accessibilityTraits.contains(.adjustable))
                                XCTAssertNotNil(handle.controller?.highlightedLine)
                                XCTAssertEqual(guided.view.overrideUserInterfaceStyle, style)
                            }
                            XCTAssertTrue(nav.popViewController(animated: false) === guided)
                        }
                    }
                }
            }
        }
    }

    private func verifyReaderTitle(_ title: String, reader: ReaderViewController, window: UIWindow) throws {
        guard let navigation = reader.navigationController,
              navigation.visibleViewController === reader,
              !navigation.isNavigationBarHidden,
              reader.navigationItem.title == title else {
            throw CaptureError.notReady("Reader navigation shows the document title")
        }
        let bar = navigation.navigationBar
        let visibleTitle = descendants(of: bar).compactMap { $0 as? UILabel }.contains { label in
            guard label.text == title, label.window === window else { return false }
            var visible = label.convert(label.bounds, to: bar).intersection(bar.bounds)
            var ancestor: UIView? = label
            while let view = ancestor {
                guard !view.isHidden, view.alpha > 0 else { return false }
                if view.clipsToBounds {
                    visible = visible.intersection(view.convert(view.bounds, to: bar))
                }
                if view === bar { break }
                ancestor = view.superview
            }
            return visible.width > 36 && visible.height > 0
        }
        guard visibleTitle else { throw CaptureError.notReady("Document title is visible in the navigation bar") }
    }

    private func capturePlayerFixtures(
        bottom: ReaderBottomBarView, window: UIWindow, verifyNavigation: @escaping @MainActor () throws -> Void
    ) async throws {
        for (loading, playing, status, name) in [
            (true, false, "Preparando audio…", "preparacion"),
            (false, true, "Reproduciendo fragmento", "reproduccion"),
            (false, false, "Fragmento en pausa", "pausa"),
        ] {
            var state = ReaderBottomBarState.hidden
            state.player = ReaderBottomBarState.PlayerState(
                speed: 1, speedOptions: [0.75, 1, 1.25, 1.5],
                elapsed: loading ? 0 : 6, remaining: loading ? nil : 11,
                isLoading: loading, isPlaying: playing, isFinished: false,
                canSkipBack: !loading, canSkipForward: !loading,
                onSpeed: { _ in }, onSkipBack: {}, onPlayPause: {}, onSkipForward: {}, onStop: {}
            )
            bottom.configure(state: state)
            try await capture("MargenOffline-escuchar-\(name)-fixture", window: window) {
                try verifyNavigation()
                let label = try XCTUnwrap(view("reader.audio.status", in: bottom) as? UILabel)
                XCTAssertEqual(label.text, status)
                XCTAssertTrue(label.window === window)
                XCTAssertFalse(bottom.isHidden)
                XCTAssertGreaterThan(label.bounds.width, bottom.bounds.width * 0.55)
            }
        }
        var state = ReaderBottomBarState.hidden
        state.speechError = .init(
            message: "No se pudo acceder al audio. Comprueba tu conexión e inténtalo nuevamente.",
            onRetry: {}, onClose: {}
        )
        bottom.configure(state: state)
        try await capture("MargenOffline-escuchar-error-fixture", window: window) {
            try verifyNavigation()
            let message = try XCTUnwrap(view("reader.audio.error.message", in: bottom) as? UILabel)
            XCTAssertGreaterThan(message.bounds.width, bottom.bounds.width * 0.72)
        }
        let previousCategory = bottom.traitCollection.preferredContentSizeCategory
        bottom.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        defer { bottom.traitOverrides.preferredContentSizeCategory = previousCategory }
        var accessible = ReaderBottomBarState.hidden
        accessible.player = .init(
            speed: 1.25, speedOptions: [0.75, 1, 1.25, 1.5],
            elapsed: 3_601, remaining: 3_780, isLoading: false, isPlaying: true,
            isFinished: false, canSkipBack: true, canSkipForward: true,
            onSpeed: { _ in }, onSkipBack: {}, onPlayPause: {}, onSkipForward: {}, onStop: {}
        )
        bottom.configure(state: accessible)
        try await capture("MargenOffline-v62-escuchar-texto-grande-fixture", window: window, traitSource: bottom) {
            try verifyNavigation()
            XCTAssertLessThanOrEqual(bottom.bounds.height, 250)
            for (identifier, value) in [("reader.audio.elapsed", "60:01"), ("reader.audio.remaining", "-63:00")] {
                let label = try XCTUnwrap(view(identifier, in: bottom) as? UILabel)
                XCTAssertEqual(label.text, value)
                XCTAssertFalse(label.hasAmbiguousLayout)
                let font = try XCTUnwrap(label.font)
                let needed = (value as NSString).size(withAttributes: [.font: font]).width
                XCTAssertGreaterThanOrEqual(label.bounds.width + 1, needed)
            }
        }
    }

    func testCaptureContinuousNarrationWithControlledSpeechEvents() async {
        await runGroup("continuous-narration-fixture") {
            try await self.withLibrary([]) { context, _, _, _ in
                let book = ReadingDocument(context: context)
                book.id = UUID()
                book.title = "Lectura continua de prueba"
                book.importedAt = .now
                book.originalText = ""
                book.formatRaw = ReadingFormat.txt.rawValue
                book.importStateRaw = ImportState.ready.rawValue
                let passages = [
                    "Desde la ventana se veía el parque. El cielo estaba claro.",
                    "Luego el viento movió las hojas junto a la banca.",
                    "Al final de la tarde, se encendieron los faroles del camino.",
                ]
                let texts = passages + (1...20).map { index in
                    "Párrafo \(index) del resto de la lectura. Este texto da espacio para seguir el avance desde el comienzo del libro."
                }
                let paragraphs = texts.enumerated().map { index, text in
                    let paragraph = ReadingParagraph(context: context)
                    paragraph.id = UUID()
                    paragraph.position = Int64(index)
                    paragraph.sectionIndex = 0
                    paragraph.orderInSection = Int64(index)
                    paragraph.sectionTitle = book.title
                    paragraph.kindRaw = ParagraphKind.body.rawValue
                    paragraph.text = text
                    paragraph.document = book
                    return paragraph
                }
                book.paragraphCount = Int64(paragraphs.count)
                try context.save()
                try book.savePosition(paragraphs[0].id)
                XCTAssertEqual(book.lastParagraphID, paragraphs[0].id)

                let followKey = "readerFollowsNarration"
                let savedFollow = UserDefaults.standard.object(forKey: followKey)
                UserDefaults.standard.removeObject(forKey: followKey)
                defer { UserDefaults.standard.set(savedFollow, forKey: followKey) }

                try await self.withReaderState(in: context) {
                    let driver = ControlledNarrationSynthesizer()
                    let speech = ParagraphSpeech(
                        synthesizer: driver,
                        audioSession: .init(activate: {}, deactivate: {})
                    )
                    defer { speech.stop() }
                    let reader = ReaderViewController.instantiate(
                        documentID: book.id, initialParagraphID: paragraphs[0].id, client: self.client, speech: speech
                    )
                    let library = UIViewController()
                    library.title = "Biblioteca"
                    let navigation = UINavigationController(rootViewController: library)
                    try await withCaptureWindow(root: navigation) { window in
                        navigation.pushViewController(reader, animated: false)
                        let table = try XCTUnwrap(findSubview(in: reader.view) { $0 is UITableView } as? UITableView)
                        try await waitForCapture("narration fixture has a visible opening block") {
                            table.visibleCells.compactMap { $0 as? ReaderBlockCell }
                                .contains { $0.content.block?.paragraphID == paragraphs[0].id }
                        }
                        @MainActor
                        func tool(_ title: String) throws -> UIAction {
                            let more = try XCTUnwrap(reader.navigationItem.rightBarButtonItems?.last)
                            XCTAssertEqual(more.accessibilityLabel, "Más opciones")
                            XCTAssertTrue(more.accessibilityHint?.contains("Escuchar desde aquí") == true)
                            let group = try XCTUnwrap(more.menu?.children.compactMap { $0 as? UIMenu }
                                .first { $0.title == "Herramientas de lectura" })
                            return try XCTUnwrap(group.children.compactMap { $0 as? UIAction }
                                .first { $0.title == title })
                        }
                        @MainActor
                        func status() -> UILabel? {
                            findSubview(in: reader.view) { $0.accessibilityIdentifier == "reader.audio.status" } as? UILabel
                        }
                        @MainActor
                        func press(_ label: String) throws {
                            let button = try XCTUnwrap(findSubview(in: reader.view) {
                                $0 is UIButton && $0.accessibilityLabel == label
                            } as? UIButton)
                            XCTAssertTrue(button.isEnabled)
                            XCTAssertTrue(button.window === window)
                            button.sendActions(for: .primaryActionTriggered)
                        }

                        XCTAssertFalse(try tool("Escuchar desde aquí").attributes.contains(.disabled))
                        XCTAssertEqual(try tool("Seguir la narración en pantalla").state, .off)
                        reader.startNarration()
                        try await waitForCapture("first utterance queued") { driver.current?.speechString == passages[0] }
                        XCTAssertTrue(speech.isLoading)
                        XCTAssertFalse(speech.isPlaying)
                        let first = try XCTUnwrap(driver.current)
                        driver.start(first)
                        try await waitForCapture("first utterance active") { speech.isPlaying }
                        let mark = NSRange(location: 0, length: 5)
                        driver.mark(mark, in: first)
                        try await waitForCapture("first spoken range rendered") {
                            speech.wordRange == mark && status()?.text == "Narrando desde aquí"
                        }
                        try await self.capture("MargenOffline-v8-1-narracion-activa-fixture", window: window) {
                            try self.verifyReaderTitle(book.title, reader: reader, window: window)
                            XCTAssertEqual(book.lastParagraphID, paragraphs[0].id)
                            XCTAssertEqual(driver.utterances.count, 1)
                        }

                        try press("Pausar")
                        try await waitForCapture("narration paused") { status()?.text == "Narración en pausa" }
                        try await self.capture("MargenOffline-v8-1-narracion-pausa-fixture", window: window) {
                            XCTAssertTrue(speech.isPaused)
                            XCTAssertEqual(speech.activeBlockID?.paragraphID, paragraphs[0].id)
                        }
                        try press("Reanudar")
                        try await waitForCapture("narration resumed") { speech.isPlaying }
                        XCTAssertEqual(driver.utterances.count, 1)

                        let cell = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }
                            .first { $0.content.block?.paragraphID == paragraphs[0].id })
                        let text = try XCTUnwrap(cell.content.readingTextView)
                        let manual = NSRange(location: 9, length: 7)
                        text.selectedRange = manual
                        cell.content.textViewDidChangeSelection(text)
                        driver.mark(NSRange(location: 6, length: 2), in: first)
                        try await waitForCapture("manual selection coexists with word events") {
                            speech.wordRange == NSRange(location: 6, length: 2)
                        }
                        try await self.capture("MargenOffline-v8-1-narracion-seleccion-fixture", window: window) {
                            XCTAssertEqual(text.selectedRange, manual)
                            XCTAssertFalse(try view("reader.textSelection.actions", in: reader.view).isHidden)
                            XCTAssertTrue(speech.isPlaying)
                            XCTAssertEqual(book.lastParagraphID, paragraphs[0].id)
                        }
                        text.selectedRange = NSRange(location: 0, length: 0)
                        cell.content.textViewDidChangeSelection(text)
                        let scrollBeforeAdvance = table.contentOffset.y

                        driver.finish(first)
                        try await waitForCapture("second utterance queued after finishing first") {
                            driver.current?.speechString == passages[1]
                        }
                        let second = try XCTUnwrap(driver.current)
                        driver.start(second)
                        try await waitForCapture("second utterance active") { speech.isPlaying }
                        XCTAssertEqual(speech.activeBlockID?.paragraphID, paragraphs[1].id)
                        XCTAssertEqual(book.lastParagraphID, paragraphs[0].id)
                        XCTAssertEqual(table.contentOffset.y, scrollBeforeAdvance, accuracy: 1)

                        reader.toggleNarrationFollowing()
                        XCTAssertEqual(try tool("Seguir la narración en pantalla").state, .on)
                        driver.finish(second)
                        try await waitForCapture("third utterance queued") { driver.current?.speechString == passages[2] }
                        XCTAssertEqual(book.lastParagraphID, paragraphs[0].id)
                        XCTAssertEqual(table.contentOffset.y, scrollBeforeAdvance, accuracy: 1)
                        let third = try XCTUnwrap(driver.current)
                        let followedRow = IndexPath(row: 2, section: 0)
                        @MainActor
                        func isFollowingThirdRow() -> Bool {
                            let top = table.rectForRow(at: followedRow).minY - table.adjustedContentInset.top
                            return table.cellForRow(at: followedRow) != nil && abs(table.contentOffset.y - top) <= 1
                        }
                        driver.start(third)
                        try await waitForCapture("reading follows actual start of the third utterance") {
                            isFollowingThirdRow() && status()?.text == "Narrando desde aquí"
                        }
                        driver.mark(NSRange(location: 0, length: 2), in: third)
                        try await waitForCapture("third spoken range rendered") { speech.wordRange?.length == 2 }
                        try await self.capture("MargenOffline-v8-1-narracion-seguimiento-fixture", window: window) {
                            XCTAssertEqual(speech.activeBlockID?.paragraphID, paragraphs[2].id)
                            XCTAssertEqual(book.lastParagraphID, paragraphs[0].id)
                            XCTAssertTrue(isFollowingThirdRow())
                        }

                        driver.cancel(third)
                        try await waitForCapture("transport cancellation offers resume") {
                            speech.isPaused && status()?.text == "Narración en pausa"
                        }
                        try press("Reanudar")
                        try await waitForCapture("canceled utterance replaced on resume") { driver.utterances.count == 4 }
                        let recovered = try XCTUnwrap(driver.current)
                        XCTAssertFalse(recovered === third)
                        XCTAssertEqual(speech.activeBlockID?.paragraphID, paragraphs[2].id)
                        driver.start(recovered)
                        try await waitForCapture("recovered narration is playing") { speech.isPlaying }
                        try press("Detener")
                        XCTAssertNil(driver.current)
                        // Let the queued delegate event and any resulting advance run.
                        // A callback from the old utterance must not start another fragment.
                        driver.finish(recovered)
                        try await Task.sleep(for: .milliseconds(150))
                        XCTAssertNil(speech.activeBlockID)
                        XCTAssertFalse(speech.isPlaying)
                        XCTAssertEqual(driver.utterances.count, 4)
                        XCTAssertEqual(book.lastParagraphID, paragraphs[0].id)
                    }
                }
            }
        }
    }

    func testCaptureContentsAndAnnotations() async {
        await runGroup("contents-annotations") {
            try await self.withLibrary([.epub]) { context, _, books, _ in
                let book = try XCTUnwrap(books[.epub])
                let excerpt = try self.readingExcerpt(from: book, in: context)
                let section = Int(excerpt.sectionIndex)
                let store = AnnotationsStore()
                store.start(context: context, documentID: book.id)
                let bookmark = try XCTUnwrap(store.addBookmark(
                    document: book, sectionIndex: section, sectionTitle: excerpt.sectionTitle,
                    paragraphID: excerpt.id, blockIndex: 0, label: nil
                ))
                let quote = excerpt.text.prefix(32)
                let nextQuote = excerpt.text.dropFirst(32).prefix(32)
                let mark = try XCTUnwrap(store.addAnnotation(
                    document: book, paragraphID: excerpt.id, sectionIndex: section, paragraphText: excerpt.text,
                    range: NSRange(location: 0, length: quote.utf16.count), note: nil
                ))
                let note = try XCTUnwrap(store.addAnnotation(
                    document: book, paragraphID: excerpt.id, sectionIndex: section, paragraphText: excerpt.text,
                    range: NSRange(location: quote.utf16.count, length: nextQuote.utf16.count),
                    note: "Nota de prueba para la captura."
                ))
                try await self.withReaderState(in: context) {
                    let reader = ReaderViewController.instantiate(documentID: book.id, initialParagraphID: excerpt.id, client: self.client)
                    let navigation = UINavigationController(rootViewController: makeLibrary(context, storyboard: true))
                    try await withCaptureWindow(root: navigation) { window in
                        navigation.pushViewController(reader, animated: false)
                        try await self.capture("MargenOffline-resaltado-en-lector-fixture", window: window) {
                            try self.verifyReaderTitle(book.title, reader: reader, window: window)
                        }
                        let savedPosition = book.lastParagraphID
                        let indexItem = try XCTUnwrap(reader.navigationItem.rightBarButtonItems?.first {
                            $0.accessibilityLabel == "Índice"
                        })
                        let target = try XCTUnwrap(indexItem.target)
                        _ = target.perform(try XCTUnwrap(indexItem.action), with: nil)
                        let sheet = try XCTUnwrap(reader.presentedViewController as? UINavigationController)
                        // Cold simulator voice assets can block the main actor for
                        // more than eight seconds while the reader is starting.
                        // Keep the actual attachment/transition checks, with a bound.
                        try await waitForCapture("Contents sheet presentation", timeout: .seconds(20)) {
                            sheet.viewIfLoaded?.window === window && sheet.transitionCoordinator == nil
                        }
                        let contents = try XCTUnwrap(sheet.topViewController as? ReaderContentsViewController)
                        contents.loadViewIfNeeded()
                        let notes = try XCTUnwrap(view("reader.contents.segment.2", in: contents.view) as? UIButton)
                        notes.sendActions(for: .primaryActionTriggered)
                        let table = try XCTUnwrap(findSubview(in: contents.view) { $0 is UITableView } as? UITableView)
                        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 1, section: 0))
                        try await self.capture("MargenOffline-v8-nota-detalle-fixture", window: window) {
                            let detail = try XCTUnwrap(sheet.topViewController as? ReaderNoteDetailViewController)
                            let content = try XCTUnwrap(view("reader.note.detail", in: detail.view) as? UILabel)
                            XCTAssertEqual(content.text, note.noteText)
                            XCTAssertNotNil(findSubview(in: detail.view) { ($0 as? UILabel)?.text == note.quotedText })
                            XCTAssertFalse(detail.navigationItem.hidesBackButton)
                            XCTAssertNil(detail.navigationItem.leftBarButtonItem)
                            let barTraits = sheet.navigationBar.traitCollection
                            let tint = try XCTUnwrap(sheet.navigationBar.tintColor)
                            XCTAssertEqual(tint.resolvedColor(with: barTraits),
                                           MargenTheme.Companion.text.resolvedColor(with: barTraits))
                            XCTAssertEqual(book.lastParagraphID, savedPosition)
                        }
                    }
                }

                let contents = ReaderContentsViewController(
                    sections: book.sections, currentIndex: section,
                    bookmarks: [.init(paragraphID: bookmark.paragraphID, blockIndex: Int(bookmark.blockIndex),
                                      title: bookmark.sectionTitle ?? "Marcador", detail: String(quote))],
                    annotations: [mark, note].map {
                        .init(annotation: $0, title: $0.noteText ?? "Resaltado", detail: $0.quotedText)
                    }
                )
                try await withCaptureWindow(root: UINavigationController(rootViewController: contents)) { window in
                    try await self.capture("MargenOffline-indice", window: window)
                    window.overrideUserInterfaceStyle = .dark
                    try await self.capture("MargenOffline-indice-oscuro", window: window)
                    window.overrideUserInterfaceStyle = .light
                    for (index, name) in [(1, "marcadores"), (2, "resaltados-y-notas")] {
                        let button = try XCTUnwrap(view("reader.contents.segment.\(index)", in: contents.view) as? UIButton)
                        button.sendActions(for: .primaryActionTriggered)
                        try await self.capture("MargenOffline-\(name)-fixture", window: window)
                    }
                }
            }
        }
    }

    func testCaptureSettingsAndSearch() async {
        await runGroup("settings-search") {
            let settings = ReaderSettingsViewController.instantiate(settings: ReaderSettings())
            try await withCaptureWindow(root: UINavigationController(rootViewController: settings)) { window in
                try await self.capture("MargenOffline-personalizacion", window: window)
                let table = try XCTUnwrap(settings.view.subviews.compactMap { $0 as? UITableView }.first)
                XCTAssertTrue(table.window === window)
                table.scrollToRow(at: IndexPath(row: 0, section: 1), at: .top, animated: false)
                try await self.capture("MargenOffline-ajustes-muestras-de-tema", window: window) {
                    for index in ReaderSettings.Theme.allCases.indices {
                        _ = try view("reader.settings.theme.\(index)", in: table)
                    }
                }
                table.scrollToRow(at: IndexPath(row: 0, section: 3), at: .top, animated: false)
                try await self.capture("MargenOffline-temas-y-movimiento", window: window)
                window.overrideUserInterfaceStyle = .dark
                try await self.capture("MargenOffline-ajustes-oscuro", window: window)
            }

            try await self.withLibrary([.epub]) { context, _, books, _ in
                let book = try XCTUnwrap(books[.epub])
                let search = BookSearchViewController(documentID: book.id, context: context, initialQuery: "Quijote")
                let navigation = UINavigationController(rootViewController: search)
                try await self.capture("MargenOffline-busqueda", root: navigation)
                try await self.capture("MargenOffline-busqueda-oscuro", root: navigation, style: .dark)
            }
        }
    }

    func testCaptureAudioAndHelp() async {
        await runGroup("audio-help") {
            try await self.withLibrary([.epub]) { context, _, books, _ in
                let book = try XCTUnwrap(books[.epub])
                let audio = BookAudioSheetViewController.instantiate(documentID: book.id, context: context,
                                                         client: self.client, preparation: BookAudioPreparation())
                let audioNavigation = UINavigationController(rootViewController: audio)
                try await withCaptureWindow(root: audioNavigation) { window in
                    try await waitForCapture("Local cover in Audio del libro") {
                        descendants(of: audio.view).compactMap { $0 as? CompanionDocumentArtworkView }.contains { $0.hasPreview }
                    }
                    try await self.capture("MargenOffline-audio-sin-descarga", window: window)
                    window.overrideUserInterfaceStyle = .dark
                    try await self.capture("MargenOffline-audio-oscuro", window: window)
                }
                let excerpt = try self.readingExcerpt(from: book, in: context)
                let help = ParagraphHelpViewController.instantiate(paragraph: excerpt.text, client: self.client)
                try await withCaptureWindow(root: UINavigationController(rootViewController: help)) { window in
                    try await self.capture("MargenOffline-ayuda-fragmento-sin-enviar", window: window)
                    window.overrideUserInterfaceStyle = .dark
                    try await self.capture("MargenOffline-ayuda-fragmento-oscuro", window: window)
                    let explain = try XCTUnwrap(view("paragraphHelp.explain", in: help.view) as? UIButton)
                    explain.sendActions(for: .primaryActionTriggered)
                    window.layoutIfNeeded()
                    try self.assertHelpEditorFits(help)
                    let editor = try view("paragraphHelp.explanation", in: help.view)
                    let scroll = try XCTUnwrap(help.view.subviews.compactMap { $0 as? UIScrollView }.first)
                    let target = editor.convert(editor.bounds, to: scroll).insetBy(dx: 0, dy: -32)
                    scroll.scrollRectToVisible(target, animated: false)
                    let textEditor = try XCTUnwrap(editor as? UITextView)
                    XCTAssertTrue(textEditor.becomeFirstResponder())
                    defer { textEditor.resignFirstResponder() }
                    try await waitForCapture("Explanation editor focus") { textEditor.isFirstResponder }
                    let draft = "El fragmento explica las condiciones de uso del libro digital."
                    textEditor.insertText(draft)
                    scroll.scrollRectToVisible(target, animated: false)
                    try await self.capture("MargenOffline-ayuda-editor-oscuro", window: window) {
                        XCTAssertTrue(textEditor.isFirstResponder)
                        XCTAssertEqual(textEditor.text, draft)
                        XCTAssertTrue(scroll.bounds.intersects(editor.convert(editor.bounds, to: scroll)))
                    }
                    let consent = try view("paragraphHelp.consent", in: help.view)
                    scroll.scrollRectToVisible(consent.convert(consent.bounds, to: scroll).insetBy(dx: 0, dy: -12), animated: false)
                    window.layoutIfNeeded()
                    XCTAssertLessThanOrEqual(scroll.convert(scroll.bounds, to: help.view).maxY,
                                             help.view.keyboardLayoutGuide.layoutFrame.minY + 1)
                    XCTAssertTrue(scroll.bounds.intersects(consent.convert(consent.bounds, to: scroll)))
                    let submit = try view("paragraphHelp.submit", in: help.view)
                    let submitFrame = submit.convert(submit.bounds, to: scroll)
                    scroll.scrollRectToVisible(submitFrame, animated: false)
                    XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(submitFrame))
                    textEditor.resignFirstResponder()

                    help.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                    window.layoutIfNeeded()
                    try self.assertHelpEditorFits(help)
                }
                try await self.captureHelpToolResults(paragraph: excerpt.text)
                try await self.captureHelpRequestStates(paragraph: excerpt.text)
            }
        }
    }

    private func captureHelpToolResults(paragraph: String) async throws {
        let quote = String(paragraph.prefix(100))
        let cases: [(String, String, UIUserInterfaceStyle, ParagraphHelpViewController.Results)] = [
            ("pista", "Pista generada por IA", .light, .init(
                hint: "Vuelve al aviso que abre esta edición y fíjate en las condiciones de uso.",
                claro: nil, feedback: nil
            )),
            ("claro", "Versión generada por IA", .dark, .init(
                hint: nil, claro: "El aviso explica bajo qué condiciones puedes usar el libro digital.",
                feedback: nil
            )),
            ("explicacion", "Comentarios generados por IA", .light, .init(
                hint: nil, claro: nil, explanation: "El aviso explica las condiciones para usar este libro digital.",
                feedback: .init(
                    strengths: ["Reconociste que el aviso habla del uso del libro digital."],
                    gaps: ["Vuelve al original para localizar las condiciones aplicables."],
                    citations: [quote], discardedCitations: 0
                )
            )),
        ]
        for (name, heading, appearance, results) in cases {
            let help = ParagraphHelpViewController.instantiate(paragraph: paragraph, client: client, results: results)
            try await withCaptureWindow(root: UINavigationController(rootViewController: help), style: appearance) { window in
                if name == "claro" {
                    let picker = try XCTUnwrap(findSubview(in: help.view) { $0 is UISegmentedControl } as? UISegmentedControl)
                    picker.selectedSegmentIndex = 0
                    picker.sendActions(for: .valueChanged)
                    XCTAssertEqual(picker.accessibilityValue, "Original")
                    XCTAssertNotNil(findSubview(in: help.view) { ($0 as? UITextView)?.text == paragraph })
                    picker.selectedSegmentIndex = 1
                    picker.sendActions(for: .valueChanged)
                    XCTAssertEqual(picker.accessibilityValue, "Claro")
                }
                try await captureHelpState("MargenOffline-v7-ayuda-\(name)-fixture", in: help,
                                           window: window, showing: heading)
            }
        }
    }

    private func captureHelpRequestStates(paragraph: String) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HelpEvidenceURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let offlineFixture = ReaderAPI(configuredURL: "https://margen-fixture.invalid", token: nil, session: session)
        let help = ParagraphHelpViewController.instantiate(paragraph: paragraph, client: offlineFixture)
        try await withCaptureWindow(root: UINavigationController(rootViewController: help), style: .dark) { window in
            let explain = try XCTUnwrap(view("paragraphHelp.explain", in: help.view) as? UIButton)
            explain.sendActions(for: .primaryActionTriggered)
            let editor = try XCTUnwrap(view("paragraphHelp.explanation", in: help.view) as? UITextView)
            editor.text = "El aviso presenta las condiciones de uso de la edición."
            help.textViewDidChange(editor)
            let consent = try XCTUnwrap(view("paragraphHelp.consent", in: help.view) as? UISwitch)
            let submit = try XCTUnwrap(view("paragraphHelp.submit", in: help.view) as? UIButton)
            XCTAssertFalse(submit.isEnabled)
            consent.setOn(true, animated: false)
            consent.sendActions(for: .valueChanged)
            XCTAssertTrue(submit.isEnabled)
            submit.sendActions(for: .primaryActionTriggered)
            try await captureHelpState("MargenOffline-v7-ayuda-carga-fixture", in: help,
                                       window: window, showing: "Comparando tu explicación…")
            let message = "No se pudo completar la solicitud. Inténtalo de nuevo."
            try await waitForCapture("Offline fixture error") {
                findSubview(in: help.view) { ($0 as? UILabel)?.text == message } != nil
            }
            try await captureHelpState("MargenOffline-v7-ayuda-error-fixture", in: help,
                                       window: window, showing: message) {
                XCTAssertEqual(submit.configuration?.title, "Reintentar explicación")
            }
        }
    }

    private func captureHelpState(
        _ name: String, in help: ParagraphHelpViewController, window: UIWindow, showing text: String,
        validate: (@MainActor () throws -> Void)? = nil
    ) async throws {
        window.layoutIfNeeded()
        let scroll = try XCTUnwrap(help.view.subviews.compactMap { $0 as? UIScrollView }.first)
        let target = try XCTUnwrap(findSubview(in: scroll) { ($0 as? UILabel)?.text == text })
        let frame = target.convert(target.bounds, to: scroll)
        scroll.scrollRectToVisible(frame.insetBy(dx: 0, dy: -90), animated: false)
        try await capture(name, window: window) {
            window.layoutIfNeeded()
            let labelFrame = target.convert(target.bounds, to: window)
            let viewport = scroll.convert(scroll.bounds, to: window).intersection(window.bounds)
            XCTAssertTrue(target.window === window && target.isDescendant(of: scroll), text)
            XCTAssertFalse(target.isHidden, text)
            XCTAssertFalse(labelFrame.isEmpty, text)
            XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(labelFrame),
                          "\(text): \(labelFrame) outside \(viewport); scroll offset \(scroll.contentOffset)")
            try validate?()
        }
    }

    private func assertHelpEditorFits(_ help: ParagraphHelpViewController) throws {
        let editor = try XCTUnwrap(view("paragraphHelp.explanation", in: help.view) as? UITextView)
        let scroll = try XCTUnwrap(help.view.subviews.compactMap { $0 as? UIScrollView }.first)
        let frame = editor.convert(editor.bounds, to: scroll)
        XCTAssertEqual(scroll.contentSize.width, scroll.bounds.width, accuracy: 1)
        XCTAssertGreaterThanOrEqual(frame.width, min(620, scroll.bounds.width - 56))
        XCTAssertGreaterThanOrEqual(frame.height, 120)
        XCTAssertFalse(editor.hasAmbiguousLayout)
    }

    func testCaptureRepaso() async {
        await runGroup("repaso") {
            try await self.withLibrary([.epub]) { context, defaults, books, _ in
                let repaso = RepasoHomeViewController.instantiate(context: context, onOpenLibrary: {}, onOpenRepaso: { _ in },
                                                      onOpenReader: { _, _ in })
                let tabs = makeTabs(home: makeHome(context, streak: ReadingStreak(defaults: defaults), storyboard: true),
                                    library: makeLibrary(context, storyboard: true), repaso: repaso)
                tabs.selectedIndex = AppTab.repaso.index
                try await self.capture("MargenOffline-repaso-sin-sesion", root: tabs)
                try await self.capture("MargenOffline-repaso-oscuro", root: tabs, style: .dark)

                let book = try XCTUnwrap(books[.epub])
                let session = try self.savedRepasoFixture(book: book, context: context)
                try book.savePosition(session.lastParagraphID)
                try await self.capture("MargenOffline-repaso-lectura-guardada-fixture", root: tabs)
                let results = RepasoViewController(
                    context: context, documentID: book.id, client: self.client,
                    currentParagraphID: session.lastParagraphID, initialSessionID: session.id,
                    usesCompanionResults: true,
                    onOpenCitation: { _ in }
                )
                try await withCaptureWindow(root: UINavigationController(rootViewController: results)) { window in
                    try await waitForCapture("Saved Repaso score and citation") {
                        findSubview(in: results.view) { ($0 as? UILabel)?.text == "2 de 3" } != nil
                            && findSubview(in: results.view) { $0.accessibilityIdentifier == "Repaso.Completado" } != nil
                            && findSubview(in: results.view) {
                                guard let title = ($0 as? UIButton)?.configuration?.attributedTitle else { return false }
                                return String(title.characters) == "Ver párrafo"
                            } != nil
                    }
                    try await self.capture("MargenOffline-repaso-resultados-fixture", window: window) {
                        let icon = try XCTUnwrap(view("Repaso.Resultado.IconoCita", in: results.view) as? UIImageView)
                        XCTAssertEqual(icon.image?.isSymbolImage, true)
                        XCTAssertGreaterThan(icon.bounds.width, 0)
                    }
                    window.overrideUserInterfaceStyle = .dark
                    try await self.capture("MargenOffline-repaso-resultados-oscuro-fixture", window: window)
                }
                let draft = try self.savedRepasoFixture(book: book, context: context)
                draft.completedAt = nil
                draft.answersData = try ReviewPayloadCodec.encodeAnswers([0, nil, nil])
                try context.save()
                let quiz = RepasoViewController(
                    context: context, documentID: book.id, client: self.client,
                    currentParagraphID: draft.lastParagraphID, initialSessionID: draft.id,
                    onOpenCitation: { _ in }
                )
                try await withCaptureWindow(root: UINavigationController(rootViewController: quiz)) { window in
                    let firstOption = "Repaso.Pregunta.0.Opción.0"
                    try await waitForCapture("Restored Repaso quiz") {
                        findSubview(in: quiz.view) { $0.accessibilityIdentifier == firstOption } != nil
                    }
                    let validate: @MainActor () throws -> Void = {
                        let selected = try view(firstOption, in: quiz.view)
                        XCTAssertTrue(selected.accessibilityTraits.contains(.selected))
                        XCTAssertGreaterThanOrEqual(selected.bounds.height, 44)
                        let submit = try XCTUnwrap(view("Repaso.Comprobar", in: quiz.view) as? UIButton)
                        XCTAssertFalse(submit.isEnabled)
                    }
                    try await self.capture("MargenOffline-v7-repaso-cuestionario-fixture", window: window, validate: validate)
                    quiz.traitOverrides.preferredContentSizeCategory = .accessibilityMedium
                    window.overrideUserInterfaceStyle = .dark
                    try await self.capture("MargenOffline-v7-repaso-cuestionario-texto-grande-fixture", window: window) {
                        try validate()
                        let option = try view(firstOption, in: quiz.view)
                        XCTAssertEqual(option.traitCollection.preferredContentSizeCategory, .accessibilityMedium)
                    }
                }
                try await self.captureRepasoConsent(book: book, context: context)
            }
        }
    }

    private func captureRepasoConsent(book: ReadingDocument, context: NSManagedObjectContext) async throws {
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "document == %@ AND text BEGINSWITH[c] %@", book, "En un lugar de la Mancha")
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: true)]
        request.fetchLimit = 1
        let opening = try XCTUnwrap(context.fetch(request).first)
        request.predicate = NSPredicate(
            format: "document == %@ AND sectionIndex == %lld AND position >= %lld AND kindRaw == %@",
            book, opening.sectionIndex, opening.position, ParagraphKind.body.rawValue
        )
        request.fetchLimit = 4
        let lastRead = try XCTUnwrap(context.fetch(request).last)
        let section = try XCTUnwrap(book.sections.first { $0.index == Int(lastRead.sectionIndex) })
        let consent = RepasoViewController(
            context: context, documentID: book.id, client: client,
            currentParagraphID: lastRead.id, onOpenCitation: { _ in }
        )
        consent.traitOverrides.preferredContentSizeCategory = .large
        try await withCaptureWindow(root: UINavigationController(rootViewController: consent)) { window in
            @MainActor
            func sectionButton() -> UIButton? {
                findSubview(in: consent.view) {
                    guard let title = ($0 as? UIButton)?.configuration?.attributedTitle else { return false }
                    return String(title.characters) == section.title
                } as? UIButton
            }
            try await waitForCapture("A reached Don Quijote section") { sectionButton() != nil }
            try XCTUnwrap(sectionButton()).sendActions(for: .primaryActionTriggered)
            let switchID = "Repaso.Consentimiento.Control"
            try await waitForCapture("Repaso consent for the reached section") {
                findSubview(in: consent.view) { $0.accessibilityIdentifier == switchID } != nil
            }
            try await self.capture("MargenOffline-v8-1-repaso-consentimiento-fixture", window: window) {
                let toggle = try XCTUnwrap(view(switchID, in: consent.view) as? UISwitch)
                let row = try XCTUnwrap(toggle.superview as? UIStackView)
                let label = try XCTUnwrap(row.arrangedSubviews.first as? UILabel)
                let generate = try XCTUnwrap(findSubview(in: consent.view) {
                    ($0 as? UIButton)?.configuration?.title == "Generar 3 preguntas"
                } as? UIButton)
                XCTAssertTrue(toggle.isEnabled)
                XCTAssertFalse(toggle.isOn)
                XCTAssertFalse(generate.isEnabled)
                XCTAssertEqual(toggle.accessibilityLabel, label.text)
                let toggleFrame = toggle.convert(toggle.bounds, to: row)
                XCTAssertTrue(row.bounds.contains(toggleFrame),
                              "Repaso consent switch \(toggleFrame) extends beyond row \(row.bounds)")
                let viewport = consent.view.safeAreaLayoutGuide.layoutFrame
                XCTAssertTrue(viewport.contains(toggle.convert(toggle.bounds, to: consent.view)))
                XCTAssertTrue(viewport.contains(label.convert(label.bounds, to: consent.view)))
            }
        }
    }

    private func savedRepasoFixture(book: ReadingDocument, context: NSManagedObjectContext) throws -> ReviewSession {
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(
            format: "document == %@ AND text CONTAINS[c] %@", book, "This eBook is for the use of anyone"
        )
        request.fetchLimit = 1
        let source = try XCTUnwrap(context.fetch(request).first)
        let citation = String(source.text.prefix(160))
        let prompts: [(String, [String])] = [
            ("¿De qué trata el fragmento?", ["Del uso del libro digital", "Del argumento de la novela y de los personajes que aparecen en esta edición", "Del índice", "Del autor"]),
            ("¿En qué formato está la obra?", ["Libro digital", "Grabación", "Carta manuscrita", "Mapa"]),
            ("¿A quién se dirige el aviso?", ["A quien use el libro", "A la editorial", "A Cervantes", "A un personaje"]),
        ]
        let questions = prompts.map { prompt, options in
            ReviewQuestion(
                id: UUID(), prompt: prompt, options: options, correctIndex: 0,
                sourceParagraphID: source.id, sourceQuote: citation, explanation: nil
            )
        }
        let session = try XCTUnwrap(NSEntityDescription.insertNewObject(
            forEntityName: "ReviewSession", into: context
        ) as? ReviewSession)
        session.id = UUID()
        session.createdAt = Date()
        session.completedAt = session.createdAt
        session.document = book
        session.sectionIndex = source.sectionIndex
        session.sectionTitle = source.sectionTitle ?? book.title
        session.firstParagraphID = source.id
        session.lastParagraphID = source.id
        session.questionsData = try ReviewPayloadCodec.encodeQuestions(questions)
        session.answersData = try ReviewPayloadCodec.encodeAnswers([0, 1, 0])
        try context.save()
        return session
    }

    func testCaptureOriginalPDF() async {
        await runGroup("pdf") {
            try await self.withLibrary([.pdf]) { _, _, books, _ in
                let book = try XCTUnwrap(books[.pdf])
                let source = try XCTUnwrap(book.storedSourceURL)
                let sourceDocument = try XCTUnwrap(PDFDocument(url: source))
                let sourcePage = try XCTUnwrap(sourceDocument.page(at: 0))
                let crop = sourcePage.bounds(for: .cropBox)
                let pdf = PDFPageImageViewController(url: source, pageIndex: 0)
                try await withCaptureWindow(root: UINavigationController(rootViewController: pdf)) { window in
                    try await waitForCapture("PDF thumbnail fitted in its viewport") {
                        (findSubview(in: pdf.view) { $0.accessibilityIdentifier == "pdf.preview.page" } as? UIImageView)
                            .map { $0.image != nil && $0.bounds.width > 0 && $0.bounds.height > 0 } ?? false
                    }
                    let viewport = try XCTUnwrap(view("pdf.preview.viewport", in: pdf.view) as? UIScrollView)
                    let page = try XCTUnwrap(view("pdf.preview.page", in: viewport) as? UIImageView)
                    let image = try XCTUnwrap(page.image)
                    let assertFit: @MainActor () -> Void = {
                        let frame = page.convert(page.bounds, to: viewport)
                        XCTAssertTrue(viewport.bounds.insetBy(dx: -1, dy: -1).contains(frame))
                        XCTAssertEqual(frame.width / frame.height, image.size.width / image.size.height, accuracy: 0.01)
                        XCTAssertEqual(frame.width / frame.height, crop.width / crop.height, accuracy: 0.01)
                        XCTAssertEqual(frame.midX, viewport.bounds.midX, accuracy: 1)
                        XCTAssertEqual(frame.midY, viewport.bounds.midY, accuracy: 1)
                    }
                    try await self.capture("MargenOffline-pdf-original", window: window, validate: assertFit)
                    window.overrideUserInterfaceStyle = .dark
                    try await self.capture("MargenOffline-pdf-original-oscuro", window: window, validate: assertFit)
                    viewport.setZoomScale(2, animated: false)
                    XCTAssertEqual(viewport.zoomScale, 2, accuracy: 0.01)
                    viewport.setZoomScale(1, animated: false)
                    assertFit()
                }
            }
        }
    }

    func testCaptureOCR() async throws {
        let name = "MargenOffline-ocr-antes-de-reconocer-fixture"
        captureLog("group ocr: begin")
        let png = try await captureOCR(named: name)
        attachCapture(png, named: name)
        captureLog("group ocr: complete")
    }

    func testCaptureOCRDark() async throws {
        let name = "MargenOffline-ocr-oscuro-fixture"
        captureLog("group ocr-dark: begin")
        let png = try await captureOCR(named: name, style: .dark)
        attachCapture(png, named: name)
        captureLog("group ocr-dark: complete")
    }

    func testCaptureUnsupportedImportWithReadableError() async throws {
        try await withLibrary([]) { context, _, _, scratch in
            let importer = ImportCoordinator()
            let unsupported = scratch.appendingPathComponent("Documento no compatible.rtf")
            XCTAssertFalse(importer.start(url: unsupported, context: context))
            XCTAssertFalse(importer.hasActiveJob)
            let progress = ImportProgressViewController.instantiate(importer: importer, context: context) { _ in
                XCTFail("An unsupported document must not open")
            }
            XCTAssertNotNil(progress.storyboard)
            let navigation = UINavigationController(rootViewController: progress)
            let message = "No se pudo completar la importación"
            try await withCaptureWindow(root: navigation, style: .dark) { window in
                try await waitForCapture("Unsupported import error") {
                    findSubview(in: progress.view) { ($0 as? UILabel)?.text == message } != nil
                }
                try await self.capture("MargenOffline-v8-2-importacion-error-fixture", window: window) {
                    let label = try XCTUnwrap(findSubview(in: progress.view) { ($0 as? UILabel)?.text == message })
                    let frame = label.convert(label.bounds, to: window)
                    XCTAssertEqual(label.traitCollection.userInterfaceStyle, .dark)
                    XCTAssertFalse(label.isHidden)
                    XCTAssertFalse(frame.isEmpty)
                    XCTAssertTrue(window.bounds.contains(frame))
                }
            }
        }
    }

    func testCaptureImportStoryboard() async throws {
        try await withLibrary([]) { context, _, _, scratch in
            let importer = ImportCoordinator()
            let documentID = UUID()
            let fileName = "Cuaderno de lectura.txt"
            let source = scratch.appendingPathComponent(fileName)
            try Data("Primera página del cuaderno.".utf8).write(to: source)
            defer { DocumentStorage.deleteSource(relativePath: "\(documentID.uuidString).txt") }
            XCTAssertTrue(importer.start(url: source, context: context, preferredDocumentID: documentID))
            await importer.waitForIdle()
            XCTAssertEqual(importer.job?.state, .ready)

            let variants: [(UIUserInterfaceStyle, UIContentSizeCategory, String)] = [
                (.light, .large, "claro"),
                (.dark, .large, "oscuro"),
                (.dark, .accessibilityExtraExtraExtraLarge, "texto-grande"),
            ]
            for (appearance, textSize, suffix) in variants {
                let options = ImportOptionsViewController.instantiate(fileName: fileName)
                XCTAssertNotNil(options.storyboard)
                let optionsNavigation = UINavigationController(rootViewController: options)
                optionsNavigation.traitOverrides.preferredContentSizeCategory = textSize
                try await withCaptureWindow(root: optionsNavigation, style: appearance) { window in
                    try await self.capture("MargenOffline-importacion-opciones-\(suffix)", window: window) {
                        let toggle = try XCTUnwrap(view("Importacion.Opciones.Audio", in: options.view) as? UISwitch)
                        let row = try XCTUnwrap(toggle.superview as? UIStackView)
                        let confirm = try XCTUnwrap(view("Importacion.Opciones.Confirmar", in: options.view) as? UIButton)
                        XCTAssertFalse(toggle.isOn)
                        XCTAssertFalse(row.hasAmbiguousLayout)
                        XCTAssertEqual(row.axis, textSize.isAccessibilityCategory ? .vertical : .horizontal)
                        let toggleFrame = toggle.convert(toggle.bounds, to: row)
                        XCTAssertTrue(row.bounds.insetBy(dx: -1, dy: -1).contains(toggleFrame),
                                      "Switch frame \(toggleFrame) exceeds the row \(row.bounds)")
                        XCTAssertGreaterThanOrEqual(confirm.bounds.height, 44)
                        XCTAssertEqual(row.traitCollection.userInterfaceStyle, appearance)
                    }
                    if textSize.isAccessibilityCategory {
                        let confirm = try view("Importacion.Opciones.Confirmar", in: options.view)
                        let cancel = try view("Importacion.Opciones.Cancelar", in: options.view)
                        let scroll = try XCTUnwrap(confirm.superview?.superview as? UIScrollView)
                        let bottom = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
                        XCTAssertGreaterThan(bottom, 0)
                        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: bottom), animated: false)
                        try await self.capture("MargenOffline-importacion-opciones-texto-grande-acciones", window: window) {
                            let visible = scroll.bounds.inset(by: scroll.adjustedContentInset)
                            XCTAssertTrue(visible.contains(confirm.convert(confirm.bounds, to: scroll)))
                            XCTAssertTrue(visible.contains(cancel.convert(cancel.bounds, to: scroll)))
                        }
                    }
                }

                let progress = ImportProgressViewController.instantiate(importer: importer, context: context) { _ in }
                XCTAssertNotNil(progress.storyboard)
                let progressNavigation = UINavigationController(rootViewController: progress)
                progressNavigation.traitOverrides.preferredContentSizeCategory = textSize
                try await withCaptureWindow(root: progressNavigation, style: appearance) { window in
                    try await self.capture("MargenOffline-importacion-progreso-\(suffix)", window: window) {
                        let card = try XCTUnwrap(view("Importacion.Progreso.Tarjeta", in: progress.view) as? UIStackView)
                        let column = try view("Importacion.Progreso.Contenido", in: progress.view)
                        let open = try XCTUnwrap(view("Importacion.Progreso.AccionPrincipal", in: progress.view) as? UIButton)
                        XCTAssertFalse(card.isHidden)
                        XCTAssertFalse(column.hasAmbiguousLayout)
                        XCTAssertEqual(card.axis, textSize.isAccessibilityCategory ? .vertical : .horizontal)
                        XCTAssertEqual(open.configuration?.title, "Abrir documento")
                        XCTAssertGreaterThanOrEqual(open.bounds.height, 44)
                        XCTAssertTrue(column.bounds.insetBy(dx: -1, dy: -1).contains(open.convert(open.bounds, to: column)))
                        XCTAssertEqual(card.traitCollection.userInterfaceStyle, appearance)
                    }
                }
            }
        }
    }

    private func captureOCR(named name: String, style: UIUserInterfaceStyle = .light) async throws -> CapturedEvidence {
        try await withLibrary([]) { context, _, _, scratch in
            let url = scratch.appendingPathComponent("Pagina escaneada.pdf")
            let id = UUID()
            defer {
                DocumentStorage.deleteSource(relativePath: "\(id.uuidString).pdf")
                DocumentStorage.deleteImages(documentID: id)
            }

            captureLog("ocr fixture: render raster PDF")
            try self.writeScannedPDF(to: url)
            captureLog("ocr fixture: import begin")
            _ = try await ImportEngine.importDocument(
                from: url, format: .pdf, into: context, preferredDocumentID: id, progress: { _ in }
            )
            captureLog("ocr fixture: import complete")

            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            let scanned = try XCTUnwrap(context.fetch(request).first)
            guard scanned.missingPages == [0] else {
                throw CaptureError.notReady("OCR expected one scanned page, got \(scanned.missingPages)")
            }
            let source = try XCTUnwrap(scanned.storedSourceURL)
            captureLog("ocr controller: instantiate begin")
            let ocr = ScannedPagesViewController.instantiate(documentID: id, pdfURL: source, pages: [0], context: context)
            captureLog("ocr controller: instantiate complete")
            captureLog("ocr controller: loadViewIfNeeded begin")
            ocr.loadViewIfNeeded()
            captureLog("ocr controller: loadViewIfNeeded complete")

            return try await withCaptureWindow(
                root: UINavigationController(rootViewController: ocr), name: name, style: style
            ) { window in
                try await capturePNG(named: name, in: window)
            }
        }
    }

    private func runGroup(_ name: String, _ body: @MainActor () async throws -> Void) async {
        captureLog("group \(name): begin")
        do {
            try await body()
            captureLog("group \(name): complete")
        } catch {
            captureLog("group \(name): failed: \(error)")
            XCTFail("Capture group \(name): \(error)")
        }
    }

    private func withLibrary<Result>(
        _ formats: Set<ReadingFormat>,
        _ body: @MainActor (NSManagedObjectContext, UserDefaults, [ReadingFormat: ReadingDocument], URL) async throws -> Result
    ) async throws -> Result {
        let suite = "MargenOffline-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: scratch)
        }
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext
        context.automaticallyMergesChangesFromParent = true
        let seeds = DefaultLibrary.seeds.filter { seed in
            formats.contains { $0.rawValue == seed.pathExtension }
        }.map { seed in
            DefaultLibrarySeed(documentID: UUID(), resourceName: seed.resourceName,
                               pathExtension: seed.pathExtension, expectedTitle: seed.expectedTitle)
        }
        defer {
            for seed in seeds {
                DocumentStorage.deleteSource(relativePath: "\(seed.documentID.uuidString).\(seed.pathExtension)")
                DocumentStorage.deleteImages(documentID: seed.documentID)
            }
        }
        let importer = DefaultLibraryImporter(importer: ImportCoordinator(), defaults: defaults)
        for seed in seeds {
            captureLog("import \(seed.fileName): begin")
            await importer.importPendingSeeds(context: context, seeds: [seed])
            guard importer.isComplete(seed) else { throw CaptureError.notReady("Import of \(seed.fileName)") }
            captureLog("import \(seed.fileName): complete")
        }
        let documents = try context.fetch(NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument"))
        guard Set(documents.map(\.id)) == Set(seeds.map(\.documentID)),
              Set(documents.map(\.format)) == formats, documents.allSatisfy({ $0.importState == .ready }) else {
            throw CaptureError.notReady("Imported document IDs, formats or states did not match the fixture")
        }
        let books = Dictionary(uniqueKeysWithValues: documents.map { ($0.format, $0) })
        return try await body(context, defaults, books, scratch)
    }

    private func readingExcerpt(from book: ReadingDocument, in context: NSManagedObjectContext) throws -> ReadingParagraph {
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "document == %@ AND kindRaw == %@", book, ParagraphKind.body.rawValue)
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: true)]
        request.fetchBatchSize = 32
        return try XCTUnwrap(context.fetch(request).first { $0.text.count >= 64 })
    }

    private func withReaderState(in context: NSManagedObjectContext, _ body: @MainActor () async throws -> Void) async throws {
        let previousContext = AppServices.context
        let key = "readerDisplayMode"
        let themeKey = "readerTheme"
        let guideKey = "readerLineGuide"
        let previousGuide = UserDefaults.standard.object(forKey: guideKey)
        let previousMode = UserDefaults.standard.object(forKey: key)
        let previousTheme = UserDefaults.standard.object(forKey: themeKey)
        AppServices.context = context
        UserDefaults.standard.set("scroll", forKey: key)
        UserDefaults.standard.removeObject(forKey: themeKey)
        UserDefaults.standard.removeObject(forKey: guideKey)
        defer {
            AppServices.context = previousContext
            UserDefaults.standard.set(previousMode, forKey: key)
            UserDefaults.standard.set(previousTheme, forKey: themeKey)
            UserDefaults.standard.set(previousGuide, forKey: guideKey)
            _ = ReaderSettings.load()
        }
        try await body()
    }

    private func writeScannedPDF(to url: URL) throws {
        let size = CGSize(width: 500, height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { drawing in
            UIColor.white.setFill()
            drawing.fill(CGRect(origin: .zero, size: size))
            ("Página escaneada de prueba" as NSString).draw(at: CGPoint(x: 18, y: 50), withAttributes: [
                .font: UIFont.systemFont(ofSize: 26), .foregroundColor: UIColor.black,
            ])
        }
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { drawing in
            drawing.beginPage()
            image.draw(at: .zero)
        }
        try data.write(to: url, options: .atomic)
    }

    private func capture(_ name: String, root: UIViewController, style: UIUserInterfaceStyle = .light) async throws {
        try await withCaptureWindow(root: root, name: name, style: style) { window in
            try await self.capture(name, window: window)
        }
    }
}

/// Emits native delegate events with controlled timing. It never asks an
/// AVSpeechSynthesizer to render or play audio.
@MainActor
private final class ControlledNarrationSynthesizer: NativeSpeechSynthesizing {
    weak var delegate: AVSpeechSynthesizerDelegate?
    private let sender = AVSpeechSynthesizer()
    private(set) var utterances: [AVSpeechUtterance] = []
    private(set) var current: AVSpeechUtterance?
    private(set) var isSpeaking = false

    func speak(_ utterance: AVSpeechUtterance) {
        utterances.append(utterance)
        current = utterance
    }

    func pauseSpeaking(at boundary: AVSpeechBoundary) -> Bool {
        isSpeaking && current != nil
    }

    func continueSpeaking() -> Bool {
        isSpeaking && current != nil
    }

    func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool {
        let hadUtterance = current != nil
        current = nil
        isSpeaking = false
        return hadUtterance
    }

    func start(_ utterance: AVSpeechUtterance) {
        isSpeaking = current === utterance
        delegate?.speechSynthesizer?(sender, didStart: utterance)
    }

    func mark(_ range: NSRange, in utterance: AVSpeechUtterance) {
        delegate?.speechSynthesizer?(sender, willSpeakRangeOfSpeechString: range, utterance: utterance)
    }

    func finish(_ utterance: AVSpeechUtterance) {
        if current === utterance { _ = stopSpeaking(at: .immediate) }
        delegate?.speechSynthesizer?(sender, didFinish: utterance)
    }

    func cancel(_ utterance: AVSpeechUtterance) {
        if current === utterance { _ = stopSpeaking(at: .immediate) }
        delegate?.speechSynthesizer?(sender, didCancel: utterance)
    }
}

private enum CaptureError: LocalizedError {
    case notReady(String)
    case image(String)

    var errorDescription: String? {
        switch self {
        case let .notReady(detail): "Capture setup did not complete: \(detail)"
        case let .image(name): "UIKit did not produce a PNG for \(name)"
        }
    }
}

@MainActor
private func withCaptureWindow<Result>(
    root: UIViewController, name: String? = nil, style: UIUserInterfaceStyle = .light,
    _ body: @MainActor (UIWindow) async throws -> Result
) async throws -> Result {
    let label = name ?? String(describing: type(of: root))
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = try XCTUnwrap(scenes.first { $0.activationState == .foregroundActive } ?? scenes.first,
                             "Simulator has no connected scene for captures")
    let previous = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.overrideUserInterfaceStyle = style
    defer {
        captureLog("\(label): unmount window begin")
        window.isHidden = true
        window.rootViewController = nil
        previous?.makeKey()
        captureLog("\(label): unmount window complete")
    }
    captureLog("\(label): mount window begin")
    window.rootViewController = root
    window.makeKeyAndVisible()
    try await waitForCapture("\(label) attached to its window") {
        root.viewIfLoaded?.window === window
    }
    captureLog("\(label): mount window complete")
    return try await body(window)
}

@MainActor
private func waitForCapture(_ step: String, timeout: Duration = .seconds(8), until ready: @MainActor () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !ready() {
        guard ContinuousClock.now < deadline else { throw CaptureError.notReady(step) }
        try await Task.sleep(for: .milliseconds(35))
    }
}

@MainActor
private func awaitCaptureDisplayCommit(in window: UIWindow) async {
    window.setNeedsLayout()
    window.layoutIfNeeded()
    window.setNeedsDisplay()
    window.layer.setNeedsDisplay()
    await withCheckedContinuation { continuation in
        CATransaction.begin()
        CATransaction.setCompletionBlock { continuation.resume() }
        window.layoutIfNeeded()
        window.layer.displayIfNeeded()
        CATransaction.commit()
    }
    await CaptureDisplayLinkFrame.wait()
}

@MainActor
private final class CaptureDisplayLinkFrame: NSObject {
    private var continuation: CheckedContinuation<Void, Never>?

    static func wait() async {
        let waiter = CaptureDisplayLinkFrame()
        await waiter.waitForFrame()
    }

    private func waitForFrame() async {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let displayLink = CADisplayLink(target: self, selector: #selector(didDisplayFrame(_:)))
            displayLink.add(to: .main, forMode: .common)
        }
    }

    @objc private func didDisplayFrame(_ displayLink: CADisplayLink) {
        displayLink.invalidate()
        continuation?.resume()
        continuation = nil
    }
}

@MainActor
private func waitForStableReaderViewport(table: UITableView, textView: UITextView, window: UIWindow) async {
    struct State: Equatable {
        let offsetX: CGFloat
        let offsetY: CGFloat
        let contentWidth: CGFloat
        let contentHeight: CGFloat
        let textFrame: CGRect
        let viewportFrame: CGRect
    }

    var previous: State?
    var stableFrames = 0
    let deadline = ContinuousClock.now + .seconds(8)
    while stableFrames < 3, ContinuousClock.now < deadline {
        window.layoutIfNeeded()
        table.layoutIfNeeded()
        textView.layoutIfNeeded()
        await CaptureDisplayLinkFrame.wait()

        let isAnimating: Bool
        if #available(iOS 17.4, *) {
            isAnimating = table.isScrollAnimating
        } else {
            isAnimating = false
        }
        let state = State(
            offsetX: table.contentOffset.x,
            offsetY: table.contentOffset.y,
            contentWidth: table.contentSize.width,
            contentHeight: table.contentSize.height,
            textFrame: textView.convert(textView.bounds, to: window),
            viewportFrame: table.convert(table.bounds, to: window)
        )
        if table.isTracking || table.isDecelerating || isAnimating
            || table.layer.animationKeys()?.isEmpty == false
            || textView.layer.animationKeys()?.isEmpty == false {
            stableFrames = 0
        } else if state == previous {
            stableFrames += 1
        } else {
            stableFrames = 0
        }
        previous = state
    }
    XCTAssertEqual(stableFrames, 3, "The reader must finish scrolling and layout before its first screenshot")
}

@MainActor
func assertReaderPixels(_ png: Data, textView: UITextView, in window: UIWindow,
                        viewport: UIView? = nil,
                               file: StaticString = #filePath, line: UInt = #line) throws {
    guard let image = UIImage(data: png)?.cgImage else {
        XCTFail("First reader capture must decode as a raster image", file: file, line: line)
        return
    }
    let scaleX = CGFloat(image.width) / window.bounds.width
    let scaleY = CGFloat(image.height) / window.bounds.height
    var body = textView.convert(textView.bounds, to: window).intersection(window.bounds)
    if let viewport {
        body = body.intersection(viewport.convert(viewport.bounds, to: window))
    }
    guard body.width > 0, body.height > 0 else {
        XCTFail("First reader capture must include the visible source text", file: file, line: line)
        return
    }
    let pixelRect = CGRect(x: body.minX * scaleX,
                           y: body.minY * scaleY,
                           width: body.width * scaleX,
                           height: body.height * scaleY).integral.intersection(
                            CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard pixelRect.width > 0, pixelRect.height > 0 else {
        XCTFail("First reader capture must include the visible body region", file: file, line: line)
        return
    }
    let expected = textView.textColor?.resolvedColor(with: window.traitCollection) ?? .label
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    guard expected.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        XCTFail("Visible source text must have a measurable foreground color", file: file, line: line)
        return
    }
    let foreground = [red, green, blue].map { UInt8(($0 * 255).rounded()) }
    let textPixels = readerForegroundPixelCount(image, in: pixelRect, foreground: foreground)
    XCTAssertGreaterThan(textPixels, 250,
                         "The first reader PNG must contain rasterized source text (\(textPixels) foreground pixels)",
                         file: file, line: line)
}

@MainActor
func readerForegroundPixelCount(_ image: CGImage, in pixelRect: CGRect, foreground: [UInt8]) -> Int {
    let bytesPerPixel = 4
    let bytesPerRow = image.width * bytesPerPixel
    var pixels = [UInt8](repeating: 0, count: image.height * bytesPerRow)
    let left = max(0, Int(pixelRect.minX)), right = min(image.width, Int(pixelRect.maxX))
    let top = max(0, Int(pixelRect.minY)), bottom = min(image.height, Int(pixelRect.maxY))
    guard right > left, bottom > top else { return 0 }
    return pixels.withUnsafeMutableBytes { rawPixels -> Int in
        guard let context = CGContext(data: rawPixels.baseAddress, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = rawPixels.bindMemory(to: UInt8.self)
        var foregroundPixels = 0
        for y in top..<bottom {
            for x in left..<right {
                let offset = y * bytesPerRow + x * bytesPerPixel
                let distance = abs(Int(bytes[offset]) - Int(foreground[0]))
                    + abs(Int(bytes[offset + 1]) - Int(foreground[1]))
                    + abs(Int(bytes[offset + 2]) - Int(foreground[2]))
                if distance <= 72 { foregroundPixels += 1 }
            }
        }
        return foregroundPixels
    }
}

@MainActor
private func findSubview(in root: UIView, matching predicate: @MainActor (UIView) -> Bool) -> UIView? {
    if predicate(root) { return root }
    for child in root.subviews {
        if let match = findSubview(in: child, matching: predicate) { return match }
    }
    return nil
}

@MainActor
private func descendants(of view: UIView) -> [UIView] {
    view.subviews.flatMap { [$0] + descendants(of: $0) }
}

@MainActor
private func tabContentBoundary(of tabs: MargenTabBarController, in window: UIWindow) throws -> CGFloat {
    let bar = tabs.tabBar
    let surface: UIView
    if #available(iOS 26.0, *) {
        surface = bar
    } else {
        surface = try view("Margen.TabCapsule", in: bar)
    }
    return surface.convert(surface.bounds, to: window).minY
}

@MainActor
private func assertReviewFooterVisible(
    _ last: UIView, in scroll: UIScrollView, tabs: MargenTabBarController, window: UIWindow,
    file: StaticString = #filePath, line: UInt = #line
) throws {
    window.layoutIfNeeded()
    let insets = scroll.adjustedContentInset
    let bottom = max(-insets.top, scroll.contentSize.height - scroll.bounds.height + insets.bottom)
    scroll.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
    window.layoutIfNeeded()
    let gap = try tabContentBoundary(of: tabs, in: window) - last.convert(last.bounds, to: window).maxY
    XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(last.convert(last.bounds, to: scroll)), file: file, line: line)
    XCTAssertGreaterThanOrEqual(gap, 12, "The final saved attempt must clear the tab bar", file: file, line: line)
}

private func captureLog(_ message: String) {
    FileHandle.standardError.write(Data("[MargenCapture] \(message)\n".utf8))
}

private final class HelpEvidenceURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "margen-fixture.invalid"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

private struct CapturedEvidence {
    let png: Data
    let appearance: String
    let textCategory: String
    let contrast: String
    let reduceTransparency: String
    let transparencySource: String
    let systemTransparency: String
}

@MainActor
private func capturePNG(
    named name: String, in window: UIWindow, traitSource: UIView? = nil,
    fixtureReduceTransparency: Bool? = nil, validate: (@MainActor () throws -> Void)? = nil
) async throws -> CapturedEvidence {
    captureLog("\(name): verify window begin")
    var visibleController = window.rootViewController
    while let presented = visibleController?.presentedViewController {
        visibleController = presented
    }
    guard !window.isHidden, visibleController?.viewIfLoaded?.window === window,
          window.bounds.width > 0, window.bounds.height > 0 else {
        throw CaptureError.notReady("\(name) has no visible window")
    }
    captureLog("\(name): verify window complete")

    captureLog("\(name): layoutIfNeeded begin")
    window.layoutIfNeeded()
    captureLog("\(name): layoutIfNeeded complete")

    await awaitCaptureDisplayCommit(in: window)

    if let validate {
        captureLog("\(name): validating the visible state")
        try validate()
    }
    let png: Data? = autoreleasepool {
        captureLog("\(name): UIGraphicsImageRenderer init begin")
        let renderer = UIGraphicsImageRenderer(size: window.bounds.size)
        captureLog("\(name): UIGraphicsImageRenderer init complete")
        var complete = false
        captureLog("\(name): renderer.image begin")
        let image = renderer.image { _ in
            captureLog("\(name): drawHierarchy begin")
            complete = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            captureLog("\(name): drawHierarchy complete (\(complete))")
        }
        captureLog("\(name): renderer.image complete")
        guard complete else { return nil }
        captureLog("\(name): pngData begin")
        let data = image.pngData()
        captureLog("\(name): pngData complete (\(data?.count ?? 0) bytes)")
        return data
    }
    guard let png else { throw CaptureError.image(name) }
    // Resolve the visible view after layout so a reader's theme or a sheet's
    // text override is recorded. A capture of a specific component can supply its view.
    var displayed = window.rootViewController
    while let controller = displayed {
        if let next = controller.presentedViewController
            ?? (controller as? UITabBarController)?.selectedViewController
            ?? (controller as? UINavigationController)?.visibleViewController {
            displayed = next
        } else {
            break
        }
    }
    let traits = (traitSource ?? displayed?.viewIfLoaded)?.traitCollection ?? window.traitCollection
    let systemReduced = UIAccessibility.isReduceTransparencyEnabled
    let capturedReduced = fixtureReduceTransparency ?? systemReduced
    return CapturedEvidence(
        png: png,
        appearance: traits.userInterfaceStyle == .dark ? "dark" : "light",
        textCategory: traits.preferredContentSizeCategory.rawValue,
        contrast: traits.accessibilityContrast == .high ? "high" : "normal",
        reduceTransparency: capturedReduced ? "reduced" : "standard",
        transparencySource: fixtureReduceTransparency == nil ? "system" : "fixture",
        systemTransparency: systemReduced ? "reduced" : "standard"
    )
}

private extension XCTestCase {
    @MainActor
    func capture(
        _ name: String, window: UIWindow, traitSource: UIView? = nil,
        fixtureReduceTransparency: Bool? = nil, validate: (@MainActor () throws -> Void)? = nil
    ) async throws {
        let png = try await capturePNG(
            named: name, in: window, traitSource: traitSource,
            fixtureReduceTransparency: fixtureReduceTransparency, validate: validate
        )
        attachCapture(png, named: name)
    }

    @MainActor
    func attachCapture(_ evidence: CapturedEvidence, named name: String) {
        captureLog("\(name): XCTAttachment init begin")
        let attachment = XCTAttachment(data: evidence.png, uniformTypeIdentifier: "public.png")
        captureLog("\(name): XCTAttachment init complete")
        attachment.name = [name, evidence.appearance, evidence.textCategory, evidence.contrast,
                           evidence.reduceTransparency, evidence.transparencySource, evidence.systemTransparency]
            .joined(separator: "__")
        attachment.lifetime = .keepAlways
        captureLog("\(name): add(attachment) begin")
        add(attachment)
        captureLog("\(name): add(attachment) complete (\(evidence.png.count) bytes)")
    }
}
