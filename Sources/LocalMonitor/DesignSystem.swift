import AppKit
import Darwin
import SwiftUI

enum LMTheme {
    static let canvas = dynamic(light: (0.96, 0.95, 0.93), dark: (0.067, 0.090, 0.102))
    static let sidebar = dynamic(light: (0.93, 0.93, 0.91), dark: (0.094, 0.125, 0.141))
    static let surface = dynamic(light: (1.0, 1.0, 1.0), dark: (0.110, 0.145, 0.165))
    static let elevated = dynamic(light: (0.97, 0.97, 0.96), dark: (0.145, 0.192, 0.224))
    static let border = dynamic(light: (0.82, 0.84, 0.84), dark: (0.188, 0.251, 0.278))
    static let text = dynamic(light: (0.08, 0.11, 0.12), dark: (0.933, 0.957, 0.957))
    static let secondary = dynamic(light: (0.35, 0.42, 0.45), dark: (0.608, 0.686, 0.725))
    static let inference = dynamic(light: (0.12, 0.62, 0.54), dark: (0.294, 0.835, 0.737))
    static let memory = dynamic(light: (0.30, 0.45, 0.85), dark: (0.510, 0.655, 1.0))
    static let compute = dynamic(light: (0.48, 0.38, 0.82), dark: (0.710, 0.627, 1.0))
    static let thermal = dynamic(light: (0.82, 0.48, 0.20), dark: (0.961, 0.690, 0.455))
    static let vision = dynamic(light: (0.78, 0.32, 0.52), dark: (0.929, 0.510, 0.682))
    static let critical = dynamic(light: (0.82, 0.20, 0.20), dark: (0.937, 0.392, 0.392))

    private static func dynamic(light: (Double, Double, Double),
                                dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let value = isDark ? dark : light
            return NSColor(srgbRed: value.0, green: value.1, blue: value.2, alpha: 1)
        })
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let trailing: () -> Trailing

    init(_ title: String, subtitle: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 30, weight: .bold))
                Text(subtitle).font(.system(size: 13)).foregroundStyle(LMTheme.secondary)
            }
            Spacer()
            HStack(spacing: 8) { trailing() }
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}

struct StatusChip: View {
    let label: String
    let color: Color
    var icon: String?

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 7)) }
            Text(label)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(color.opacity(0.28), lineWidth: 1))
    }
}

struct IllustrativeChip: View {
    var body: some View {
        Text("Illustrative data")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(LMTheme.thermal)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(LMTheme.thermal.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(LMTheme.thermal.opacity(0.35), lineWidth: 1))
    }
}

struct HeaderButton: View {
    let title: String
    var icon: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(LMTheme.text)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(LMTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color(red: 0.03, green: 0.12, blue: 0.11))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(LMTheme.inference, in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }
}


