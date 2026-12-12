import Foundation

struct StatRow: Identifiable { let id: String; var label: String; var value: String; var warn: Bool }
struct BarRow: Identifiable {
    let id: String; var label: String; var frac: Double; var right: String
    var level: Int  // 0 ok, 1 warn, 2 critical
}

struct SpeedState {
    var value = 0.0
    var live = false
    var avg: Double?
    var active = 0
    var hist: [Double] = []
}

struct FetchResult {
    var healthOK: Bool
    var model: String
    var loaded: [(name: String, vram: Double)]
    var scrape: Scrape?
}

/// Per-engine state, updated from each poll's result. Plain value type so it can be tested headless.
struct EngineState: Identifiable {
    var id: String { "\(cfg.name)|\(cfg.baseURL)" }
    let cfg: ResolvedEngine
    var checked = false
    var up = false
    var model = ""
    var decode = SpeedState()
    var prefill = SpeedState()
    var hasSpeed = false
    var queued = 0
    var stats: [StatRow] = []
    var bars: [BarRow] = []
    var todayOut = 0.0
    var todayIn = 0.0
    private var prev: Scrape?
    private var histLast: [String: Double] = [:]
    private var persist: Bool

    init(_ cfg: ResolvedEngine, persist: Bool = true) {
        self.cfg = cfg; self.persist = persist
        if persist { (todayOut, todayIn) = Today.load(cfg.name) }
    }

    mutating func apply(_ r: FetchResult) {
        checked = true
        let wasUp = up
        up = r.healthOK
        model = up ? r.model : ""
        guard up || (r.scrape != nil && cfg.type == "prometheus") else {
            decode.live = false; prefill.live = false; prev = nil
            decode.hist = (decode.hist + [0]).suffix(60).map { $0 }
            prefill.hist = (prefill.hist + [0]).suffix(60).map { $0 }
            stats = []; bars = []
            return
        }
        _ = wasUp
        guard let sc = r.scrape else {
            // Engine without metrics (ollama/openai): only show loaded models.
            stats = r.loaded.map { StatRow(id: "m-" + $0.name, label: $0.name, value: Fmt.gb($0.vram), warn: false) }
            return
        }
        let m = cfg.metrics
        if m.decodeTokens != nil || m.prefillTokens != nil { hasSpeed = true }
        let wall = prev.map { sc.time.timeIntervalSince($0.time) } ?? 0
        var dec = decode, pre = prefill
        let dOut = Self.update(&dec, cfg, prev, tokens: m.decodeTokens, time: m.decodeTime, active: m.decodeActive, sc, wall)
        let dIn = Self.update(&pre, cfg, prev, tokens: m.prefillTokens, time: m.prefillTime, active: m.prefillActive, sc, wall)
        decode = dec; prefill = pre
        if let q = m.queued, let v = sc.value(q) { queued = Int(v) }
        if persist, dOut > 0 || dIn > 0 { (todayOut, todayIn) = Today.add(cfg.name, out: dOut, in: dIn) }
        buildStats(sc)
        stats += r.loaded.map { StatRow(id: "m-" + $0.name, label: $0.name, value: Fmt.gb($0.vram), warn: false) }
        prev = sc
    }

    /// Returns the positive token delta seen this poll.
    private static func update(_ s: inout SpeedState, _ cfg: ResolvedEngine, _ prev: Scrape?, tokens: String?, time: String?, active: String?,
                                 _ sc: Scrape, _ wall: Double) -> Double {
        s.active = active.flatMap { sc.value($0) }.map { Int($0) } ?? 0
        var speed: Double?
        var dTok = 0.0
        if let t = tokens, let cur = sc.value(t), let p = prev?.value(t), cur > p {
            dTok = cur - p
            var dTime = 0.0
            if let tk = time, let ct = sc.value(tk), let pt = prev?.value(tk) { dTime = (ct - pt) * cfg.scale }
            let denom = time != nil && dTime > 0 ? dTime : wall
            if denom > 0 { speed = dTok / denom }
        }
        if let sp = speed { s.value = sp }
        s.live = dTok > 0
        s.hist = Array((s.hist + [speed ?? 0]).suffix(60))
        if let t = tokens, let k = time, let ct = sc.value(t), let cw = sc.value(k), cw > 0 {
            s.avg = ct / (cw * cfg.scale)
        } else { s.avg = nil }
        return dTok
    }

