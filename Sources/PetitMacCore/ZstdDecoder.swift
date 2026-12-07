import CZstd
import Foundation

public enum ZstdError: LocalizedError, Equatable {
    case contextCreationFailed
    case decompressionFailed(String)
    case outputLimitExceeded(Int)
    case truncatedFrame

    public var errorDescription: String? {
        switch self {
        case .contextCreationFailed:
            "Failed to allocate Zstandard decompression context."
        case .decompressionFailed(let reason):
            "Zstandard decompression failed: \(reason)"
        case .outputLimitExceeded(let limit):
            "Decompressed payload exceeded safety limit (\(limit) bytes)."
        case .truncatedFrame:
            "Zstandard stream ended before frame completion."
        }
    }
}

public enum ZstdDecoder {
    public static func decompress(_ input: Data, maxOutputBytes: Int = 64 * 1024 * 1024) throws
        -> Data
    {
        guard !input.isEmpty else { return Data() }

        guard let context = ZSTD_createDCtx() else {
            throw ZstdError.contextCreationFailed
        }
        defer { ZSTD_freeDCtx(context) }

        let chunkSize = max(ZSTD_DStreamOutSize(), 65_536)
        var scratch = [UInt8](repeating: 0, count: chunkSize)
        var output = Data()

        var frameEnded = false
        try input.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            var inBuffer = ZSTD_inBuffer(src: baseAddress, size: rawBuffer.count, pos: 0)
            var result: Int = 0
            var filledOutputBuffer = false

            // Continue draining while input remains OR zstd still has buffered output to flush.
            while inBuffer.pos < inBuffer.size || (result > 0 && filledOutputBuffer) {
                let previousInPos = inBuffer.pos
                var producedBytes = 0

                try scratch.withUnsafeMutableBytes { outRaw in
                    var outBuffer = ZSTD_outBuffer(
                        dst: outRaw.baseAddress,
                        size: outRaw.count,
                        pos: 0
                    )
                    result = ZSTD_decompressStream(context, &outBuffer, &inBuffer)
                    if ZSTD_isError(result) != 0 {
                        let message = String(cString: ZSTD_getErrorName(result))
                        throw ZstdError.decompressionFailed(message)
                    }
                    producedBytes = outBuffer.pos
                    if producedBytes > 0 {
                        let nextSize = output.count + producedBytes
                        if nextSize > maxOutputBytes {
                            throw ZstdError.outputLimitExceeded(maxOutputBytes)
                        }
                        output.append(contentsOf: outRaw.prefix(producedBytes))
                    }
                }

                frameEnded = (result == 0)
                filledOutputBuffer = (producedBytes == chunkSize)

                if inBuffer.pos == previousInPos && producedBytes == 0 {
                    break
                }
            }
        }

        if !frameEnded {
            throw ZstdError.truncatedFrame
        }
        return output
    }
}
