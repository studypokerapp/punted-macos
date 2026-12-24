import Compression
import Foundation

public struct TextFile: Sendable {
    public let name: String
    public let text: String
}

/// Reads hand-history text from a .txt file, a .zip of them, or a folder.
public enum HandFiles {
    static let maxEntry = 64 << 20
    static let maxTotal = 512 << 20

    public struct TooBig: LocalizedError { public var errorDescription: String? { "That export is too large to import." } }
    public struct BadZip: LocalizedError { public var errorDescription: String? { "That zip file couldn't be read." } }

    public static func read(_ url: URL) throws -> [TextFile] {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            let children = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            return try children.filter { ["txt", "zip"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.path < $1.path }.flatMap(read)
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        if url.pathExtension.lowercased() == "zip" { return try unzip(data) }
        guard data.count <= maxEntry else { throw TooBig() }
        return [TextFile(name: url.lastPathComponent, text: String(decoding: data, as: UTF8.self))]
    }

    /// A minimal zip reader (stored and deflate entries), so there are no dependencies.
    static func unzip(_ data: Data) throws -> [TextFile] {
        let b = [UInt8](data)
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard b.count >= 22,
              let end = stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1).first(where: { u32($0) == 0x0605_4b50 })
        else { throw BadZip() }

        var files: [TextFile] = []
        var total = 0
        var at = u32(end + 16)
        for _ in 0..<u16(end + 10) {
            guard at + 46 <= b.count, u32(at) == 0x0201_4b50 else { throw BadZip() }
            let method = u16(at + 10), packed = u32(at + 20), size = u32(at + 24)
            let nameLength = u16(at + 28), skip = u16(at + 30) + u16(at + 32), local = u32(at + 42)
            guard at + 46 + nameLength <= b.count else { throw BadZip() }
            let name = String(decoding: b[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            at += 46 + nameLength + skip

            guard name.lowercased().hasSuffix(".txt"), !name.hasPrefix("__MACOSX/") else { continue }
            total += size
            guard size <= maxEntry, total <= maxTotal else { throw TooBig() }
            guard local + 30 <= b.count, u32(local) == 0x0403_4b50 else { throw BadZip() }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + packed <= b.count else { throw BadZip() }

            var out: [UInt8]
            if method == 0 {
                out = Array(b[start..<(start + packed)])
            } else if method == 8 {
                out = [UInt8](repeating: 0, count: size)
                let written = b.withUnsafeBufferPointer { source in
                    compression_decode_buffer(&out, size, source.baseAddress! + start, packed, nil, COMPRESSION_ZLIB)
                }
                guard written == size else { throw BadZip() }
            } else {
                throw BadZip()
            }
            files.append(TextFile(name: (name as NSString).lastPathComponent, text: String(decoding: out, as: UTF8.self)))
        }
        return files
    }
}
