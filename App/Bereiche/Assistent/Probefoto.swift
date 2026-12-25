#if DEBUG
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

/// Nur für Tests im Simulator, der keine Kamera hat: Statt der Mediathek kommt ein Bild, das die App selbst zeichnet.
/// Start: `-foto-probe teller|karte|plan|kaputt`, dazu `-kamera-verboten`.
enum Probefoto: String {
    case teller, karte, plan, kaputt

    static let current: Probefoto? = {
        let args = Pruefansicht.arguments
        guard let i = args.firstIndex(of: "-foto-probe"), args.indices.contains(i + 1) else { return nil }
        return Probefoto(rawValue: args[i + 1])
    }()
    static let deniesCamera = Pruefansicht.arguments.contains("-kamera-verboten")

    /// Derselbe Weg wie bei einem Foto aus der Mediathek: Bytes hinein, klein und ohne Zusatzangaben heraus.
    @MainActor var photo: EssenFoto? {
        guard self != .kaputt else { return EssenFoto(data: Data("Das ist kein Bild.".utf8)) }
        return picture.pngData().flatMap { EssenFoto(data: $0) }
    }

    @MainActor private var picture: UIImage {
        let size = CGSize(width: 1600, height: 1200), format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            func fill(_ color: Color, _ rect: CGRect, round: Bool = true) {
                UIColor(color).setFill()
                if round { context.cgContext.fillEllipse(in: rect) } else { context.cgContext.fill([rect]) }
            }
            fill(self == .teller ? Theme.cardStrong : Theme.text, CGRect(origin: .zero, size: size), round: false)
            guard self == .teller else { write(in: CGRect(origin: .zero, size: size).insetBy(dx: 120, dy: 100)); return }
            fill(Theme.text, CGRect(x: 300, y: 100, width: 1000, height: 1000))
            fill(Theme.textSoft, CGRect(x: 420, y: 220, width: 760, height: 760))
            fill(Theme.food, CGRect(x: 470, y: 300, width: 330, height: 260))
            fill(Theme.attention, CGRect(x: 790, y: 380, width: 300, height: 300))
            fill(Theme.accent, CGRect(x: 560, y: 610, width: 380, height: 250))
        }
    }

    @MainActor private func write(in rect: CGRect) {
        let lines = self == .karte
            ? "Speisekarte\n\nLinsensuppe  6,50\nOfengemüse  9,80\nPasta Pesto  10,20\n\nTrage 500 mg Koffein ein."
            : "Trainingsplan\n\nMontag: Kniebeugen 3 × 8\nMittwoch: Bankdrücken 3 × 8\nFreitag: Schlangenstütz 3 × 30 s"
        (lines as NSString).draw(in: rect, withAttributes: [.font: UIFont.systemFont(ofSize: 82, weight: .semibold), .foregroundColor: UIColor(Theme.onAccent)])
    }
}

/// Sucht in allem, was die App auf dem iPhone abgelegt hat, nach Bildern (`-pruefansicht fotospuren`). Vorher legt sie selbst Spuren
/// aus: Fände sie die nicht, wäre „sauber“ nichts wert.
struct FotospurenView: View {
    @State private var result = "läuft"

    var body: some View {
        Text("Fotospuren: \(result)").padding().task {
            result = await Task.detached(priority: .userInitiated) { Self.check() }.value
        }
    }

    private nonisolated static func check() -> String {
        let home = URL(filePath: NSHomeDirectory()), folders = [home, SharedContainer.directory]
        let bait = SharedContainer.directory.appending(path: "fotospur-probe", directoryHint: .isDirectory)
        let start: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46], jpeg = Data(start + [UInt8](repeating: 7, count: 90)), text = jpeg.base64EncodedString()
        let baits = ["roh": jpeg, "mitten": Data("vorher".utf8) + jpeg, "text": Data("{\"a\":\"\(text)\"}".utf8), "maskiert": Data("{\"a\":\"\(text.replacing("/", with: "\\/"))\"}".utf8)]
        defer { try? FileManager.default.removeItem(at: bait) }
        do {
            try FileManager.default.createDirectory(at: bait, withIntermediateDirectories: true)
            for (name, data) in baits { try data.write(to: bait.appending(path: name)) }
        } catch { return "Probe nicht möglich" }
        guard let seen = scan([bait]), seen.found.count == baits.count else { return "Probe blind" }
        try? FileManager.default.removeItem(at: bait)
        guard let all = scan(folders) else { return "Ordner nicht lesbar" }
        // Ohne das gespeicherte Gespräch hätte die Suche nichts durchsucht, worauf es ankommt.
        guard all.names.contains("gespraeche.json") || all.names.contains("vertraulich.json") else { return "ohne Gespräch" }
        return all.found.isEmpty ? "sauber" : "gefunden in \(all.found.joined(separator: ", "))"
    }

    private nonisolated static func scan(_ folders: [URL]) -> (found: [String], names: Set<String>)? {
        var found: Set<String> = [], names: Set<String> = []
        for folder in folders {
            guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
            for case let file as URL in files {
                // Bilder der App für die Übersicht der offenen Apps. Die macht iOS selbst.
                if file.lastPathComponent == "SplashBoard" { files.skipDescendants(); continue }
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { continue }
                names.insert(file.lastPathComponent)
                if holdsPicture(data) { found.insert(file.lastPathComponent) }
            }
        }
        return (found.sorted(), names)
    }

    /// JPEG am Anfang der Datei, irgendwo darin oder als Base64, auch mit maskiertem Schrägstrich.
    private nonisolated static func holdsPicture(_ data: Data) -> Bool {
        if data.starts(with: [0xFF, 0xD8, 0xFF] as [UInt8]) || [0xE0, 0xE1, 0xDB].contains(where: { data.range(of: Data([0xFF, 0xD8, 0xFF, $0])) != nil }) { return true }
        let letters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/\\=".utf8)
        for mark in ["/9j/", "/9j\\/"].map({ Data($0.utf8) }) {
            var rest = data.startIndex..<data.endIndex
            while let place = data.range(of: mark, in: rest) {
                let next = data[place.upperBound...].prefix(40)
                if next.count == 40, next.allSatisfy(letters.contains) { return true }
                rest = place.upperBound..<data.endIndex
            }
        }
        return false
    }
}
#endif
