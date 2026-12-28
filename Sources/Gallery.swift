import SwiftUI

/// Where people choose what's on their notch, and in what order.
struct GalleryView: View {
    @EnvironmentObject var notch: Notch
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("What’s on your notch").font(.system(size: 17, weight: .bold))
                Spacer()
                Button("Done") { notch.adding = false }.buttonStyle(Pill())
            }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(notch.tabs + notch.order.filter { !notch.tabs.contains($0) }, id: \.self) { GalleryRow(tab: $0) }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Small readouts beside the tabs, on the music page").font(.system(size: 12)).opacity(0.7)
                        HStack(spacing: 6) { ForEach(Glance.allCases, id: \.self) { g in
                            let on = notch.glances.contains(g)
                            Button { notch.glance(g, !on) } label: { Label(g.label, systemImage: on ? "checkmark" : "plus") }.buttonStyle(Pill(solid: on)).accessibilityAddTraits(on ? .isSelected : [])
                        } }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                }
            }
        }
    }
}

struct GalleryRow: View {
    @EnvironmentObject var notch: Notch
    let tab: Tab
    var body: some View {
        let on = notch.tabs.contains(tab)
        HStack(spacing: 11) {
            Image(systemName: tab.icon).font(.system(size: 14, weight: .semibold)).frame(width: 24).opacity(on ? 1 : 0.7).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.label).font(.system(size: 13, weight: .semibold))
                Text(tab.about).font(.system(size: 12)).opacity(0.7).lineLimit(1)
            }
            Spacer(minLength: 4)
            if on {
                arrow("chevron.up", "Move \(tab.label) earlier", tab == notch.tabs.first) { notch.move(tab, -1) }
                arrow("chevron.down", "Move \(tab.label) later", tab == notch.tabs.last) { notch.move(tab, 1) }
            }
            Button(on ? "Remove" : "Add") { notch.shows(tab).wrappedValue = !on }.buttonStyle(Pill(solid: !on)).accessibilityLabel("\(on ? "Remove" : "Add") \(tab.label)")
        }.frame(height: 42)
    }
    func arrow(_ icon: String, _ label: String, _ end: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: icon).font(.system(size: 11, weight: .bold)).frame(width: 24, height: 24) }.buttonStyle(Press()).disabled(end).opacity(end ? 0.3 : 1).help(label).accessibilityLabel(label)
    }
}

/// A tiny readout that can sit beside the tabs on the music page.
enum Glance: String, CaseIterable { case battery, processor, memory, screenTime
    var label: String { switch self { case .battery: "Battery"; case .processor: "Processor"; case .memory: "Memory"; case .screenTime: "Screen time" } }
}

struct GlanceBar: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var monitor: Monitor
    @EnvironmentObject var screenTime: ScreenTime
    var body: some View {
        HStack(spacing: 12) { ForEach(notch.glances, id: \.self) { g in
            if let (icon, words) = read(g) { HStack(spacing: 4) { Image(systemName: icon).font(.system(size: 11)); Text(words).font(.system(size: 12, weight: .medium).monospacedDigit()) }.accessibilityElement(children: .ignore).accessibilityLabel("\(g.label) \(words)").help(g.label) }
        } }
        .fixedSize().frame(height: 24).padding(.horizontal, 8)
        .onAppear { monitor.watch(true) }.onDisappear { monitor.watch(false) }
    }
    func read(_ g: Glance) -> (String, String)? { switch g {
        case .battery: monitor.battery.map { ($0.charging || $0.plugged ? "battery.100.bolt" : $0.percent < 20 ? "battery.25" : $0.percent < 60 ? "battery.50" : "battery.100", "\($0.percent)%") }
        case .processor: ("cpu", "\(Int(monitor.cpu * 100))%")
        case .memory: ("memorychip", "\(Int(monitor.memory.used / monitor.memory.total * 100))%")
        case .screenTime: screenTime.counting ? ("hourglass", span(screenTime.total(Date()))) : nil } }
}