struct SelectField: View {
    let label: String
    let value: String
    let options: [String]
    let onSelect: (String) -> Void
    @State private var isPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(LMTheme.secondary)
            Button {
                isPresented.toggle()
            } label: {
                HStack {
                    Text(value)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(LMTheme.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(LMTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(options, id: \.self) { option in
                        Button {
                            onSelect(option)
                            isPresented = false
                        } label: {
                            HStack {
                                Text(option).font(.system(size: 12))
                                Spacer()
                                if option == value {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(LMTheme.inference)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .frame(minWidth: 180)
                .background(LMTheme.surface)
            }
        }
    }
}

struct HeaderPopoverButton: View {
    let title: String
    let options: [String]
    let onSelect: (String) -> Void
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(LMTheme.text)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(LMTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(options, id: \.self) { option in
                    Button {
                        onSelect(option)
                        isPresented = false
                    } label: {
                        Text(option)
                            .font(.system(size: 12))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .frame(minWidth: 180)
            .background(LMTheme.surface)
        }
    }
}

struct RingGauge: View {
    let value: Int
    let color: Color
    var size: CGFloat = 92

    var body: some View {
        ZStack {
            Circle().stroke(LMTheme.elevated, lineWidth: 9)
            Circle()
                .trim(from: 0, to: max(0.02, min(1, Double(value) / 100)))
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(value)")
                .font(.system(size: 26, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(LMTheme.text)
        }
        .frame(width: size, height: size)
    }
}

struct LegendDot: View {
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(label).font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
        }
    }
}

struct BarRow: View {
    let label: String
    let value: String
    let fraction: Double?
    let color: Color
    var valueColor: Color = LMTheme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label).font(.system(size: 12)).foregroundStyle(LMTheme.secondary)
                Spacer()
                Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(valueColor)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(LMTheme.elevated)
                    if let fraction {
                        Capsule().fill(color)
                            .frame(width: max(0, min(1, fraction)) * geometry.size.width)
                    }
                }
            }
            .frame(height: 6)
        }
    }
}

struct WaterfallRow: View {
    let label: String
    let value: String
    let start: Double
    let width: Double
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(LMTheme.secondary)
                .frame(width: 92, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(LMTheme.elevated)
                    Capsule().fill(color)
                        .frame(width: max(4, min(1, width) * geometry.size.width))
                        .offset(x: max(0, min(1, start)) * geometry.size.width)
                }
            }
            .frame(height: 6)
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(LMTheme.text)
                .frame(width: 62, alignment: .trailing)
        }
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    var unit: String?
    var detail: String?
    var icon: String?
    var accent: Color = LMTheme.inference
    var sparkline: [Double?]?
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 11)).foregroundStyle(accent)
                }
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(LMTheme.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value)
                    .font(.system(size: compact ? 26 : 28, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit {
                    Text(unit).font(.system(size: 12)).foregroundStyle(LMTheme.secondary)
                }
            }
            if let detail {
                Text(detail).font(.system(size: 11)).foregroundStyle(LMTheme.secondary).lineLimit(2)
            }
            if let sparkline {
                Sparkline(values: sparkline, color: accent, height: 22)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(compact ? 12 : 14)
        .background(LMTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(LMTheme.border, lineWidth: 1))
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String, trailing: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Spacer()
                if let trailing {
                    Text(trailing).font(.system(size: 11)).foregroundStyle(LMTheme.secondary)
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(LMTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(LMTheme.border, lineWidth: 1))
    }
}

struct Sparkline: View {
    let values: [Double?]
    let color: Color
    var height: CGFloat = 28

    var body: some View {
        GeometryReader { geometry in
            let valid = values.compactMap { $0 }
            let minimum = valid.min() ?? 0
            let maximum = valid.max() ?? 1
            let range = max(maximum - minimum, 0.001)
            let points: [CGPoint] = values.enumerated().compactMap { index, value in
                guard let value else { return nil }
                let x = CGFloat(index) / CGFloat(max(values.count - 1, 1)) * geometry.size.width
                let y = geometry.size.height
                    - CGFloat((value - minimum) / range) * (geometry.size.height - 4) - 2
                return CGPoint(x: x, y: y)
            }
            ZStack {
                if points.count > 1 {
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: geometry.size.height))
                        for point in points { path.addLine(to: point) }
                        path.addLine(to: CGPoint(x: points[points.count - 1].x, y: geometry.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0.0)],
                                         startPoint: .top, endPoint: .bottom))
                }
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: height)
    }
}

struct StackedMemoryBar: View {
    struct Segment: Identifiable {
        let id = UUID()
        let label: String
        let value: Double
        let color: Color
    }

    let segments: [Segment]
    let total: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        let fraction = total > 0 ? max(0, min(1, segment.value / total)) : 0
                        RoundedRectangle(cornerRadius: 3)
                            .fill(segment.color)
                            .frame(width: max(0, geometry.size.width * fraction - 2))
                    }
                }
            }
            .frame(height: 12)
            .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 4))
            HStack(spacing: 12) {
                ForEach(segments) { segment in
                    HStack(spacing: 4) {
                        Circle().fill(segment.color).frame(width: 7, height: 7)
                        Text(segment.label).font(.caption2).foregroundStyle(LMTheme.secondary)
                    }
                }
            }
        }
    }
}

struct HealthSummary: View {
    let badge: String
    let title: String
    let subtitle: String
    let evidence: [String]
    let color: Color

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(LMTheme.elevated, lineWidth: 10)
                Circle().trim(from: 0, to: 0.78)
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(badge).font(.title2.bold()).monospacedDigit()
            }
            .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title3.bold()).foregroundStyle(color)
                Text(subtitle).font(.callout).foregroundStyle(LMTheme.secondary)
                HStack(spacing: 8) {
                    ForEach(evidence, id: \.self) { item in
                        Text(item)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(LMTheme.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(LMTheme.elevated, in: Capsule())
                    }
                }
            }
        }
    }
}

struct ProgressRow: View {
    let label: String
    let value: String
    let fraction: Double?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.callout).foregroundStyle(LMTheme.secondary)
                Spacer()
                Text(value).font(.callout.weight(.semibold)).monospacedDigit()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(LMTheme.elevated)
                    if let fraction {
                        Capsule().fill(color)
                            .frame(width: max(0, min(1, fraction)) * geometry.size.width)
                    }
                }
            }
            .frame(height: 6)
        }
    }
}

