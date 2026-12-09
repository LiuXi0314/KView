import Foundation

enum CodeFormatter {
    static func format(_ input: String, language: String, sortJSONKeys: Bool = false) -> (formatted: String, label: String) {
        let lang = language.lowercased()
        switch lang {
        case "json":
            if sortJSONKeys, let sorted = formatJSONSorted(input) {
                return (sorted, "JSON（已排序）")
            }
            if let preserved = formatJSONPreservingOrder(input) {
                return (preserved, "JSON")
            }
            return (formatBraceCode(input), "JSON")
        case "html", "htm", "xml", "svg", "plist":
            return (formatXML(input), lang.uppercased())
        case "swift", "js", "javascript", "ts", "typescript", "jsx", "tsx",
             "java", "kt", "kotlin", "c", "cpp", "cc", "h", "hpp", "m", "mm",
             "go", "rs", "rust", "css", "scss", "less", "php":
            return (formatBraceCode(input), lang.uppercased())
        case "md", "markdown", "mdx":
            return (formatMarkdown(input), "Markdown")
        default:
            return (normalizeWhitespace(input), lang.isEmpty ? "文本" : lang.uppercased())
        }
    }

    /// Formats valid JSON while strictly preserving original key order
    private static func formatJSONPreservingOrder(_ input: String) -> String? {
        guard let data = input.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil else {
            return nil
        }

        let chars = Array(input)
        var out = ""
        out.reserveCapacity(input.count + input.count / 4)
        var indent = 0
        let unit = "  "
        var i = 0
        var inString = false

        while i < chars.count {
            let c = chars[i]
            if inString {
                out.append(c)
                if c == "\\" && i + 1 < chars.count {
                    i += 1
                    out.append(chars[i])
                } else if c == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if c == "\"" {
                inString = true
                out.append(c)
                i += 1
                continue
            }

            if c == " " || c == "\t" || c == "\n" || c == "\r" {
                i += 1
                continue
            }

            switch c {
            case "{", "[":
                out.append(c)
                // Look ahead for empty {} or []
                var j = i + 1
                while j < chars.count && (chars[j] == " " || chars[j] == "\t" || chars[j] == "\n" || chars[j] == "\r") {
                    j += 1
                }
                if j < chars.count && ((c == "{" && chars[j] == "}") || (c == "[" && chars[j] == "]")) {
                    out.append(chars[j])
                    i = j + 1
                    continue
                }
                indent += 1
                out.append("\n")
                out.append(String(repeating: unit, count: indent))
            case "}", "]":
                indent = max(0, indent - 1)
                out.append("\n")
                out.append(String(repeating: unit, count: indent))
                out.append(c)
            case ",":
                out.append(",\n")
                out.append(String(repeating: unit, count: indent))
            case ":":
                out.append(": ")
            default:
                out.append(c)
            }
            i += 1
        }

        return out + "\n"
    }

    private static func formatJSONSorted(_ input: String) -> String? {
        guard let data = input.data(using: .utf8) else { return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        guard JSONSerialization.isValidJSONObject(obj),
              let prettyData = try? JSONSerialization.data(
                  withJSONObject: obj,
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ),
              let str = String(data: prettyData, encoding: .utf8) else {
            return nil
        }
        return str + "\n"
    }

    private static func formatBraceCode(_ input: String) -> String {
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var result: [String] = []
        var indentLevel = 0
        var inBlockComment = false
        var inTripleQuote = false
        var inBacktickString = false
        let indentUnit = "    "

        for rawLine in lines {
            if inTripleQuote || inBacktickString {
                result.append(rawLine)
                updateMultilineStringState(
                    in: rawLine,
                    inTripleQuote: &inTripleQuote,
                    inBacktickString: &inBacktickString
                )
                continue
            }

            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if result.last != "" {
                    result.append("")
                }
                continue
            }

            var leadingClose = 0
            for ch in trimmed {
                if ch == "}" || ch == "]" || ch == ")" {
                    leadingClose += 1
                } else {
                    break
                }
            }

            let effectiveIndent = max(0, indentLevel - leadingClose)
            result.append(String(repeating: indentUnit, count: effectiveIndent) + trimmed)

            let delta = netBraceDelta(
                in: trimmed,
                inBlockComment: &inBlockComment,
                inTripleQuote: &inTripleQuote,
                inBacktickString: &inBacktickString
            )
            indentLevel = max(0, indentLevel + delta)
        }

        while result.last == "" {
            result.removeLast()
        }
        return result.joined(separator: "\n") + (result.isEmpty ? "" : "\n")
    }

    private static func updateMultilineStringState(
        in line: String,
        inTripleQuote: inout Bool,
        inBacktickString: inout Bool
    ) {
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\" {
                i += 2
                continue
            }
            if inTripleQuote {
                if i + 2 < chars.count && chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                    inTripleQuote = false
                    i += 3
                    continue
                }
            } else if inBacktickString {
                if c == "`" {
                    inBacktickString = false
                }
            }
            i += 1
        }
    }

    private static func netBraceDelta(
        in line: String,
        inBlockComment: inout Bool,
        inTripleQuote: inout Bool,
        inBacktickString: inout Bool
    ) -> Int {
        let chars = Array(line)
        var i = 0
        var delta = 0
        var inSingleQuote = false
        var inDoubleQuote = false

        while i < chars.count {
            let c = chars[i]
            let next: Character? = (i + 1 < chars.count) ? chars[i + 1] : nil
            let next2: Character? = (i + 2 < chars.count) ? chars[i + 2] : nil

            if inBlockComment {
                if c == "*" && next == "/" {
                    inBlockComment = false
                    i += 2
                    continue
                }
                i += 1
                continue
            }

            if inTripleQuote {
                if c == "\\" { i += 2; continue }
                if c == "\"" && next == "\"" && next2 == "\"" {
                    inTripleQuote = false
                    i += 3
                    continue
                }
                i += 1
                continue
            }

            if inBacktickString {
                if c == "\\" { i += 2; continue }
                if c == "`" { inBacktickString = false }
                i += 1
                continue
            }

            if inSingleQuote {
                if c == "\\" { i += 2; continue }
                if c == "'" { inSingleQuote = false }
                i += 1
                continue
            }

            if inDoubleQuote {
                if c == "\\" { i += 2; continue }
                if c == "\"" { inDoubleQuote = false }
                i += 1
                continue
            }

            if c == "/" && next == "/" {
                break
            }
            if c == "/" && next == "*" {
                inBlockComment = true
                i += 2
                continue
            }
            if c == "\"" && next == "\"" && next2 == "\"" {
                inTripleQuote = true
                i += 3
                continue
            }
            if c == "'" { inSingleQuote = true; i += 1; continue }
            if c == "\"" { inDoubleQuote = true; i += 1; continue }
            if c == "`" { inBacktickString = true; i += 1; continue }

            if c == "{" || c == "[" {
                delta += 1
            } else if c == "}" || c == "]" {
                delta -= 1
            }
            i += 1
        }
        return delta
    }

    private static func formatXML(_ input: String) -> String {
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n")

        // Protect CDATA blocks and XML comments verbatim so inner angle brackets are never split or indented
        var protectedBlocks: [String] = []
        var masked = normalized
        if let rawRegex = try? NSRegularExpression(pattern: "<!\\[CDATA\\[[\\s\\S]*?\\]\\]>|<!--[\\s\\S]*?-->", options: []) {
            let ns = masked as NSString
            let matches = rawRegex.matches(in: masked, options: [], range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                let mutable = NSMutableString(string: masked)
                for match in matches.reversed() {
                    let original = ns.substring(with: match.range)
                    let idx = protectedBlocks.count
                    protectedBlocks.append(original)
                    mutable.replaceCharacters(in: match.range, with: "<!--KVIEW_RAW_\(idx)-->")
                }
                masked = mutable as String
            }
        }

        let spaced = masked.replacingOccurrences(
            of: ">\\s*<",
            with: ">\n<",
            options: .regularExpression
        )
        let lines = spaced.components(separatedBy: "\n")
        var result: [String] = []
        var indentLevel = 0
        let indentUnit = "  "
        let voidTags: Set<String> = [
            "area", "base", "br", "col", "embed", "hr", "img", "input",
            "link", "meta", "param", "source", "track", "wbr"
        ]

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            let isClosing = trimmed.hasPrefix("</")
            if isClosing {
                indentLevel = max(0, indentLevel - 1)
            }

            result.append(String(repeating: indentUnit, count: indentLevel) + trimmed)

            let isCommentOrDecl = trimmed.hasPrefix("<!--") || trimmed.hasPrefix("<?") || trimmed.hasPrefix("<!")
            let isSelfClosing = trimmed.hasSuffix("/>")
            let hasInlineClosing = !isClosing && trimmed.contains("</")

            if !isClosing && !isCommentOrDecl && !isSelfClosing && !hasInlineClosing && trimmed.hasPrefix("<") {
                let tagName = trimmed.dropFirst()
                    .prefix { $0.isLetter || $0.isNumber || $0 == "-" }
                    .lowercased()
                if !tagName.isEmpty && !voidTags.contains(tagName) {
                    indentLevel += 1
                }
            }
        }

        var output = result.joined(separator: "\n") + (result.isEmpty ? "" : "\n")
        for (idx, original) in protectedBlocks.enumerated() {
            output = output.replacingOccurrences(of: "<!--KVIEW_RAW_\(idx)-->", with: original)
        }
        return output
    }

    private static func formatMarkdown(_ input: String) -> String {
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var result: [String] = []
        var inCodeBlock = false
        var consecutiveBlanks = 0

        for rawLine in lines {
            let trimmedTrailing = rawLine.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression)
            if trimmedTrailing.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inCodeBlock.toggle()
                consecutiveBlanks = 0
                result.append(trimmedTrailing)
                continue
            }
            if inCodeBlock {
                result.append(trimmedTrailing)
                continue
            }
            if trimmedTrailing.isEmpty {
                consecutiveBlanks += 1
                if consecutiveBlanks <= 1 {
                    result.append("")
                }
                continue
            }
            consecutiveBlanks = 0
            if let range = trimmedTrailing.range(of: "^(#{1,6})([^#\\s])", options: .regularExpression) {
                let prefix = String(trimmedTrailing[range])
                let hashes = prefix.dropLast()
                let firstChar = prefix.last!
                let rest = trimmedTrailing[range.upperBound...]
                result.append("\(hashes) \(firstChar)\(rest)")
            } else {
                result.append(trimmedTrailing)
            }
        }
        while result.last == "" { result.removeLast() }
        return result.joined(separator: "\n") + (result.isEmpty ? "" : "\n")
    }

    private static func normalizeWhitespace(_ input: String) -> String {
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n").map { line in
            line.replacingOccurrences(of: "\t", with: "    ")
                .replacingOccurrences(of: "[ ]+$", with: "", options: .regularExpression)
        }
        var trimmed = lines
        while trimmed.last == "" { trimmed.removeLast() }
        return trimmed.joined(separator: "\n") + (trimmed.isEmpty ? "" : "\n")
    }
}
