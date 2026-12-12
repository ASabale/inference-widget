# Inference Widget

![Inference Widget](docs/screenshot.png)

Inference Widget is a macOS menu bar app for Apple Silicon Macs. It shows GPU
load, power, and memory from `macmon`, plus live generation and prefill speeds
and health stats for the local LLM inference servers you run (Splash, vLLM,
SGLang, llama.cpp, Ollama, LM Studio, or any Prometheus-style `/metrics`
endpoint).

## Features

- Menu bar label with GPU %, package power, and total tokens/s across engines.
- System section: GPU utilization and sparkline, GPU memory, RAM, swap, and package power.
- One card per engine with generation and prefill speed tiles, sparklines,
  today's token totals, server stats, and capacity bars.
- Config-driven: add any engine with a JSON file, no code changes needed.
- Hot reload: edits to the config are picked up automatically within about 2 seconds.
- Optional launch at login.

## Requirements

- Apple Silicon Mac (arm64)
- macOS 13 or later
- Optional: [`macmon`](https://github.com/vladkens/macmon) for GPU and power stats

```sh
brew install macmon
```

Without `macmon` the app still shows engine stats and displays a hint in the
System section.

## Install

1. Download `InferenceWidget-<version>-arm64.zip` from the
   [GitHub releases page](https://github.com/ASabale/inference-widget/releases).
2. Unzip it and move `InferenceWidget.app` to `/Applications`.
3. The release is ad-hoc signed, not notarized, so macOS Gatekeeper blocks the
   first launch. Do one of the following:
   - Clear the quarantine flag in Terminal:
     ```sh
     xattr -dr com.apple.quarantine /Applications/InferenceWidget.app
     ```
   - Or right-click `InferenceWidget.app` in Applications, choose **Open**, then
     click **Open** in the dialog.
4. Open the app. It appears in the menu bar and has no Dock icon.

## Build from source

Requires the Xcode Command Line Tools (Swift toolchain).

```sh
scripts/build-app.sh            # writes build/InferenceWidget.app
scripts/build-app.sh --zip      # also writes build/InferenceWidget-<version>-arm64.zip
scripts/build-app.sh --install  # copies the app to /Applications, replacing any existing copy
```

- `VERSION` sets the version string. Default: `git describe --tags` without the
  leading `v`, or `0.1.0` if no tag exists.
- `SDKROOT` is honored by `swift build` if you set it; otherwise the default SDK is used.

The app is ad-hoc signed by the script. Run it with `open build/InferenceWidget.app`.

## Configuration

The config lives at `~/.config/inference-widget/config.json`. If the file is
missing at launch, the app writes a default that covers Ollama, LM Studio,
llama.cpp, and vLLM. The menu has **Open config** and **Reload** buttons. The
app also reloads automatically when the file's modification time changes.

A complete example is in [`config.example.json`](config.example.json).

### Top-level fields

| Field | Default | Description |
| --- | --- | --- |
| `pollSeconds` | `1` | Seconds between scrapes. |
| `hideDownEngines` | `false` | Hide engines whose health check fails. |
| `macmonPath` | `null` | Path to `macmon`. If null, searches `/opt/homebrew/bin`, `/usr/local/bin`, then `PATH`. |
| `menuBar` | see below | Controls what the menu bar label shows. |
| `engines` | `[]` | List of engines to monitor. |

`menuBar` has three booleans, all defaulting to `true`: `showGPU`, `showPower`,
and `showTokensPerSecond`.

### Engine fields

| Field | Description |
| --- | --- |
| `name` | Display name. |
| `url` | Base URL, for example `http://127.0.0.1:8010`. |
| `type` | One of `splash`, `vllm`, `sglang`, `llamacpp`, `ollama`, `openai`, `prometheus`. |
| `metricsPath` | Metrics path. Default `/metrics`. |
| `healthPath` | Health path. Default `/v1/models` (`/api/ps` for Ollama). |
| `metrics` | Metric name map. Fields override the preset's. |
| `stats` | Extra stat rows. Appended to the preset's list. |
| `bars` | Extra capacity bars. Appended to the preset's list. |
| `replacePresetStats` | If `true`, `stats` and `bars` replace the preset's instead of appending. |

### Metric map

All fields are optional metric names (strings) except `timeUnit`.

| Key | Meaning |
| --- | --- |
| `decodeTokens` | Counter of generated (output) tokens. |
| `decodeTime` | Counter of time spent decoding. |
| `prefillTokens` | Counter of prompt (input) tokens. |
| `prefillTime` | Counter of time spent in prefill. |
| `decodeActive` | Gauge of requests currently decoding. |
| `prefillActive` | Gauge of requests currently in prefill. |
| `queued` | Gauge of queued requests. |
| `timeUnit` | `"s"` or `"ms"` for the time counters. Default `"s"`. |

### Stat rows

```json
{ "label": "TTFT p95", "metric": "splash_ttft_p95_milliseconds", "format": "ms", "warnAbove": 10000 }
```

| Format | Display |
| --- | --- |
| `number` | Integer. |
| `pct` | Value already in 0 to 100. |
| `ratio_pct` | Value in 0 to 1, shown as a percentage. |
| `ms` | Milliseconds. |
| `s_ms` | Seconds, shown as milliseconds. |
| `bytes` | Shown in GB with one decimal. |
| `hist_ms` | Prometheus histogram base name. Shows the mean over the last poll window: Δ(`<name>_sum`) / Δ(`<name>_count`) × 1000 ms. Keeps the last value when there are no new samples. |

`warnAbove` and `warnBelow` compare against the raw metric value (for `hist_ms`,
the mean in seconds). A stat whose metric is absent from the scrape is hidden,
so a preset can list old and new metric names side by side.

### Capacity bars

```json
{ "label": "Memory", "used": "myserver_memory_used_bytes", "limit": "myserver_memory_limit_bytes", "format": "bytes", "warnAt": 0.9 }
```

`format` is `bytes` or `number`. `warnAt` is a fraction: the bar turns orange at
or above it and red at or above 0.97. A bar is hidden if either series is missing.

### Series lookup

A series string is matched first against the full scraped key exactly as
printed, such as `name{label="v"}`. If nothing matches, it is matched against the
metric name, summing all label sets with that name. The Prometheus parser
handles quoted label values containing spaces, optional trailing timestamps,
`NaN` and `+Inf`, and comment lines.

### Presets

Built-in presets are used when an engine's `type` matches. A config entry
overrides or extends them.

| Type | Status | Notes |
| --- | --- | --- |
| `splash` | Tested against a live server | Full metrics, stats, and bars. |
| `vllm` | Best-effort, unverified | Token counters, running and waiting requests, TTFT, KV cache usage. |
| `sglang` | Best-effort, unverified | Token counters, running requests, TTFT, token usage. |
| `llamacpp` | Best-effort, unverified | Needs `llama-server --metrics`. Token and time counters, KV cache usage. |
| `ollama` | Best-effort, unverified | No metrics. Lists loaded models from `GET /api/ps` with their VRAM size. |
| `openai` | Best-effort, unverified | Health check only (`/v1/models`). Shows up or down and the first model ID. |
| `prometheus` | No preset | Everything comes from your config. |

Presets with "unverified" are based on the upstream metric names and may need
adjustment for your server version. Use the `metrics`, `stats`, and `bars`
fields to correct them, or report the mismatch.

## How speeds are computed

Each poll, the app compares the current scrape with the previous one:

- Decode speed (tokens/s) = Δ `decodeTokens` / Δ `decodeTime` (scaled by `timeUnit`).
  If `decodeTime` is not mapped, it uses Δ `decodeTokens` / Δ wall-clock seconds.
- Prefill speed is computed the same way from the prefill counters.
- An engine is "live" when its token counter increased during the poll. When it is
  not live, the last value is shown dimmed and labeled "idle", and the sparkline
  appends 0.
- Lifetime average = `decodeTokens` / `decodeTime`, shown only when both are mapped.

The app uses deltas over counters rather than the lifetime gauges because a
lifetime average is dominated by everything the server has ever done and reacts
slowly to current load. Deltas over one poll show the speed right now. Counter
resets on server restart are ignored, so they never produce negative totals.

Daily totals are the sum of positive token deltas per engine per local calendar
day, stored in UserDefaults so they survive app restarts. The panel shows them as
"Today: 1.2M out · 34M in".

## Self-test

```sh
/Applications/InferenceWidget.app/Contents/MacOS/InferenceWidget --selftest
```

`--selftest` loads the config, scrapes every engine twice about 1.5 s apart,
prints the health, model, speeds, stats and bars the panel would show, and exits. Set
`INFERENCE_WIDGET_CONFIG` to a file path to test with an alternate config
instead of `~/.config/inference-widget/config.json`:

```sh
INFERENCE_WIDGET_CONFIG=/path/to/test-config.json \
  /Applications/InferenceWidget.app/Contents/MacOS/InferenceWidget --selftest
```

## Snapshot

```sh
/Applications/InferenceWidget.app/Contents/MacOS/InferenceWidget --snapshot panel.png 6
```

Runs the monitors headless for the given number of seconds (default 4), then
renders the panel to a PNG. `docs/screenshot.png` was made this way while a
request was running.

## Launch at login

Turn on **Launch at login** in the panel footer. It uses `SMAppService`. If
macOS refuses, the error appears under the toggle. For an ad-hoc-signed app you
may also need to allow it under **System Settings → General → Login Items**.

## Troubleshooting

- **No GPU or power numbers.** Install `macmon` (`brew install macmon`), or set
  `macmonPath` to its full path.
- **Engine shows as down.** Check that the server is running and that `url` and
  `healthPath` are correct. Ollama uses `/api/ps` for health; `openai` and
  most others use `/v1/models`.
- **Engine is up but no speed tiles.** The engine has no decode or prefill
  metrics mapped. Check that its metrics endpoint is reachable at `metricsPath`
  and that the metric names in `metrics` match what it exports.
- **Speeds show "idle" during load.** Confirm that the token counters increase
  during generation. Check the exact series names in the metrics endpoint.
- **A stat or bar is missing.** Its metric is absent from the scrape. Stats and
  bars are hidden when their series are not present.
- **Config changes do not apply.** The file must be saved as valid JSON. Use
  **Reload** to force a reload, and check the file with
  `python3 -m json.tool ~/.config/inference-widget/config.json`.
- **App will not open (Gatekeeper).** See the Gatekeeper step under Install.

## Contributing

Issues and pull requests are welcome at
[github.com/ASabale/inference-widget](https://github.com/ASabale/inference-widget).
Before opening a pull request, make sure the release build succeeds:

```sh
swift build -c release
```

Keep changes focused, and when adding or changing a preset, note which server
version you tested against.

## License

Released under the [MIT License](LICENSE).
