import Foundation

/// The three root destinations mirrored from `prototype/index.html`. Each tab
/// owns its own navigation stack so switching tabs keeps its return context.
enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case inicio
    case biblioteca
    case repaso

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inicio: "Inicio"
        case .biblioteca: "Biblioteca"
        case .repaso: "Repaso"
        }
    }

    var systemImage: String {
        switch self {
        case .inicio: "house"
        case .biblioteca: "books.vertical"
        case .repaso: "checkmark.circle"
        }
    }
}

enum HomeRoute: Hashable {
    case reader(UUID)
}

enum LibraryRoute: Hashable {
    case reader(UUID)
}

/// Routes inside the **Repaso** tab. A reader pushed from a citation sits above
/// the Repaso view, so going back restores the same quiz or result.
enum RepasoRoute: Hashable {
    case repaso(documentID: UUID, currentParagraphID: UUID?, initialSessionID: UUID?)
    case reader(documentID: UUID, paragraphID: UUID?)
}

/// Target of a Repaso citation, shared by both entry points: the **Repaso** tab
/// stack and the **Repaso** sheet opened from the reader. It only carries the
/// owning document and the verified source paragraph.
struct RepasoCitation: Identifiable, Hashable, Sendable {
    let documentID: UUID
    let paragraphID: UUID

    var id: String {
        "\(documentID.uuidString)-\(paragraphID.uuidString)"
    }

    /// A citation reader is pushed above the Repaso view, so its Back button
    /// returns to that same view. It never offers the Repaso shortcut again.
    var readerRoute: RepasoRoute {
        .reader(documentID: documentID, paragraphID: paragraphID)
    }
}

enum RepasoRouting {
    /// The citation keeps the document that owns the Repaso and the exact
    /// source paragraph the question quoted.
    static func citation(documentID: UUID, sourceParagraphID: UUID) -> RepasoCitation {
        RepasoCitation(documentID: documentID, paragraphID: sourceParagraphID)
    }

    static func citation(documentID: UUID, question: ReviewQuestion) -> RepasoCitation {
        citation(documentID: documentID, sourceParagraphID: question.sourceParagraphID)
    }

    static func citationRoute(documentID: UUID, sourceParagraphID: UUID) -> RepasoRoute {
        citation(documentID: documentID, sourceParagraphID: sourceParagraphID).readerRoute
    }

    static func citationRoute(documentID: UUID, question: ReviewQuestion) -> RepasoRoute {
        citation(documentID: documentID, question: question).readerRoute
    }
}