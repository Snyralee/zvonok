import Foundation

/// A JSON value that keeps key order.
///
/// Our own parser is needed to: (1) show syntax errors in the interface
/// language with line and column; (2) not confuse `true` and `1`;
/// (3) on export, write keys in a readable order and text without
/// escaping Cyrillic, CJK and emoji.
indirect enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([(String, JSONValue)])

    static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): return true
        case let (.bool(a), .bool(b)): return a == b
        case let (.int(a), .int(b)): return a == b
        case let (.double(a), .double(b)): return a == b
        case let (.string(a), .string(b)): return a == b
        case let (.array(a), .array(b)): return a == b
        case let (.object(a), .object(b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: return false
        }
    }

    subscript(key: String) -> JSONValue? {
        guard case let .object(pairs) = self else { return nil }
        return pairs.first(where: { $0.0 == key })?.1
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

// MARK: - Building objects for export

/// An ordered object: keys are written in insertion order, `nil` is skipped.
struct JSONObjectBuilder {
    private(set) var pairs: [(String, JSONValue)] = []

    mutating func set(_ key: String, _ value: JSONValue?) {
        guard let value else { return }
        pairs.append((key, value))
    }

    mutating func set(_ key: String, _ value: String?) {
        set(key, value.map(JSONValue.string))
    }

    mutating func set(_ key: String, _ value: Int?) {
        set(key, value.map(JSONValue.int))
    }

    var value: JSONValue { .object(pairs) }
}

// MARK: - Parser

struct JSONParseError: Error, Hashable {
    enum Reason: Hashable {
        case unexpectedCharacter(String)
        case unexpectedEnd
        case unterminatedString
        case invalidEscape
        case invalidNumber
        case invalidUTF8
        case trailingData
    }

    let reason: Reason
    let line: Int
    let column: Int
}

struct JSONParser {
    private let bytes: [UInt8]
    private var index = 0

    static func parse(_ data: Data) throws -> JSONValue {
        var parser = JSONParser(bytes: [UInt8](data))
        return try parser.parseDocument()
    }

    static func parse(_ text: String) throws -> JSONValue {
        try parse(Data(text.utf8))
    }

    private init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    private mutating func parseDocument() throws -> JSONValue {
        // UTF-8 BOM
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            index = 3
        }
        skipWhitespace()
        let value = try parseValue(depth: 0)
        skipWhitespace()
        if index < bytes.count {
            throw error(.trailingData)
        }
        return value
    }

    private mutating func parseValue(depth: Int) throws -> JSONValue {
        guard depth < 64 else { throw error(.unexpectedCharacter(currentCharacter)) }
        guard index < bytes.count else { throw error(.unexpectedEnd) }
        switch bytes[index] {
        case UInt8(ascii: "{"): return try parseObject(depth: depth)
        case UInt8(ascii: "["): return try parseArray(depth: depth)
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): try expectLiteral("true"); return .bool(true)
        case UInt8(ascii: "f"): try expectLiteral("false"); return .bool(false)
        case UInt8(ascii: "n"): try expectLiteral("null"); return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return try parseNumber()
        default: throw error(.unexpectedCharacter(currentCharacter))
        }
    }

    private mutating func parseObject(depth: Int) throws -> JSONValue {
        index += 1 // {
        var pairs: [(String, JSONValue)] = []
        skipWhitespace()
        if peek == UInt8(ascii: "}") {
            index += 1
            return .object(pairs)
        }
        while true {
            skipWhitespace()
            guard index < bytes.count else { throw error(.unexpectedEnd) }
            guard bytes[index] == UInt8(ascii: "\"") else { throw error(.unexpectedCharacter(currentCharacter)) }
            let key = try parseString()
            skipWhitespace()
            try expect(":")
            skipWhitespace()
            let value = try parseValue(depth: depth + 1)
            if let existing = pairs.firstIndex(where: { $0.0 == key }) {
                pairs[existing].1 = value // as in JSONSerialization: the last one wins
            } else {
                pairs.append((key, value))
            }
            skipWhitespace()
            guard index < bytes.count else { throw error(.unexpectedEnd) }
            if bytes[index] == UInt8(ascii: ",") {
                index += 1
                continue
            }
            if bytes[index] == UInt8(ascii: "}") {
                index += 1
                return .object(pairs)
            }
            throw error(.unexpectedCharacter(currentCharacter))
        }
    }

    private mutating func parseArray(depth: Int) throws -> JSONValue {
        index += 1 // [
        var items: [JSONValue] = []
        skipWhitespace()
        if peek == UInt8(ascii: "]") {
            index += 1
            return .array(items)
        }
        while true {
            skipWhitespace()
            items.append(try parseValue(depth: depth + 1))
            skipWhitespace()
            guard index < bytes.count else { throw error(.unexpectedEnd) }
            if bytes[index] == UInt8(ascii: ",") {
                index += 1
                continue
            }
            if bytes[index] == UInt8(ascii: "]") {
                index += 1
                return .array(items)
            }
            throw error(.unexpectedCharacter(currentCharacter))
        }
    }

    private mutating func parseString() throws -> String {
        let start = index
        index += 1 // "
        var buffer: [UInt8] = []
        while true {
            guard index < bytes.count else {
                index = start
                throw error(.unterminatedString)
            }
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "\""):
                index += 1
                guard let string = String(bytes: buffer, encoding: .utf8) else {
                    index = start
                    throw error(.invalidUTF8)
                }
                return string
            case UInt8(ascii: "\\"):
                index += 1
                guard index < bytes.count else { throw error(.unterminatedString) }
                let escaped = bytes[index]
                index += 1
                switch escaped {
                case UInt8(ascii: "\""): buffer.append(UInt8(ascii: "\""))
                case UInt8(ascii: "\\"): buffer.append(UInt8(ascii: "\\"))
                case UInt8(ascii: "/"): buffer.append(UInt8(ascii: "/"))
                case UInt8(ascii: "b"): buffer.append(0x08)
                case UInt8(ascii: "f"): buffer.append(0x0C)
                case UInt8(ascii: "n"): buffer.append(0x0A)
                case UInt8(ascii: "r"): buffer.append(0x0D)
                case UInt8(ascii: "t"): buffer.append(0x09)
                case UInt8(ascii: "u"):
                    var scalar = try parseHex4()
                    if (0xD800...0xDBFF).contains(scalar) {
                        // surrogate pair
                        guard index + 1 < bytes.count,
                              bytes[index] == UInt8(ascii: "\\"),
                              bytes[index + 1] == UInt8(ascii: "u")
                        else { throw error(.invalidEscape) }
                        index += 2
                        let low = try parseHex4()
                        guard (0xDC00...0xDFFF).contains(low) else { throw error(.invalidEscape) }
                        scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                    } else if (0xDC00...0xDFFF).contains(scalar) {
                        throw error(.invalidEscape)
                    }
                    guard let unicode = Unicode.Scalar(scalar) else { throw error(.invalidEscape) }
                    buffer.append(contentsOf: Array(String(Character(unicode)).utf8))
                default:
                    index -= 1
                    throw error(.invalidEscape)
                }
            case 0x00..<0x20:
                throw error(.unexpectedCharacter(currentCharacter))
            default:
                buffer.append(byte)
                index += 1
            }
        }
    }

    private mutating func parseHex4() throws -> UInt32 {
        guard index + 4 <= bytes.count else { throw error(.invalidEscape) }
        var value: UInt32 = 0
        for _ in 0..<4 {
            let byte = bytes[index]
            let digit: UInt32
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = UInt32(byte - UInt8(ascii: "0"))
            case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = UInt32(byte - UInt8(ascii: "a") + 10)
            case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = UInt32(byte - UInt8(ascii: "A") + 10)
            default: throw error(.invalidEscape)
            }
            value = value * 16 + digit
            index += 1
        }
        return value
    }

    private mutating func parseNumber() throws -> JSONValue {
        let start = index
        if peek == UInt8(ascii: "-") { index += 1 }
        guard let first = peek, isDigit(first) else { throw error(.invalidNumber) }
        if first == UInt8(ascii: "0") {
            index += 1
            if let next = peek, isDigit(next) { throw error(.invalidNumber) }
        } else {
            while let byte = peek, isDigit(byte) { index += 1 }
        }
        var isInteger = true
        if peek == UInt8(ascii: ".") {
            isInteger = false
            index += 1
            guard let byte = peek, isDigit(byte) else { throw error(.invalidNumber) }
            while let byte = peek, isDigit(byte) { index += 1 }
        }
        if peek == UInt8(ascii: "e") || peek == UInt8(ascii: "E") {
            isInteger = false
            index += 1
            if peek == UInt8(ascii: "+") || peek == UInt8(ascii: "-") { index += 1 }
            guard let byte = peek, isDigit(byte) else { throw error(.invalidNumber) }
            while let byte = peek, isDigit(byte) { index += 1 }
        }
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
        if isInteger, let value = Int(text) {
            return .int(value)
        }
        guard let value = Double(text) else {
            index = start
            throw error(.invalidNumber)
        }
        return .double(value)
    }

    private mutating func expectLiteral(_ literal: String) throws {
        for expected in literal.utf8 {
            guard index < bytes.count else { throw error(.unexpectedEnd) }
            guard bytes[index] == expected else { throw error(.unexpectedCharacter(currentCharacter)) }
            index += 1
        }
    }

    private mutating func expect(_ character: Character) throws {
        guard index < bytes.count else { throw error(.unexpectedEnd) }
        guard let ascii = character.asciiValue, bytes[index] == ascii else {
            throw error(.unexpectedCharacter(currentCharacter))
        }
        index += 1
    }

    private mutating func skipWhitespace() {
        while index < bytes.count {
            switch bytes[index] {
            case 0x20, 0x09, 0x0A, 0x0D: index += 1
            default: return
            }
        }
    }

    private var peek: UInt8? { index < bytes.count ? bytes[index] : nil }

    private func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }

    /// The character at the current position (whole, even if it is multi-byte).
    private var currentCharacter: String {
        guard index < bytes.count else { return "" }
        var end = index + 1
        while end < bytes.count, end - index < 4, bytes[end] & 0xC0 == 0x80 { end += 1 }
        return String(decoding: bytes[index..<end], as: UTF8.self)
    }

    private func error(_ reason: JSONParseError.Reason) -> JSONParseError {
        var line = 1
        var column = 1
        var position = 0
        let limit = min(index, bytes.count)
        while position < limit {
            if bytes[position] == 0x0A {
                line += 1
                column = 1
            } else if bytes[position] & 0xC0 != 0x80 {
                column += 1
            }
            position += 1
        }
        return JSONParseError(reason: reason, line: line, column: column)
    }
}

