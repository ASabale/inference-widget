import Foundation

struct Preset {
    var metrics = MetricMap()
    var stats: [StatSpec] = []
    var bars: [BarSpec] = []
    var healthPath: String?
}

private func st(_ l: String, _ m: String, _ f: String, above: Double? = nil, below: Double? = nil) -> StatSpec {
    StatSpec(label: l, metric: m, format: f, warnAbove: above, warnBelow: below)
}
private func bar(_ l: String, _ u: String, _ lim: String, _ w: Double) -> BarSpec {
    BarSpec(label: l, used: u, limit: lim, format: "bytes", warnAt: w)
}

enum Presets {
    static func preset(for type: String) -> Preset {
        switch type.lowercased() {
        case "splash":
            return Preset(
                metrics: MetricMap(decodeTokens: "splash_decode_output_tokens_total", decodeTime: "splash_decode_wall_milliseconds_total",
                                   prefillTokens: "splash_prefill_input_tokens_total", prefillTime: "splash_prefill_wall_milliseconds_total",
                                   decodeActive: "splash_scheduler_decoding", prefillActive: "splash_scheduler_prefilling",
                                   queued: "splash_scheduler_queued", timeUnit: "ms"),
                stats: [
                    st("TTFT p50", "splash_ttft_p50_milliseconds", "ms"),
                    st("TTFT p95", "splash_ttft_p95_milliseconds", "ms", above: 10000),
                    st("Token gap p50", "splash_itl_p50_milliseconds", "ms"),
                    st("Draft acceptance", "splash_draft_acceptance_ratio", "ratio_pct", below: 0.25),
                    st("Cache hit", "splash_cache_token_hit_ratio", "ratio_pct", below: 0.5),
                    st("Queued", "splash_scheduler_queued", "number", above: 0),
                    st("Failed", "splash_requests_failed_total", "number", above: 0),
                    st("Cancelled", "splash_requests_cancelled_total", "number"),
                    st("Peak memory", "splash_memory_peak_bytes", "bytes"),
                ],
                bars: [
                    bar("Memory", "splash_memory_current_bytes", "splash_memory_limit_bytes", 0.9),
                    bar("Disk cache", "splash_disk_used_bytes", "splash_disk_limit_bytes", 0.95),
                    bar("KV cache", "splash_kv_active_bytes", "splash_kv_allocated_bytes", 0.95),
                ])
        case "vllm":
            return Preset(
                metrics: MetricMap(decodeTokens: "vllm:generation_tokens_total", prefillTokens: "vllm:prompt_tokens_total",
                                   decodeActive: "vllm:num_requests_running", queued: "vllm:num_requests_waiting", timeUnit: "s"),
                stats: [
                    st("TTFT", "vllm:time_to_first_token_seconds", "hist_ms"),
                    st("Token gap", "vllm:inter_token_latency_seconds", "hist_ms"),
                    st("Token gap", "vllm:time_per_output_token_seconds", "hist_ms"),
                    st("Running", "vllm:num_requests_running", "number"),
                    st("Waiting", "vllm:num_requests_waiting", "number", above: 0),
                    st("Preemptions", "vllm:num_preemptions_total", "number"),
                    st("KV cache", "vllm:kv_cache_usage_perc", "ratio_pct", above: 0.95),
                    st("KV cache", "vllm:gpu_cache_usage_perc", "ratio_pct", above: 0.95),
                ])
        case "sglang":
            return Preset(
                metrics: MetricMap(decodeTokens: "sglang:generation_tokens_total", prefillTokens: "sglang:prompt_tokens_total",
                                   decodeActive: "sglang:num_running_reqs", queued: "sglang:num_queue_reqs", timeUnit: "s"),
                stats: [
                    st("TTFT", "sglang:time_to_first_token_seconds", "hist_ms"),
                    st("Token gap", "sglang:inter_token_latency_seconds", "hist_ms"),
                    st("Token usage", "sglang:token_usage", "ratio_pct"),
                    st("Cache hit", "sglang:cache_hit_rate", "ratio_pct"),
                ])
        case "llamacpp":
            return Preset(
                metrics: MetricMap(decodeTokens: "llamacpp:tokens_predicted_total", decodeTime: "llamacpp:tokens_predicted_seconds_total",
                                   prefillTokens: "llamacpp:prompt_tokens_total", prefillTime: "llamacpp:prompt_seconds_total",
                                   decodeActive: "llamacpp:requests_processing", queued: "llamacpp:requests_deferred", timeUnit: "s"),
                stats: [st("KV cache", "llamacpp:kv_cache_usage_ratio", "ratio_pct")])
        case "ollama":
            return Preset(healthPath: "/api/ps")
        default:
            return Preset()
        }
    }
}

struct ResolvedEngine: Equatable {
    var name: String
    var baseURL: String
    var type: String
    var metricsPath: String
    var healthPath: String
    var explicitHealth: Bool
    var fetchMetrics: Bool
    var metrics: MetricMap
    var stats: [StatSpec]
    var bars: [BarSpec]

    var hostPort: String {
        guard let u = URL(string: baseURL), let h = u.host else { return baseURL }
        return u.port.map { "\(h):\($0)" } ?? h
    }
    var scale: Double { metrics.timeUnit == "ms" ? 0.001 : 1 }

    init(_ c: EngineConfig) {
        let type = (c.type ?? "openai").lowercased()
        let p = Presets.preset(for: type)
        name = c.name
        baseURL = c.url.hasSuffix("/") ? String(c.url.dropLast()) : c.url
        self.type = type
        metricsPath = c.metricsPath ?? "/metrics"
        healthPath = c.healthPath ?? p.healthPath ?? "/v1/models"
        explicitHealth = c.healthPath != nil
        fetchMetrics = !(type == "ollama" || type == "openai") || c.metricsPath != nil
        var m = p.metrics
        if let o = c.metrics {
            m.decodeTokens = o.decodeTokens ?? m.decodeTokens
            m.decodeTime = o.decodeTime ?? m.decodeTime
            m.prefillTokens = o.prefillTokens ?? m.prefillTokens
            m.prefillTime = o.prefillTime ?? m.prefillTime
            m.decodeActive = o.decodeActive ?? m.decodeActive
            m.prefillActive = o.prefillActive ?? m.prefillActive
            m.queued = o.queued ?? m.queued
            m.timeUnit = o.timeUnit ?? m.timeUnit
        }
        if m.timeUnit == nil { m.timeUnit = "s" }
        metrics = m
        let replace = c.replacePresetStats ?? false
        stats = (replace ? [] : p.stats) + (c.stats ?? [])
        bars = (replace ? [] : p.bars) + (c.bars ?? [])
    }
}
