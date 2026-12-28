import AppKit
import AudioToolbox
import CoreAudio
import CoreBluetooth
import IOBluetooth
import SwiftUI

struct Speaker: Identifiable, Equatable { var id: AudioDeviceID, name: String, kind: UInt32
    var icon: String { switch kind {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "headphones"
        case kAudioDeviceTransportTypeAirPlay: "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "display"
        case kAudioDeviceTransportTypeBuiltIn: "laptopcomputer"
        default: "hifispeaker" } }
}

struct Gadget: Identifiable, Equatable {
    var id: String, name: String, kind: String, connected: Bool, battery: Int? // id is the Bluetooth address
    /// Losing one of these could leave someone unable to click anything.
    var steers: Bool { ["Keyboard", "Mouse", "Trackpad", "Combo Keyboard"].contains { kind.contains($0) } }
    var icon: String { kind.contains("Head") ? "headphones" : kind.contains("Keyboard") ? "keyboard" : kind.contains("Mouse") ? "computermouse" : kind.contains("Trackpad") ? "rectangle.and.hand.point.up.left" : kind.contains("Speaker") ? "hifispeaker" : kind.contains("Phone") ? "iphone" : kind.contains("Game") ? "gamecontroller" : "dot.radiowaves.left.and.right" }

    /// Reads the Bluetooth part of System Information, which needs no permission. Nil when Bluetooth is off.
    static func read(_ data: Data) -> [Gadget]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let info = (root["SPBluetoothDataType"] as? [[String: Any]])?.first else { return [] }
        if ((info["controller_properties"] as? [String: Any])?["controller_state"] as? String)?.contains("off") == true { return nil }
        return [("device_connected", true), ("device_not_connected", false)].flatMap { key, on in
            (info[key] as? [[String: Any]] ?? []).flatMap { $0 }.compactMap { name, value in
                guard let d = value as? [String: Any], let address = d["device_address"] as? String else { return nil }
                let levels = ["Main", "Left", "Right"].compactMap { (d["device_batteryLevel" + $0] as? String).flatMap { Int($0.filter(\.isNumber)) } }
                return Gadget(id: address, name: name, kind: d["device_minorType"] as? String ?? "", connected: on, battery: levels.min())
            }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        }
    }
}

