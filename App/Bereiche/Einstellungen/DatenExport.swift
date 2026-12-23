import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Exportdatei für den Speichern-Dialog; den Inhalt baut `UserExport` im Rechenkern.
struct JSONDokument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
