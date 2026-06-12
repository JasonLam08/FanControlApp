import Foundation
import Combine

// MARK: - Data Models

struct FanInfo: Identifiable {
    let id: Int
    var actualSpeed: Double
    var minimumSpeed: Double
    var maximumSpeed: Double
    var targetSpeed: Double
    var isManual: Bool

    var speedPercent: Double {
        guard maximumSpeed > minimumSpeed else { return 0 }
        return ((actualSpeed - minimumSpeed) / (maximumSpeed - minimumSpeed)) * 100.0
    }

    var canControl: Bool {
        maximumSpeed > minimumSpeed && minimumSpeed > 0
    }

    var label: String { "Fan \(id + 1)" }
}

struct ThermalInfo {
    var cpuTemp: Double = 0
    var gpuTemp: Double = 0
}

// MARK: - FanManager

class FanManager: ObservableObject {
    @Published var fans: [FanInfo] = []
    @Published var thermal = ThermalInfo()
    @Published var isConnected = false
    @Published var debugLog: [String] = []
    @Published var temperatureSensors: [TemperatureSensorReading] = []
    @Published var fanStatus: String = "Waiting for fan data..."
    @Published var controlStatus: String = ""

    private var timer: Timer?
    private var burstRefreshTimer: Timer?
    private var lastBurstImmediateRead = Date.distantPast
    private var savedManualTargetsBeforeSleep: [Int: Double] = [:]
    private var sleepAutoModeActive = false
    private let smcService = SMCService()
    private let hidSensorService = HIDSensorService()
    private let helperClient = HelperClient()
    private let smcQueue = DispatchQueue(label: "FanControl.SMC")

    init() {
        log("Init - starting sensor read")
        doRead()
        startMonitoring()
    }

    deinit {
        restoreAutoBeforeQuit()
        stopMonitoring()
    }

    func log(_ msg: String) {
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let entry = "[\(ts)] \(msg)"
        print(entry)
        DispatchQueue.main.async {
            self.debugLog.append(entry)
            if self.debugLog.count > 200 { self.debugLog.removeFirst() }
        }
    }

    func startMonitoring(interval: TimeInterval = 2.0) {
        stopMonitoring()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.doRead()
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        burstRefreshTimer?.invalidate()
        burstRefreshTimer = nil
    }

    func refresh() {
        doRead()
    }

    func prepareForSleep() {
        if sleepAutoModeActive {
            log("Sleep: auto restore already active")
            return
        }

        let manualTargets = Dictionary(uniqueKeysWithValues: fans.compactMap { fan -> (Int, Double)? in
            guard fan.isManual else { return nil }
            let target = fan.targetSpeed > 0 ? fan.targetSpeed : fan.actualSpeed
            return target > 0 ? (fan.id, target) : nil
        })

        guard !manualTargets.isEmpty else {
            log("Sleep: no manual fan targets to preserve")
            return
        }

        savedManualTargetsBeforeSleep = manualTargets
        sleepAutoModeActive = true
        log("Sleep: preserving manual fan targets \(manualTargets.map { "F\($0.key + 1)=\(Int($0.value))" }.joined(separator: ", ")); restoring auto")

        smcQueue.sync {
            guard smcService.isOpen || smcService.open() else {
                log("Sleep: AppleSMC open failed")
                return
            }

            var directOK = true
            for fanIndex in manualTargets.keys {
                directOK = smcService.writeValue("F\(fanIndex)Md", value: 0) && directOK
            }

            if !directOK {
                _ = helperClient.resetAllToAuto()
            }
        }

        DispatchQueue.main.async {
            for fanIndex in manualTargets.keys {
                if let index = self.fans.firstIndex(where: { $0.id == fanIndex }) {
                    self.fans[index].isManual = false
                }
            }
        }
    }

