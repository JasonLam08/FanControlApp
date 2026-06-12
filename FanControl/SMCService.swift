import Foundation
import IOKit

final class SMCService {
    private let selector: UInt32 = 2
    private let structSize = 0xa8
    private let keyOffset = 0
    private let dataSizeOffset = 28
    private let dataTypeOffset = 32
    private let dataAttributesOffset = 36
    private let resultOffset = 40
    private let statusOffset = 41
    private let data8Offset = 42
    private let data32Offset = 44
    private let bytesOffset = 48

    private let smcCmdReadBytes: UInt8 = 5
    private let smcCmdWriteBytes: UInt8 = 6
    private let smcCmdReadKeyInfo: UInt8 = 9
    private let smcCmdReadIndex: UInt8 = 8

    private var connection: io_connect_t = 0
    private var userClientOpen = false
    private let lock = NSLock()

    private(set) var isOpen = false
    private(set) var serviceName = ""

    init() {
        _ = open()
    }

    deinit {
        close()
    }

    @discardableResult
    func open() -> Bool {
        guard !isOpen else { return true }

        let serviceNames = ["AppleSMC", "AppleSMCKeysEndpoint", "IOSMCService"]
        for name in serviceNames {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name))
            guard service != 0 else { continue }
            defer { IOObjectRelease(service) }

