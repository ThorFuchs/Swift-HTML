// SPDX-License-Identifier: Apache-2.0

/// The readable text of a node could not be produced.
/// Traversal limits are reported as ``HTMLTraversalError``.
public enum HTMLReadableTextError: Error, Sendable, Equatable {
    /// The text is longer than the caller's limit, in UTF-8 bytes.
    case outputTooLarge(limit: Int)
}

extension HTMLNode {
    /// Returns the text below this node the way a reader sees it, without the
    /// elements the caller leaves out. The document is not changed.
    ///
    /// Blocks, list items, table rows and `br` start a new line, and table cells
    /// in a row are separated by a tab. Runs of white space become one space,
    /// except in `pre`. Blocks are never separated by empty lines; only
    /// consecutive `br` elements and `pre` content produce them. The result has
    /// no line breaks at its start or end.
    ///
    /// Elements that browsers never render, such as `head`, `script`, `style`
    /// and `template`, are always left out. Nothing else is: `hidden`
    /// attributes, inline styles and classes are up to `isExcluded`.
    ///
    /// - Parameters:
    ///   - limits: The traversal budget. The content of elements that are left
    ///     out does not count toward it.
    ///   - maximumBytes: The longest result, in UTF-8 bytes. Longer text throws
    ///     ``HTMLReadableTextError/outputTooLarge(limit:)``.
    ///   - isExcluded: Returns whether an element is left out with its content.
    ///     Called once for each element below this node, in document order, but
    ///     not for this node and not inside elements that are left out. It must
    ///     not change the tree.
    /// - Throws: ``HTMLReadableTextError``, ``HTMLTraversalError``,
    ///   `CancellationError`, or an error thrown by `isExcluded`.
    public func readableText(
        limits: HTMLTraversalLimits,
        maximumBytes: Int = 4 * 1024 * 1024,
        excluding isExcluded: (HTMLElement) throws -> Bool = { _ in false }
    ) throws -> String {
        var builder = ReadableTextBuilder(maximumBytes: maximumBytes)
        var preformattedDepth = 0
        var ancestor = parent
        while let current = ancestor {
            if current.name == "pre" { preformattedDepth = 1; break }
            ancestor = current.parent
        }

        var startsPreformatted = false
        try traverse(limits: limits, enter: { node, depth in
            let followsPreTag = startsPreformatted
            startsPreformatted = false
            if let text = node.wholeText {
                try builder.append(text, preformatted: preformattedDepth > 0, afterPreTag: followsPreTag)
                return .skipChildren
            }
            guard let element = node.element else {
                return node.kind == .document ? .visitChildren : .skipChildren
            }
            let name = element.tagName
            if depth > 0 {
                if ReadableTextRules.neverRendered.contains(name) { return .skipChildren }
                if try isExcluded(element) { return .skipChildren }
            }
            if name == "br" {
                builder.lineBreak()
            } else if name == "tr" {
                builder.rowBoundary()
            } else if name == "td" || name == "th" {
                builder.beginCell()
            } else if ReadableTextRules.blocks.contains(name) {
                builder.blockBoundary()
            }
            if name == "pre" {
                preformattedDepth += 1
                startsPreformatted = true
            }
            return .visitChildren
        }, leave: { node in
            guard let name = node.element?.tagName else { return }
            if name == "pre" { preformattedDepth -= 1 }
            if name == "tr" {
                builder.rowBoundary()
            } else if name == "td" || name == "th" {
                builder.endCell()
            } else if ReadableTextRules.blocks.contains(name) {
                builder.blockBoundary()
            }
        })
        return String(decoding: builder.output, as: UTF8.self)
    }
}

extension HTMLElement {
    /// Returns the text of this element the way a reader sees it, without the
    /// elements the caller leaves out. The document is not changed.
    ///
    /// See ``HTMLNode/readableText(limits:maximumBytes:excluding:)`` for the rules.
    public func readableText(
        limits: HTMLTraversalLimits,
        maximumBytes: Int = 4 * 1024 * 1024,
        excluding isExcluded: (HTMLElement) throws -> Bool = { _ in false }
    ) throws -> String {
        try node.readableText(limits: limits, maximumBytes: maximumBytes, excluding: isExcluded)
    }
}

