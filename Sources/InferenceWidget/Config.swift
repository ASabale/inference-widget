import Foundation

struct MetricMap: Codable, Equatable {
    var decodeTokens: String?
    var decodeTime: String?
    var prefillTokens: String?
    var prefillTime: String?
    var decodeActive: String?
    var prefillActive: String?
    var queued: String?
    var timeUnit: String?
}

struct StatSpec: Codable, Equatable {
    var label: String
    var metric: String
    var format: String
    var warnAbove: Double?
    var warnBelow: Double?
}

struct BarSpec: Codable, Equatable {
    var label: String
    var used: String
    var limit: String
    var format: String?
    var warnAt: Double?
}

struct MenuBarConfig: Codable, Equatable {
    var showGPU: Bool?
    var showPower: Bool?
    var showTokensPerSecond: Bool?
}

struct EngineConfig: Codable, Equatable {
    var name: String
    var url: String
    var type: String?
    var metricsPath: String?
    var healthPath: String?
    var metrics: MetricMap?
    var stats: [StatSpec]?
    var bars: [BarSpec]?
    var replacePresetStats: Bool?
}

struct AppConfig: Codable, Equatable {
    var pollSeconds: Double?
    var hideDownEngines: Bool?
    var macmonPath: String?
    var menuBar: MenuBarConfig?
    var engines: [EngineConfig]

    var poll: Double { max(0.5, pollSeconds ?? 1) }
    var hideDown: Bool { hideDownEngines ?? false }
    var showGPU: Bool { menuBar?.showGPU ?? true }
    var showPower: Bool { menuBar?.showPower ?? true }
    var showTPS: Bool { menuBar?.showTokensPerSecond ?? true }

    static let defaultConfig = AppConfig(
        pollSeconds: 1, hideDownEngines: true, macmonPath: nil,
        menuBar: MenuBarConfig(showGPU: true, showPower: true, showTokensPerSecond: true),
        engines: [
            EngineConfig(name: "Ollama", url: "http://127.0.0.1:11434", type: "ollama"),
            EngineConfig(name: "LM Studio", url: "http://127.0.0.1:1234", type: "openai"),
            EngineConfig(name: "llama.cpp", url: "http://127.0.0.1:8080", type: "llamacpp"),
            EngineConfig(name: "vLLM", url: "http://127.0.0.1:8000", type: "vllm"),
        ])
}

enum ConfigStore {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/inference-widget/config.json")
    }

    /// INFERENCE_WIDGET_CONFIG overrides the path (used for testing).
    static var url: URL {
        if let p = ProcessInfo.processInfo.environment["INFERENCE_WIDGET_CONFIG"], !p.isEmpty {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
        }
        return defaultURL
    }

    static func mtime() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Loads the config; writes the default one if the default path is missing.
    static func load() -> (AppConfig, String?) {
        let u = url
        if !FileManager.default.fileExists(atPath: u.path) {
            guard u.path == defaultURL.path else { return (AppConfig(engines: []), "Config not found: \(u.path)") }
            do {
                try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
                try enc.encode(AppConfig.defaultConfig).write(to: u)
            } catch { return (.defaultConfig, "Could not write default config: \(error.localizedDescription)") }
            return (.defaultConfig, nil)
        }
        do {
            let data = try Data(contentsOf: u)
            return (try JSONDecoder().decode(AppConfig.self, from: data), nil)
        } catch {
            return (AppConfig(engines: []), "Config error: \(error.localizedDescription)")
        }
    }
}
