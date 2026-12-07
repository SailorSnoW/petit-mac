import Foundation
import PetitZstdFFI

public enum ZstdError: LocalizedError, Equatable, Sendable {
    case decompressionFailed(String)
    case outputLimitExceeded(Int)
    case truncatedFrame

    public var errorDescription: String? {
        switch self {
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
        guard maxOutputBytes >= 0 else {
            throw ZstdError.outputLimitExceeded(maxOutputBytes)
        }

        let result = input.withUnsafeBytes { rawBuffer -> PetitZstdResult in
            let baseAddress = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self)
            return petit_zstd_decompress(baseAddress, rawBuffer.count, maxOutputBytes)
        }

        switch result.status {
        case PETIT_ZSTD_STATUS_OK:
            guard let dataPtr = result.data_ptr, result.data_len > 0 else {
                petit_zstd_result_free(result)
                return Data()
            }
            return Data(
                bytesNoCopy: dataPtr,
                count: result.data_len,
                deallocator: .custom { ptr, count in
                    petit_zstd_result_free(
                        PetitZstdResult(
                            status: PETIT_ZSTD_STATUS_OK,
                            data_ptr: ptr.assumingMemoryBound(to: UInt8.self),
                            data_len: count
                        )
                    )
                }
            )
        case PETIT_ZSTD_STATUS_OUTPUT_LIMIT_EXCEEDED:
            petit_zstd_result_free(result)
            throw ZstdError.outputLimitExceeded(maxOutputBytes)
        case PETIT_ZSTD_STATUS_TRUNCATED_FRAME:
            petit_zstd_result_free(result)
            throw ZstdError.truncatedFrame
        default:
            defer { petit_zstd_result_free(result) }
            let message = Self.decodeErrorMessage(ptr: result.data_ptr, length: result.data_len)
            throw ZstdError.decompressionFailed(message)
        }
    }

    private static func decodeErrorMessage(ptr: UnsafeMutablePointer<UInt8>?, length: Int) -> String
    {
        guard let ptr, length > 0 else {
            return "Unknown decompression error."
        }
        let data = Data(bytes: ptr, count: length)
        return String(data: data, encoding: .utf8) ?? "Unknown decompression error."
    }
}
