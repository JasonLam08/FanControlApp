import Foundation

private struct IconChunk {
    let type: String
    let filename: String
}

private let chunks = [
    IconChunk(type: "icp4", filename: "icon_16x16.png"),
    IconChunk(type: "ic11", filename: "icon_16x16@2x.png"),
    IconChunk(type: "icp5", filename: "icon_32x32.png"),
    IconChunk(type: "ic12", filename: "icon_32x32@2x.png"),
    IconChunk(type: "ic07", filename: "icon_128x128.png"),
    IconChunk(type: "ic13", filename: "icon_128x128@2x.png"),
    IconChunk(type: "ic08", filename: "icon_256x256.png"),
    IconChunk(type: "ic14", filename: "icon_256x256@2x.png"),
    IconChunk(type: "ic09", filename: "icon_512x512.png"),
    IconChunk(type: "ic10", filename: "icon_512x512@2x.png")
]

private func appendBigEndian(_ value: UInt32, to data: inout Data) {
    var bigEndianValue = value.bigEndian
    withUnsafeBytes(of: &bigEndianValue) {
        data.append(contentsOf: $0)
    }
}

private func fail(_ message: String) -> Never {
    fputs("CreateICNS: \(message)\n", stderr)
    exit(1)
}

guard CommandLine.arguments.count == 3 else {
    fail("usage: CreateICNS <iconset-directory> <output.icns>")
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
var encodedChunks = Data()

for chunk in chunks {
    let inputURL = iconsetURL.appendingPathComponent(chunk.filename)
    guard let png = try? Data(contentsOf: inputURL),
          png.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
          png.count <= Int(UInt32.max) - 8
    else {
        fail("missing or invalid PNG: \(inputURL.path)")
    }

    encodedChunks.append(contentsOf: chunk.type.utf8)
    appendBigEndian(UInt32(png.count + 8), to: &encodedChunks)
    encodedChunks.append(png)
}

guard encodedChunks.count <= Int(UInt32.max) - 8 else {
    fail("encoded icon is too large")
}

var icns = Data("icns".utf8)
appendBigEndian(UInt32(encodedChunks.count + 8), to: &icns)
icns.append(encodedChunks)

do {
    try icns.write(to: outputURL, options: .atomic)
} catch {
    fail("could not write \(outputURL.path): \(error.localizedDescription)")
}
