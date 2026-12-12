import SwiftUI
import ServiceManagement

@MainActor final class Monitor: ObservableObject {
    @Published var config = AppConfig(engines: [])
    @Published var configError: String?
    @Published var sample: Sample?
    @Published var gpuHist: [Double] = []
    @Published var powerHist: [Double] = []
    @Published var engines: [EngineState] = []
    @Published var macmonAvailable = false
    @Published var loginError: String?
    @Published var launchAtLogin = false

    private var sys: SystemMonitor?
    private var sysPath: String??
    private var cfgMTime: Date?
    private var generation = 0

    init() {
        reload()
        refreshLoginState()
        Task { await pollLoop() }
        Task { await configLoop() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sys?.stop() }
        }
    }

    func reload() {
        let (c, err) = ConfigStore.load()
        cfgMTime = ConfigStore.mtime()
        config = c; configError = err
        generation += 1
        engines = c.engines.map { EngineState(ResolvedEngine($0)) }
        let path = SystemMonitor.locate(c.macmonPath)
        if sysPath == nil || sysPath! != path {
            sys?.stop()
            sysPath = .some(path)
            macmonAvailable = path != nil
            sample = nil; gpuHist = []; powerHist = []
            sys = SystemMonitor(path: path) { [weak self] s in
                Task { @MainActor in
                    guard let self else { return }
                    self.sample = s
                    self.gpuHist = Array((self.gpuHist + [s.gpu]).suffix(90))
                    self.powerHist = Array((self.powerHist + [s.chipW]).suffix(90))
                }
            }
        }
    }

    private func configLoop() async {
        while true {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if ConfigStore.mtime() != cfgMTime { reload() }
        }
    }

    private func pollLoop() async {
        while true {
            let gen = generation
            let cfgs = engines.map { $0.cfg }
            let results = await withTaskGroup(of: (Int, FetchResult).self) { g -> [(Int, FetchResult)] in
                for (i, c) in cfgs.enumerated() { g.addTask { (i, await Fetcher.fetch(c)) } }
                var out: [(Int, FetchResult)] = []
                for await r in g { out.append(r) }
                return out
            }
            if gen == generation {
                for (i, r) in results where i < engines.count { engines[i].apply(r) }
            }
            try? await Task.sleep(nanoseconds: UInt64(config.poll * 1_000_000_000))
        }
    }

    var visibleEngines: [EngineState] {
        engines.filter { !config.hideDown || $0.up || !$0.checked }
    }

    var liveTPS: Double { engines.filter { $0.decode.live }.reduce(0) { $0 + $1.decode.value } }

    var menuTitle: String {
        var parts: [String] = []
        if let s = sample {
            var t = "▦"
            if config.showGPU { t += String(format: " %.0f%%", s.gpu) }
            if config.showPower { t += String(format: " %.0fW", s.watts) }
            parts.append(t)
        } else { parts.append(macmonAvailable ? "▦" : (liveTPS > 0 && config.showTPS ? "▦" : "▦ LLM")) }
        if config.showTPS, liveTPS > 0 { parts.append(String(format: "%.0f t/s", liveTPS)) }
        return parts.joined(separator: " · ")
    }

    func openConfig() { NSWorkspace.shared.open(ConfigStore.url) }

    func refreshLoginState() { launchAtLogin = SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        refreshLoginState()
    }
}

struct InferenceWidgetApp: App {
    @StateObject private var m = Monitor()
    var body: some Scene {
        MenuBarExtra {
            Panel(m: m)
        } label: {
            Text(m.menuTitle).monospacedDigit()
        }
        .menuBarExtraStyle(.window)
    }
}

@main enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let secs = i + 2 < args.count ? Double(args[i + 2]) ?? 4 : 4
            MainActor.assumeIsolated { Snapshot.run(path: args[i + 1], seconds: secs) }
            exit(0)
        }
        if CommandLine.arguments.contains("--selftest") {
            SelfTest.run()
            exit(0)
        }
        InferenceWidgetApp.main()
    }
}
