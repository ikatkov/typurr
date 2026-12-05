import Combine
import SwiftUI

/// First-run onboarding card for Input Monitoring permission & Launch at login (SPEC §6).
struct OnboardingView: View {
    let onStartKeyboardTap: () -> Bool
    let onDismiss: () -> Void

    @State private var isGranted: Bool = InputPermission.isGranted
    @State private var tapStarted: Bool = false
    @State private var didRequest: Bool = false
    @State private var launchAtLogin: Bool = LaunchAtLogin.isEnabled

    private let pollTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Typurr")
                        .font(.headline)
                    Text("A tiny cat that types along with you")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Text("Typurr needs Input Monitoring to see which keys you press. It never records, saves or sends what you type.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)

            if isGranted && tapStarted {
                Label("Keyboard access is active! Try typing in any app.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            } else if isGranted && !tapStarted {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Permission granted — relaunch Typurr to activate keyboard monitoring.", systemImage: "arrow.clockwise.circle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                    Button("Relaunch Typurr") {
                        InputPermission.relaunchApp()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                HStack(spacing: 8) {
                    Button("Allow keyboard access") {
                        didRequest = true
                        _ = InputPermission.requestAccess()
                        refreshPermission()
                    }
                    .buttonStyle(.borderedProminent)

                    if didRequest {
                        Button("Open System Settings") {
                            InputPermission.openSystemSettings()
                        }
                    }

                    Spacer()

                    Button("Not now") {
                        onDismiss()
                    }
                }
            }

            Divider()

            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { newValue in
                    _ = LaunchAtLogin.setEnabled(newValue)
                    launchAtLogin = LaunchAtLogin.isEnabled
                }

            if isGranted && tapStarted {
                HStack {
                    Spacer()
                    Button("Done") {
                        onDismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(18)
        .frame(width: 360)
        .onAppear {
            refreshPermission()
        }
        .onReceive(pollTimer) { _ in
            refreshPermission()
        }
    }

    private func refreshPermission() {
        let granted = InputPermission.isGranted
        isGranted = granted
        if granted && !tapStarted {
            tapStarted = onStartKeyboardTap()
        }
    }
}
