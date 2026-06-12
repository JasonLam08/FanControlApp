import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var fanManager: FanManager
    private let popoverBackground = Color(red: 0.075, green: 0.082, blue: 0.092).opacity(0.98)
    private let panelBackground = Color(red: 0.115, green: 0.125, blue: 0.138).opacity(0.96)

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider().padding(.horizontal, 12)

            ScrollView {
                VStack(spacing: 12) {
                    if fanManager.isConnected {
                        if fanManager.thermal.cpuTemp > 0 {
                            temperatureSection
                        }
                        ForEach(fanManager.fans) { fan in
                            FanCard(fan: fan)
                        }
                        // Fan mode buttons
                        if !fanManager.fans.isEmpty {
                            fanModeSection
                        }
                    } else {
                        noDataView
                    }
                }
                .padding(12)
            }

            Divider().padding(.horizontal, 12)
            footerSection
        }
        .frame(width: 320, height: 460)
        .background(popoverBackground)
    }

    private var headerSection: some View {
        HStack {
            Image(systemName: "fan.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Color(red: 0.039, green: 0.518, blue: 1.0))
            Text("Fan Control")
                .font(.system(size: 14, weight: .bold))
            Spacer()
            Circle()
                .fill(fanManager.isConnected ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            Text(fanManager.isConnected ? "Connected" : "Connecting...")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var temperatureSection: some View {
        HStack(spacing: 16) {
            TempGauge(label: "CPU", temp: fanManager.thermal.cpuTemp, icon: "cpu")
            if fanManager.thermal.gpuTemp > 0 {
                TempGauge(label: "GPU", temp: fanManager.thermal.gpuTemp, icon: "square.stack.3d.up")
            }
            Spacer()
        }
        .padding(12)
        .background(panelBackground)
        .cornerRadius(8)
    }

    private var fanModeSection: some View {
        VStack(spacing: 8) {
            Text("FAN MODE")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                ModeButton(title: "Auto", icon: "arrow.triangle.2.circlepath", color: .blue) {
                    fanManager.resetAllToAuto()
                }
                ModeButton(title: "Normal", icon: "wind", color: .green) {
                    fanManager.setAllFansPercent(0.40)
                }
                ModeButton(title: "Boost", icon: "flame", color: .orange) {
                    fanManager.setAllFansPercent(0.70)
                }
                ModeButton(title: "Max", icon: "bolt.fill", color: .red) {
                    fanManager.setAllFansPercent(1.0)
                }
            }
        }
    }

    private var noDataView: some View {
        VStack(spacing: 10) {
            Image(systemName: "sensor.tag.radiowaves.forward")
                .font(.system(size: 28))
                .foregroundColor(.secondary)
            Text("Waiting for sensor data...")
                .font(.system(size: 13, weight: .medium))
            Text("Use Refresh to retry reading sensors.\nFirst read may take a few seconds.")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button("Copy Launch Command") {
                let p = Bundle.main.bundlePath
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\"\(p)/Contents/MacOS/FanControl\"", forType: .string)
            }
            .buttonStyle(.borderedProminent).controlSize(.small)
            .padding(.top, 4)
        }
        .padding(.vertical, 20)
    }

    private var footerSection: some View {
        HStack {
            Button(action: { fanManager.refresh() }) {
                Label("Refresh", systemImage: "arrow.clockwise").font(.system(size: 11))
            }.buttonStyle(.borderless)
            Spacer()
            Button(action: uninstallApp) {
                Label("Uninstall", systemImage: "trash").font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .foregroundColor(.red)
            Button(action: { NSApplication.shared.terminate(nil) }) {
                Label("Quit", systemImage: "power").font(.system(size: 11))
            }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func uninstallApp() {
        let alert = NSAlert()
        alert.messageText = "Uninstall Fan Control?"
        alert.informativeText = "This will restore automatic fan control and remove the app, helper, launch daemon, logs, and installer receipt."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        fanManager.restoreAutoBeforeQuit()

        let shellCommand = "set -e; " +
            "/usr/bin/printf 'autoall\\n' | /usr/bin/nc -w 1 127.0.0.1 47819 >/dev/null 2>&1 || true; " +
            "/usr/bin/killall FanControl >/dev/null 2>&1 || true; " +
            "/bin/launchctl bootout system/com.local.fancontrol.helper >/dev/null 2>&1 || true; " +
            "/bin/rm -rf /Applications/FanControl.app; " +
            "/bin/rm -f /Library/PrivilegedHelperTools/com.local.fancontrol.helper; " +
            "/bin/rm -f /Library/LaunchDaemons/com.local.fancontrol.helper.plist; " +
            "/bin/rm -f /var/log/fancontrol-helper.log /var/log/fancontrol-helper.err; " +
            "/usr/sbin/pkgutil --forget com.local.fancontrol.pkg >/dev/null 2>&1 || true"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e",
            "do shell script \"\(shellCommand.escapedForAppleScriptString)\" with administrator privileges"
        ]

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    DispatchQueue.main.async {
                        showUninstallError()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    showUninstallError()
                }
            }
        }
    }
}

private func showUninstallError() {
    let alert = NSAlert()
    alert.messageText = "Uninstall failed"
    alert.informativeText = "Fan Control could not complete the uninstall. You can try again or remove it from Terminal."
    alert.alertStyle = .warning
    alert.addButton(withTitle: "OK")
    alert.runModal()
}

private extension String {
    var escapedForAppleScriptString: String {
        replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}

// MARK: - Fan Card

struct FanCard: View {
    let fan: FanInfo
    private let cardBackground = Color(red: 0.115, green: 0.125, blue: 0.138).opacity(0.98)

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "fan.fill")
                    .font(.system(size: 12))
                    .foregroundColor(Color(red: 0.039, green: 0.518, blue: 1.0))
                Text(fan.label)
                    .font(.system(size: 12, weight: .semibold))

                if fan.isManual {
                    Text("Manual")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(Color(red: 0.039, green: 0.518, blue: 1.0))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color(red: 0.039, green: 0.518, blue: 1.0).opacity(0.15))
                        .cornerRadius(10)
                } else {
                    Text("Auto")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.green)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color.green.opacity(0.15))
                        .cornerRadius(10)
                }

                Spacer()

                Text("\(Int(fan.actualSpeed))")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(rpmColor(fan.speedPercent))
                +
                Text(" RPM")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(.secondary)
            }

            // Single progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(NSColor.separatorColor).opacity(0.3))
                        .frame(height: 5)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(
                            colors: [.blue, .green, .orange, .red],
                            startPoint: .leading, endPoint: .trailing
                        ))
                        .frame(width: geo.size.width * CGFloat(min(max(fan.speedPercent, 0), 100) / 100.0), height: 5)
                }
            }.frame(height: 5)

            // Bottom info: min/max, and target if manual
            HStack {
                Text("Min: \(Int(fan.minimumSpeed))")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                Spacer()
                if fan.isManual {
                    Text("Target: \(Int(fan.targetSpeed)) RPM")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(Color(red: 0.039, green: 0.518, blue: 1.0))
                }
                Spacer()
                Text("Max: \(Int(fan.maximumSpeed))")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .padding(12)
        .background(cardBackground)
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    fan.isManual ? Color(red: 0.039, green: 0.518, blue: 1.0).opacity(0.4) : Color.clear,
                    lineWidth: 1
                )
        )
    }

    private func rpmColor(_ p: Double) -> Color {
        switch p {
        case 0..<25: return .blue
        case 25..<50: return .green
        case 50..<75: return .orange
        default: return .red
        }
    }
}

// MARK: - Temperature Gauge

struct TempGauge: View {
    let label: String
    let temp: Double
    let icon: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(tempColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
                Text("\(Int(temp))℃")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(tempColor)
            }
        }
    }

    private var tempColor: Color {
        switch temp {
        case ..<55: return .green
        case 55..<70: return .yellow
        case 70..<85: return Color(red: 1.0, green: 0.584, blue: 0.0) // deep orange
        default: return .red
        }
    }
}

// MARK: - Mode Button

struct ModeButton: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 14))
                Text(title).font(.system(size: 9, weight: .medium))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(color.opacity(0.12)).foregroundColor(color).cornerRadius(6)
        }.buttonStyle(.borderless)
    }
}
