import Foundation
import SwiftUI

/// Structured Markdown blocks for update release notes shown in Library -> Updates.
enum ReleaseNotesBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case bulletItem(indent: Int, text: String)
    case orderedItem(indent: Int, marker: String, text: String)
    case blockquote(text: String)
    case codeBlock(code: String)
    case divider
    case paragraph(text: String)
}

/// Lightweight, dependency-free Markdown block + inline parser tailored for
/// release notes (headings, nested unordered/ordered lists, blockquotes,
/// code blocks, dividers, paragraphs, bold, italic, inline code, links).
enum ReleaseNotesMarkdownParser {
    static func parse(_ markdown: String, strippingLeadingTitle: String? = nil) -> [ReleaseNotesBlock] {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [ReleaseNotesBlock] = []
        var index = 0
        var paragraphBuffer: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !joined.isEmpty {
                blocks.append(.paragraph(text: joined))
            }
            paragraphBuffer.removeAll()
        }

        while index < lines.count {
            let rawLine = lines[index]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            // Fenced code block (```)
            if trimmed.hasPrefix("```") {
                flushParagraph()
                index += 1
                var codeLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        index += 1
                        break
                    }
                    codeLines.append(candidate)
                    index += 1
                }
                let code = codeLines.joined(separator: "\n")
                if !code.isEmpty {
                    blocks.append(.codeBlock(code: code))
                }
                continue
            }

            // Horizontal rule (---, ***, ___)
            if isHorizontalRule(trimmed) {
                flushParagraph()
                blocks.append(.divider)
                index += 1
                continue
            }

            // ATX Heading (# ... ######)
            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            // Blockquote (> ...)
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoteLines: [String] = []
                while index < lines.count {
                    let qTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
                    guard qTrimmed.hasPrefix(">") else { break }
                    var content = String(qTrimmed.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoteLines.append(content)
                    index += 1
                }
                let text = quoteLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                if !text.isEmpty {
                    blocks.append(.blockquote(text: text))
                }
                continue
            }

            // Unordered list item (-, *, +) with nesting depth
            if let bullet = parseBullet(rawLine) {
                flushParagraph()
                var itemLines = [bullet.text]
                index += 1
                while index < lines.count {
                    let nextRaw = lines[index]
                    let nextTrimmed = nextRaw.trimmingCharacters(in: .whitespaces)
                    if nextTrimmed.isEmpty || nextTrimmed.hasPrefix("```") || isHorizontalRule(nextTrimmed)
                        || parseHeading(nextTrimmed) != nil || nextTrimmed.hasPrefix(">")
                        || parseBullet(nextRaw) != nil || parseOrdered(nextRaw) != nil {
                        break
                    }
                    // Indented continuation line belongs to the same bullet item.
                    if leadingSpaces(nextRaw) > bullet.spaces {
                        itemLines.append(nextTrimmed)
                        index += 1
                    } else {
                        break
                    }
                }
                blocks.append(.bulletItem(indent: bullet.indent, text: itemLines.joined(separator: " ")))
                continue
            }

            // Ordered list item (1. ...)
            if let ordered = parseOrdered(rawLine) {
                flushParagraph()
                var itemLines = [ordered.text]
                index += 1
                while index < lines.count {
                    let nextRaw = lines[index]
                    let nextTrimmed = nextRaw.trimmingCharacters(in: .whitespaces)
                    if nextTrimmed.isEmpty || nextTrimmed.hasPrefix("```") || isHorizontalRule(nextTrimmed)
                        || parseHeading(nextTrimmed) != nil || nextTrimmed.hasPrefix(">")
                        || parseBullet(nextRaw) != nil || parseOrdered(nextRaw) != nil {
                        break
                    }
                    if leadingSpaces(nextRaw) > ordered.spaces {
                        itemLines.append(nextTrimmed)
                        index += 1
                    } else {
                        break
                    }
                }
                blocks.append(.orderedItem(indent: ordered.indent, marker: ordered.marker, text: itemLines.joined(separator: " ")))
                continue
            }

            paragraphBuffer.append(trimmed)
            index += 1
        }

        flushParagraph()

        // Avoid repeating a top-level `# Nous Browser X.Y.Z` heading already shown in the update card header.
        if let leadingTitle = strippingLeadingTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !leadingTitle.isEmpty,
           case .heading(let level, let text) = blocks.first,
           level == 1,
           text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == leadingTitle {
            blocks.removeFirst()
        }

        return blocks
    }

    /// Parses inline Markdown (`**bold**`, `*italic*`, `` `code` ``, `[link](url)`, `~~strike~~`)
    /// into a styled `AttributedString` matching macOS Liquid Glass typography.
    static func attributedInline(
        _ text: String,
        baseFontSize: CGFloat = 12.5,
        codeBackground: Color = Color.primary.opacity(0.065)
    ) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard var attributed = try? AttributedString(markdown: text, options: options) else {
            return AttributedString(text)
        }

        for run in attributed.runs {
            let range = run.range
            let intent = run.inlinePresentationIntent ?? []
            let isBold = intent.contains(.stronglyEmphasized)
            let isItalic = intent.contains(.emphasized)
            let isCode = intent.contains(.code)
            let isStrikethrough = intent.contains(.strikethrough)

            if isCode {
                attributed[range].font = .system(
                    size: max(10.5, baseFontSize - 1),
                    weight: isBold ? .semibold : .medium,
                    design: .monospaced
                )
                attributed[range].foregroundColor = .primary
                attributed[range].backgroundColor = codeBackground
            } else if isBold && isItalic {
                attributed[range].font = .system(size: baseFontSize, weight: .semibold).italic()
                attributed[range].foregroundColor = .primary
            } else if isBold {
                attributed[range].font = .system(size: baseFontSize, weight: .semibold)
                attributed[range].foregroundColor = .primary
            } else if isItalic {
                attributed[range].font = .system(size: baseFontSize).italic()
            }

            if isStrikethrough {
                attributed[range].strikethroughStyle = .single
            }
            if run.link != nil {
                attributed[range].foregroundColor = .accentColor
            }
        }
        return attributed
    }

    // MARK: - Line helpers

    private static func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 2 }
            else { break }
        }
        return count
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { $0 != " " }
        guard compact.count >= 3, let first = compact.first, first == "-" || first == "*" || first == "_" else {
            return false
        }
        return compact.allSatisfy { $0 == first }
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return (level, title)
    }

    private static func parseBullet(_ line: String) -> (indent: Int, spaces: Int, text: String)? {
        let spaces = leadingSpaces(line)
        let stripped = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let marker = stripped.first, marker == "-" || marker == "*" || marker == "+" else {
            return nil
        }
        let afterMarker = stripped.dropFirst()
        guard afterMarker.first == " " || afterMarker.first == "\t" else { return nil }
        let text = afterMarker.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let indent = min(3, spaces / 2)
        return (indent, spaces, text)
    }

    private static func parseOrdered(_ line: String) -> (indent: Int, spaces: Int, marker: String, text: String)? {
        let spaces = leadingSpaces(line)
        let stripped = line.drop(while: { $0 == " " || $0 == "\t" })
        let digits = stripped.prefix(while: { $0.isNumber })
        guard !digits.isEmpty, digits.count <= 4 else { return nil }
        let afterDigits = stripped.dropFirst(digits.count)
        guard let punct = afterDigits.first, punct == "." || punct == ")" else { return nil }
        let afterPunct = afterDigits.dropFirst()
        guard afterPunct.first == " " || afterPunct.first == "\t" else { return nil }
        let text = afterPunct.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let indent = min(3, spaces / 2)
        return (indent, spaces, "\(digits).", text)
    }
}

