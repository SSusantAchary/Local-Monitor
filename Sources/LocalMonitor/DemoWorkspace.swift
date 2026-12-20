import SwiftUI

@MainActor @Observable
final class WorkspaceMode {
    private static let key = "LocalMonitor.DemoWorkspace"

    var isDemo: Bool {
        didSet { UserDefaults.standard.set(isDemo, forKey: Self.key) }
    }

    init() {
        if UserDefaults.standard.object(forKey: Self.key) == nil {
            isDemo = false
        } else {
            isDemo = UserDefaults.standard.bool(forKey: Self.key)
        }
    }

    func exitDemo() { isDemo = false }
    func enterDemo() { isDemo = true }
}

enum DemoData {
    static let deviceChip = "Apple M4"
    static let deviceSubtitle = "MacBook Air · 32 GB"
    static let memoryTotalGiB = 32.0
    static let memoryUsedGiB = 24.8
    static let headroomGiB = 7.2
    static let pressureLabel = "Moderate pressure"

    struct ModelRow: Identifiable {
        let id = UUID()
        let name: String
        let state: String
        let context: String
        let decode: String
        let allocated: String
        let stateColor: Color
    }

    static let connectedModels: [ModelRow] = [
        .init(name: "Qwen3-0.6B · Q8", state: "Decoding", context: "8K / 32K",
              decode: "61.1 t/s", allocated: "0.82 GiB", stateColor: LMTheme.inference),
        .init(name: "LFM2-350M · Q4", state: "Ready", context: "—",
              decode: "—", allocated: "0.33 GiB", stateColor: LMTheme.inference),
        .init(name: "SmolLM2-1.7B · Q4", state: "Idle", context: "—",
              decode: "—", allocated: "0.94 GiB", stateColor: LMTheme.secondary),
    ]

    static let decodeSpark: [Double?] = [58.2, 59.1, 60.0, 60.4, 60.8, 61.0, 61.2, 61.1, 61.3, 61.1,
                                         61.0, 61.1, 61.2, 61.1, 61.0, 61.1, 61.2, 61.1, 61.0, 61.1]
    static let ttftSpark: [Double?] = [150, 152, 155, 158, 160, 157, 154, 152, 155, 156,
                                       155, 153, 151, 154, 155, 156, 155, 154, 155, 155]
    static let gpuSpark: [Double?] = [60, 62, 65, 68, 70, 72, 75, 78, 80, 82,
                                      83, 82, 81, 82, 82, 83, 82, 82, 82, 82]
    static let powerSpark: [Double?] = [9.5, 10.0, 10.5, 11.0, 11.5, 12.0, 12.5, 13.0, 13.2, 13.4,
                                        13.5, 13.4, 13.3, 13.4, 13.5, 13.4, 13.4, 13.3, 13.4, 13.4]

    struct WorkloadRow: Identifiable {
        let id = UUID()
        let modality: String
        let title: String
        let subtitle: String
        let value: String
        let detail: String
        let color: Color
    }

    static let workloads: [WorkloadRow] = [
        .init(modality: "LLM", title: "Qwen3-0.6B · Q8", subtitle: "mlx-one · Decoding",
              value: "61.1 tok/s", detail: "384 tokens generated", color: LMTheme.inference),
        .init(modality: "VLM", title: "Qwen2.5-VL-3B", subtitle: "External vision adapter · Encoding",
              value: "310 ms", detail: "Visual encoder · 1 image", color: LMTheme.memory),
        .init(modality: "ASR", title: "Whisper Small", subtitle: "External audio adapter · Transcribing",
              value: "0.31 RTF", detail: "42 / 80 audio sec processed", color: LMTheme.compute),
        .init(modality: "TTS", title: "Speech synthesis", subtitle: "External adapter · Queued",
              value: "—", detail: "Waiting for runtime", color: LMTheme.thermal),
    ]

    struct CapabilityRow: Identifiable {
        let id = UUID()
        let label: String
        let status: String
        let color: Color
    }

    static let capabilities: [CapabilityRow] = [
        .init(label: "Text / LLM", status: "Connected", color: LMTheme.inference),
        .init(label: "Vision / VLM", status: "External demo", color: LMTheme.memory),
        .init(label: "ASR / Speech", status: "External demo", color: LMTheme.compute),
        .init(label: "TTS / Audio", status: "External demo", color: LMTheme.thermal),
        .init(label: "Image generation", status: "Not connected", color: LMTheme.secondary),
        .init(label: "Video generation", status: "Not connected", color: LMTheme.secondary),
        .init(label: "Embeddings / OCR", status: "Not connected", color: LMTheme.secondary),
    ]

    struct StageRow: Identifiable {
        let id = UUID()
        let label: String
        let value: String
        let fraction: Double
        let color: Color
    }

    static let selectedWorkloadStages: [StageRow] = [
        .init(label: "Preprocess", value: "78 ms", fraction: 0.25, color: LMTheme.secondary),
        .init(label: "Vision encoder", value: "310 ms", fraction: 1.0, color: LMTheme.memory),
        .init(label: "Projector", value: "Pending", fraction: 0.0, color: LMTheme.compute),
        .init(label: "Text generation", value: "Pending", fraction: 0.0, color: LMTheme.inference),
    ]

    struct DayTokens: Identifiable {
        let id = UUID()
        let label: String
        let input: Double
        let output: Double
    }

    static let tokenDays: [DayTokens] = [
        .init(label: "Dec 13", input: 0.38, output: 0.10),
        .init(label: "14", input: 0.68, output: 0.17),
        .init(label: "15", input: 0.45, output: 0.12),
        .init(label: "16", input: 0.82, output: 0.18),
        .init(label: "17", input: 0.95, output: 0.24),
        .init(label: "18", input: 0.80, output: 0.20),
        .init(label: "19", input: 0.68, output: 0.17),
    ]

