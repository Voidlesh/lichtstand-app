import SwiftUI
import UIKit

// Wegwerf-Probe: Wo bricht iOS Wörter mit weichem Trennzeichen, je Sprache und Schreibweise? Nur Beispieltext.

let shy: Character = "\u{AD}"
let argumente = ProcessInfo.processInfo.arguments
func wert(_ name: String) -> String? { argumente.firstIndex(of: name).flatMap { argumente.indices.contains($0 + 1) ? argumente[$0 + 1] : nil } }
func melde(_ text: String) { print("P| " + text); fflush(stdout) }
var start = Date()

let alleSprachen = ["en", "de", "et", "sl", "lt", "lv", "is", "cs", "sk", "bg", "hr", "sr", "bs", "mk", "sq", "ro", "hu", "pl", "fi", "nb", "da", "sv", "nl", "tr", "uk", "ru", "el", "ca", "eu", "gl", "ga", "cy", "af", "lb", "fo", "ka", "hy", "id", "ms", "vi", "ja", "und", "zxx", "mis"]
let sprachen = wert("-sprachen")?.split(separator: ",").map(String.init) ?? ["en", "de", "et", "sl", "lt", "lv", "is", "sk", "bg", "sq", "ka", "zxx", "und"]

enum Schreibweise: String, CaseIterable {
    case ohne, weich, geklebt
    func setze(_ text: String) -> String {
        switch self {
        case .ohne: return text
        case .weich: return LineBreaks.marked(text)
        case .geklebt:
            // Zwischen allen anderen Buchstaben eines Worts mit Trennstelle steht „hier nicht trennen“.
            return LineBreaks.marked(text).split(separator: " ", omittingEmptySubsequences: false).map { part -> String in
                guard part.contains(shy) else { return String(part) }
                var out = "", last: Character?
                for c in part { if let last, last.isLetter, c.isLetter { out += "\u{2060}" }; out.append(c); last = c }
                return out
            }.joined(separator: " ")
        }
    }
}

final class Kasten { var zeilen: [String] = [] }

@MainActor func lies(_ value: Text.LayoutKey.Value, _ text: String, _ box: Kasten) {
    let units = Array(text.utf16)
    var found: [String] = []
    for anchored in value {
        var starts: [Text.Layout.CharacterIndex] = []
        for line in anchored.layout {
            var first: Text.Layout.CharacterIndex?
            for run in line { for index in run.characterIndices { if first == nil || index < first! { first = index } } }
            if let first { starts.append(first) }
        }
        guard let base = starts.min() else { continue }
        for (number, one) in starts.enumerated() {
            let from = base.distance(to: one), to = number + 1 < starts.count ? base.distance(to: starts[number + 1]) : units.count
            guard from >= 0, to <= units.count, from < to else { found.append("?\(from)-\(to)"); continue }
            found.append(String(decoding: units[from..<to], as: UTF16.self))
        }
    }
    box.zeilen = found
}

struct Zeile: View {
    let text: String, sprache: String, breite: CGFloat, groesse: DynamicTypeSize, box: Kasten?
    var body: some View {
        let shown = Text(verbatim: text).typesettingLanguage(Locale.Language(identifier: sprache))
        Group {
            if let box { shown.overlayPreferenceValue(Text.LayoutKey.self) { value in let _ = lies(value, text, box); Color.clear } } else { shown }
        }
        .font(.body).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true).frame(width: breite, alignment: .leading).background(.white)
        .environment(\.dynamicTypeSize, groesse)
    }
}

@MainActor func bild(_ view: some View) -> CGImage? { autoreleasepool { let r = ImageRenderer(content: view); r.scale = 2; return r.cgImage } }

