import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var clipboard: Clipboard
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem = false
    @AppStorage("player") private var player = "auto"
    var body: some View {
        Form {
            Section("On your notch") {
                ForEach(notch.order, id: \.self) { Toggle($0.label, isOn: notch.shows($0)) }
                Picker("Opens on", selection: $notch.firstTab) {
                    Text("Last tab used").tag("last")
                    ForEach(notch.tabs, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
            }
            Section("General") {
                Toggle(isOn: $notch.peeksOn) { Text("Drop down when something is due"); Text("For reminders, and five minutes before meetings. Silent, and never over a full-screen app.") }
                Toggle(isOn: $notch.hotkeyOn) { Text("Open with Control-Option-N"); if notch.hotkeyTaken { Text("Another app is using this shortcut, so it won’t open AirNotch.") } }
                Toggle(isOn: $atLogin) { Text("Open at login"); if loginProblem { Text("macOS didn’t allow that. Try System Settings, General, Login Items.") } }
                    .onChange(of: atLogin) { _, on in
                        guard on != (SMAppService.mainApp.status == .enabled) else { return }
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginProblem = false } catch { loginProblem = true; atLogin = !on }
                    }
            }
            Section("Music and lyrics") {
                Picker("Music app", selection: $player) { Text("Whichever is playing").tag("auto"); ForEach(Player.allCases, id: \.self) { Text($0.name).tag($0.rawValue) } }
                Toggle("Show lyrics", isOn: $notch.lyricsOn)
                Picker(selection: $notch.richOn) { Text("Rich").tag(true); Text("Simple").tag(false) } label: {
                    Text("Style"); Text("Rich moves word by word with glow and drifting color. Simple just lights up the current line and is easier on your Mac.")
                }
                Slider(value: $notch.lyricSize, in: 16...32, step: 1) { Text("Size") }
                if notch.richOn {
                    Slider(value: $notch.glow, in: 0...1.6) { Text("Glow") }
                    Toggle("Blur the other lines", isOn: $notch.blurOn)
                }
                Stepper(value: $notch.delay, in: 0...1000, step: 50) {
                    Text("Delay: \(Int(notch.delay)) ms")
                    Text("For Bluetooth headphones, which play a little late. To fix one song, hover over its lyrics.")
                }
            }
            Section("Clipboard history") {
                Toggle(isOn: Binding(get: { !clipboard.paused }, set: { clipboard.pause(!$0) })) { Text("Keep what I copy"); Text("In this Mac’s memory only. Never saved to disk or sent anywhere, and gone when you quit.") }
                LabeledContent("\(clipboard.clips.count) kept right now") { Button("Delete all") { clipboard.deleteAll() }.disabled(clipboard.clips.isEmpty) }
            }
            Section("Look") {
                Picker("Background", selection: $notch.background) {
                    Text("Glass").tag(Background.glass)
                    Text("Album cover").tag(Background.cover)
                    Text("Black").tag(Background.black)
                    Text("My color").tag(Background.color)
                }
                if notch.background == .glass { Toggle(isOn: $notch.clearGlass) { Text("Extra clear"); Text("Brightest over a wallpaper. Words are harder to read over white windows.") } }
                if notch.background == .color { ColorPicker("Color", selection: $notch.ownColor, supportsOpacity: false) }
                Slider(value: $notch.width, in: 520...780) { Text("Music width") }
            }
        }
        .formStyle(.grouped).frame(width: 440, height: 460)
    }
}