struct CapabilityNotice: View {
    let title: String
    let message: String
    var icon: String = "info.circle"

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(LMTheme.secondary)
            Text(title).font(.title3.bold())
            Text(message).font(.callout).foregroundStyle(LMTheme.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

struct DiagnosticCard: View {
    let title: String
    let message: String
    let evidence: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(LMTheme.thermal)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(LMTheme.thermal)
                Text(message).font(.callout)
                Text(evidence).font(.caption).foregroundStyle(LMTheme.secondary)
            }
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
            }
        }
        .padding(14)
        .background(LMTheme.thermal.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(LMTheme.thermal.opacity(0.35), lineWidth: 1))
    }
}

struct DeviceInfo {
    let chip: String
    let cores: Int
    let memoryBytes: UInt64
    let osVersion: String

    var socPowerPeakWatts: Double {
        let name = chip.lowercased()
        if name.contains("m5") { return 30 }
        if name.contains("m4") {
            if name.contains("max") { return 70 }
            if name.contains("pro") { return 45 }
            return 25
        }
        if name.contains("m3") {
            if name.contains("max") { return 60 }
            if name.contains("pro") { return 40 }
            return 22
        }
        if name.contains("m2") {
            if name.contains("ultra") { return 80 }
            if name.contains("max") { return 55 }
            if name.contains("pro") { return 35 }
            return 20
        }
        if name.contains("m1") {
            if name.contains("ultra") { return 60 }
            if name.contains("max") { return 45 }
            if name.contains("pro") { return 30 }
            return 15
        }
        return 25
    }

    var memoryBandwidthPeakGBps: Double? {
        let name = chip.lowercased()
        if name.contains("m5") { return 153.6 }
        if name.contains("m4") {
            if name.contains("max") { return 546 }
            if name.contains("pro") { return 273 }
            return 120
        }
        if name.contains("m3") {
            if name.contains("ultra") { return 800 }
            if name.contains("max") { return 400 }
            if name.contains("pro") { return 150 }
            return 100
        }
        if name.contains("m2") {
            if name.contains("ultra") { return 800 }
            if name.contains("max") { return 400 }
            if name.contains("pro") { return 200 }
            return 100
        }
        if name.contains("m1") {
            if name.contains("ultra") { return 819 }
            if name.contains("max") { return 410 }
            if name.contains("pro") { return 205 }
            return 68
        }
        return nil
    }

    static func read() -> DeviceInfo {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var chip = "Apple Silicon"
        if size > 0 {
            var buffer = [CChar](repeating: 0, count: size)
            if sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 {
                let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                chip = String(decoding: bytes, as: UTF8.self)
            }
        }
        return DeviceInfo(
            chip: chip,
            cores: ProcessInfo.processInfo.processorCount,
            memoryBytes: ProcessInfo.processInfo.physicalMemory,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString
        )
    }
}

enum LMFormat {
    static func bytes(_ value: UInt64?) -> String {
        guard let value else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }

    static func bytes(_ value: Int64?) -> String {
        guard let value, value >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .memory)
    }

    static func rate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(max(0, value)), countStyle: .file) + "/s"
    }

    static func tokenRate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + " tok/s"
    }

    static func percent(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + "%"
    }

    static func ms(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + " ms"
    }

    static func count(_ value: Int?) -> String {
        guard let value, value >= 0 else { return "—" }
        return value.formatted()
    }

    static func date(_ timestamp: Double) -> String {
        Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .standard)
    }

    static func gib(_ bytes: UInt64?) -> String {
        guard let bytes else { return "—" }
        return gib(Double(bytes))
    }

    static func gib(_ bytes: Int64?) -> String {
        guard let bytes, bytes >= 0 else { return "—" }
        return gib(Double(bytes))
    }

    static func gib(_ bytes: Double) -> String {
        let value = bytes / 1_073_741_824
        return value.formatted(.number.precision(.fractionLength(value >= 10 ? 1 : 2))) + " GiB"
    }

    static func mib(_ bytes: Int64?) -> String {
        guard let bytes, bytes >= 0 else { return "—" }
        let value = Double(bytes) / 1_048_576
        return value.formatted(.number.precision(.fractionLength(0))) + " MiB"
    }

    static func compact(_ value: Int) -> String {
        let number = Double(value)
        if number >= 1_000_000 { return (number / 1_000_000).formatted(.number.precision(.fractionLength(1))) + "M" }
        if number >= 1_000 { return (number / 1_000).formatted(.number.precision(.fractionLength(1))) + "K" }
        return value.formatted()
    }

    static func hours(_ seconds: Double) -> String {
        let hours = seconds / 3600
        return hours.formatted(.number.precision(.fractionLength(1))) + " h"
    }
}
