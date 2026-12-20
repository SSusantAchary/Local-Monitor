<h1 align="center">LocalMonitor</h1>

<p align="center">
  <strong>Native macOS monitoring for local AI.</strong><br>
  See Mac resource pressure, MLX-One inference activity, and token budgets in one app.
</p>

<p align="center">
  <a href="https://github.com/SSusantAchary/Local-Monitor/releases/tag/v0.1.0"><strong>Download v0.1.0</strong></a>
  · <a href="#connect-mlx-one">Quickstart</a>
  · <a href="#local-ai-monitoring-at-a-glance">Comparison</a>
  · <a href="#architecture-and-references">Architecture</a>
  · <a href="screenshots/demo/">Screenshots</a>
</p>

---

## Why LocalMonitor

When a local model slows down, you need to see what the Mac was doing, where the request spent its time, and how much context the workload used.

1. **See what competed for resources.** Track CPU, memory pressure, swap, and thermal state alongside the processes running on your Mac.
2. **Find where the request spent its time.** Inspect queue time, time to first token, and prefill and decode throughput alongside host activity on the timeline.
3. **Check context before running a prompt.** Count plain text or formatted chat with the model’s tokenizer, reserve output tokens, and see whether the request fits.

> **Current scope · v0.1.0** — Development preview for Apple Silicon and macOS 15+. Host monitoring runs on its own. Workload telemetry and the Token Calculator use a compatible MLX-One runtime. Live agent tracing requires an adapter.

![LocalMonitor demo workspace with illustrative data](screenshots/demo.gif)

## Download

[Download LocalMonitor v0.1.0 for Apple Silicon](https://github.com/SSusantAchary/Local-Monitor/releases/tag/v0.1.0)

Requires **macOS 15 or newer** on Apple Silicon. Open `LocalMonitor-v0.1.0-arm64.dmg` and drag LocalMonitor into Applications. This is an ad hoc-signed development preview. macOS Gatekeeper may block the downloaded app pending Developer ID signing and notarization. [Apple macOS distribution guide](https://developer.apple.com/macos/distribution/) · [Apple notarization documentation](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

## What you can do

| View | What it shows |
| --- | --- |
| Overview and Processes | CPU, memory pressure, thermal state, swap, storage, network, and per-process CPU, memory footprint, and available disk I/O. |
| Workloads and Timeline | MLX-One model activity, queue and slot usage, cached and generated tokens, time to first token, and prefill and decode throughput alongside host metrics. |
| Token Calculator | Count plain-text or formatted chat tokens with the model’s tokenizer. Reserve space for output and check for context overflow. |
| Benchmark Lab and Model Fit | Run a benchmark on demand against a connected runtime and estimate memory requirements with documented assumptions. |

Host monitoring works as soon as the app starts. In **Settings → MLX-One connection**, use the port of your local server and enter its API key if configured. **Settings → Workspace → Demo workspace** opens the illustrated dashboard from the GIF. Agent and tool activity requires instrumented client traces.

## Local AI monitoring at a glance

| Capability | **LocalMonitor v0.1.0** | Anubis OSS | mlxtop | llmwatch |
| --- | --- | --- | --- | --- |
| Interface on macOS | Native app | Native app | Terminal | Terminal |
| Host telemetry | CPU, memory pressure, swap, disk, network | CPU, GPU, memory, power, thermals | Memory, paging, GPU | RAM, swap, disk, top processes |
| Inference metrics | Queue, cache, TTFT, prefill and decode | Benchmark throughput and TTFT | Token rates, queue and cache by engine | Ollama throughput and context |
| **Preflight token calculator** | **Plain text, formatted chat, and context budget** | — | — | — |
| History | **SQLite host and request timeline** | Saved benchmark runs and reports | Live history, recording and replay | OpenCode usage totals |
| Agent visibility | Agents & Tools dashboard¹ | — | Per-session inference and Splash attribution | OpenCode session tokens and cost |
| Runtime coverage | MLX-One | Ollama, LM Studio, MLX-LM, and other compatible servers | Ollama, LM Studio, llama.cpp, and others | Ollama with OpenCode session stats |

¹ The Agents & Tools dashboard needs an instrumented client. A live agent adapter is pending for LocalMonitor. Its full inference metrics and Token Calculator require a compatible MLX-One build. **—** indicates no equivalent feature found in the cited documentation.

Sources reviewed December 2026. [Anubis OSS features](https://github.com/uncSoft/anubis-oss#features) · [mlxtop documentation](https://github.com/maximpri/mlxtop#readme) · [llmwatch documentation](https://avinashpeyyety.github.io/llmwatch/)

## Connect MLX-One

LocalMonitor uses MLX-One as its inference and tokenization backend. It connects over IPv4 loopback and reads the runtime’s compact telemetry. The calculator also uses `GET /v1/tokenizers` and `POST /v1/tokenize`; choose an MLX-One build that exposes those routes. The [MLX-One terminal-monitor baseline](https://github.com/SSusantAchary/mlx-one/tree/16ab557de6799c16121da46a10093af474c175d9) provides compact runtime telemetry. The full integration was tested with additional local MLX-One changes, so that baseline alone does not provide all calculator and request-history features. [MLX-One source](https://github.com/SSusantAchary/mlx-one)

With a compatible MLX-One environment activated, start a local runtime:

```sh
mlx-one serve Qwen/Qwen2.5-0.5B \
  --host 127.0.0.1 --port 8899 --context-length 1024
```

Set the LocalMonitor connection port to `8899`. Host monitoring remains available when the runtime stops.

## Local data

LocalMonitor stores host samples, request metrics, timeline markers, and sampled process contributors under `~/Library/Application Support/LocalMonitor/history.sqlite3`. Settings control retention, process-name storage, and deletion. Token Calculator input stays in memory. The history store uses SQLite write-ahead logging. [SQLite WAL documentation](https://sqlite.org/wal.html)

This preview has known limits in history export redaction and storage-cap enforcement. Review exported data before sharing it. Host and inference metrics vary by macOS permissions and runtime capabilities.

## Build from source

Install Swift 6 through Xcode or the Xcode command line tools, plus Rust and Cargo.

```sh
git clone https://github.com/SSusantAchary/Local-Monitor.git
cd Local-Monitor
make test
make run
```

`make test` runs the Rust and Swift suites and builds the release executable. To package an app and DMG locally, run `make package`.

## Architecture and references

- **Swift and SwiftUI** for the app, charts, connection settings, and runtime transport. [Apple Swift Charts](https://developer.apple.com/documentation/charts)
- **C++** for Mach and Darwin host and process sampling. macOS reports thermal state through Foundation. [Apple thermal state documentation](https://developer.apple.com/documentation/foundation/processinfo/thermalstate-swift.enum)
- **Rust and SQLite** for counter rates, history persistence, rollups, and timeline queries. [SQLite WAL documentation](https://sqlite.org/wal.html)
- **Design inspiration** for at-a-glance Mac health and plain-language resource status. [Brello Mac Health](https://brello.ai/mac/health/)

## License

[Apache License 2.0](LICENSE).
