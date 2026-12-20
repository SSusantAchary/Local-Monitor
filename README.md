# LocalMonitor

Native macOS monitor for host resources and local MLX-One inference. It combines live host telemetry, MLX-One runtime telemetry, local SQLite history, and a design-kit workspace for analytics, agents, performance, benchmarks, hardware, model fit, storage, and reports.

![LocalMonitor demo](screenshots/demo.gif)

All 13 screens are in [`screenshots/demo/`](screenshots/demo/).

## Requirements

- Apple Silicon Mac running macOS 15 or newer
- Swift 6 / Xcode command line tools
- Rust and Cargo
- MLX-One pinned to the tested source revision below

## Pinned MLX-One runtime

LocalMonitor M1 is tested against MLX-One **0.1.6** from the adjacent checkout:

- Repository: `mlx-one-monitor`
- Commit: `16ab557de6799c16121da46a10093af474c175d9`
- Version reported by the CLI: `0.1.6`

The installed PyPI `mlx-one 0.1.3` package does not expose the compact runtime telemetry used by this slice. Run the pinned checkout from source, for example:

```sh
PYTHONPATH=/path/to/mlx-one-monitor/src python -m mlx_one.cli serve Qwen/Qwen2.5-0.5B \
  --offline --host 127.0.0.1 --port 8899 --parallel 2 --queue-size 4 \
  --context-length 1024 --api-key localmonitor-test
```

The pinned checkout includes the M1 telemetry contract additions in `src/mlx_one/server/monitoring.py` and `src/mlx_one/server/generation_engine.py`: opaque `request_id`, `runtime_instance_id`, `model_id`, `finish_reason`, model TTFT, queue/prefill/decode timings, prefill/decode rates, `actual_prefill_tokens`, context occupancy, memory, and cache fields.

## Build and test

```sh
cd local_apps/LocalMonitor
make test
make run
```

In a restricted workspace where SwiftPM cannot start its manifest sandbox:

```sh
make test SWIFT_BUILD_FLAGS=--disable-sandbox
```

`make test` runs the Rust counter tests, the Swift fixture and lifecycle tests, and the release build.

## Live M1 verification

With the pinned server running on port 8899:

```sh
python scripts/verify_m1_live.py \
  --url http://127.0.0.1:8899 \
  --key localmonitor-test \
  --model Qwen/Qwen2.5-0.5B \
  --benchmark-runs 5
```

The script runs cold/warm prefix-reuse requests, a small output-limit request, a near-context request, a cancelled mid-stream request, a concurrency probe for slots and queue depth, repeated-poll checks, and a monitor-off/on prefill and decode benchmark.

Run the Swift live checks against the same server:

```sh
LOCALMONITOR_LIVE_PORT=8899 \
LOCALMONITOR_LIVE_KEY=localmonitor-test \
LOCALMONITOR_LIVE_TOKEN_ACCEPTANCE=1 \
LOCALMONITOR_LIVE_EXPECT_REQUESTS=5 \
swift test --filter 'MLXOneTests/testLive'
```

To verify host sampling continues after the runtime stops, start the following test, then stop the server while it waits:

```sh
LOCALMONITOR_LIVE_PORT=8899 \
LOCALMONITOR_LIVE_KEY=localmonitor-test \
LOCALMONITOR_LIVE_STOP_TEST=1 \
swift test --filter 'MonitorTests/testLiveHostSamplingContinuesAfterRuntimeStops'
```

## Live M2 verification

```sh
make build
python3 scripts/verify_m2_live.py
```

The probe checks host counters and process accounting against macOS reference tools. On Apple Silicon running macOS 15.8.3, the single-core burner measured 99.4% in LocalMonitor and 97.5% in `ps`. The probe returned zero failures. SwiftPM fixture tests separately cover sampling gaps, counter regression, and PID reuse.

## M3 history and timeline

LocalMonitor persists host samples, MLX-One request summaries, markers, top process contributors, and rollups in a local SQLite database at `~/Library/Application Support/LocalMonitor/history.sqlite3`.

- Raw host samples: 24 hours by default
- 1-minute rollups: 7 days by default
- 5-minute rollups: 30 days by default
- Request summaries: 7 days by default
- Database + WAL cap: 100 MiB by default
- Prompts, completions, environment values, command arguments, and credentials are never stored or exported
- Process names and model IDs are redacted by default in exports

The Timeline view provides aligned request, CPU, memory pressure, swap, disk, network, and thermal tracks with gap rendering, markers, time scrubbing, request inspection, per-model token rollups, and deterministic temporal explanations. Settings control retention, process-name storage, and deletion.

Run the M3 replay and history checks:

```sh
swift test --filter HistoryStoreTests
```

The replay test covers startup, queueing, warm decode, constrained memory, markers, gap rendering, redacted export, restart recovery, retention, corrupt-database recovery, and a 30-day query performance check.

## Package as DMG

```sh
make package
```

This builds the release binary, creates `build/LocalMonitor.app` with an ad hoc signature, and produces `build/LocalMonitor-0.1.0-development-arm64.dmg` containing the app and an Applications symlink. Set `LOCALMONITOR_SIGN_IDENTITY` to a Developer ID identity to sign with hardened runtime instead of ad hoc.

## Design workspace

LocalMonitor opens in **live monitoring** mode and shows this Mac's real telemetry. Turn on **Settings → Workspace → Demo workspace** to view the design kit screens with illustrative fixtures:

- Overview: inference health, unified memory, decode/TTFT/GPU/power sparklines, connected models, hardware activity and diagnostics
- Live Activity: active workloads, modality capabilities, selected workload pipeline and menu bar preview
- Usage Analytics: token consumption, modality distribution, model usage and agent/tool activity
- Inference Performance: request trace waterfall, context/KV cache, throughput trends and bottleneck analysis
- Benchmark Lab: prior baseline examples, Model Fit estimate and model comparison table
- Model Fit: architecture-aware memory range with explicit assumptions

Every demo screen carries an **Illustrative data** chip, the sidebar footer reads **DEMO WORKSPACE**, and the footer states that the sample UI is not a production reading. The menu bar follows the same mode. In live mode, unavailable metrics are shown as unavailable rather than invented. Benchmark Lab runs only on explicit click against the connected MLX-One runtime and keeps failed, timed-out and cancelled runs visible.

## Scope

LocalMonitor includes MLX-One workload telemetry (M1), the Token Calculator (M1b), host and process attribution (M2), persistent timeline and history (M3), and the design-kit workspace with Benchmark Lab and Model Fit. Native release packaging (M4) remains. Physical-Mac sleep/wake verification for M2 remains a manual hardware check.
