import Foundation

/// Keeps every imported source file inside the app container so reading never
/// depends on the original Files URL or a security-scoped bookmark.
enum DocumentStorage {
    static var rootDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Margen", isDirectory: true)
    }

    static var sourcesDirectory: URL {
        rootDirectory.appendingPathComponent("Sources", isDirectory: true)
    }

    static func prepare() throws {
        try FileManager.default.createDirectory(
            at: sourcesDirectory,
            withIntermediateDirectories: true
        )
    }

    /// Copies the selected file into the app container and returns its path
    /// relative to `sourcesDirectory`. The caller owns security-scoped access.
    static func storeCopy(of url: URL, documentID: UUID, extension pathExtension: String) throws -> String {
        try prepare()
        let fileName = "\(documentID.uuidString).\(pathExtension.lowercased())"
        let destination = sourcesDirectory.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        return fileName
    }

    static func sourceURL(relativePath: String) -> URL {
        sourcesDirectory.appendingPathComponent(relativePath)
    }

    static func deleteSource(relativePath: String?) {
        guard let relativePath else { return }
        try? FileManager.default.removeItem(at: sourceURL(relativePath: relativePath))
    }
}