private enum ReadableTextRules {
    static let neverRendered: Set<String> = [
        "head", "title", "script", "style", "template", "datalist", "iframe", "noembed", "noframes",
    ]
    /// Elements that start and end a line. Rows and cells are handled separately.
    static let blocks: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "caption", "center", "dd", "details",
        "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form",
        "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "hr", "html", "legend", "li",
        "listing", "main", "menu", "nav", "ol", "optgroup", "option", "p", "plaintext", "pre",
        "search", "section", "summary", "table", "tbody", "tfoot", "thead", "ul", "xmp",
    ]
}

/// Collects text and writes separators only once more text follows them.
private struct ReadableTextBuilder {
    let maximumBytes: Int
    private(set) var output: [UInt8] = []
    private var pendingLineBreaks = 0
    private var pendingTabs = 0
    private var pendingSpace = false
    /// Whether the current line has text.
    private var lineHasText = false
    /// Whether the current line has text since the last cell started.
    private var segmentHasText = false
    /// The state before each open cell, to undo separators from cells without text.
    private var openCells: [CellStart] = []

    private struct CellStart {
        let outputCount: Int
        let lineBreaks: Int
        let tabs: Int
        let lineHasText: Bool
    }

    init(maximumBytes: Int) { self.maximumBytes = maximumBytes }

    /// `afterPreTag`: whether the text directly follows a `pre` start tag, where
    /// browsers ignore one line break.
    mutating func append(_ text: String, preformatted: Bool, afterPreTag: Bool) throws {
        var bytes = Substring(text).utf8
        if afterPreTag {
            if bytes.first == 0x0D { bytes = bytes.dropFirst() }
            if bytes.first == 0x0A { bytes = bytes.dropFirst() }
        }
        var previousWasReturn = false
        for byte in bytes {
            let isReturn = byte == 0x0D
            defer { previousWasReturn = isReturn }
            if preformatted {
                if byte == 0x0A && previousWasReturn { continue }
                if byte == 0x0A || isReturn {
                    lineBreak()
                } else {
                    try write(byte)
                }
            } else if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0C || isReturn {
                if segmentHasText { pendingSpace = true }
            } else {
                try write(byte)
            }
        }
    }

    mutating func lineBreak() {
        pendingLineBreaks += 1
        startLine()
    }

    mutating func blockBoundary() {
        if segmentHasText { pendingLineBreaks += 1; startLine() }
        pendingSpace = false
    }

    mutating func rowBoundary() {
        if lineHasText { pendingLineBreaks += 1 }
        startLine()
    }

    mutating func beginCell() {
        openCells.append(CellStart(
            outputCount: output.count, lineBreaks: pendingLineBreaks, tabs: pendingTabs, lineHasText: lineHasText
        ))
    }

    mutating func endCell() {
        guard let start = openCells.popLast() else { return }
        if output.count > start.outputCount {
            // Line breaks that end the content of a cell do not separate it from the next cell.
            pendingLineBreaks = 0
            pendingTabs = 1
            lineHasText = true
        } else {
            pendingLineBreaks = start.lineBreaks
            pendingTabs = start.tabs + 1
            lineHasText = start.lineHasText
        }
        pendingSpace = false
        segmentHasText = false
    }

    private mutating func startLine() {
        pendingTabs = 0
        pendingSpace = false
        lineHasText = false
        segmentHasText = false
    }

    private mutating func write(_ byte: UInt8) throws {
        if pendingLineBreaks > 0 {
            if !output.isEmpty { try write(0x0A, count: pendingLineBreaks) }
            pendingLineBreaks = 0
        }
        if pendingTabs > 0 {
            try write(0x09, count: pendingTabs)
            pendingTabs = 0
        }
        if pendingSpace {
            try write(0x20, count: 1)
            pendingSpace = false
        }
        try write(byte, count: 1)
        lineHasText = true
        segmentHasText = true
    }

    private mutating func write(_ byte: UInt8, count: Int) throws {
        guard count <= maximumBytes - output.count else {
            throw HTMLReadableTextError.outputTooLarge(limit: maximumBytes)
        }
        output.append(contentsOf: repeatElement(byte, count: count))
    }
}
