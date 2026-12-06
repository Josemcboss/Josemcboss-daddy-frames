import Foundation

/// Lector mínimo de .lrtemplate (tabla de Lua con `value.settings`).
enum LuaValue {
    case number(Double)
    case string(String)
    case bool(Bool)
    case null
    case table([(key: LuaValue?, value: LuaValue)])

    func field(_ name: String) -> LuaValue? {
        guard case .table(let items) = self else { return nil }
        for item in items {
            if case .string(let k)? = item.key, k == name { return item.value }
        }
        return nil
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }
}

enum LRTemplateParser {
    private enum Tok: Equatable {
        case ident(String), string(String), number(Double), sym(Character)
    }

    static func parse(_ data: Data) -> RawPreset? {
        let text = String(decoding: data, as: UTF8.self)
        var parser = Parser(tokens: tokenize(Array(text)))
        parser.skipToTable()
        guard let root = parser.parseValue(), case .table = root else { return nil }

        var raw = RawPreset()
        raw.name = root.field("title")?.stringValue ?? root.field("internalName")?.stringValue
        guard let settings = root.field("value")?.field("settings"), case .table(let items) = settings else { return raw }
        for item in items {
            guard case .string(let key)? = item.key else { continue }
            switch item.value {
            case .number(let n): raw.scalars[key] = String(n)
            case .bool(let b): raw.scalars[key] = b ? "True" : "False"
            case .string(let s): raw.scalars[key] = s
            case .table(let inner):
                let nums: [Double] = inner.compactMap { entry in
                    if case .number(let n) = entry.value { return n }
                    return nil
                }
                var pairs: [String] = []
                var i = 0
                while i + 1 < nums.count {
                    pairs.append("\(nums[i]), \(nums[i + 1])")
                    i += 2
                }
                if !pairs.isEmpty { raw.lists[key] = pairs }
            case .null: break
            }
        }
        return raw
    }

    // MARK: Tokenizer

    private static func tokenize(_ c: [Character]) -> [Tok] {
        var out: [Tok] = []
        var i = 0
        while i < c.count {
            let ch = c[i]
            if ch.isWhitespace { i += 1; continue }
            if ch == "-", i + 1 < c.count, c[i + 1] == "-" {
                while i < c.count, c[i] != "\n" { i += 1 }
                continue
            }
            if ch == "\"" || ch == "'" {
                let quote = ch
                var s = ""
                i += 1
                while i < c.count, c[i] != quote {
                    if c[i] == "\\", i + 1 < c.count {
                        i += 1
                        switch c[i] {
                        case "n": s.append("\n")
                        case "t": s.append("\t")
                        default: s.append(c[i])
                        }
                    } else {
                        s.append(c[i])
                    }
                    i += 1
                }
                i += 1
                out.append(.string(s))
                continue
            }
            if ch.isNumber || (ch == "-" && i + 1 < c.count && (c[i + 1].isNumber || c[i + 1] == ".")) || (ch == "." && i + 1 < c.count && c[i + 1].isNumber) {
                var s = String(ch)
                i += 1
                while i < c.count, c[i].isNumber || c[i] == "." || c[i] == "e" || c[i] == "E"
                        || ((c[i] == "-" || c[i] == "+") && (c[i - 1] == "e" || c[i - 1] == "E")) {
                    s.append(c[i])
                    i += 1
                }
                out.append(.number(Double(s) ?? 0))
                continue
            }
            if ch.isLetter || ch == "_" {
                var s = String(ch)
                i += 1
                while i < c.count, c[i].isLetter || c[i].isNumber || c[i] == "_" {
                    s.append(c[i])
                    i += 1
                }
                out.append(.ident(s))
                continue
            }
            out.append(.sym(ch))
            i += 1
        }
        return out
    }

    // MARK: Parser

    private struct Parser {
        var tokens: [Tok]
        var i = 0

        init(tokens: [Tok]) { self.tokens = tokens }

        mutating func skipToTable() {
            while i < tokens.count, tokens[i] != .sym("{") { i += 1 }
        }

        mutating func parseValue() -> LuaValue? {
            guard i < tokens.count else { return nil }
            switch tokens[i] {
            case .number(let n): i += 1; return .number(n)
            case .string(let s): i += 1; return .string(s)
            case .ident(let id):
                i += 1
                switch id {
                case "true": return .bool(true)
                case "false": return .bool(false)
                case "nil": return .null
                default: return .string(id)
                }
            case .sym("{"): return parseTable()
            default: return nil
            }
        }

        mutating func parseTable() -> LuaValue? {
            i += 1
            var items: [(key: LuaValue?, value: LuaValue)] = []
            while i < tokens.count {
                if tokens[i] == .sym("}") { i += 1; return .table(items) }
                if tokens[i] == .sym(",") || tokens[i] == .sym(";") { i += 1; continue }
                var key: LuaValue?
                if case .ident(let name) = tokens[i], i + 1 < tokens.count, tokens[i + 1] == .sym("=") {
                    key = .string(name)
                    i += 2
                } else if tokens[i] == .sym("[") {
                    i += 1
                    key = parseValue()
                    if i < tokens.count, tokens[i] == .sym("]") { i += 1 }
                    if i < tokens.count, tokens[i] == .sym("=") { i += 1 }
                }
                guard let v = parseValue() else { return nil }
                items.append((key: key, value: v))
            }
            return nil
        }
    }
}