func punkte(_ image: CGImage) -> [UInt8] {
    var data = [UInt8](repeating: 255, count: image.width * image.height)
    data.withUnsafeMutableBytes { raw in
        let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return data
}

@MainActor var bekannt: [String: CGFloat] = [:]
@MainActor func natuerlich(_ text: String, _ size: DynamicTypeSize) -> CGFloat {
    let key = "\(size) \(text)"
    if let known = bekannt[key] { return known }
    let new = CGFloat(bild(Text(verbatim: text).font(.body).fixedSize().environment(\.dynamicTypeSize, size))?.width ?? 0) / 2
    bekannt[key] = new
    return new
}

let sichtbar = { (text: String) -> String in String(text.map { $0 == shy ? "¬" : $0 == "\u{200B}" ? "¦" : $0 == "\u{2060}" ? "_" : $0 == "\u{A0}" ? "~" : $0 }).replacingOccurrences(of: "_", with: "") }

/// Ein Umbruch, den niemand vorgesehen hat.
func fehler(_ zeilen: [String]) -> [String] {
    guard zeilen.count > 1 else { return [] }
    return (1..<zeilen.count).compactMap { i -> String? in
        guard let last = zeilen[i - 1].last(where: { $0 != "\u{2060}" }), let next = zeilen[i].first(where: { $0 != "\u{2060}" }) else { return "leer" }
        if last.isWhitespace || last == shy || last == "\u{200B}" || last == "-" { return "“,.;)!?".contains(next) ? "Zeichen allein: \(sichtbar(zeilen[i - 1]))/\(sichtbar(zeilen[i]))" : nil }
        return "\(sichtbar(zeilen[i - 1]))/\(sichtbar(zeilen[i]))"
    }
}

@MainActor func tabelle() {
    melde("Trennwörterbuch: " + alleSprachen.map { "\($0)=\(CFStringIsHyphenationAvailableForLocale(CFLocaleCreate(nil, CFLocaleIdentifier($0 as CFString))) ? 1 : 0)" }.joined(separator: " "))
    let woerter = ["Gesundheitswerte", "Wiederholung", "Herzfrequenzvariabilität", "umgerechnet", "verschwinden", "eingetragen", "Schlafdefizit", "eingestellten", "Hintergrundaktualisierung", "nachgetragen", "Wert Gesundheitswerte sind nicht dabei", "für eine Wiederholung"]
    let saetze = ["Tippe auf „Hinzufügen“ oder „Add“, dann", "Tippe auf „+“, dann weiter", "am 28. Dez. 2026", "nach 30 Tagen, nur dann", "„Wie geht es?“ steht da", "ein kurzer Text ohne lange Worte (Klammer) und 7 Std. 8 Min."]
    for groesse in [DynamicTypeSize.large, .accessibility5] {
        for sprache in sprachen { for weise in Schreibweise.allCases {
            var schlecht: [String: Int] = [:], gelesen = 0, abweichend = 0, hoehen = 0, mehr: Set<String> = []
            for text in woerter + saetze {
                let shown = weise.setze(text), isWord = !text.contains("„") && !text.contains("30") && !text.contains("28") && !text.contains("kurzer")
                if weise == .ohne, isWord { continue }
                // Schmaler als das breiteste Stück darf es nicht werden, dann wäre ein harter Bruch richtig.
                let teile = shown.split(whereSeparator: { ($0.isWhitespace && $0 != "\u{A0}") || $0 == shy || $0 == "\u{200B}" }).map { String($0) + (shown.contains(shy) ? "-" : "") }
                let least = teile.map { natuerlich($0, groesse) }.max() ?? 100, most = natuerlich(shown, groesse)
                let step: CGFloat = groesse == .large ? 6 : 22
                var breite = (least + 2).rounded(.up)
                while breite < min(most + step, groesse == .large ? 330 : 900) {
                    let box = Kasten()
                    let a = bild(Zeile(text: shown, sprache: sprache, breite: breite, groesse: groesse, box: box)), b = bild(Zeile(text: shown, sprache: sprache, breite: breite, groesse: groesse, box: nil))
                    gelesen += 1
                    if box.zeilen.isEmpty { mehr.insert("nichts gelesen") }
                    for one in fehler(box.zeilen) { schlecht[one, default: 0] += 1 }
                    if let a, let b {
                        if a.height != b.height || punkte(a) != punkte(b) { abweichend += 1 }
                        // Gemessen gegen gezeichnet: Bis in die letzte Zeile der gemessenen Höhe muss Tinte liegen, und darunter nichts fehlen.
                        let zeile = CGFloat(b.height) / CGFloat(max(box.zeilen.count, 1)), eine = groesse == .large ? 20.33 : 62.0
                        if abs(zeile / 2 - eine) > eine * 0.12 { hoehen += 1; mehr.insert("Höhe je Zeile \(Int(zeile / 2)) bei \(sichtbar(shown).prefix(30))") }
                    }
                    breite += step
                }
            }
            let list = schlecht.sorted { $0.value > $1.value }.prefix(14).map { "[\($0.key)]×\($0.value)" }.joined(separator: " ")
            melde("\(groesse) \(sprache) \(weise.rawValue): \(schlecht.values.reduce(0, +)) falsch von \(gelesen), Bild anders \(abweichend), Höhe \(hoehen) \(mehr.sorted().prefix(3)) \(list)")
        } }
        melde("Zeit \(Int(Date().timeIntervalSince(start))) s")
    }
    melde("FERTIG")
}

/// Bild zum Ansehen: dieselben Wörter, je Sprache eine Spalte.
struct Galerie: View {
    let groesse: DynamicTypeSize, weise: Schreibweise
    var body: some View {
        let isLarge = groesse != .large
        let texte = isLarge ? ["Gesundheitswerte", "Wiederholung", "Herzfrequenzvariabilität", "Tippe auf „Hinzufügen“ oder", "auf „+“, dann"]
            : ["Gesundheitswerte sind nicht dabei.", "Gewicht für eine Wiederholung", "Herzfrequenzvariabilität", "in dein Gewicht umgerechnet", "Vertrauliche verschwinden nach", "gestern eingetragen", "„Hinzufügen“ oder „Add“, dann", "am 28. Dez. 2026"]
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "\(weise.rawValue): " + sprachen.prefix(isLarge ? 1 : 3).joined(separator: " | ")).font(.system(size: 14))
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(sprachen.prefix(isLarge ? 1 : 3)), id: \.self) { sprache in
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(texte, id: \.self) { text in
                            Text(verbatim: weise.setze(text)).typesettingLanguage(Locale.Language(identifier: sprache)).font(.body).fixedSize(horizontal: false, vertical: true)
                                .frame(width: isLarge ? 350 : 116, alignment: .leading).border(.red.opacity(0.4))
                        }
                    }
                }
            }
        }
        .environment(\.dynamicTypeSize, groesse).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.white).foregroundStyle(.black)
    }
}