/// Where sound comes out, the microphone, and paired Bluetooth devices.
final class Devices: NSObject, ObservableObject {
    @Published var speakers: [Speaker] = []
    @Published var speaker: AudioDeviceID = 0
    @Published var volume: Double?       // nil when the device has no volume of its own, like most monitors
    @Published var gadgets: [Gadget] = []
    @Published var bluetoothOff = false
    @Published var busy: String?         // the address being connected or disconnected
    @Published var problem: String?
    @Published private(set) var micOff = false
    private var watchers = 0, timer: Timer?, listening = false, before: [String: Float32] = [:]
    private let queue = DispatchQueue(label: "bluetooth-list")
    var fake = false // tests never touch the real speakers, microphone or Bluetooth

    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        guard !fake else { return }
        if watchers == 0 { timer?.invalidate(); timer = nil; problem = nil }
        else if timer == nil {
            refresh()
            let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
            RunLoop.main.add(t, forMode: .common); timer = t
        }
    }
    func refresh() { readSpeakers(); readGadgets() }

    // MARK: Sound

    func readSpeakers() {
        speakers = Audio.devices(kAudioObjectPropertyScopeOutput).map { Speaker(id: $0, name: Audio.name($0), kind: Audio.number($0, kAudioDevicePropertyTransportType) ?? 0) }
        speaker = Audio.number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        volume = Audio.level(speaker, Audio.main, kAudioObjectPropertyScopeOutput).map(Double.init)
    }
    func play(on s: Speaker) {
        speaker = s.id
        guard !fake else { return }
        for p in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] { Audio.set(AudioObjectID(kAudioObjectSystemObject), p, s.id) }
        readSpeakers()
        if speaker != s.id { problem = "Your Mac didn’t switch to \(s.name)." }
    }
    func setVolume(_ v: Double) {
        volume = v
        if !fake { Audio.set(speaker, Audio.main, Float32(v), kAudioObjectPropertyScopeOutput); if v > 0 { Audio.set(speaker, kAudioDevicePropertyMute, UInt32(0), kAudioObjectPropertyScopeOutput) } }
    }

    // MARK: Microphone

    /// Turns off every microphone, not just the current one, so plugging in headphones during a call can't switch one back on.
    func mute(_ on: Bool) {
        problem = nil
        guard !fake else { micOff = on; return }
        if on { micOff = true; listen(); silence() } else { micOff = false; restore() }
    }
    private func silence() {
        guard micOff else { return }
        for mic in Audio.devices(kAudioObjectPropertyScopeInput) {
            let id = Audio.uid(mic)
            if before[id] == nil {
                guard Audio.number(mic, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput) != 1 else { continue } // already off, so leave it that way later too
                before[id] = Audio.level(mic, Audio.main, kAudioObjectPropertyScopeInput) ?? 1
                UserDefaults.standard.set(before, forKey: "micLevels") // so a crash can't leave a microphone off for good
            }
            if !Audio.set(mic, kAudioDevicePropertyMute, UInt32(1), kAudioObjectPropertyScopeInput) { Audio.set(mic, Audio.main, Float32(0), kAudioObjectPropertyScopeInput) }
        }
        let current: AudioDeviceID = Audio.number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice) ?? 0
        if current != 0, !Self.silent(current) { restore(); micOff = false; problem = "\(Audio.name(current)) can’t be muted from here." }
    }
    static func silent(_ mic: AudioDeviceID) -> Bool { Audio.number(mic, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput) == 1 || Audio.level(mic, Audio.main, kAudioObjectPropertyScopeInput) == 0 }
    /// Puts every microphone AirNotch turned off back how it was. One that's unplugged is remembered until it returns. Also runs at launch and when quitting.
    func restore() {
        if before.isEmpty { before = (UserDefaults.standard.dictionary(forKey: "micLevels") as? [String: Double] ?? [:]).mapValues(Float32.init) }
        for mic in Audio.devices(kAudioObjectPropertyScopeInput) { if let level = before.removeValue(forKey: Audio.uid(mic)) {
            Audio.set(mic, kAudioDevicePropertyMute, UInt32(0), kAudioObjectPropertyScopeInput)
            if Audio.level(mic, Audio.main, kAudioObjectPropertyScopeInput) == 0 { Audio.set(mic, Audio.main, level, kAudioObjectPropertyScopeInput) }
        } }
        UserDefaults.standard.set(before.isEmpty ? nil : before, forKey: "micLevels")
        if !before.isEmpty { listen() }
    }
    private func listen() {
        guard !listening else { return }
        listening = true
        for p in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var a = Audio.address(p)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in if let self { self.micOff ? self.silence() : self.restore() } }
        }
    }

    // MARK: Bluetooth

    func readGadgets() {
        queue.async { [weak self] in
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler"); p.arguments = ["SPBluetoothDataType", "-json"]
            p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            let found = Gadget.read(data)
            DispatchQueue.main.async {
                guard let self else { return }
                self.bluetoothOff = found == nil
                if self.gadgets != found ?? [] { self.gadgets = found ?? [] }
            }
        }
    }
    func toggle(_ g: Gadget) {
        guard busy == nil else { return }
        problem = nil; busy = g.id
        guard !fake else { return }
        if [.denied, .restricted].contains(CBManager.authorization) { busy = nil; problem = "Allow AirNotch under Bluetooth in System Settings, Privacy & Security."; return }
        guard let device = IOBluetoothDevice(addressString: g.id) else { busy = nil; problem = "\(g.name) isn’t paired with this Mac."; return }
        let status = g.connected ? device.closeConnection() : device.openConnection(self) // the second one answers later, in connectionComplete
        if status != kIOReturnSuccess { busy = nil; problem = "Couldn’t \(g.connected ? "disconnect" : "connect") \(g.name)."; return }
        settle(g, tries: 12)
    }
    /// Waits for the change to show up. Headphones also become the speaker once they're in.
    private func settle(_ g: Gadget, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.busy == g.id else { return }
            self.refresh()
            if let now = self.gadgets.first(where: { $0.id == g.id }), now.connected != g.connected {
                if now.connected, let s = self.speakers.first(where: { $0.name == g.name }) { self.play(on: s); self.busy = nil }
                else if !now.connected || !now.kind.contains("Head") || tries < 7 { self.busy = nil }
                else { self.settle(g, tries: tries - 1) }
            } else if tries > 0 { self.settle(g, tries: tries - 1) }
            else { self.busy = nil; self.problem = g.connected ? "\(g.name) didn’t disconnect." : "\(g.name) didn’t answer. Is it on and close by?" }
        }
    }
    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        guard status != kIOReturnSuccess, let id = busy, !device.isConnected() else { return }
        busy = nil; problem = "\(gadgets.first { $0.id == id }?.name ?? "It") didn’t answer. Is it on and close by?"
    }
}

