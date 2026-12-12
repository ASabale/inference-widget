import Foundation

/// Headless check: scrape every configured engine twice and print what the UI would show.
enum SelfTest {
    static func run() {
        let (cfg, err) = ConfigStore.load()
        if let err { print("config: \(err)") }
        print("config: \(ConfigStore.url.path), \(cfg.engines.count) engine(s)")
        let sema = DispatchSemaphore(value: 0)
        Task.detached {
            var states = cfg.engines.map { EngineState(ResolvedEngine($0), persist: false) }
            for round in 1...2 {
                for i in states.indices { states[i].apply(await Fetcher.fetch(states[i].cfg)) }
                if round == 1 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            }
            for e in states { report(e) }
            sema.signal()
        }
        sema.wait()
    }

    static func report(_ e: EngineState) {
        print("\n== \(e.cfg.name) [\(e.cfg.type)] \(e.cfg.hostPort)")
        print("health: \(e.up ? "up" : "DOWN")  model: \(e.model.isEmpty ? "-" : e.model)")
        if e.hasSpeed {
            for (n, s) in [("decode", e.decode), ("prefill", e.prefill)] {
                print(String(format: "%@: %.1f tok/s %@  avg %@  active %d", n, s.value, s.live ? "live" : "idle",
                             s.avg.map { String(format: "%.1f", $0) } ?? "n/a", s.active))
            }
            print("queued: \(e.queued)")
        }
        for r in e.stats { print("stat  \(r.label): \(r.value)\(r.warn ? "  (warn)" : "")") }
        for b in e.bars { print(String(format: "bar   %@: %@ (%.0f%%) level %d", b.label, b.right, b.frac * 100, b.level)) }
    }
}
