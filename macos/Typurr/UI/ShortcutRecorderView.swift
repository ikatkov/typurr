import AppKit
import SwiftUI

/// Interactive hotkey recorder control for Settings (SPEC §5 / S8).
struct ShortcutRecorderRow: View {
    let title: String
    @Binding var combo: HotKeyCombo
    let defaultCombo: HotKeyCombo

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? "Press shortcut…" : combo.displayString)
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .frame(minWidth: 110)
            }
            .buttonStyle(.bordered)
            .tint(isRecording ? .accentColor : nil)

            if combo != defaultCombo {
                Button("Reset") {
                    stopRecording()
                    combo = defaultCombo
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 0x35 { // Escape cancels
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            // Require at least Command, Option, or Control so bare typing isn't stolen globally
            let hasPrimaryMod = flags.contains(.command) || flags.contains(.option) || flags.contains(.control)
            guard hasPrimaryMod else {
                NSSound.beep()
                return nil
            }
            let carbonMods = HotKeyCombo.carbonModifiers(from: flags)
            combo = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