    private mutating func buildStats(_ sc: Scrape) {
        var rows: [StatRow] = []
        for (i, spec) in cfg.stats.enumerated() {
            var v: Double
            if spec.format == "hist_ms" {
                guard let s = sc.byName[spec.metric + "_sum"], let c = sc.byName[spec.metric + "_count"] else { continue }
                if let ps = prev?.byName[spec.metric + "_sum"], let pc = prev?.byName[spec.metric + "_count"], c > pc, s >= ps {
                    v = (s - ps) / (c - pc)
                } else if let last = histLast[spec.metric] { v = last }
                else if c > 0 { v = s / c } else { continue }
                histLast[spec.metric] = v
            } else {
                guard let x = sc.value(spec.metric) else { continue }
                v = x
            }
            let warn = (spec.warnAbove.map { v > $0 } ?? false) || (spec.warnBelow.map { v < $0 } ?? false)
            rows.append(StatRow(id: "s\(i)", label: spec.label, value: Fmt.stat(v, spec.format), warn: warn))
        }
        stats = rows
        var bs: [BarRow] = []
        for (i, b) in cfg.bars.enumerated() {
            guard let u = sc.value(b.used), let l = sc.value(b.limit), l > 0 else { continue }
            let f = u / l
            let w = b.warnAt ?? 0.9
            let right = b.format == "number" ? "\(Int(u)) / \(Int(l))" : "\(Fmt.gb(u)) / \(Fmt.gb(l))"
            bs.append(BarRow(id: "b\(i)", label: b.label, frac: f, right: right, level: f >= 0.97 ? 2 : (f >= w ? 1 : 0)))
        }
        bars = bs
    }
}

enum Fmt {
    static func gb(_ b: Double) -> String { String(format: "%.1f GB", b / 1_073_741_824) }
    static func stat(_ v: Double, _ f: String) -> String {
        switch f {
        case "pct": return String(format: "%.0f%%", v)
        case "ratio_pct": return String(format: "%.0f%%", v * 100)
        case "ms": return String(format: "%.0f ms", v)
        case "s_ms", "hist_ms": return String(format: "%.0f ms", v * 1000)
        case "bytes": return gb(v)
        default: return String(format: "%.0f", v)
        }
    }
    static func big(_ v: Double) -> String {
        if v >= 1e9 { return String(format: "%.1fB", v / 1e9) }
        if v >= 1e6 { return String(format: "%.1fM", v / 1e6) }
        if v >= 1e3 { return String(format: "%.1fK", v / 1e3) }
        return String(format: "%.0f", v)
    }
}

/// Per-day token totals persisted in UserDefaults.
enum Today {
    private static let d = UserDefaults.standard
    private static func day() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }
    private static func keys(_ n: String) -> (String, String, String) {
        ("today.\(n).day", "today.\(n).out", "today.\(n).in")
    }
    static func load(_ n: String) -> (Double, Double) {
        let k = keys(n)
        guard d.string(forKey: k.0) == day() else { return (0, 0) }
        return (d.double(forKey: k.1), d.double(forKey: k.2))
    }
    static func add(_ n: String, out: Double, in i: Double) -> (Double, Double) {
        let k = keys(n)
        var (o, p) = load(n)
        o += max(out, 0); p += max(i, 0)
        d.set(day(), forKey: k.0); d.set(o, forKey: k.1); d.set(p, forKey: k.2)
        return (o, p)
    }
}

enum Fetcher {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 2
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func get(_ url: String) async -> (Data, Int)? {
        guard let u = URL(string: url) else { return nil }
        guard let (d, r) = try? await session.data(from: u), let h = r as? HTTPURLResponse else { return nil }
        return (d, h.statusCode)
    }

    static func fetch(_ e: ResolvedEngine) async -> FetchResult {
        var res = FetchResult(healthOK: false, model: "", loaded: [], scrape: nil)
        async let metrics: (Data, Int)? = e.fetchMetrics ? get(e.baseURL + e.metricsPath) : nil
        let doHealth = e.type != "prometheus" || e.explicitHealth
        if doHealth, let (data, code) = await get(e.baseURL + e.healthPath), code == 200 {
            res.healthOK = true
            let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if e.type == "ollama" {
                let ms = o?["models"] as? [[String: Any]] ?? []
                res.loaded = ms.map { (($0["name"] as? String) ?? "?", ($0["size_vram"] as? NSNumber)?.doubleValue ?? 0) }
                res.model = res.loaded.first?.name ?? ""
            } else if let id = (o?["data"] as? [[String: Any]])?.first?["id"] as? String {
                res.model = id.split(separator: "/").last.map(String.init) ?? id
            }
        }
        if let (data, code) = await metrics, code == 200, let text = String(data: data, encoding: .utf8) {
            res.scrape = Scrape.parse(text)
            if !doHealth { res.healthOK = true }
        }
        return res
    }
}
