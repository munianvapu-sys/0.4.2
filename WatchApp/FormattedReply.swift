import SwiftUI

struct FormattedReply: View {
    private let blocks: [ReplyBlock]
    let tint: Color

    init(source: String, tint: Color) {
        blocks = ReplyFormatting.blocks(source)
        self.tint = tint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(blocks.indices, id: \.self) { index in
                blockView(blocks[index])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: ReplyBlock) -> some View {
        switch block {
        case .paragraph(let source):
            inline(source).font(.body)
        case .heading(let level, let title):
            inline(title)
                .font(level < 3 ? .headline : .callout.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
        case .item(let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker).font(.footnote.weight(.semibold)).foregroundStyle(tint)
                inline(text).font(.body)
            }
        case .quote(let source):
            inline(source)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    Capsule().fill(tint.opacity(0.65)).frame(width: 2)
                }
        case .code(let language, let text):
            VStack(alignment: .leading, spacing: 4) {
                if !language.isEmpty {
                    Text(language).font(.caption2).foregroundStyle(.secondary)
                }
                ScrollView(.horizontal) {
                    Text(text).font(.system(.footnote, design: .monospaced))
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
            .padding(8)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        case .equation(let source):
            ScrollView(.horizontal) {
                if let formula = Formula.parse(source) {
                    EquationView(formula: formula)
                        .accessibilityLabel(Text(formula.inlineText))
                } else {
                    Text(source).font(.system(.footnote, design: .monospaced))
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
            .padding(8)
            .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
        case .table(let headers, let rows):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows.indices, id: \.self) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(headers.indices, id: \.self) { column in
                            VStack(alignment: .leading, spacing: 2) {
                                inline(headers[column]).font(.caption2.weight(.semibold))
                                    .foregroundStyle(tint)
                                inline(rows[row][column]).font(.callout)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                }
                if rows.isEmpty {
                    inline(headers.joined(separator: " · ")).font(.callout)
                }
            }
        case .rule:
            Divider()
        }
    }

    private func inline(_ source: String) -> Text {
        var markdown = ""
        var start = source.startIndex
        var formulas: [(token: String, text: String)] = []
        for (index, span) in ReplyFormatting.inlineMathRanges(source).enumerated() {
            let token = "\u{E000}math\(index)\u{E001}"
            let text = Formula.parse(span.formula)?.inlineText ?? String(source[span.range])
            markdown.append(contentsOf: source[start..<span.range.lowerBound])
            markdown.append(contentsOf: token)
            start = span.range.upperBound
            formulas.append((token, text))
        }
        markdown.append(contentsOf: source[start...])
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        var value = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        for (token, text) in formulas {
            if let range = value.range(of: token) {
                var replacement = AttributedString(text)
                if let attributes = value[range].runs.first?.attributes {
                    replacement.mergeAttributes(attributes)
                }
                value.replaceSubrange(range, with: replacement)
            }
        }
        let unsafeLinks: [Range<AttributedString.Index>] = value.runs.compactMap { run in
            guard let link = run.link, !["https", "http"].contains(link.scheme?.lowercased() ?? "")
            else { return nil }
            return run.range
        }
        for range in unsafeLinks { value[range].link = nil }
        return Text(value)
    }
}

private struct EquationView: View {
    let formula: Formula
    @ScaledMetric(relativeTo: .body) private var baseSize: CGFloat = 15

    var body: some View {
        render(formula, size: baseSize)
            .fixedSize(horizontal: true, vertical: true)
            .accessibilityElement(children: .ignore)
    }

    private func render(_ formula: Formula, size: CGFloat) -> AnyView {
        switch formula {
        case .text(let value):
            AnyView(Text(value).font(.system(size: size, design: .serif)))
        case .row(let elements):
            AnyView(HStack(spacing: 1) {
                ForEach(elements.indices, id: \.self) { index in
                    render(elements[index], size: size)
                }
            })
        case .fraction(let numerator, let denominator):
            AnyView(VStack(spacing: 2) {
                render(numerator, size: size * 0.85)
                Rectangle().fill(.primary).frame(height: 0.75)
                render(denominator, size: size * 0.85)
            }.fixedSize(horizontal: true, vertical: false))
        case .radical(let expression, let index):
            AnyView(HStack(alignment: .top, spacing: 1) {
                if let index { render(index, size: size * 0.65) }
                Text("√").font(.system(size: size, design: .serif))
                VStack(spacing: 1) {
                    Rectangle().fill(.primary).frame(height: 0.75)
                    render(expression, size: size)
                }.fixedSize(horizontal: true, vertical: false)
            })
        case .scripts(let base, let lower, let upper):
            AnyView(HStack(alignment: upper == nil ? .top : lower == nil ? .bottom : .center, spacing: 1) {
                render(base, size: size)
                VStack(alignment: .leading, spacing: 0) {
                    if let upper { render(upper, size: size * 0.68) }
                    if let lower { render(lower, size: size * 0.68) }
                }.offset(y: lower == nil ? -size * 0.30 : upper == nil ? size * 0.40 : 0)
            })
        }
    }
}
