import Foundation

public enum JSONModelTarget: String, CaseIterable, Identifiable, Sendable {
    case swiftCodable
    case typescript
    case goStruct

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .swiftCodable: return "Swift Codable"
        case .typescript: return "TypeScript"
        case .goStruct: return "Go Struct"
        }
    }
}

/// Converts JSON payloads into strongly-typed Swift Codable, TypeScript interface, or Go struct definitions.
public enum JSONModelGenerator {
    private struct InferredField: Equatable {
        let key: String
        let type: InferredType
    }

    private indirect enum InferredType: Equatable {
        case string
        case int
        case double
        case bool
        case null
        case any
        case optional(InferredType)
        case array(InferredType)
        case object(name: String, fields: [InferredField])
    }

    public static func generate(
        from json: String,
        rootName: String = "RootModel",
        target: JSONModelTarget
    ) throws -> String {
        let value = try DevToolsEngine.parseExactJSON(json)
        let sanitizedRoot = pascalCase(rootName.isEmpty ? "RootModel" : rootName)
        var collectedObjects: [(name: String, fields: [InferredField])] = []
        var usedNames: Set<String> = []

        func uniqueStructName(_ raw: String) -> String {
            let base = pascalCase(raw.isEmpty ? "NestedItem" : raw)
            if !usedNames.contains(base) {
                usedNames.insert(base)
                return base
            }
            var idx = 2
            while usedNames.contains("\(base)\(idx)") {
                idx += 1
            }
            let unique = "\(base)\(idx)"
            usedNames.insert(unique)
            return unique
        }

        func infer(_ val: DevToolsEngine.ExactJSONValue, suggestedName: String) -> InferredType {
            switch val {
            case .null:
                return .null
            case .bool:
                return .bool
            case .number(let lexeme):
                if lexeme.contains(".") || lexeme.contains("e") || lexeme.contains("E") {
                    return .double
                }
                return .int
            case .string:
                return .string
            case .array(let items):
                guard !items.isEmpty else { return .array(.any) }
                let objectItems = items.compactMap { item -> [(String, DevToolsEngine.ExactJSONValue)]? in
                    if case .object(let pairs) = item { return pairs }
                    return nil
                }
                if objectItems.count == items.count {
                    let elemName = uniqueStructName(singularize(suggestedName))
                    let mergedFields = mergeObjectArray(objectItems, inferChild: infer)
                    collectedObjects.append((elemName, mergedFields))
                    return .array(.object(name: elemName, fields: mergedFields))
                }
                var merged: InferredType?
                for item in items {
                    let itemType = infer(item, suggestedName: singularize(suggestedName))
                    merged = merged.map { unifyTypes($0, itemType) } ?? itemType
                }
                return .array(merged ?? .any)
            case .object(let pairs):
                let structName = uniqueStructName(suggestedName)
                var fields: [InferredField] = []
                for (key, child) in pairs {
                    let childType = infer(child, suggestedName: key)
                    fields.append(InferredField(key: key, type: childType))
                }
                collectedObjects.append((structName, fields))
                return .object(name: structName, fields: fields)
            }
        }

        func mergeObjectArray(
            _ objects: [[(String, DevToolsEngine.ExactJSONValue)]],
            inferChild: (DevToolsEngine.ExactJSONValue, String) -> InferredType
        ) -> [InferredField] {
            var orderedKeys: [String] = []
            var keyValues: [String: [DevToolsEngine.ExactJSONValue]] = [:]
            for obj in objects {
                for (k, v) in obj {
                    if keyValues[k] == nil { orderedKeys.append(k) }
                    keyValues[k, default: []].append(v)
                }
            }
            return orderedKeys.map { key in
                let values = keyValues[key] ?? []
                var combined: InferredType?
                for val in values {
                    let t = inferChild(val, key)
                    combined = combined.map { unifyTypes($0, t) } ?? t
                }
                var finalType = combined ?? .any
                if values.count < objects.count {
                    finalType = wrapOptional(finalType)
                }
                return InferredField(key: key, type: finalType)
            }
        }

        func unifyTypes(_ a: InferredType, _ b: InferredType) -> InferredType {
            if a == b { return a }
            switch (a, b) {
            case (.null, let other), (let other, .null):
                return wrapOptional(other)
            case (.optional(let inner), let other), (let other, .optional(let inner)):
                return wrapOptional(unifyTypes(inner, other))
            case (.int, .double), (.double, .int):
                return .double
            case (.array(let x), .array(let y)):
                return .array(unifyTypes(x, y))
            default:
                return .any
            }
        }

        func wrapOptional(_ t: InferredType) -> InferredType {
            if case .optional = t { return t }
            if case .null = t { return .optional(.any) }
            return .optional(t)
        }

        let rootType = infer(value, suggestedName: sanitizedRoot)
        if collectedObjects.isEmpty {
            switch target {
            case .swiftCodable:
                return "typealias \(sanitizedRoot) = \(swiftTypeString(rootType))"
            case .typescript:
                return "export type \(sanitizedRoot) = \(tsTypeString(rootType));"
            case .goStruct:
                return "type \(sanitizedRoot) \(goTypeString(rootType))"
            }
        }

        // Put root first, followed by nested types in order of appearance
        let orderedStructs: [(name: String, fields: [InferredField])]
        if let rootIdx = collectedObjects.lastIndex(where: { $0.name == sanitizedRoot }) {
            var copy = collectedObjects
            let rootEntry = copy.remove(at: rootIdx)
            orderedStructs = [rootEntry] + copy
        } else {
            orderedStructs = collectedObjects.reversed()
        }

        switch target {
        case .swiftCodable:
            return renderSwift(structs: orderedStructs)
        case .typescript:
            return renderTypeScript(structs: orderedStructs)
        case .goStruct:
            return renderGo(structs: orderedStructs)
        }
    }

