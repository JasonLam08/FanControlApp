import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var fanManager: FanManager
    @State private var isShowingSchedule = false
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
                            scheduleSection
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
        .frame(width: 340, height: 520)
        .background(popoverBackground)
        .sheet(isPresented: $isShowingSchedule) {
            FanScheduleEditor(fanManager: fanManager)
        }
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
                ModeButton(
                    title: "Auto",
                    icon: "arrow.triangle.2.circlepath",
                    color: .blue,
                    isSelected: displayedPreset == "Auto",
                    isApplying: applyingPreset == "Auto"
                ) {
                    fanManager.requestAllToAuto()
                }
                ModeButton(
                    title: "Normal",
                    icon: "wind",
                    color: .green,
                    isSelected: displayedPreset == "Normal",
                    isApplying: applyingPreset == "Normal"
                ) {
                    fanManager.setAllFansPercent(0.40)
                }
                ModeButton(
                    title: "Boost",
                    icon: "flame",
                    color: .orange,
                    isSelected: displayedPreset == "Boost",
                    isApplying: applyingPreset == "Boost"
                ) {
                    fanManager.setAllFansPercent(0.70)
                }
                ModeButton(
                    title: "Max",
                    icon: "bolt.fill",
                    color: .red,
                    isSelected: displayedPreset == "Max",
                    isApplying: applyingPreset == "Max"
                ) {
                    fanManager.setAllFansPercent(1.0)
                }
            }

            if !fanManager.controlStatus.isEmpty {
                HStack(spacing: 6) {
                    if fanManager.isApplyingMode {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: fanManager.hasControlError
                              ? "exclamationmark.triangle.fill"
                              : "checkmark.circle.fill")
                    }
                    Text(fanManager.controlStatus)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(fanManager.hasControlError ? .red : .secondary)
                .padding(.horizontal, 2)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var displayedPreset: String? {
        fanManager.requestedPreset ?? fanManager.activePreset
    }

    private var applyingPreset: String? {
        fanManager.isApplyingMode ? fanManager.requestedPreset : nil
    }

    private var scheduleSection: some View {
        Button(action: { isShowingSchedule = true }) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(LinearGradient(
                            colors: [
                                Color(red: 0.31, green: 0.36, blue: 1.0),
                                Color(red: 0.04, green: 0.65, blue: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 38, height: 38)
                    Image(systemName: "clock.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Daily Timer")
                            .font(.system(size: 12, weight: .semibold))
                        if fanManager.schedule.isEnabled {
                            Text(scheduleBadgeText)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(fanManager.isScheduleApplied ? .green : .blue)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background((fanManager.isScheduleApplied ? Color.green : Color.blue).opacity(0.14))
                                .cornerRadius(5)
                        }
                    }
                    Text(fanManager.schedule.isEnabled
                         ? fanManager.scheduleSummaryText
                         : "Set a daily start and stop time")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if fanManager.schedule.isEnabled && !fanManager.isScheduleActive {
                        Text("Outside window · current mode stays unchanged")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.blue.opacity(0.85))
                            .lineLimit(1)
                    }
                }

                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(10)
            .background(panelBackground)
            .cornerRadius(9)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var scheduleBadgeText: String {
        guard fanManager.isScheduleActive else { return "WAITING" }
        return fanManager.isScheduleApplied ? "RUNNING" : "STARTING"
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
    let isSelected: Bool
    let isApplying: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Group {
                    if isApplying {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: icon).font(.system(size: 14))
                    }
                }
                .frame(height: 16)
                Text(title).font(.system(size: 9, weight: .medium))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(color.opacity(isSelected ? 0.28 : 0.12))
            .foregroundColor(color)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(color.opacity(isSelected ? 0.85 : 0), lineWidth: 1.2)
            )
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(title) fan mode")
        .accessibilityValue(isApplying ? "Applying" : (isSelected ? "Selected" : "Not selected"))
    }
}

// MARK: - Daily Schedule Editor

struct FanScheduleEditor: View {
    @ObservedObject var fanManager: FanManager
    @Environment(\.presentationMode) private var presentationMode
    @State private var isEnabled: Bool
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var selectedMode: ScheduledFanMode
    @State private var validationMessage = ""

    private let background = Color(red: 0.065, green: 0.071, blue: 0.082)
    private let panel = Color(red: 0.105, green: 0.116, blue: 0.132)
    private let accent = Color(red: 0.18, green: 0.55, blue: 1.0)

