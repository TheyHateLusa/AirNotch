import AppKit
import IOKit.ps
import SwiftUI

/// Reads how busy the Mac is. Only measures while something on screen is showing it.
final class Monitor: ObservableObject {
    struct Battery: Equatable { var percent: Int, charging: Bool, plugged: Bool, minutes: Int? }
    @Published private(set) var cpu = 0.0          // 0 to 1
    @Published private(set) var history: [Double] = []
    @Published private(set) var memory = (used: 0.0, total: Double(ProcessInfo.processInfo.physicalMemory))
    @Published private(set) var disk = (free: 0.0, total: 0.0)
    @Published private(set) var battery: Battery?
    @Published private(set) var network = (down: 0.0, up: 0.0) // bytes a second
    @Published private(set) var hot = false
    private var watchers = 0, timer: Timer?, ticks: [UInt32] = [], bytes: (down: UInt32, up: UInt32, at: Date)?, beats = 0

    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        if watchers == 0 { timer?.invalidate(); timer = nil; ticks = []; bytes = nil; history = [] }
        else if timer == nil {
            beats = 0; measure()
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.measure() }
            t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); timer = t
        }
    }
    var watching: Bool { timer != nil }

    func measure() {
        let now = Self.cpuTicks()
        if let busy = Self.busy(from: ticks, to: now) { cpu = busy; history = (history + [busy]).suffix(60) }
        ticks = now
        memory.used = Self.memoryUsed()
        let b = Self.traffic(), at = Date()
        if let old = bytes, at.timeIntervalSince(old.at) > 0.2 { // the counters are 32-bit and wrap around
            let s = at.timeIntervalSince(old.at); network = (Double(b.down &- old.down) / s, Double(b.up &- old.up) / s)
        }
        bytes = (b.down, b.up, at)
        hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        if beats % 20 == 0 { battery = Self.readBattery(); disk = Self.readDisk() }
        beats += 1
    }

    /// Share of time the processor wasn't idle between two readings of user, system, idle and nice.
    static func busy(from a: [UInt32], to b: [UInt32]) -> Double? {
        guard a.count == 4, b.count == 4 else { return nil }
        let d = zip(b, a).map { Double($0 &- $1) }, total = d.reduce(0, +)
        return total > 0 ? 1 - d[2] / total : nil
    }
    private static func cpuTicks() -> [UInt32] {
        var info = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) } }
        return ok == KERN_SUCCESS ? [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3] : []
    }
    /// The same sum Activity Monitor calls "Memory Used": apps, wired and compressed.
    private static func memoryUsed() -> Double {
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &v) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) } }
        guard ok == KERN_SUCCESS else { return 0 }
        return (Double(v.internal_page_count) - Double(v.purgeable_count) + Double(v.wire_count) + Double(v.compressor_page_count)) * Double(getpagesize())
    }
    private static func traffic() -> (down: UInt32, up: UInt32) {
        var list: UnsafeMutablePointer<ifaddrs>?, down: UInt32 = 0, up: UInt32 = 0
        guard getifaddrs(&list) == 0 else { return (0, 0) }
        defer { freeifaddrs(list) }
        for p in sequence(first: list!, next: { $0.pointee.ifa_next }) where p.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) && String(cString: p.pointee.ifa_name).hasPrefix("en") {
            if let d = p.pointee.ifa_data?.assumingMemoryBound(to: if_data.self).pointee { down &+= d.ifi_ibytes; up &+= d.ifi_obytes }
        }
        return (down, up)
    }
    static func readBattery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let now = d[kIOPSCurrentCapacityKey] as? Int, let most = d[kIOPSMaxCapacityKey] as? Int, most > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false, left = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            return Battery(percent: now * 100 / most, charging: charging, plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, minutes: left > 0 ? left : nil)
        }
        return nil
    }
    private static func readDisk() -> (free: Double, total: Double) {
        let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        return (Double(v?.volumeAvailableCapacityForImportantUsage ?? 0), Double(v?.volumeTotalCapacity ?? 0))
    }

    private static let sizes: ByteCountFormatter = { let f = ByteCountFormatter(); f.countStyle = .file; f.allowsNonnumericFormatting = false; return f }() // or it writes "Zero KB"
    static func size(_ bytes: Double) -> String { sizes.string(fromByteCount: Int64(bytes)) }
    static func gigabytes(_ bytes: Double) -> String { String(format: "%.1f", bytes / 1_073_741_824) } // memory is counted in 1024s
    var batteryWords: String? { battery.map { b in
        let left = b.minutes.map { ", " + span(Double($0) * 60) + (b.charging ? " to full" : " left") } ?? ""
        return "\(b.percent)%" + (b.charging ? ", charging" : b.plugged ? ", plugged in" : "") + left } }
}