    // MARK: - Language Renderers

    private static func renderSwift(structs: [(name: String, fields: [InferredField])]) -> String {
        structs.map { item in
            var lines = ["struct \(item.name): Codable, Sendable {"]
            var resolvedFields: [(prop: String, raw: String, type: InferredType)] = []
            var needsCodingKeys = false
            var usedProps: Set<String> = []
            for field in item.fields {
                var prop = camelCase(field.key)
                if swiftKeywords.contains(prop) {
                    prop = "`\(prop)`"
                } else {
                    while usedProps.contains(prop) {
                        prop += "Value"
                    }
                }
                usedProps.insert(prop)
                let cleanProp = prop.replacingOccurrences(of: "`", with: "")
                if cleanProp != field.key {
                    needsCodingKeys = true
                }
                resolvedFields.append((prop: prop, raw: field.key, type: field.type))
                lines.append("    let \(prop): \(swiftTypeString(field.type))")
            }
            if needsCodingKeys {
                lines.append("")
                lines.append("    enum CodingKeys: String, CodingKey {")
                for entry in resolvedFields {
                    let cleanProp = entry.prop.replacingOccurrences(of: "`", with: "")
                    if cleanProp == entry.raw {
                        lines.append("        case \(entry.prop)")
                    } else {
                        lines.append("        case \(entry.prop) = \"\(entry.raw)\"")
                    }
                }
                lines.append("    }")
            }
            lines.append("}")
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func renderTypeScript(structs: [(name: String, fields: [InferredField])]) -> String {
        structs.map { item in
            var lines = ["export interface \(item.name) {"]
            for field in item.fields {
                let isOptional: Bool
                let baseType: InferredType
                if case .optional(let inner) = field.type {
                    isOptional = true
                    baseType = inner
                } else {
                    isOptional = false
                    baseType = field.type
                }
                let keyDisplay = isValidJSIdentifier(field.key) ? field.key : "\"\(field.key)\""
                lines.append("  \(keyDisplay)\(isOptional ? "?" : ""): \(tsTypeString(baseType));")
            }
            lines.append("}")
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func renderGo(structs: [(name: String, fields: [InferredField])]) -> String {
        structs.map { item in
            var lines = ["type \(item.name) struct {"]
            for field in item.fields {
                let goField = pascalCase(field.key.isEmpty ? "Field" : field.key)
                let goType = goTypeString(field.type)
                lines.append("\t\(goField) \(goType) `json:\"\(field.key)\"`")
            }
            lines.append("}")
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func swiftTypeString(_ t: InferredType) -> String {
        switch t {
        case .string: return "String"
        case .int: return "Int"
        case .double: return "Double"
        case .bool: return "Bool"
        case .null: return "String?"
        case .any: return "String"
        case .optional(let inner):
            let base = swiftTypeString(inner)
            return base.hasSuffix("?") ? base : "\(base)?"
        case .array(let elem):
            return "[\(swiftTypeString(elem))]"
        case .object(let name, _):
            return name
        }
    }

    private static func tsTypeString(_ t: InferredType) -> String {
        switch t {
        case .string: return "string"
        case .int, .double: return "number"
        case .bool: return "boolean"
        case .null: return "null"
        case .any: return "unknown"
        case .optional(let inner): return "\(tsTypeString(inner)) | null"
        case .array(let elem):
            let inner = tsTypeString(elem)
            return inner.contains("|") ? "(\(inner))[]" : "\(inner)[]"
        case .object(let name, _): return name
        }
    }

    private static func goTypeString(_ t: InferredType) -> String {
        switch t {
        case .string: return "string"
        case .int: return "int64"
        case .double: return "float64"
        case .bool: return "bool"
        case .null, .any: return "any"
        case .optional(let inner):
            switch inner {
            case .array, .any, .null: return goTypeString(inner)
            default: return "*\(goTypeString(inner))"
            }
        case .array(let elem): return "[]\(goTypeString(elem))"
        case .object(let name, _): return name
        }
    }

    // MARK: - Identifier Helpers

    private static let swiftKeywords: Set<String> = [
        "class", "struct", "enum", "protocol", "extension", "func", "var", "let",
        "if", "else", "for", "while", "switch", "case", "default", "break",
        "continue", "return", "throw", "throws", "import", "in", "is", "as",
        "true", "false", "nil", "self", "Self", "super", "init", "deinit",
        "typealias", "operator", "subscript", "public", "private", "internal", "static"
    ]

    private static func splitWords(_ raw: String) -> [String] {
        var words: [String] = []
        var current = ""
        for ch in raw {
            if !ch.isLetter && !ch.isNumber {
                if !current.isEmpty {
                    words.append(current)
                    current = ""
                }
            } else if ch.isUppercase, let last = current.last, last.isLowercase || last.isNumber {
                words.append(current)
                current = String(ch)
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    private static func camelCase(_ raw: String) -> String {
        let words = splitWords(raw)
        guard let first = words.first else { return "field" }
        var head = first.lowercased()
        if head.first?.isNumber == true { head = "k" + head }
        let tail = words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return ([head] + tail).joined()
    }

    private static func pascalCase(_ raw: String) -> String {
        let words = splitWords(raw)
        guard !words.isEmpty else { return "Model" }
        var joined = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        if joined.first?.isNumber == true { joined = "M" + joined }
        return joined
    }

    private static func singularize(_ raw: String) -> String {
        if raw.lowercased().hasSuffix("ies") && raw.count > 3 {
            return String(raw.dropLast(3)) + "y"
        }
        if raw.lowercased().hasSuffix("s") && raw.count > 2 && !raw.lowercased().hasSuffix("ss") {
            return String(raw.dropLast())
        }
        return raw + "Item"
    }

    private static func isValidJSIdentifier(_ raw: String) -> Bool {
        guard let first = raw.first, first.isLetter || first == "_" || first == "$" else { return false }
        return raw.dropFirst().allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }
    }
}
