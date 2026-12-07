import Foundation

enum ReplyBlock: Equatable {
    case paragraph(String)
    case heading(Int, String)
    case item(marker: String, text: String)
    case quote(String)
    case code(language: String, text: String)
    case equation(String)
    case table(headers: [String], rows: [[String]])
    case rule
}

enum ReplyFormatting {
    private static let heading = regex(#"^ {0,3}(#{1,6})[ \t]+(.+?)(?:[ \t]+#+)?$"#)
    private static let item = regex(#"^\s*([-+*]|\d{1,9}[.)])[ \t]+(.+)$"#)
    private static let fence = regex(#"^ {0,3}(~{3,}|`{3,})[ \t]*(.*)$"#)
    private static let rule = regex(#"^ {0,3}(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,})$"#)
    private static let separator = regex(#"^:?-{3,}:?$"#)
    private static let inlineTokens = regex(#"(`+).*?\1|(?<!\\)\\\((.+?)\\\)|(?<![\\$])\$(?![$\s])([^$`\n]+?)(?<![\s\\])\$(?![$\d])"#)
    private static let tableTokens = regex(#"(`+).*?\1|(?<!\\)\|"#)

    static func blocks(_ source: String) -> [ReplyBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var result: [ReplyBlock] = []
        var paragraph: [String] = []
        var index = 0
        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            result.append(.paragraph(paragraph.joined(separator: "\n")))
            paragraph.removeAll(keepingCapacity: true)
        }
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
            } else if let match = groups(fence, line) {
                flushParagraph()
                let marker = match[1]
                let language = match[2].split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
                var body: [String] = []
                index += 1
                while index < lines.count {
                    let closing = lines[index].trimmingCharacters(in: .whitespaces)
                    if let first = marker.first, closing.hasPrefix(marker), closing.allSatisfy({ $0 == first }) { break }
                    body.append(lines[index])
                    index += 1
                }
                result.append(.code(language: language, text: body.joined(separator: "\n")))
            } else if let display = displayMath(in: lines, from: index) {
                flushParagraph()
                result.append(.equation(display.source))
                index = display.end
            } else if let match = groups(heading, line) {
                flushParagraph()
                result.append(.heading(match[1].count, match[2]))
            } else if groups(rule, line) != nil {
                flushParagraph()
                result.append(.rule)
            } else if let match = groups(item, line) {
                flushParagraph()
                var marker = match[1].first?.isNumber == true ? match[1] : "•"
                var text = match[2]
                if ["[ ] ", "[x] ", "[X] "].contains(String(text.prefix(4))) {
                    marker = text.hasPrefix("[ ]") ? "☐" : "☑"
                    text = String(text.dropFirst(4))
                }
                result.append(.item(marker: marker, text: text))
            } else if trimmed.hasPrefix(">") {
                flushParagraph()
                var quote = [String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)]
                while index + 1 < lines.count {
                    let next = lines[index + 1].trimmingCharacters(in: .whitespaces)
                    guard next.hasPrefix(">") else { break }
                    quote.append(String(next.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                result.append(.quote(quote.joined(separator: "\n")))
            } else if index + 1 < lines.count, let headers = tableCells(line),
                      let delimiters = tableCells(lines[index + 1]), headers.count == delimiters.count,
                      delimiters.allSatisfy({ groups(separator, $0) != nil }) {
                flushParagraph()
                var rows: [[String]] = []
                index += 1
                while index + 1 < lines.count, let cells = tableCells(lines[index + 1]),
                      cells.count == headers.count {
                    rows.append(cells)
                    index += 1
                }
                result.append(.table(headers: headers, rows: rows))
            } else {
                paragraph.append(line)
            }
            index += 1
        }
        flushParagraph()
        return result
    }

    // Inline code takes precedence over math. Keep the Markdown and math in separate ranges.
    static func inlineMathRanges(_ source: String) -> [(range: Range<String.Index>, formula: String)] {
        inlineTokens.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap { match in
            guard let range = Range(match.range, in: source),
                  let body = Range(match.range(at: 2), in: source) ?? Range(match.range(at: 3), in: source)
            else { return nil }
            return (range, String(source[body]))
        }
    }

    private static func displayMath(in lines: [String], from start: Int) -> (source: String, end: Int)? {
        let first = lines[start].trimmingCharacters(in: .whitespaces)
        let pairs = [(#"$$"#, #"$$"#), (#"\["#, #"\]"#)]
        guard let (opening, closing) = pairs.first(where: { first.hasPrefix($0.0) }) else { return nil }
        var pieces: [String] = []
        for index in start..<lines.count {
            let line = lines[index].trimmingCharacters(in: .whitespaces)
            let content = index == start ? String(line.dropFirst(opening.count)) : line
            if content.hasSuffix(closing) {
                pieces.append(String(content.dropLast(closing.count)))
                let source = pieces.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                return source.isEmpty ? nil : (source, index)
            }
            // A paragraph break after an unmatched opener should not swallow subsequent blocks.
            if index > start, content.isEmpty { return nil }
            pieces.append(content)
        }
        return nil
    }

    private static func tableCells(_ source: String) -> [String]? {
        let pipes = tableTokens.matches(in: source, range: NSRange(source.startIndex..., in: source))
            .compactMap { match -> Range<String.Index>? in
                guard match.range(at: 1).location == NSNotFound else { return nil }
                return Range(match.range, in: source)
            }
        guard !pipes.isEmpty else { return nil }
        var cells: [String] = []
        var start = source.startIndex
        for pipe in pipes {
            cells.append(String(source[start..<pipe.lowerBound]).trimmingCharacters(in: .whitespaces))
            start = pipe.upperBound
        }
        cells.append(String(source[start...]).trimmingCharacters(in: .whitespaces))
        if cells.first == "" { cells.removeFirst() }
        if cells.last == "" { cells.removeLast() }
        return cells.count >= 2 ? cells : nil
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Patterns are constants controlled by the app.
        try! NSRegularExpression(pattern: pattern)
    }

    private static func groups(_ expression: NSRegularExpression, _ source: String) -> [String]? {
        guard let match = expression.firstMatch(in: source, range: NSRange(source.startIndex..., in: source))
        else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: source).map { String(source[$0]) } ?? ""
        }
    }
}

indirect enum Formula: Equatable {
    case text(String)
    case row([Formula])
    case fraction(Formula, Formula)
    case radical(Formula, Formula?)
    case scripts(base: Formula, lower: Formula?, upper: Formula?)

    var inlineText: String {
        switch self {
        case .text(let text): text
        case .row(let elements): elements.map(\.inlineText).joined()
        case .fraction(let top, let bottom): "\(top.enclosed)⁄\(bottom.enclosed)"
        case .radical(let value, let index):
            (index.map { Self.scriptText($0.inlineText, alphabet: Self.upper, prefix: "^") } ?? "") + "√" + value.enclosed
        case .scripts(let base, let lower, let upper):
            base.enclosed
                + (lower.map { Self.scriptText($0.inlineText, alphabet: Self.lower, prefix: "_") } ?? "")
                + (upper.map { Self.scriptText($0.inlineText, alphabet: Self.upper, prefix: "^") } ?? "")
        }
    }

    private var enclosed: String {
        switch self {
        case .row(let items) where items.count > 1: "(\(inlineText))"
        case .fraction: "(\(inlineText))"
        case .text(let text) where text.contains(where: { $0.isWhitespace || "+−=×÷".contains($0) }):
            "(\(text))"
        default: inlineText
        }
    }

    private static let lower = Dictionary(uniqueKeysWithValues: zip("0123456789+-=()aehijklmnoprstuvx", "₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ"))
    private static let upper = Dictionary(uniqueKeysWithValues: zip("0123456789+-=()in", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ⁱⁿ"))

    private static func scriptText(_ text: String, alphabet: [Character: Character], prefix: String) -> String {
        let converted = text.compactMap { alphabet[$0 == "−" ? "-" : $0] }
        return converted.count == text.count ? String(converted) : "\(prefix)(\(text))"
    }

    static func parse(_ source: String) -> Formula? {
        // Keep unusually large or deeply nested expressions as source text.
        let characters = Array(source.prefix(1_001))
        guard !characters.isEmpty, characters.count <= 1_000 else { return nil }
        var parser = FormulaParser(characters: characters)
        guard let formula = try? parser.row(until: nil, depth: 0), parser.isAtEnd else { return nil }
        return formula
    }
}

private struct FormulaParser {
    let characters: [Character]
    private var index = 0
    private enum Invalid: Error { case syntax }

    init(characters: [Character]) { self.characters = characters }
    var isAtEnd: Bool { index == characters.count }
    private var next: Character? { isAtEnd ? nil : characters[index] }

    mutating func row(until closing: Character?, depth: Int) throws -> Formula {
        guard depth < 16 else { throw Invalid.syntax }
        var parts: [Formula] = []
        while let character = next, character != closing {
            if character.isWhitespace {
                index += 1
                if parts.last != .text(" ") { parts.append(.text(" ")) }
                continue
            }
            parts.append(try scriptedAtom(depth: depth))
        }
        if closing != nil {
            guard next == closing else { throw Invalid.syntax }
            index += 1
        }
        var merged: [Formula] = []
        var pendingText = ""
        for part in parts {
            if case .text(let value) = part {
                pendingText += value
            } else {
                if !pendingText.isEmpty { merged.append(.text(pendingText)); pendingText = "" }
                merged.append(part)
            }
        }
        if !pendingText.isEmpty { merged.append(.text(pendingText)) }
        return merged.count == 1 ? merged[0] : .row(merged)
    }

    private mutating func scriptedAtom(depth: Int) throws -> Formula {
        let base = try atom(depth: depth)
        var lower: Formula?
        var upper: Formula?
        while true {
            let beforeWhitespace = index
            skipWhitespace()
            if next == "_", lower == nil {
                index += 1
                lower = try argument(depth: depth)
            } else if next == "^", upper == nil {
                index += 1
                upper = try argument(depth: depth)
            } else {
                index = beforeWhitespace
                break
            }
        }
        if lower == nil && upper == nil { return base }
        return .scripts(base: base, lower: lower, upper: upper)
    }

    private mutating func argument(depth: Int) throws -> Formula {
        skipWhitespace()
        return try atom(depth: depth + 1)
    }

    private mutating func atom(depth: Int) throws -> Formula {
        guard depth < 16, let character = next, !"}_^".contains(character) else { throw Invalid.syntax }
        index += 1
        if character == "{" { return try row(until: "}", depth: depth + 1) }
        guard character == "\\" else {
            return .text(character == "-" ? "−" : String(character))
        }
        let start = index
        while let letter = next, letter.isASCII, letter.isLetter { index += 1 }
        if start == index {
            guard let literal = next, #"{ }_#$%\,;:!|"#.contains(literal) else { throw Invalid.syntax }
            index += 1
            return .text(",;: ".contains(literal) ? " " : literal == "!" ? "" : String(literal))
        }
        let command = String(characters[start..<index])
        if let symbol = Self.symbols[command] { return .text(symbol) }
        switch command {
        case "frac", "dfrac", "tfrac":
            let top = try argument(depth: depth)
            return .fraction(top, try argument(depth: depth))
        case "sqrt":
            skipWhitespace()
            var degree: Formula?
            if next == "[" {
                index += 1
                degree = try row(until: "]", depth: depth + 1)
            }
            return .radical(try argument(depth: depth), degree)
        case "text", "operatorname":
            let text = try groupSource()
            return .text(text)
        case "mathrm", "mathbf", "mathit", "mathsf":
            return try argument(depth: depth)
        case "ce":
            let source = try groupSource()
            return .text(Self.chemical(source))
        case "left", "right", "big", "Big", "bigl", "bigr", "Bigl", "Bigr":
            if next == "." { index += 1; return .text("") }
            return try argument(depth: depth)
        default:
            throw Invalid.syntax
        }
    }

    private mutating func groupSource() throws -> String {
        skipWhitespace()
        guard next == "{" else { throw Invalid.syntax }
        index += 1
        let start = index
        var depth = 1
        while let character = next {
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            if depth == 0 {
                let value = String(characters[start..<index])
                index += 1
                return value
            }
            index += 1
        }
        throw Invalid.syntax
    }

    private mutating func skipWhitespace() {
        while next?.isWhitespace == true { index += 1 }
    }

    private static func chemical(_ source: String) -> String {
        let subscripts = Array("₀₁₂₃₄₅₆₇₈₉")
        let normalized = source.replacingOccurrences(of: "<=>", with: "⇌")
            .replacingOccurrences(of: "<->", with: "↔")
            .replacingOccurrences(of: "->", with: "→")
            .replacingOccurrences(of: "<-", with: "←")
        var result = ""
        var isFormula = false
        for character in normalized {
            if character.isASCII, let digit = character.wholeNumberValue, isFormula, digit < 10 {
                result.append(subscripts[digit])
            } else {
                result.append(character)
                isFormula = character.isLetter || character == ")" || character == "]"
            }
        }
        return result
    }

    private static let symbols: [String: String] = [
        "alpha":"α", "beta":"β", "gamma":"γ", "delta":"δ", "epsilon":"ε", "varepsilon":"ϵ",
        "zeta":"ζ", "eta":"η", "theta":"θ", "vartheta":"ϑ", "iota":"ι", "kappa":"κ", "lambda":"λ",
        "mu":"μ", "nu":"ν", "xi":"ξ", "pi":"π", "rho":"ρ", "sigma":"σ", "tau":"τ", "upsilon":"υ",
        "phi":"φ", "varphi":"ϕ", "chi":"χ", "psi":"ψ", "omega":"ω", "Gamma":"Γ", "Delta":"Δ",
        "Theta":"Θ", "Lambda":"Λ", "Xi":"Ξ", "Pi":"Π", "Sigma":"Σ", "Phi":"Φ", "Psi":"Ψ", "Omega":"Ω",
        "times":"×", "cdot":"·", "div":"÷", "pm":"±", "mp":"∓", "le":"≤", "leq":"≤", "ge":"≥",
        "geq":"≥", "ne":"≠", "neq":"≠", "approx":"≈", "equiv":"≡", "propto":"∝", "infty":"∞",
        "partial":"∂", "nabla":"∇", "sum":"∑", "prod":"∏", "int":"∫", "iint":"∬", "oint":"∮",
        "rightarrow":"→", "leftarrow":"←", "leftrightarrow":"↔", "to":"→", "Rightarrow":"⇒",
        "Leftarrow":"⇐", "Leftrightarrow":"⇔", "uparrow":"↑", "downarrow":"↓", "mapsto":"↦",
        "in":"∈", "notin":"∉", "subset":"⊂", "subseteq":"⊆", "supset":"⊃", "cup":"∪", "cap":"∩",
        "forall":"∀", "exists":"∃", "emptyset":"∅", "angle":"∠", "degree":"°", "circ":"°",
        "ell":"ℓ", "hbar":"ℏ", "angstrom":"Å", "ohm":"Ω", "micro":"μ", "ldots":"…", "cdots":"⋯", "langle":"⟨", "rangle":"⟩",
        "lvert":"|", "rvert":"|", "vert":"|", "Vert":"‖", "quad":"  ", "qquad":"   ",
        "sin":"sin", "cos":"cos", "tan":"tan", "log":"log", "ln":"ln", "exp":"exp", "lim":"lim"
    ]
}
