import Compression
import Foundation

/// Lector mínimo de .zip (almacenado y deflate; sin ZIP64 ni cifrado).
enum ZipReader {
    struct Entry {
        let name: String
        let data: Data
    }

    private static let maxEntrySize = 300 * 1024 * 1024

    static func entries(_ zip: Data) -> [Entry] {
        let b = [UInt8](zip)
        func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

        // Fin del directorio central
        guard b.count >= 22 else { return [] }
        var eocd = -1
        var p = b.count - 22
        let lowest = max(0, b.count - 22 - 65535)
        while p >= lowest {
            if b[p] == 0x50, b[p + 1] == 0x4b, b[p + 2] == 0x05, b[p + 3] == 0x06 { eocd = p; break }
            p -= 1
        }
        guard eocd >= 0 else { return [] }
        let count = u16(eocd + 10)
        var cd = u32(eocd + 16)

        var out: [Entry] = []
        for _ in 0..<count {
            guard cd + 46 <= b.count, u32(cd) == 0x02014b50 else { break }
            let method = u16(cd + 10)
            let csize = u32(cd + 20)
            let usize = u32(cd + 24)
            let nameLen = u16(cd + 28), extraLen = u16(cd + 30), commentLen = u16(cd + 32)
            let local = u32(cd + 42)
            guard cd + 46 + nameLen <= b.count else { break }
            let name = String(decoding: b[(cd + 46)..<(cd + 46 + nameLen)], as: UTF8.self)
            cd += 46 + nameLen + extraLen + commentLen

            if name.hasSuffix("/") || name.hasPrefix("__MACOSX/") || usize > maxEntrySize { continue }
            guard local + 30 <= b.count, u32(local) == 0x04034b50 else { continue }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + csize <= b.count else { continue }
            let packed = b[start..<(start + csize)]

            switch method {
            case 0:
                out.append(Entry(name: name, data: Data(packed)))
            case 8:
                if usize == 0 { out.append(Entry(name: name, data: Data())); continue }
                if csize == 0 { continue }
                var dst = [UInt8](repeating: 0, count: usize)
                let written = packed.withUnsafeBufferPointer { src in
                    dst.withUnsafeMutableBufferPointer { buf in
                        compression_decode_buffer(buf.baseAddress!, usize, src.baseAddress!, csize, nil, COMPRESSION_ZLIB)
                    }
                }
                if written == usize { out.append(Entry(name: name, data: Data(dst))) }
            default:
                continue
            }
        }
        return out
    }
}