    init(fanManager: FanManager) {
        self.fanManager = fanManager
        let schedule = fanManager.schedule
        _isEnabled = State(initialValue: schedule.isEnabled)
        _startTime = State(initialValue: Self.date(for: schedule.startMinutes))
        _endTime = State(initialValue: Self.date(for: schedule.endMinutes))
        _selectedMode = State(initialValue: schedule.mode)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(spacing: 16) {
                    timeSection
                    modeSection
                    safetyNote

                    if !validationMessage.isEmpty {
                        Label(validationMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
            }

            footer
        }
        .frame(width: 420, height: 580)
        .background(background)
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.34, green: 0.35, blue: 1.0), accent],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 46, height: 46)
                Image(systemName: "clock.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Daily Fan Schedule")
                    .font(.system(size: 16, weight: .bold))
                Text("Runs automatically at the same time every day")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }

            Spacer()
            Toggle("", isOn: $isEnabled)
                .labelsHidden()
                .toggleStyle(SwitchToggleStyle(tint: accent))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(panel)
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("ACTIVE WINDOW")

            HStack(spacing: 10) {
                ScheduleTimeField(
                    title: "START",
                    subtitle: "Fan mode begins",
                    icon: "play.fill",
                    color: .green,
                    selection: $startTime
                )

                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)

                ScheduleTimeField(
                    title: "STOP",
                    subtitle: "Returns to Auto",
                    icon: "stop.fill",
                    color: accent,
                    selection: $endTime
                )
            }

            if startMinutes > endMinutes {
                Label("Stop time is on the next day", systemImage: "moon.stars.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(Color(red: 0.61, green: 0.66, blue: 1.0))
            } else if startMinutes == endMinutes {
                Label("Choose different start and stop times", systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.orange)
            }
        }
        .padding(14)
        .background(panel)
        .cornerRadius(12)
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("MODE WHEN ACTIVE")

            HStack(spacing: 9) {
                ForEach(ScheduledFanMode.allCases) { mode in
                    ScheduleModeChoice(
                        mode: mode,
                        isSelected: selectedMode == mode,
                        action: { selectedMode = mode }
                    )
                }
            }
        }
        .padding(14)
        .background(panel)
        .cornerRadius(12)
    }

    private var safetyNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "shield.checkerboard")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.green)
            Text("Outside the active window, the timer leaves your current manual mode unchanged. “Start” applies the selected mode and “Stop” restores Apple Auto. Thermal protection always remains active.")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.green.opacity(0.07))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.green.opacity(0.14), lineWidth: 1)
        )
    }

    private var footer: some View {
        HStack {
            Button("Cancel") {
                presentationMode.wrappedValue.dismiss()
            }
            .buttonStyle(.borderless)

            Spacer()

            Button(action: save) {
                Text("Save Schedule")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
            }
            .buttonStyle(PlainButtonStyle())
            .foregroundColor(.white)
            .background(accent)
            .cornerRadius(7)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(panel)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.secondary)
    }

    private var startMinutes: Int { Self.minutes(from: startTime) }
    private var endMinutes: Int { Self.minutes(from: endTime) }

    private func save() {
        validationMessage = ""
        var schedule = DailyFanSchedule(
            isEnabled: isEnabled,
            startMinutes: startMinutes,
            endMinutes: endMinutes,
            mode: selectedMode
        )

        // Turning a rule off must always be possible. If the user made the draft
        // times equal, preserve the last valid range while disabling it.
        if !isEnabled && !schedule.isValid {
            schedule.startMinutes = fanManager.schedule.startMinutes
            schedule.endMinutes = fanManager.schedule.endMinutes
        }

        guard schedule.isValid else {
            validationMessage = "Start and stop time cannot be the same."
            return
        }

        guard fanManager.updateSchedule(schedule) else {
            validationMessage = "The schedule could not be saved. Please check the times."
            return
        }
        presentationMode.wrappedValue.dismiss()
    }

    private static func date(for minutes: Int) -> Date {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: minutes, to: startOfDay) ?? startOfDay
    }

    private static func minutes(from date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}

private struct ScheduleTimeField: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    @Binding var selection: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary)
            }
            DatePicker("", selection: $selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(subtitle)
                .font(.system(size: 9))
                .foregroundColor(.secondary)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.16))
        .cornerRadius(9)
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(color.opacity(0.18), lineWidth: 1)
        )
    }
}

private struct ScheduleModeChoice: View {
    let mode: ScheduledFanMode
    let isSelected: Bool
    let action: () -> Void

    private var color: Color {
        switch mode {
        case .normal: return .green
        case .boost: return .orange
        case .max: return .red
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: mode.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                Text(mode.title)
                    .font(.system(size: 10, weight: .semibold))
                Text(mode.subtitle)
                    .font(.system(size: 9, weight: .medium))
                    .opacity(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .foregroundColor(isSelected ? color : .secondary)
            .background(isSelected ? color.opacity(0.13) : Color.black.opacity(0.12))
            .cornerRadius(9)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(isSelected ? color.opacity(0.55) : Color.white.opacity(0.05), lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}
