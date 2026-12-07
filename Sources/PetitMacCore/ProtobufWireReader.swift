import Foundation

public enum ProtobufError: LocalizedError, Equatable {
    case truncated
    case invalidVarint
    case invalidWireType(UInt64)
    case invalidFieldNumber
    case invalidUTF8

    public var errorDescription: String? {
        switch self {
        case .truncated:
            "Unexpected end of protobuf stream."
        case .invalidVarint:
            "Malformed varint in protobuf stream."
        case .invalidWireType(let wire):
            "Unsupported protobuf wire type: \(wire)."
        case .invalidFieldNumber:
            "Invalid protobuf field number."
        case .invalidUTF8:
            "Invalid UTF-8 string in protobuf field."
        }
    }
}

public struct ProtobufField: Sendable {
    public enum Value: Sendable {
        case varint(UInt64)
        case fixed64(UInt64)
        case lengthDelimited(Data)
        case fixed32(UInt32)
    }

    public let number: Int
    public let value: Value

    public func string() throws -> String {
        guard case .lengthDelimited(let data) = value else {
            throw ProtobufError.invalidWireType(2)
        }
        guard let decoded = String(data: data, encoding: .utf8) else {
            throw ProtobufError.invalidUTF8
        }
        return decoded
    }

    public func data() throws -> Data {
        guard case .lengthDelimited(let data) = value else {
            throw ProtobufError.invalidWireType(2)
        }
        return data
    }

    public func uint64() throws -> UInt64 {
        guard case .varint(let number) = value else {
            throw ProtobufError.invalidWireType(0)
        }
        return number
    }

    public func int64() throws -> Int64 {
        Int64(bitPattern: try uint64())
    }
}

public struct ProtobufWireReader: Sendable {
    private let bytes: Data
    private var offset: Data.Index

    public init(_ data: Data) {
        self.bytes = data
        self.offset = data.startIndex
    }

    public mutating func nextField() throws -> ProtobufField? {
        guard offset < bytes.endIndex else { return nil }
        let tag = try readVarint()
        let fieldNumber = Int(tag >> 3)
        let wireType = tag & 0x07
        guard fieldNumber > 0 else {
            throw ProtobufError.invalidFieldNumber
        }

        switch wireType {
        case 0:
            return ProtobufField(number: fieldNumber, value: .varint(try readVarint()))
        case 1:
            let slice = try readSlice(count: 8)
            var value: UInt64 = 0
            for (index, byte) in slice.enumerated() {
                value |= UInt64(byte) << (index * 8)
            }
            return ProtobufField(number: fieldNumber, value: .fixed64(value))
        case 2:
            let length = try readVarint()
            guard length <= UInt64(Int.max) else { throw ProtobufError.truncated }
            let slice = try readSlice(count: Int(length))
            return ProtobufField(number: fieldNumber, value: .lengthDelimited(slice))
        case 5:
            let slice = try readSlice(count: 4)
            var value: UInt32 = 0
            for (index, byte) in slice.enumerated() {
                value |= UInt32(byte) << (index * 8)
            }
            return ProtobufField(number: fieldNumber, value: .fixed32(value))
        default:
            throw ProtobufError.invalidWireType(wireType)
        }
    }

    private mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < bytes.endIndex {
            let byte = bytes[offset]
            offset = bytes.index(after: offset)
            if shift == 63 && (byte & 0x7F) > 1 {
                throw ProtobufError.invalidVarint
            }
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 {
                return result
            }
            shift += 7
            if shift >= 64 {
                throw ProtobufError.invalidVarint
            }
        }
        throw ProtobufError.truncated
    }

    private mutating func readSlice(count: Int) throws -> Data.SubSequence {
        guard count >= 0, bytes.distance(from: offset, to: bytes.endIndex) >= count else {
            throw ProtobufError.truncated
        }
        let end = bytes.index(offset, offsetBy: count)
        let slice = bytes[offset..<end]
        offset = end
        return slice
    }
}