/// The few Core Audio calls needed, in one place.
enum Audio {
    static let main = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    static func address(_ p: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { AudioObjectPropertyAddress(mSelector: p, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
    static func devices(_ scope: AudioObjectPropertyScope) -> [AudioDeviceID] {
        var a = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            var s = address(kAudioDevicePropertyStreams, scope), n: UInt32 = 0
            return AudioObjectGetPropertyDataSize(id, &s, 0, nil, &n) == noErr && n > 0 && number(id, kAudioDevicePropertyIsHidden) != 1
        }
    }
    private static func text(_ id: AudioDeviceID, _ p: AudioObjectPropertySelector) -> String {
        var a = address(p), v: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v?.takeRetainedValue() as String? ?? "" : ""
    }
    static func name(_ id: AudioDeviceID) -> String { text(id, kAudioObjectPropertyName) }
    static func uid(_ id: AudioDeviceID) -> String { text(id, kAudioDevicePropertyDeviceUID) }
    static func number(_ id: AudioObjectID, _ p: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = address(p, scope), v: UInt32 = 0, size = UInt32(4)
        return AudioObjectHasProperty(id, &a) && AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
    }
    static func level(_ id: AudioObjectID, _ p: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> Float32? {
        var a = address(p, scope), v: Float32 = 0, size = UInt32(4)
        return AudioObjectHasProperty(id, &a) && AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
    }
    @discardableResult static func set<T>(_ id: AudioObjectID, _ p: AudioObjectPropertySelector, _ value: T, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
        var a = address(p, scope), can: DarwinBoolean = false, v = value
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &can) == noErr, can.boolValue else { return false }
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr
    }
}

struct DevicesView: View {
    @EnvironmentObject var devices: Devices
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Play sound on").font(.system(size: 12)).opacity(0.7)
                    ScrollView(showsIndicators: false) { VStack(spacing: 2) { ForEach(devices.speakers) { s in
                        Button { devices.play(on: s) } label: { DeviceRow(icon: s.icon, name: s.name) { if s.id == devices.speaker { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) } } }
                            .buttonStyle(Press()).accessibilityLabel(s.name).accessibilityAddTraits(s.id == devices.speaker ? .isSelected : [])
                    } } }.frame(maxHeight: .infinity)
                    if let v = devices.volume {
                        HStack(spacing: 8) {
                            Image(systemName: "speaker.fill").font(.system(size: 11)).accessibilityHidden(true)
                            Slider(value: Binding(get: { v }, set: devices.setVolume), in: 0...1).controlSize(.small).tint(.white).accessibilityLabel("Volume")
                            Image(systemName: "speaker.wave.3.fill").font(.system(size: 11)).accessibilityHidden(true)
                        }
                    }
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bluetooth").font(.system(size: 12)).opacity(0.7)
                    if devices.bluetoothOff { Text("Bluetooth is off.").font(.system(size: 13)).padding(.vertical, 6) }
                    else if devices.gadgets.isEmpty { Text("Nothing paired yet.").font(.system(size: 13)).padding(.vertical, 6) }
                    ScrollView(showsIndicators: false) { VStack(spacing: 2) { ForEach(devices.gadgets) { GadgetRow(gadget: $0) } } }.frame(maxHeight: .infinity)
                }.frame(maxWidth: .infinity)
            }
            if let problem = devices.problem { Text(problem).font(.system(size: 12, weight: .medium)) }
            HStack(spacing: 8) {
                MicButton()
                Spacer()
                Button("Bluetooth settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!) }.buttonStyle(Pill(solid: false))
            }
        }
        .onAppear { devices.watch(true) }.onDisappear { devices.watch(false) }
    }
}

struct DeviceRow<End: View>: View {
    let icon: String, name: String
    @ViewBuilder var end: End
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 13)).frame(width: 20)
            Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            end
        }.frame(height: 30).contentShape(Rectangle()).help(name)
    }
}

struct GadgetRow: View {
    @EnvironmentObject var devices: Devices
    let gadget: Gadget
    @State private var sure = false
    var body: some View {
        DeviceRow(icon: gadget.icon, name: gadget.name) {
            if let b = gadget.battery, gadget.connected { Text("\(b)%").font(.system(size: 12).monospacedDigit()).opacity(0.7).accessibilityLabel("Battery \(b) percent") }
            if devices.busy == gadget.id { ProgressView().controlSize(.small).accessibilityLabel("Working") }
            else {
                Button(sure ? "Really?" : gadget.connected ? "Disconnect" : "Connect") {
                    if gadget.connected, gadget.steers, !sure { sure = true } else { sure = false; devices.toggle(gadget) }
                }.buttonStyle(Pill(solid: !gadget.connected)).disabled(devices.busy != nil).accessibilityLabel("\(sure ? "Really disconnect" : gadget.connected ? "Disconnect" : "Connect") \(gadget.name)")
            }
        }
    }
}

struct MicButton: View {
    @EnvironmentObject var devices: Devices
    var body: some View {
        Button { devices.mute(!devices.micOff) } label: { Label(devices.micOff ? "Turn mic on" : "Mute mic", systemImage: devices.micOff ? "mic.slash.fill" : "mic.fill") }
            .buttonStyle(Pill(solid: devices.micOff)).help("Mutes your microphone in every app, calls included")
    }
}
