import SwiftUI

func heat(_ v: Double) -> Color { v > 85 ? .red : v > 55 ? .orange : .green }

struct Spark: View {
    let data: [Double]; let maxV: Double; let color: Color
    var body: some View {
        GeometryReader { g in
            let n = max(data.count - 1, 1)
            let pts = data.enumerated().map { CGPoint(x: g.size.width * CGFloat($0.offset) / CGFloat(n),
                                                     y: g.size.height * (1 - CGFloat(min($0.element / maxV, 1)))) }
            ZStack {
                Path { p in guard let f = pts.first else { return }
                    p.move(to: CGPoint(x: f.x, y: g.size.height)); pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height)) }
                    .fill(LinearGradient(colors: [color.opacity(0.45), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                Path { p in guard let f = pts.first else { return }; p.move(to: f); pts.dropFirst().forEach { p.addLine(to: $0) } }
                    .stroke(color, lineWidth: 1.5)
            }
        }
    }
}

struct Bar: View {
    let label: String; let frac: Double; let right: String; let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(label).font(.caption).foregroundStyle(.secondary); Spacer(); Text(right).font(.caption.monospacedDigit()) }
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                GeometryReader { g in Capsule().fill(color).frame(width: g.size.width * CGFloat(min(max(frac, 0), 1))) }
            }.frame(height: 6)
        }
    }
}

struct SpeedTile: View {
    let title: String; let s: SpeedState; let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(s.live ? color : Color.gray.opacity(0.4)).frame(width: 6, height: 6)
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if s.active > 0 { Text("×\(s.active)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(s.value > 0 ? String(format: "%.0f", s.value) : "—")
                    .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(s.live ? color : .secondary)
                Text("tok/s").font(.caption2).foregroundStyle(.secondary)
            }
            Spark(data: s.hist, maxV: max(s.hist.max() ?? 1, 1), color: color).frame(height: 22).opacity(s.live ? 1 : 0.5)
            Text((s.avg.map { String(format: "avg %.0f · ", $0) } ?? "") + (s.live ? "live" : "idle"))
                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    }
}

struct EngineCard: View {
    let e: EngineState
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(e.up ? Color.green : Color.gray.opacity(0.4)).frame(width: 8, height: 8)
                Text(e.cfg.name).font(.callout)
                Text(e.cfg.hostPort).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Text(e.up ? e.model : (e.checked ? "down" : "…")).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            if e.up {
                if e.hasSpeed {
                    HStack(spacing: 8) {
                        SpeedTile(title: "Generation", s: e.decode, color: .green)
                        SpeedTile(title: "Prefill", s: e.prefill, color: .cyan)
                    }
                    Text("Today: \(Fmt.big(e.todayOut)) out · \(Fmt.big(e.todayIn)) in")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                if !e.stats.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                        ForEach(e.stats) { r in
                            HStack(spacing: 4) {
                                Text(r.label).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 2)
                                Text(r.value).font(.caption.monospacedDigit()).foregroundStyle(r.warn ? Color.orange : .primary)
                            }
                        }
                    }
                }
                ForEach(e.bars) { b in
                    Bar(label: b.label, frac: b.frac, right: b.right, color: b.level == 2 ? .red : b.level == 1 ? .orange : .blue)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.25)))
    }
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct SystemSection: View {
    @ObservedObject var m: Monitor
    var body: some View {
        if let s = m.sample {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("GPU").font(.headline)
                    Text(String(format: "%.0f%%", s.gpu)).font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(heat(s.gpu))
                    Spacer()
                    Text("\(s.freq) MHz · \(Int(s.temp))°C · \(String(format: "%.1f", s.watts)) W").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spark(data: m.gpuHist, maxV: 100, color: heat(s.gpu)).frame(height: 46)
                Bar(label: "GPU memory in use / allocated", frac: s.memUsed / max(s.memAlloc, 1),
                    right: "\(Fmt.gb(s.memUsed)) / \(Fmt.gb(s.memAlloc))", color: .purple)
                Bar(label: "Unified RAM", frac: s.ram / max(s.ramTotal, 1),
                    right: "\(Fmt.gb(s.ram)) / \(Fmt.gb(s.ramTotal))", color: s.pressure > 1 ? .red : .blue)
                Bar(label: "Swap", frac: s.swap / 10_737_418_240, right: Fmt.gb(s.swap), color: s.swap > 4e9 ? .orange : .teal)
                HStack { Text("Package power").font(.caption).foregroundStyle(.secondary); Spacer()
                    Text(String(format: "%.0f W", s.chipW)).font(.caption.monospacedDigit()) }
                Spark(data: m.powerHist, maxV: 120, color: .yellow).frame(height: 24)
            }
        } else if m.macmonAvailable {
            Text("Waiting for macmon…").foregroundStyle(.secondary)
        } else {
            Text("brew install macmon for GPU/power stats").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct Panel: View {
    @ObservedObject var m: Monitor
    /// Snapshot mode: no ScrollView / checkbox (ImageRenderer can't draw AppKit-backed views).
    var staticRender = false
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SystemSection(m: m)
            Divider()
            if let e = m.configError { Text(e).font(.caption).foregroundStyle(.red) }
            let list = m.visibleEngines
            if list.isEmpty {
                Text(m.engines.isEmpty ? "No engines configured." : "No engines are up.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if list.count <= 2 || staticRender {
                VStack(spacing: 10) { ForEach(list) { EngineCard(e: $0) } }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) { ForEach(list) { EngineCard(e: $0) } }
                        .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
                }
                .frame(height: listHeight > 0 ? min(listHeight, 600) : nil)
                .onPreferenceChange(HeightKey.self) { listHeight = $0 }
            }
            Divider()
            if !staticRender {
            Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox).font(.caption)
            }
            if let err = m.loginError { Text(err).font(.caption2).foregroundStyle(.red) }
            HStack(spacing: 14) {
                Button("Open config") { m.openConfig() }
                Button("Reload") { m.reload() }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            .buttonStyle(.plain).font(.caption)
        }
        .padding(14).frame(width: 360)
    }
}
