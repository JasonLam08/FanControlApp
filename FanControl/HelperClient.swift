import Foundation
import Darwin

final class HelperClient {
    private let host = "127.0.0.1"
    private let port: UInt16 = 47819

    func setFanSpeed(index: Int, rpm: Double) -> Bool {
        send(command: "set \(index) \(Int(rpm.rounded()))")
    }

    func setAllFansPercent(_ percent: Double) -> Bool {
        let basisPoints = Int((percent * 10_000).rounded())
        return send(command: "setall \(basisPoints)")
    }

    func spinUpAndSetAllFansPercent(_ percent: Double) -> Bool {
        let basisPoints = Int((percent * 10_000).rounded())
        return send(command: "rampall \(basisPoints)")
    }

    func setAutoMode(index: Int) -> Bool {
        send(command: "auto \(index)")
    }

    func resetAllToAuto() -> Bool {
        send(command: "autoall")
    }

    func ping() -> Bool {
        send(command: "ping")
    }

    private func send(command: String) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        // rampall may briefly run Max until stopped fans report motion.
        var timeout = timeval(tv_sec: 7, tv_usec: 0)
        withUnsafePointer(to: &timeout) { pointer in
            _ = setsockopt(
                fd,
                SOL_SOCKET,
                SO_RCVTIMEO,
                pointer,
                socklen_t(MemoryLayout<timeval>.size)
            )
            _ = setsockopt(
                fd,
                SOL_SOCKET,
                SO_SNDTIMEO,
                pointer,
                socklen_t(MemoryLayout<timeval>.size)
            )
        }
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        inet_pton(AF_INET, host, &addr.sin_addr)

        let connected = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else { return false }

        let payload = Array((command + "\n").utf8)
        let sent = payload.withUnsafeBytes { raw in
            Darwin.write(fd, raw.baseAddress, payload.count)
        }
        guard sent == payload.count else { return false }

        var buffer = [UInt8](repeating: 0, count: 256)
        let count = Darwin.read(fd, &buffer, buffer.count)
        guard count > 0 else { return false }

        let response = String(bytes: buffer.prefix(count), encoding: .utf8) ?? ""
        return response.hasPrefix("OK")
    }
}
