import Foundation

struct Sample {
    var gpu = 0.0, watts = 0.0, freq = 0, temp = 0.0
    var memUsed = 0.0, memAlloc = 0.0, ram = 0.0, ramTotal = 0.0
    var swap = 0.0, pressure = 0, chipW = 0.0
}

/// Runs `macmon pipe` and reports parsed samples.
final class SystemMonitor {
    private var proc: Process?
    let path: String?

    static func locate(_ configured: String?) -> String? {
        let fm = FileManager.default
        if let c = configured, !c.isEmpty {
            let p = (c as NSString).expandingTildeInPath
            return fm.isExecutableFile(atPath: p) ? p : nil
        }
        var dirs = ["/opt/homebrew/bin", "/usr/local/bin"]
        dirs += (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return dirs.map { $0 + "/macmon" }.first { fm.isExecutableFile(atPath: $0) }
    }

    init(path: String?, onSample: @escaping @Sendable (Sample) -> Void) {
        self.path = path
        guard let path else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["pipe", "-i", "1000"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        var buf = Data()
        pipe.fileHandleForReading.readabilityHandler = { h in
            let chunk = h.availableData
            if chunk.isEmpty { h.readabilityHandler = nil; return }
            buf.append(chunk)
            while let nl = buf.firstIndex(of: 10) {
                let line = buf.subdata(in: buf.startIndex..<nl); buf.removeSubrange(buf.startIndex...nl)
                guard let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                let m = j["memory"] as? [String: Any] ?? [:]
                let t = j["temp"] as? [String: Any] ?? [:]
                let gu = j["gpu_usage"] as? [Any] ?? []
                func d(_ x: Any?) -> Double { (x as? NSNumber)?.doubleValue ?? 0 }
                onSample(Sample(gpu: d(gu.count > 1 ? gu[1] : 0) * 100, watts: d(j["gpu_power"]),
                                freq: Int(d(gu.first)), temp: d(t["gpu_temp_avg"]),
                                memUsed: d(j["gpu_mem_in_use"]), memAlloc: d(j["gpu_mem_alloc"]),
                                ram: d(m["ram_usage"]), ramTotal: d(m["ram_total"]),
                                swap: d(m["swap_usage"]), pressure: Int(d(m["pressure_level"])),
                                chipW: d(j["all_power"])))
            }
        }
        try? p.run()
        proc = p
    }

    func stop() {
        (proc?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        if proc?.isRunning == true { proc?.terminate() }
        proc = nil
    }
}