/// Renders parsed Markdown release notes natively with clean visual hierarchy,
/// nested bullet alignment, bold emphasis, and subtle monospaced inline code styling.
struct ReleaseNotesMarkdownView: View {
    let markdown: String
    var leadingTitleToStrip: String? = nil
    @Environment(\.colorScheme) private var colorScheme

    private var blocks: [ReleaseNotesBlock] {
        ReleaseNotesMarkdownParser.parse(markdown, strippingLeadingTitle: leadingTitleToStrip)
    }

    private var codeBackground: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block, isFirst: index == 0)
            }
        }
        .font(.system(size: 12.5))
        .foregroundStyle(.secondary)
        .lineSpacing(3)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: ReleaseNotesBlock, isFirst: Bool) -> some View {
        switch block {
        case .heading(let level, let text):
            let size: CGFloat = level <= 1 ? 15 : (level == 2 ? 13.5 : 12.5)
            Text(ReleaseNotesMarkdownParser.attributedInline(text, baseFontSize: size, codeBackground: codeBackground))
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.top, isFirst ? 0 : 6)

        case .bulletItem(let indent, let text):
            HStack(alignment: .top, spacing: 8) {
                bulletGlyph(indent: indent)
                    .padding(.top, 6)
                Text(ReleaseNotesMarkdownParser.attributedInline(text, baseFontSize: 12.5, codeBackground: codeBackground))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(indent) * 18)

        case .orderedItem(let indent, let marker, let text):
            HStack(alignment: .top, spacing: 6) {
                Text(marker)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .frame(minWidth: 16, alignment: .trailing)
                Text(ReleaseNotesMarkdownParser.attributedInline(text, baseFontSize: 12.5, codeBackground: codeBackground))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(indent) * 18)

        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                Capsule()
                    .fill(Color.primary.opacity(0.18))
                    .frame(width: 2.5)
                Text(ReleaseNotesMarkdownParser.attributedInline(text, baseFontSize: 12.5, codeBackground: codeBackground))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 2)

        case .codeBlock(let code):
            Text(code)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(codeBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .divider:
            Divider()
                .padding(.vertical, 4)

        case .paragraph(let text):
            Text(ReleaseNotesMarkdownParser.attributedInline(text, baseFontSize: 12.5, codeBackground: codeBackground))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, isFirst ? 0 : 2)
        }
    }

    @ViewBuilder
    private func bulletGlyph(indent: Int) -> some View {
        if indent == 0 {
            Circle()
                .fill(Color.primary.opacity(0.45))
                .frame(width: 4.5, height: 4.5)
        } else {
            Circle()
                .strokeBorder(Color.primary.opacity(0.38), lineWidth: 1)
                .frame(width: 4.5, height: 4.5)
        }
    }
}