/// Die echten Bausteine der App, in denen die Schriftgröße im Betrieb wechselt.
struct Echt: View {
    @State private var isOn = true
    var body: some View {
        let _ = melde("gezeichnet ab \(Schriftgrad.shared.letters) Buchstaben")
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text.ganz("Gesundheitswerte sind nicht dabei.").frame(width: 210, alignment: .leading).border(.red)
                Text.ganz("Geschätztes Gewicht, umgerechnet").frame(width: 260, alignment: .leading).border(.red)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                    ForEach(["Vertrauliche verschwinden", "Herzfrequenzvariabilität", "Hintergrundaktualisierung"], id: \.self) { Text.ganz($0).frame(maxWidth: .infinity, alignment: .leading).border(.blue) }
                }
                Button(ganz: "Heute selbst eingetragen") {}.frame(width: 190).border(.green)
                Toggle(ganz: "Tippe auf „Hinzufügen“ oder „Add“, dann", isOn: $isOn).border(.green)
                Text.ganz("Zwischenblutung", isNarrow: true).frame(width: 90).border(.orange)
                WeckerProbetext()
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white).foregroundStyle(.black).umbruchwache()
    }
}
struct WeckerProbetext: View { var body: some View { Text.ganz(LineBreaks.wake("Unklar, ob das iPhone heute um 07:00 klingelt. Sieh dort nach.")).font(.footnote).frame(width: 150, alignment: .leading).border(.purple) } }

struct Tabelle: View { var body: some View { Text(verbatim: "Tabelle").task { try? await Task.sleep(for: .seconds(1)); tabelle(); exit(0) } } }

@main struct ProbeApp: App {
    init() {
        if let sprache = wert("-echte-sprache") { Umbruchwache.language = Locale.Language(identifier: sprache) }
        setvbuf(stdout, nil, _IONBF, 0)
    }
    var body: some Scene {
        WindowGroup {
            switch wert("-modus") {
            case "bild": Galerie(groesse: argumente.contains("-gross") ? .accessibility5 : .large, weise: Schreibweise(rawValue: wert("-weise") ?? "weich") ?? .weich)
            case "echt": Echt().schriftgradMelden()
            default: Tabelle()
            }
        }
    }
}
