import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

struct KomplikationRund: View {
    let metric: Metric, snapshot: Snapshot?
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            MetricRing(metric: metric, snapshot: snapshot, size: 15, showsSymbol: true).padding(2.5)
        }
    }
}

struct KomplikationRechteck: View {
    let metric: Metric, snapshot: Snapshot?
    var body: some View {
        switch metric {
        case .energy: curve(snapshot?.energyCurve ?? [])
        case .stress: curve(snapshot?.stressCurve ?? [])
        default: threeValues
        }
    }

    private func curve(_ samples: [Sample]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) {
                Label(metric.title(snapshot), systemImage: metric.symbol).lineLimit(1).font(.caption2).foregroundStyle(metric.color).widgetAccentable().accessibilityLabel(metric.label(snapshot))
                Spacer(minLength: 2)
                Text.ganz(metric.text(snapshot)).font(.figure(21)).foregroundStyle(Theme.text)
            }.lineLimit(1).minimumScaleFactor(0.7)
            if samples.count > 1 {
                StillCurve(name: metric.name, samples: samples, color: metric.color)
            } else {
                Text.ganz(snapshot == nil ? "Öffne Lichtstand am iPhone." : "Noch keine Kurve.").font(.caption2).foregroundStyle(Theme.textSoft)
                Spacer(minLength: 0)
            }
        }
    }

    /// Der gewählte Wert steht zuerst, daneben die beiden anderen.
    private var threeValues: some View {
        let base: [Metric] = [.load, .recovery, .sleep]
        let all: [Metric] = [metric] + base.filter { $0 != metric }
        return VStack(spacing: 1) {
            HStack(spacing: 6) {
                ForEach(all, id: \.self) { item in
                    VStack(spacing: 1) {
                        MetricRing(metric: item, snapshot: snapshot, size: 18)
                        Text(item.name).font(.system(size: 10)).foregroundStyle(item == metric ? Theme.text : Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity)
                }
            }
            DemoLine(snapshot: snapshot)
        }
    }
}