// MARK: - Writing

enum JSONWriter {
    /// Pretty output: 2-space indent; small objects of scalars only
    /// (like bell rows) are written on one line. Non-ASCII is not escaped.
    static func write(_ value: JSONValue) -> String {
        var output = ""
        write(value, indent: 0, into: &output)
        output.append("\n")
        return output
    }

    static func data(_ value: JSONValue) -> Data {
        Data(write(value).utf8)
    }

    private static let inlineLimit = 100

    private static func write(_ value: JSONValue, indent: Int, into output: inout String) {
        switch value {
        case .null: output.append("null")
        case let .bool(flag): output.append(flag ? "true" : "false")
        case let .int(number): output.append(String(number))
        case let .double(number):
            if number.rounded() == number, abs(number) < 1e15 {
                output.append(String(Int(number)))
            } else {
                output.append(String(number))
            }
        case let .string(text): output.append(quoted(text))
        case let .array(items):
            if items.isEmpty {
                output.append("[]")
                return
            }
            if let inline = inlineForm(value), inline.count + indent <= inlineLimit {
                output.append(inline)
                return
            }
            output.append("[\n")
            for (offset, item) in items.enumerated() {
                output.append(String(repeating: " ", count: indent + 2))
                write(item, indent: indent + 2, into: &output)
                if offset < items.count - 1 { output.append(",") }
                output.append("\n")
            }
            output.append(String(repeating: " ", count: indent))
            output.append("]")
        case let .object(pairs):
            if pairs.isEmpty {
                output.append("{}")
                return
            }
            if let inline = inlineForm(value), inline.count + indent <= inlineLimit {
                output.append(inline)
                return
            }
            output.append("{\n")
            for (offset, pair) in pairs.enumerated() {
                output.append(String(repeating: " ", count: indent + 2))
                output.append(quoted(pair.0))
                output.append(": ")
                write(pair.1, indent: indent + 2, into: &output)
                if offset < pairs.count - 1 { output.append(",") }
                output.append("\n")
            }
            output.append(String(repeating: " ", count: indent))
            output.append("}")
        }
    }

