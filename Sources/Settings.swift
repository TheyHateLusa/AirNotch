import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var notch: Notch
    var body: some View {
        Form {
            Section("Lyrics") {
                Toggle("Show lyrics", isOn: $notch.lyricsOn)
                Slider(value: $notch.lyricSize, in: 16...32, step: 1) { Text("Size") }
                Slider(value: $notch.glow, in: 0...1.6) { Text("Glow") }
                Toggle("Blur the other lines", isOn: $notch.blurOn)
                Stepper(value: $notch.delay, in: 0...1000, step: 50) {
                    Text("Delay: \(Int(notch.delay)) ms")
                    Text("For Bluetooth headphones, which play a little late. To fix one song, hover over its lyrics.")
                }
            }
            Section("Look") {
                Picker("Background", selection: $notch.background) {
                    Text("Album cover").tag(Background.cover)
                    Text("Black").tag(Background.black)
                    Text("My color").tag(Background.color)
                }
                if notch.background == .color { ColorPicker("Color", selection: $notch.ownColor, supportsOpacity: false) }
                Slider(value: $notch.width, in: 520...780) { Text("Width") }
            }
            Section("Tabs") {
                Toggle("Links", isOn: $notch.linksOn)
                Toggle("Timer", isOn: $notch.timerOn)
                Toggle("File shelf", isOn: $notch.shelfOn)
                Picker("Opens on", selection: $notch.firstTab) {
                    Text("Last tab used").tag("last")
                    ForEach(notch.tabs, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
            }
        }
        .formStyle(.grouped).frame(width: 420, height: 560)
    }
}