    func restoreAfterWake() {
        guard sleepAutoModeActive else {
            startBurstRefresh(duration: 4.0, interval: 0.8)
            return
        }

        let targets = savedManualTargetsBeforeSleep
        savedManualTargetsBeforeSleep = [:]
        sleepAutoModeActive = false

        guard !targets.isEmpty else {
            startBurstRefresh(duration: 4.0, interval: 0.8)
            return
        }

        log("Wake: restoring manual fan targets \(targets.map { "F\($0.key + 1)=\(Int($0.value))" }.joined(separator: ", "))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            for (fanIndex, rpm) in targets.sorted(by: { $0.key < $1.key }) {
                self.setFanSpeed(fanIndex: fanIndex, rpm: rpm)
            }
            self.startBurstRefresh(duration: 8.0, interval: 0.7)
        }
    }

    // MARK: - Primary Read Path

    private func doRead() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            if self.trySMCSensors() { return }
            if self.tryHIDTemperatureSensors() { return }
            if self.tryIoreg() { return }
            if self.tryPowermetricsThermal() { return }

            self.log("All strategies failed")
            DispatchQueue.main.async {
                self.isConnected = false
                self.fanStatus = "No sensor path returned usable data."
            }
        }
    }

    // MARK: - Strategy 1: AppleSMC direct on Apple Silicon

    private func trySMCSensors() -> Bool {
        smcQueue.sync {
            log("Trying: AppleSMC direct")

            guard smcService.isOpen || smcService.open() else {
                log("AppleSMC: open failed")
                return false
            }

            let fanCount = max(0, min(Int(smcService.readValue("FNum") ?? 0), 8))
            var parsedFans: [FanInfo] = []

            for index in 0..<fanCount {
                let prefix = "F\(index)"
                guard let actual = smcService.readValue("\(prefix)Ac"),
                      let minimum = smcService.readValue("\(prefix)Mn"),
                      let maximum = smcService.readValue("\(prefix)Mx")
                else {
                    continue
                }

                let target = smcService.readValue("\(prefix)Tg") ?? actual
                let mode = smcService.readValue("\(prefix)Md") ?? 0

                parsedFans.append(FanInfo(
                    id: index,
                    actualSpeed: actual,
                    minimumSpeed: minimum,
                    maximumSpeed: maximum,
                    targetSpeed: target,
                    isManual: mode >= 1
                ))
            }

            let tempReadings = readSMCTemperatures()
            let primaryTemp = tempReadings.map(\.temperature).max() ?? 0
            let gpuTemp = tempReadings
                .filter { reading in
                    let name = reading.name
                    return name.contains("TG") || name.contains("Tg") || name.contains("ftG")
                }
                .map(\.temperature)
                .max() ?? 0

            let fanSummary = parsedFans.map {
                "\($0.label)=\(Int($0.actualSpeed))rpm"
            }.joined(separator: ", ")
            let tempSummary = tempReadings.prefix(4).map {
                "\($0.name)=\(String(format: "%.1f", $0.temperature))C"
            }.joined(separator: ", ")

            log("AppleSMC found fans=\(parsedFans.count) [\(fanSummary)] temps=\(tempReadings.count) [\(tempSummary)]")

            guard !parsedFans.isEmpty || !tempReadings.isEmpty else {
                return false
            }

            let helperAvailable = helperClient.ping()

            DispatchQueue.main.async {
                self.fans = parsedFans
                self.thermal.cpuTemp = primaryTemp
                self.thermal.gpuTemp = gpuTemp
                self.temperatureSensors = Array(tempReadings.prefix(12))
                self.fanStatus = parsedFans.isEmpty
                    ? "AppleSMC is available, but no fan RPM key was found."
                    : "AppleSMC direct: fan RPM and manual target control are available."
                self.controlStatus = parsedFans.isEmpty
                    ? ""
                    : (helperAvailable ? "Root helper connected." : "Manual control needs helper: sudo ./install-helper.sh")
                self.isConnected = true
            }
            return true
        }
    }

    private func readSMCTemperatures() -> [TemperatureSensorReading] {
        let keys = [
            "TPMP", "TPDX", "Tp0Q", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0P", "Tp0T",
            "TCMX", "TCMz", "TCDX", "TCHP", "TC10", "TC11", "TC12", "TC13",
            "TG0B", "TG0C", "TG0H", "TG0V", "Tg04", "Tg05", "Tg0C", "Tg0D",
            "TW0P", "TS0P", "TB0T", "TH0x", "TMVR", "TVS0", "TVV0",
            "ftP0", "ftP1", "ftP2", "ftP3", "ftG0", "ftG1", "ftVv"
        ]

        var readings: [TemperatureSensorReading] = []
        for (index, key) in keys.enumerated() {
            guard let temp = smcService.readTemp(key) else { continue }
            readings.append(TemperatureSensorReading(
                id: "SMC-\(key)",
                name: "SMC \(key)",
                temperature: temp,
                locationID: Int64(index)
            ))
        }

        return readings.sorted {
            if $0.temperature == $1.temperature { return $0.name < $1.name }
            return $0.temperature > $1.temperature
        }
    }

    // MARK: - Strategy 2: IOHID temperature sensors

    private func tryHIDTemperatureSensors() -> Bool {
        log("Trying: IOHID temperature sensors")
        let readings = hidSensorService.readTemperatures()

        if readings.isEmpty {
            log("IOHID: no temperature readings")
            return false
        }

        let nonBattery = readings.filter { reading in
            let lower = reading.name.lowercased()
            return !lower.contains("battery") && !lower.contains("nand")
        }

        let visibleReadings = (nonBattery.isEmpty ? readings : nonBattery)
            .sorted { $0.temperature > $1.temperature }

        guard let primaryTemp = visibleReadings.map(\.temperature).max() else {
            log("IOHID: readings existed but no usable temperature")
            return false
        }

        let gpuCandidates = visibleReadings.filter { reading in
            let lower = reading.name.lowercased()
            return lower.contains("gpu") || lower.contains("agx") || lower.hasSuffix("g")
        }
        let gpuTemp = gpuCandidates.map(\.temperature).max() ?? 0

        let hottestNames = visibleReadings.prefix(5).map {
            "\($0.name)=\(String(format: "%.1f", $0.temperature))C"
        }.joined(separator: ", ")
        log("IOHID found \(readings.count) temp sensors; hottest: \(hottestNames)")

        DispatchQueue.main.async {
            self.thermal.cpuTemp = primaryTemp
            self.thermal.gpuTemp = gpuTemp
            self.temperatureSensors = Array(visibleReadings.prefix(12))
            self.fans = []
            self.fanStatus = "Temperature is available via IOHID. Fan RPM/control needs AppleSMC access."
            self.isConnected = true
        }
        return true
    }

    // MARK: - Strategy 3: ioreg

    private func tryIoreg() -> Bool {
        log("Trying: ioreg for fan data")
        let output = runCommand("/usr/sbin/ioreg",
            args: ["-r", "-l", "-n", "AppleSMC"],
            timeout: 5.0)

        if output.isEmpty {
            log("ioreg: empty output")
            return false
        }

        var foundAnything = false
        var cpuTemp: Double = 0
        var parsedFans: [FanInfo] = []

        for line in output.components(separatedBy: "\n") {
            let text = line.trimmingCharacters(in: .whitespaces)

            if text.contains("Fan") && text.contains("Speed"),
               let rpm = extractNumber(from: text), rpm > 0 {
                parsedFans.append(FanInfo(
                    id: parsedFans.count,
                    actualSpeed: rpm,
                    minimumSpeed: 1000,
                    maximumSpeed: 7000,
                    targetSpeed: rpm,
                    isManual: false
                ))
                foundAnything = true
            }

            if (text.contains("Temperature") || text.contains("temperature")),
               let temp = extractNumber(from: text), temp > 10 && temp < 130 {
                if cpuTemp == 0 {
                    cpuTemp = temp
                    foundAnything = true
                }
            }
        }

        if foundAnything {
            log("ioreg found: cpu=\(cpuTemp)C, fans=\(parsedFans.count)")
            DispatchQueue.main.async {
                self.thermal.cpuTemp = cpuTemp
                self.fans = parsedFans
                self.isConnected = true
            }
        } else {
            log("ioreg: no fan/temp data found")
        }

        return foundAnything
    }

    // MARK: - Strategy 4: powermetrics thermal

    private func tryPowermetricsThermal() -> Bool {
        log("Trying: powermetrics --samplers thermal")
        let output = runCommand("/usr/bin/powermetrics",
            args: ["--samplers", "thermal", "-n1", "-i500", "--format", "text"],
            timeout: 5.0)

        if output.isEmpty {
            log("powermetrics thermal: empty")
            return false
        }

        log("powermetrics thermal output (\(output.count) chars)")
        return parsePowermetricsOutput(output)
    }

    // MARK: - Fan Control

    func setFanSpeed(fanIndex: Int, rpm: Double) {
        startBurstRefresh()
        smcQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.smcService.isOpen || self.smcService.open() else {
                self.log("Set fan \(fanIndex + 1): AppleSMC open failed")
                return
            }

            let prefix = "F\(fanIndex)"
            guard let minimum = self.smcService.readValue("\(prefix)Mn"),
                  let maximum = self.smcService.readValue("\(prefix)Mx"),
                  self.smcService.isWritable("\(prefix)Md"),
                  self.smcService.isWritable("\(prefix)Tg")
            else {
                self.log("Set fan \(fanIndex + 1): required writable keys not available")
                return
            }

            let clamped = Swift.min(Swift.max(rpm, minimum), maximum)
            if self.writeFanDirect(prefix: prefix, rpm: clamped) {
                self.log("Set fan \(fanIndex + 1): target \(Int(clamped)) RPM")
                self.markFan(fanIndex, targetRPM: clamped, isManual: true)
                self.doRead()
                return
            }

            if self.helperClient.setFanSpeed(index: fanIndex, rpm: clamped) {
                self.log("Set fan \(fanIndex + 1): target \(Int(clamped)) RPM via helper")
                DispatchQueue.main.async { self.controlStatus = "Root helper connected." }
                self.markFan(fanIndex, targetRPM: clamped, isManual: true)
                self.doRead()
            } else {
                self.log("Set fan \(fanIndex + 1): write needs root helper. Run: sudo ./install-helper.sh")
                DispatchQueue.main.async { self.controlStatus = "Manual control needs helper: sudo ./install-helper.sh" }
            }
        }
    }

    func setAutoMode(fanIndex: Int) {
        startBurstRefresh()
        smcQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.smcService.isOpen || self.smcService.open() else {
                self.log("Auto fan \(fanIndex + 1): AppleSMC open failed")
                return
            }

            let key = "F\(fanIndex)Md"
            if self.smcService.writeValue(key, value: 0) {
                self.log("Auto fan \(fanIndex + 1): restored")
                self.markFan(fanIndex, isManual: false)
            } else if self.helperClient.setAutoMode(index: fanIndex) {
                self.log("Auto fan \(fanIndex + 1): restored via helper")
                DispatchQueue.main.async { self.controlStatus = "Root helper connected." }
                self.markFan(fanIndex, isManual: false)
            } else {
                self.log("Auto fan \(fanIndex + 1): restore needs root helper. Run: sudo ./install-helper.sh")
                DispatchQueue.main.async { self.controlStatus = "Manual control needs helper: sudo ./install-helper.sh" }
            }
            self.doRead()
        }
    }

    func setAllFansPercent(_ percent: Double) {
        let normalized = percent > 1 ? percent / 100.0 : percent
        let snapshot = fans
        for fan in snapshot where fan.canControl {
            let rpm = fan.minimumSpeed + (fan.maximumSpeed - fan.minimumSpeed) * Swift.min(Swift.max(normalized, 0), 1)
            setFanSpeed(fanIndex: fan.id, rpm: rpm)
        }
    }

    func resetAllToAuto() {
        startBurstRefresh()
        let count = fans.isEmpty ? Int(smcService.readValue("FNum") ?? 0) : fans.count
        for index in 0..<count {
            setAutoMode(fanIndex: index)
        }
    }

    func restoreAutoBeforeQuit() {
        smcQueue.sync {
            guard smcService.isOpen || smcService.open() else { return }
            let count = max(0, min(Int(smcService.readValue("FNum") ?? Double(fans.count)), 8))
            var directOK = true
            for index in 0..<count {
                directOK = smcService.writeValue("F\(index)Md", value: 0) && directOK
            }
            if !directOK {
                _ = helperClient.resetAllToAuto()
            }
        }
    }

    private func writeFanDirect(prefix: String, rpm: Double) -> Bool {
        guard smcService.writeValue("\(prefix)Md", value: 1) else {
            return false
        }

        guard smcService.writeValue("\(prefix)Tg", value: rpm) else {
            _ = smcService.writeValue("\(prefix)Md", value: 0)
            return false
        }

        return true
    }

    private func markFan(_ fanIndex: Int, targetRPM: Double? = nil, isManual: Bool) {
        DispatchQueue.main.async {
            guard let index = self.fans.firstIndex(where: { $0.id == fanIndex }) else { return }
            if let targetRPM {
                self.fans[index].targetSpeed = targetRPM
            }
            self.fans[index].isManual = isManual
        }
    }

    private func startBurstRefresh(duration: TimeInterval = 6.0, interval: TimeInterval = 0.7) {
        DispatchQueue.main.async {
            let now = Date()

            if now.timeIntervalSince(self.lastBurstImmediateRead) > 0.25 {
                self.lastBurstImmediateRead = now
                self.doRead()
            }

            self.burstRefreshTimer?.invalidate()
            let endDate = now.addingTimeInterval(duration)
            self.burstRefreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
                guard let self = self else {
                    timer.invalidate()
                    return
                }

                if Date() >= endDate {
                    timer.invalidate()
                    self.burstRefreshTimer = nil
                    self.doRead()
                    return
                }

                self.doRead()
            }
        }
    }

    // MARK: - Powermetrics Parsing

    private func parsePowermetricsOutput(_ output: String) -> Bool {
        var cpuTemp: Double = 0
        var gpuTemp: Double = 0
        var parsedFans: [FanInfo] = []

        for line in output.components(separatedBy: "\n") {
            let text = line.trimmingCharacters(in: .whitespaces)
            let lower = text.lowercased()

            if (lower.contains("cpu") || lower.contains("die")) &&
               (lower.contains("temp") || lower.contains("die temp")),
               let temp = extractTemp(from: text), cpuTemp == 0 {
                cpuTemp = temp
                log("Found CPU temp: \(temp)C from: \(text)")
            }

            if lower.contains("gpu") && (lower.contains("temp") || lower.contains("die temp")),
               let temp = extractTemp(from: text) {
                gpuTemp = temp
                log("Found GPU temp: \(temp)C from: \(text)")
            }

            if lower.contains("fan") && lower.contains("rpm"),
               let rpm = extractRPM(from: text), rpm > 0 {
                parsedFans.append(FanInfo(
                    id: parsedFans.count,
                    actualSpeed: rpm,
                    minimumSpeed: 1000,
                    maximumSpeed: 7000,
                    targetSpeed: rpm,
                    isManual: false
                ))
                log("Found fan: \(rpm) RPM from: \(text)")
            }
        }

        let found = cpuTemp > 0 || !parsedFans.isEmpty
        if found {
            log("Parsed result: CPU=\(String(format: "%.1f", cpuTemp))C GPU=\(String(format: "%.1f", gpuTemp))C fans=\(parsedFans.count)")
            DispatchQueue.main.async {
                self.thermal.cpuTemp = cpuTemp
                self.thermal.gpuTemp = gpuTemp
                self.fans = parsedFans
                self.isConnected = true
            }
        } else {
            log("No temp/fan data parsed from output")
        }

        return found
    }

    // MARK: - Helpers

    private func extractTemp(from line: String) -> Double? {
        let patterns = [
            #"(\d+\.\d+)\s*°?\s*[Cc]"#,
            #"temp\w*[:\s]+(\d+\.\d+)"#,
            #"die temp[:\s]+(\d+\.\d+)"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range(at: 1), in: line),
               let value = Double(line[range]), value > 10 && value < 150 {
                return value
            }
        }
        return nil
    }

    private func extractRPM(from line: String) -> Double? {
        let pattern = #"(\d+\.?\d*)\s*rpm"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let range = Range(match.range(at: 1), in: line) {
            return Double(line[range])
        }
        return nil
    }

    private func extractNumber(from line: String) -> Double? {
        let pattern = #"(\d+\.?\d+)"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let range = Range(match.range(at: 1), in: line) {
            return Double(line[range])
        }
        return nil
    }

    private func runCommand(_ path: String, args: [String], timeout: TimeInterval = 10.0) -> String {
        let process = Process()
        let pipe = Pipe()
        let errPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = errPipe

        do {
            try process.run()

            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning {
                    process.terminate()
                }
            }

            process.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let stdout = String(data: data, encoding: .utf8) ?? ""
            let stderr = String(data: errData, encoding: .utf8) ?? ""

            if process.terminationStatus != 0 {
                log("Command exit \(process.terminationStatus): \(path) \(args.joined(separator: " "))")
                if !stderr.isEmpty {
                    log("stderr: \(String(stderr.prefix(300)))")
                }
            }

            return stdout
        } catch {
            log("Command error: \(error.localizedDescription)")
            return ""
        }
    }
}