    /// One-line form for arrays/objects that contain only scalars.
    private static func inlineForm(_ value: JSONValue) -> String? {
        switch value {
        case let .array(items):
            guard items.allSatisfy(isScalar) else { return nil }
            var output = "[ "
            output += items.map { scalarText($0) }.joined(separator: ", ")
            output += " ]"
            return output
        case let .object(pairs):
            guard pairs.allSatisfy({ isScalar($0.1) }) else { return nil }
            var output = "{ "
            output += pairs.map { quoted($0.0) + ": " + scalarText($0.1) }.joined(separator: ", ")
            output += " }"
            return output
        default:
            return nil
        }
    }

    private static func isScalar(_ value: JSONValue) -> Bool {
        switch value {
        case .array, .object: return false
        default: return true
        }
    }

    private static func scalarText(_ value: JSONValue) -> String {
        var output = ""
        write(value, indent: 0, into: &output)
        return output
    }

    static func quoted(_ text: String) -> String {
        var output = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": output.append("\\\"")
            case "\\": output.append("\\\\")
            case "\n": output.append("\\n")
            case "\r": output.append("\\r")
            case "\t": output.append("\\t")
            case let control where control.value < 0x20:
                output.append(String(format: "\\u%04X", control.value))
            default:
                output.unicodeScalars.append(scalar)
            }
        }
        output.append("\"")
        return output
    }
}
