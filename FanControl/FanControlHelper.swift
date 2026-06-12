import Foundation
import Darwin

@main
struct FanControlHelper {
    private static let port: UInt16 = 47819

    static func main() {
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
        case "auto":
            guard parts.count == 2, let index = Int(parts[1]) else {
                respond(client, "ERR auto arguments\n")
                return
            }
            setAuto(index: index, smc: smc, client: client)
        case "autoall":
            let count = max(0, min(Int(smc.readValue("FNum") ?? 0), 8))
            var ok = true
            for index in 0..<count {
                ok = smc.writeValue("F\(index)Md", value: 0) && ok
            }
            respond(client, ok ? "OK autoall\n" : "ERR autoall\n")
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
        guard smc.writeValue("\(prefix)Md", value: 1) else {
            respond(client, "ERR manual mode\n")
            return
        }

        guard smc.writeValue("\(prefix)Tg", value: clamped) else {
            _ = smc.writeValue("\(prefix)Md", value: 0)
            respond(client, "ERR target\n")
            return
        }

        respond(client, "OK set \(index) \(Int(clamped.rounded()))\n")
    }

    private static func setAuto(index: Int, smc: SMCService, client: Int32) {
        guard index >= 0, index < 8 else {
            respond(client, "ERR fan index\n")
            return
        }

        if smc.writeValue("F\(index)Md", value: 0) {
            respond(client, "OK auto \(index)\n")
        } else {
            respond(client, "ERR auto\n")
        }
    }

    private static func respond(_ client: Int32, _ text: String) {
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBytes { raw in
            Darwin.write(client, raw.baseAddress, bytes.count)
        }
    }
}