            for connectionType: UInt32 in 0...3 {
                var candidate: io_connect_t = 0
                let openResult = IOServiceOpen(service, mach_task_self_, connectionType, &candidate)
                guard openResult == KERN_SUCCESS else { continue }

                let userClientResult = IOConnectCallScalarMethod(candidate, 0, nil, 0, nil, nil)
                guard userClientResult == KERN_SUCCESS else {
                    IOServiceClose(candidate)
                    continue
                }

                connection = candidate
                userClientOpen = true
                isOpen = true
                serviceName = "\(name) type \(connectionType)"
                print("[SMC] Connected via \(serviceName)")
                return true
            }
        }

        return false
    }

    func close() {
        guard isOpen else { return }
        if userClientOpen {
            _ = IOConnectCallScalarMethod(connection, 1, nil, 0, nil, nil)
            userClientOpen = false
        }
        IOServiceClose(connection)
        connection = 0
        isOpen = false
    }

    static func stringToFourCharCode(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        let bytes = Array(string.utf8.prefix(4))
        for index in 0..<4 {
            let byte = index < bytes.count ? bytes[index] : UInt8(ascii: " ")
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    static func fourCharCodeToString(_ code: UInt32) -> String {
        let bytes = [
            UInt8((code >> 24) & 0xff),
            UInt8((code >> 16) & 0xff),
            UInt8((code >> 8) & 0xff),
            UInt8(code & 0xff)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? "????"
    }

    private func newBuffer() -> [UInt8] {
        [UInt8](repeating: 0, count: structSize)
    }

    private func readUInt32(_ buffer: [UInt8], at offset: Int) -> UInt32 {
        buffer.withUnsafeBytes { raw in
            raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
    }

    private func writeUInt32(_ buffer: inout [UInt8], at offset: Int, value: UInt32) {
        withUnsafeBytes(of: value) { rawValue in
            for i in 0..<4 {
                buffer[offset + i] = rawValue[i]
            }
        }
    }

    private func callSMC(_ input: [UInt8]) -> [UInt8]? {
        guard isOpen else { return nil }

        lock.lock()
        defer { lock.unlock() }

        var input = input
        var output = newBuffer()
        var outputSize = structSize

        let result = input.withUnsafeMutableBytes { inputRaw in
            output.withUnsafeMutableBytes { outputRaw in
                IOConnectCallStructMethod(
                    connection,
                    selector,
                    inputRaw.baseAddress,
                    structSize,
                    outputRaw.baseAddress,
                    &outputSize
                )
            }
        }

        guard result == KERN_SUCCESS,
              outputSize == structSize,
              output[resultOffset] == 0,
              output[statusOffset] == 0
        else {
            return nil
        }

        return output
    }

    func readKeyInfo(_ key: String) -> (size: UInt32, type: String, attributes: UInt8)? {
        var input = newBuffer()
        writeUInt32(&input, at: keyOffset, value: Self.stringToFourCharCode(key))
        input[data8Offset] = smcCmdReadKeyInfo

        guard let output = callSMC(input) else { return nil }
        let size = readUInt32(output, at: dataSizeOffset)
        let type = Self.fourCharCodeToString(readUInt32(output, at: dataTypeOffset))
        let attributes = output[dataAttributesOffset]

        guard size > 0, size <= 120 else { return nil }
        return (size, type, attributes)
    }

    func readKey(_ key: String) -> [UInt8]? {
        guard let info = readKeyInfo(key) else { return nil }

        var input = newBuffer()
        writeUInt32(&input, at: keyOffset, value: Self.stringToFourCharCode(key))
        writeUInt32(&input, at: dataSizeOffset, value: info.size)
        input[data8Offset] = smcCmdReadBytes

        guard let output = callSMC(input) else { return nil }
        let size = Int(info.size)
        return Array(output[bytesOffset..<(bytesOffset + size)])
    }

    func writeKey(_ key: String, bytes: [UInt8]) -> Bool {
        guard let info = readKeyInfo(key),
              bytes.count == Int(info.size),
              bytes.count <= 120
        else {
            return false
        }

        var input = newBuffer()
        writeUInt32(&input, at: keyOffset, value: Self.stringToFourCharCode(key))
        writeUInt32(&input, at: dataSizeOffset, value: info.size)
        input[data8Offset] = smcCmdWriteBytes

        for (index, byte) in bytes.enumerated() {
            input[bytesOffset + index] = byte
        }

        return callSMC(input) != nil
    }

    func getKeyCount() -> UInt32 {
        guard let bytes = readKey("#KEY"), bytes.count >= 4 else { return 0 }
        return UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 |
               UInt32(bytes[2]) << 8 | UInt32(bytes[3])
    }

    func getKeyAtIndex(_ index: UInt32) -> String? {
        var input = newBuffer()
        input[data8Offset] = smcCmdReadIndex
        writeUInt32(&input, at: data32Offset, value: index)

        guard let output = callSMC(input) else { return nil }
        return Self.fourCharCodeToString(readUInt32(output, at: keyOffset))
    }

    func readValue(_ key: String) -> Double? {
        guard let info = readKeyInfo(key),
              let bytes = readKey(key)
        else {
            return nil
        }
        return decodeValue(type: info.type, bytes: bytes)
    }

    func writeValue(_ key: String, value: Double) -> Bool {
        guard let info = readKeyInfo(key),
              let bytes = encodeValue(type: info.type, value: value)
        else {
            return false
        }
        return writeKey(key, bytes: bytes)
    }

    func isWritable(_ key: String) -> Bool {
        guard let info = readKeyInfo(key) else { return false }
        return (info.attributes & 0x40) != 0
    }

    private func decodeValue(type: String, bytes: [UInt8]) -> Double? {
        switch type {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = bytes.withUnsafeBytes { raw in
                raw.loadUnaligned(as: UInt32.self)
            }
            return Double(Float(bitPattern: bits))
        case "ioft":
            guard bytes.count >= 8 else { return nil }
            let rawValue = bytes.withUnsafeBytes { raw in
                raw.loadUnaligned(as: UInt64.self)
            }
            return Double(rawValue) / 65_536.0
        case "ui8 ":
            return bytes.first.map(Double.init)
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) })
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            if bytes[0] == 0, bytes[1] == 0 {
                return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 |
                              UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
            }
            return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw) / 256.0
        default:
            return nil
        }
    }

    private func encodeValue(type: String, value: Double) -> [UInt8]? {
        switch type {
        case "flt ":
            var bits = Float(value).bitPattern
            return withUnsafeBytes(of: &bits) { Array($0) }
        case "ui8 ":
            guard value >= 0, value <= 255 else { return nil }
            return [UInt8(value.rounded())]
        case "ui16":
            guard value >= 0, value <= Double(UInt16.max) else { return nil }
            var raw = UInt16(value.rounded())
            return withUnsafeBytes(of: &raw) { Array($0) }
        case "ui32":
            guard value >= 0, value <= Double(UInt32.max) else { return nil }
            var raw = UInt32(value.rounded())
            return withUnsafeBytes(of: &raw) { Array($0) }
        default:
            return nil
        }
    }

    func readFPE2(_ key: String) -> Double? {
        guard let bytes = readKey(key), bytes.count >= 2 else { return nil }
        let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        return Double(raw) / 4.0
    }

    func writeFPE2(_ key: String, value: Double) -> Bool {
        let raw = UInt16(value * 4.0)
        return writeKey(key, bytes: [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)])
    }

    func readSP78(_ key: String) -> Double? {
        guard let bytes = readKey(key), bytes.count >= 2 else { return nil }
        let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
        return Double(raw) / 256.0
    }

    func readFloat(_ key: String) -> Double? {
        guard let info = readKeyInfo(key), info.type == "flt " else { return nil }
        return readValue(key)
    }

    func readTemp(_ key: String) -> Double? {
        guard let value = readValue(key), value > 0, value < 150 else { return nil }
        return value
    }
}
