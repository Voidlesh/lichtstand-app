import LichtstandKit
import LichtstandUI
import SwiftUI

/// Fensterbank mit Jahresmarken: Kalenderalter und biologisches Alter stehen als zwei Bögen darauf, dazwischen fällt Licht.
struct AltersSims: View {
    let chronological: Double, biological: Double
    /// So weit kann das Ergebnis höchstens abweichen: 10 Jahre jünger, 15 Jahre älter (`docs/BERECHNUNG.md`).
    private let youngerReach = 10.0, olderReach = 15.0
    private let sillTop: CGFloat = 112

    private var low: Double { chronological - youngerReach }
    private var high: Double { chronological + olderReach }
    private var shownBiological: Double { min(max(biological, low), high) }
    private var isYounger: Bool { biological <= chronological }
    private var light: Color { abs(biological - chronological) < 0.5 ? Theme.recovery : (isYounger ? Theme.good : Theme.attention) }

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 14
            let width = geo.size.width - inset * 2
            let calendarX = inset + width * CGFloat((chronological - low) / (high - low))
            let bodyX = inset + width * CGFloat((shownBiological - low) / (high - low))
            ZStack(alignment: .topLeading) {
                lightBand(from: min(calendarX, bodyX), to: max(calendarX, bodyX))
                sill(width: geo.size.width)
                ticks(inset: inset, width: width)
                window(filled: false, color: Theme.textSoft).position(x: calendarX, y: sillTop - 22)
                window(filled: true, color: light).position(x: bodyX, y: sillTop - 22)
                label("Kalender \(Format.number(chronological, digits: 1))", color: Theme.textSoft, x: calendarX, y: 12, total: geo.size.width)
                label("Biologisch \(Format.number(biological, digits: 1))", color: Theme.text, x: bodyX, y: 38, total: geo.size.width)
            }
        }
        .frame(height: 164)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Altersskala")
        .accessibilityValue("Kalenderalter \(Format.number(chronological, digits: 1)), biologisches Alter \(Format.number(biological, digits: 1))")
    }

    private func lightBand(from start: CGFloat, to end: CGFloat) -> some View {
        LinearGradient(colors: [light.opacity(0.05), light.opacity(0.55)], startPoint: .top, endPoint: .bottom)
            .frame(width: max(2, end - start), height: 46)
            .shadow(color: light.opacity(0.6), radius: 10)
            .offset(x: start, y: sillTop - 46)
    }

    private func sill(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(Theme.cardStrong).frame(width: width, height: 10)
            .overlay(alignment: .top) { Rectangle().fill(light.opacity(0.7)).frame(height: 1).padding(.horizontal, 4) }
            .offset(y: sillTop)
    }

    private func ticks(inset: CGFloat, width: CGFloat) -> some View {
        let years = Array(Int(low.rounded(.up))...Int(high.rounded(.down)))
        return ForEach(years, id: \.self) { year in
            let x = inset + width * CGFloat((Double(year) - low) / (high - low))
            let major = year % 5 == 0
            Rectangle().fill(major ? Theme.textSoft : Theme.textFaint.opacity(0.6))
                .frame(width: 1, height: major ? 10 : 5)
                .offset(x: x, y: sillTop + 14)
            if major {
                Text("\(year)").font(.caption2.monospacedDigit()).foregroundStyle(Theme.textFaint).fixedSize().position(x: x, y: sillTop + 36)
            }
        }
    }

    private func window(filled: Bool, color: Color) -> some View {
        ArchShape()
            .fill(filled ? color : Color.clear)
            .overlay { ArchShape().strokeBorder(filled ? Theme.text.opacity(0.7) : color, lineWidth: 1.5) }
            .frame(width: 22, height: 44)
            .shadow(color: filled ? color.opacity(0.7) : .clear, radius: 8)
    }

    private func label(_ text: String, color: Color, x: CGFloat, y: CGFloat, total: CGFloat) -> some View {
        let half: CGFloat = 70
        return Text(text).font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.6).frame(width: half * 2)
            .position(x: min(max(x, half), max(half, total - half)), y: y)
    }
}