/// "3h 12m", "12m" or "under 1m".
func span(_ seconds: Double) -> String {
    let m = Int(seconds / 60)
    return m < 1 ? "under 1m" : m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
}

struct MonitorView: View {
    @EnvironmentObject var monitor: Monitor
    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Processor").font(.system(size: 12)).opacity(0.7)
                Text("\(Int(monitor.cpu * 100))%").font(.system(size: 40, weight: .bold).monospacedDigit())
                Graph(values: monitor.history).frame(maxHeight: .infinity).accessibilityHidden(true)
                if monitor.hot { Text("Your Mac is running hot").font(.system(size: 12, weight: .medium)).padding(.top, 4) }
            }.frame(width: 170, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                row("Memory", "\(Monitor.gigabytes(monitor.memory.used)) of \(Int((monitor.memory.total / 1_073_741_824).rounded())) GB", monitor.memory.used / monitor.memory.total)
                if monitor.disk.total > 0 { row("Storage", "\(Monitor.size(monitor.disk.free)) free", 1 - monitor.disk.free / monitor.disk.total) }
                if let b = monitor.battery, let words = monitor.batteryWords { row("Battery", words, Double(b.percent) / 100) }
                Spacer(minLength: 0)
                HStack {
                    Text("Down \(Monitor.size(monitor.network.down))/s   Up \(Monitor.size(monitor.network.up))/s").font(.system(size: 12).monospacedDigit()).opacity(0.7).lineLimit(1)
                    Spacer()
                    Button("Activity Monitor") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }.buttonStyle(Pill(solid: false))
                }
            }
        }
        .onAppear { monitor.watch(true) }.onDisappear { monitor.watch(false) }
    }
    func row(_ name: String, _ words: String, _ part: Double) -> some View {
        VStack(spacing: 5) {
            HStack { Text(name).font(.system(size: 13, weight: .semibold)); Spacer(); Text(words).font(.system(size: 12).monospacedDigit()).opacity(0.7) }
            Bar(part: part)
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(name), \(words)")
    }
}

struct Bar: View {
    let part: Double
    var body: some View {
        GeometryReader { g in Capsule().fill(.white.opacity(0.2)).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: g.size.width * min(max(part, 0), 1)) } }.frame(height: 4)
    }
}

/// Processor use since the page opened, up to a minute.
struct Graph: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            let step = g.size.width / Double(max(values.count - 1, 12)), x0 = g.size.width - step * Double(max(values.count - 1, 0))
            let points = values.enumerated().map { CGPoint(x: x0 + step * Double($0), y: g.size.height * (1 - $1 * 0.94) - 1) }
            if let first = points.first, let last = points.last, points.count > 1 {
                Path { p in p.addLines(points); p.addLine(to: CGPoint(x: last.x, y: g.size.height)); p.addLine(to: CGPoint(x: first.x, y: g.size.height)); p.closeSubpath() }.fill(.white.opacity(0.16))
                Path { $0.addLines(points) }.stroke(.white, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
