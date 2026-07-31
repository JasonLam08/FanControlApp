import Foundation
import Darwin

@main
struct FanControlHelper {
    private static let port: UInt16 = 47819

    static func main() {
        signal(SIGPIPE, SIG_IGN)

        let server = socket(AF_INET, SOCK_STREAM, 0)
        guard server >= 0 else {
            fputs("FanControlHelper: socket failed\n", stderr)
            exit(1)
        }

        var reuse: Int32 = 1
        setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr)

        let bindResult = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(server, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            fputs("FanControlHelper: bind failed\n", stderr)
            close(server)
            exit(1)
        }

        guard listen(server, 8) == 0 else {
            fputs("FanControlHelper: listen failed\n", stderr)
            close(server)
            exit(1)
        }

        let smc = SMCService()
        guard smc.isOpen else {
            fputs("FanControlHelper: AppleSMC open failed\n", stderr)
            close(server)
            exit(1)
        }

        while true {
            let client = accept(server, nil, nil)
            guard client >= 0 else { continue }
            configureClientTimeouts(client)
            handle(client: client, smc: smc)
            close(client)
        }
    }

    private static func handle(client: Int32, smc: SMCService) {
        var buffer = [UInt8](repeating: 0, count: 256)
        let count = Darwin.read(client, &buffer, buffer.count)
        guard count > 0 else {
            respond(client, "ERR empty\n")
            return
        }

        let command = String(bytes: buffer.prefix(count), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = command.split(separator: " ").map(String.init)

        guard let action = parts.first else {
            respond(client, "ERR command\n")
            return
        }

        switch action {
        case "ping":
            respond(client, "OK pong\n")
        case "set":
            guard parts.count == 3,
                  let index = Int(parts[1]),
                  let rpm = Double(parts[2])
            else {
                respond(client, "ERR set arguments\n")
                return
            }
            setFan(index: index, rpm: rpm, smc: smc, client: client)
        case "setall":
            guard parts.count == 2,
                  let basisPoints = Int(parts[1]),
                  basisPoints >= 0,
                  basisPoints <= 10_000
            else {
                respond(client, "ERR setall arguments\n")
                return
            }
            let percent = Double(basisPoints) / 10_000.0
            setAllFans(percent: percent, spinUpStoppedFans: false, smc: smc, client: client)
        case "rampall":
            guard parts.count == 2,
                  let basisPoints = Int(parts[1]),
                  basisPoints >= 0,
                  basisPoints <= 10_000
            else {
                respond(client, "ERR rampall arguments\n")
                return
            }
            let percent = Double(basisPoints) / 10_000.0
            setAllFans(percent: percent, spinUpStoppedFans: true, smc: smc, client: client)
        case "auto":
            guard parts.count == 2, let index = Int(parts[1]) else {
                respond(client, "ERR auto arguments\n")
                return
            }
            setAuto(index: index, smc: smc, client: client)
        case "autoall":
            let count = max(0, min(Int(smc.readValue("FNum") ?? 0), 8))
            var ok = count > 0
            for index in 0..<count {
                ok = writeVerifiedAuto(prefix: "F\(index)", smc: smc) && ok
            }
            respond(client, ok ? "OK autoall\n" : "ERR autoall\n")
        case "state":
            respond(client, fanState(smc: smc))
        default:
            respond(client, "ERR unknown\n")
        }
    }

    private static func setFan(index: Int, rpm: Double, smc: SMCService, client: Int32) {
        guard index >= 0, index < 8 else {
            respond(client, "ERR fan index\n")
            return
        }

        let prefix = "F\(index)"
        guard let minimum = smc.readValue("\(prefix)Mn"),
              let maximum = smc.readValue("\(prefix)Mx")
        else {
            respond(client, "ERR fan range\n")
            return
        }

        let clamped = Swift.min(Swift.max(rpm, minimum), maximum)
        // On Apple silicon, entering manual mode clears a target prepared while
        // Auto is active. Switch modes first, then write and verify the target.
        guard smc.writeValue("\(prefix)Md", value: 1) else {
            respond(client, "ERR manual mode\n")
            return
        }

        guard writeVerifiedTarget(prefix: prefix, rpm: clamped, smc: smc) else {
            _ = smc.writeValue("\(prefix)Md", value: 0)
            respond(client, "ERR target verify\n")
            return
        }

        let actualTarget = Int((smc.readValue("\(prefix)Tg") ?? clamped).rounded())
        respond(client, "OK set \(index) \(actualTarget)\n")
    }

    private static func setAllFans(
        percent: Double,
        spinUpStoppedFans: Bool,
        smc: SMCService,
        client: Int32
    ) {
        let fanCount = max(0, min(Int(smc.readValue("FNum") ?? 0), 8))
        guard fanCount > 0 else {
            respond(client, "ERR no fans\n")
            return
        }

        var targets: [(index: Int, rpm: Double, maximum: Double, needsSpinUp: Bool)] = []
        for index in 0..<fanCount {
            let prefix = "F\(index)"
            guard let minimum = smc.readValue("\(prefix)Mn"),
                  let maximum = smc.readValue("\(prefix)Mx"),
                  maximum > minimum
            else {
                respond(client, "ERR fan range\n")
                return
            }
            let wasAuto = (smc.readValue("\(prefix)Md") ?? 0) < 0.5
            let isStopped = (smc.readValue("\(prefix)Ac") ?? 0) < 100
            targets.append((
                index: index,
                rpm: minimum + (maximum - minimum) * percent,
                maximum: maximum,
                needsSpinUp: spinUpStoppedFans &&
                    percent < 0.999 &&
                    wasAuto &&
                    isStopped
            ))
        }

        // This Mac clears F*Tg when F*Md changes to manual. Enable every fan first,
        // then write and verify every target; any failure restores all fans to Auto.
        for target in targets {
            guard smc.writeValue("F\(target.index)Md", value: 1) else {
                for rollback in targets {
                    _ = smc.writeValue("F\(rollback.index)Md", value: 0)
                }
                respond(client, "ERR manual mode \(target.index)\n")
                return
            }
        }

        for target in targets {
            let prefix = "F\(target.index)"
            let initialRPM = target.needsSpinUp ? target.maximum : target.rpm
            guard writeVerifiedTarget(prefix: prefix, rpm: initialRPM, smc: smc) else {
                for rollback in targets {
                    _ = smc.writeValue("F\(rollback.index)Md", value: 0)
                }
                respond(client, "ERR target verify \(target.index)\n")
                return
            }
        }

        let spinUpPrefixes = targets
            .filter(\.needsSpinUp)
            .map { "F\($0.index)" }
        if !spinUpPrefixes.isEmpty {
            waitForFansToStart(prefixes: spinUpPrefixes, smc: smc)

            // Once each stopped fan reports motion (or the bounded wait expires),
            // settle every fan on the exact preset target and verify the readback.
            for target in targets {
                let prefix = "F\(target.index)"
                guard writeVerifiedTarget(prefix: prefix, rpm: target.rpm, smc: smc) else {
                    for rollback in targets {
                        _ = smc.writeValue("F\(rollback.index)Md", value: 0)
                    }
                    respond(client, "ERR ramp target verify \(target.index)\n")
                    return
                }
            }
        }

        let verified = targets.map { target in
            let rpm = Int((smc.readValue("F\(target.index)Tg") ?? 0).rounded())
            return "F\(target.index)=\(rpm)"
        }.joined(separator: " ")
        let action = spinUpPrefixes.isEmpty ? "setall" : "rampall"
        respond(client, "OK \(action) \(verified)\n")
    }

    private static func setAuto(index: Int, smc: SMCService, client: Int32) {
        guard index >= 0, index < 8 else {
            respond(client, "ERR fan index\n")
            return
        }

        if writeVerifiedAuto(prefix: "F\(index)", smc: smc) {
            respond(client, "OK auto \(index)\n")
        } else {
            respond(client, "ERR auto\n")
        }
    }

    private static func writeVerifiedTarget(prefix: String, rpm: Double, smc: SMCService) -> Bool {
        let retryDelays: [useconds_t] = [10_000, 25_000, 60_000]
        for delay in retryDelays {
            guard smc.writeValue("\(prefix)Tg", value: rpm) else { continue }
            usleep(delay)

            guard let mode = smc.readValue("\(prefix)Md"),
                  let target = smc.readValue("\(prefix)Tg")
            else { continue }

            if mode >= 0.5, abs(target - rpm) <= 2 {
                return true
            }

            // If firmware returned the fan to Auto, re-enter manual before retrying.
            if mode < 0.5 {
                guard smc.writeValue("\(prefix)Md", value: 1) else { return false }
            }
        }
        return false
    }

    private static func writeVerifiedAuto(prefix: String, smc: SMCService) -> Bool {
        let retryDelays: [useconds_t] = [10_000, 25_000, 60_000]
        for delay in retryDelays {
            guard smc.writeValue("\(prefix)Md", value: 0) else { continue }
            usleep(delay)
            if (smc.readValue("\(prefix)Md") ?? 1) < 0.5 {
                return true
            }
        }
        return false
    }

    private static func waitForFansToStart(prefixes: [String], smc: SMCService) {
        let minimumHoldUntil = Date().addingTimeInterval(0.4)
        let deadline = Date().addingTimeInterval(5.0)
        while Date() < deadline {
            let allStarted = prefixes.allSatisfy {
                (smc.readValue("\($0)Ac") ?? 0) >= 100
            }
            if allStarted, Date() >= minimumHoldUntil {
                return
            }
            usleep(100_000)
        }
    }

    private static func fanState(smc: SMCService) -> String {
        let count = max(0, min(Int(smc.readValue("FNum") ?? 0), 8))
        let fans = (0..<count).map { index -> String in
            let prefix = "F\(index)"
            let mode = Int((smc.readValue("\(prefix)Md") ?? -1).rounded())
            let actual = Int((smc.readValue("\(prefix)Ac") ?? -1).rounded())
            let target = Int((smc.readValue("\(prefix)Tg") ?? -1).rounded())
            return "F\(index):Md=\(mode),Ac=\(actual),Tg=\(target)"
        }
        return "OK state \(fans.joined(separator: " "))\n"
    }

    private static func configureClientTimeouts(_ client: Int32) {
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        withUnsafePointer(to: &timeout) { pointer in
            _ = setsockopt(
                client,
                SOL_SOCKET,
                SO_RCVTIMEO,
                pointer,
                socklen_t(MemoryLayout<timeval>.size)
            )
            _ = setsockopt(
                client,
                SOL_SOCKET,
                SO_SNDTIMEO,
                pointer,
                socklen_t(MemoryLayout<timeval>.size)
            )
        }
        var noSigPipe: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func respond(_ client: Int32, _ text: String) {
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBytes { raw in
            Darwin.write(client, raw.baseAddress, bytes.count)
        }
    }
}