    struct ModalityShare: Identifiable {
        let id = UUID()
        let label: String
        let percent: Double
        let color: Color
    }

    static let modalityShares: [ModalityShare] = [
        .init(label: "Text", percent: 68, color: LMTheme.inference),
        .init(label: "Vision", percent: 14, color: LMTheme.memory),
        .init(label: "Audio", percent: 10, color: LMTheme.compute),
        .init(label: "Image", percent: 5, color: LMTheme.thermal),
        .init(label: "Embeddings", percent: 3, color: LMTheme.vision),
    ]

    struct Series: Identifiable {
        let id = UUID()
        let name: String
        let color: Color
        let values: [Double]
    }

    static let modelSeries: [Series] = [
        .init(name: "Qwen3-0.6B", color: LMTheme.inference, values: [12, 35, 16, 42, 48, 29, 31]),
        .init(name: "LFM2-350M", color: LMTheme.memory, values: [19, 18, 23, 17, 34, 42, 39]),
        .init(name: "Qwen2.5-0.5B", color: LMTheme.compute, values: [4, 11, 15, 12, 22, 20, 14]),
        .init(name: "SmolLM2-1.7B", color: LMTheme.thermal, values: [11, 6, 3, 13, 10, 8, 20]),
    ]

    static let toolSeries: [Series] = [
        .init(name: "Files", color: LMTheme.memory, values: [10, 27, 14, 35, 54, 22, 30]),
        .init(name: "Terminal", color: LMTheme.thermal, values: [2, 5, 13, 15, 25, 8, 12]),
        .init(name: "Retrieval", color: LMTheme.inference, values: [3, 9, 4, 8, 7, 17, 13]),
    ]

    struct TraceStage: Identifiable {
        let id = UUID()
        let label: String
        let value: String
        let start: Double
        let width: Double
        let color: Color
    }

    static let traceStages: [TraceStage] = [
        .init(label: "Queue", value: "8 ms", start: 0.0, width: 0.02, color: LMTheme.secondary),
        .init(label: "Tokenization", value: "21 ms", start: 0.02, width: 0.05, color: LMTheme.secondary),
        .init(label: "Prefix lookup", value: "5 ms", start: 0.07, width: 0.012, color: LMTheme.inference),
        .init(label: "Prefill", value: "346 ms", start: 0.082, width: 0.824, color: LMTheme.compute),
        .init(label: "First token", value: "40 ms", start: 0.906, width: 0.095, color: LMTheme.thermal),
        .init(label: "Decode", value: "Running", start: 0.0, width: 1.0, color: LMTheme.inference),
    ]

    static let decodeTrend: [Double] = [68, 67, 66, 65, 64, 52, 50, 49, 48, 47, 46, 45, 44, 43, 42, 41, 40, 40, 40]
    static let gpuTrend: [Double] = [62, 64, 66, 68, 70, 72, 74, 76, 78, 80, 82, 84, 86, 88, 88, 88, 88, 88, 88]

    struct BenchmarkRow: Identifiable {
        let id = UUID()
        let model: String
        let runtime: String
        let quant: String
        let ttft: String
        let prefill: String
        let decode: String
        let peak: String
        let verification: String
        let verificationColor: Color
    }

    static let benchmarkRows: [BenchmarkRow] = [
        .init(model: "LFM2-350M", runtime: "mlx-one", quant: "Q4", ttft: "85 ms", prefill: "2,756",
              decode: "156.5", peak: "0.326 GiB", verification: "Prior example", verificationColor: LMTheme.thermal),
        .init(model: "Qwen2.5-0.5B", runtime: "mlx-one", quant: "Q8", ttft: "97 ms", prefill: "2,456",
              decode: "73.6", peak: "0.632 GiB", verification: "Prior example", verificationColor: LMTheme.thermal),
        .init(model: "Llama 3.2 1B", runtime: "mlx-one", quant: "Q4", ttft: "228 ms", prefill: "751",
              decode: "71.4", peak: "0.886 GiB", verification: "Prior example", verificationColor: LMTheme.thermal),
        .init(model: "Qwen3-0.6B", runtime: "mlx-one", quant: "Q8", ttft: "155 ms", prefill: "1,481",
              decode: "61.1", peak: "0.816 GiB", verification: "Prior example", verificationColor: LMTheme.thermal),
        .init(model: "SmolLM2-1.7B", runtime: "mlx-one", quant: "Q4", ttft: "—", prefill: "—",
              decode: "—", peak: "—", verification: "Not run", verificationColor: LMTheme.secondary),
        .init(model: "Gemma 3 1B", runtime: "mlx-one", quant: "BF16", ttft: "—", prefill: "—",
              decode: "—", peak: "—", verification: "Not run", verificationColor: LMTheme.secondary),
        .init(model: "Phi-3 Mini 4K", runtime: "mlx-one", quant: "Q4", ttft: "—", prefill: "—",
              decode: "—", peak: "—", verification: "Not run", verificationColor: LMTheme.secondary),
    ]

    struct DecodeBar: Identifiable {
        let id = UUID()
        let label: String
        let value: Double
        let color: Color
    }

    static let decodeBars: [DecodeBar] = [
        .init(label: "LFM2-350M · Q4", value: 156.5, color: LMTheme.inference),
        .init(label: "Qwen2.5-0.5B · Q8", value: 73.6, color: LMTheme.memory),
        .init(label: "Llama 3.2 1B · Q4", value: 71.4, color: LMTheme.compute),
        .init(label: "Qwen3-0.6B · Q8", value: 61.1, color: LMTheme.thermal),
    ]
}
