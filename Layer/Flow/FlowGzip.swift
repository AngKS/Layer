import Foundation
import zlib

enum FlowGzip {
    enum Failure: Error, Equatable {
        case unreadable
    }

    static func compress(_ data: Data) throws -> Data {
        try run(data, windowBits: 15 + 16, encode: true)
    }

    static func decompress(_ data: Data) throws -> Data {
        try run(data, windowBits: 15 + 32, encode: false)
    }

    private static func run(_ data: Data, windowBits: Int32, encode: Bool) throws -> Data {
        var stream = z_stream()
        let started: Int32
        if encode {
            started = deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY,
                                    ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        } else {
            started = inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        }
        guard started == Z_OK else { throw Failure.unreadable }
        defer {
            if encode { deflateEnd(&stream) } else { inflateEnd(&stream) }
        }

        let chunk = 64 * 1024
        var output = Data()
        var status = Z_OK
        try data.withUnsafeBytes { raw in
            if let base = raw.bindMemory(to: Bytef.self).baseAddress {
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base)
            }
            stream.avail_in = uInt(data.count)
            var buffer = [UInt8](repeating: 0, count: chunk)
            repeat {
                let produced: Int = try buffer.withUnsafeMutableBytes { out in
                    stream.next_out = out.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunk)
                    status = encode ? deflate(&stream, Z_FINISH) : inflate(&stream, Z_NO_FLUSH)
                    if status == Z_STREAM_ERROR || status == Z_DATA_ERROR || status == Z_MEM_ERROR || status == Z_NEED_DICT {
                        throw Failure.unreadable
                    }
                    return chunk - Int(stream.avail_out)
                }
                if produced > 0 { output.append(buffer, count: produced) }
            } while status != Z_STREAM_END && (stream.avail_out == 0 || stream.avail_in > 0 || encode)
        }
        guard status == Z_STREAM_END else { throw Failure.unreadable }
        return output
    }
}
