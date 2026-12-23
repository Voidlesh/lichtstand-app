import Foundation
import LichtstandKit

/// Eine kleine JSON-Datei in der App Group der Uhr.
struct LocalFile<Value: Codable> {
    let name: String
    private var url: URL { SharedContainer.directory.appendingPathComponent(name) }

    func load() -> Value? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } }

    func save(_ value: Value?) throws {
        guard let value else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try FileManager.default.createDirectory(at: SharedContainer.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
