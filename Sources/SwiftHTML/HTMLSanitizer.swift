// SPDX-License-Identifier: Apache-2.0
internal import SwiftHTMLBackend

/// Which elements, attributes and URLs an ``HTMLSanitizer`` lets through.
///
/// A policy is an allowlist: everything it does not name is removed. Some
/// elements and attributes are never emitted, whatever a policy says, such as
/// `script`, `style`, `iframe`, `svg`, `math`, event handlers (`on*`), inline
/// `style` and `srcset`. Names are compared in lowercase.
public struct HTMLSanitizerPolicy: Sendable, Equatable {
    /// What happens to `id` attributes.
    public enum IDHandling: Sendable, Equatable {
        /// `id` attributes are removed.
        case remove
        /// Valid `id` values are kept unchanged.
        case keep
        /// Valid `id` values are kept behind a prefix, such as `user-content-`.
        case prefix(String)
    }

    /// Elements that may appear in the output, such as `p` or `a`.
    public var elements: Set<String>
    /// Attributes allowed on every allowed element, such as `title`.
    public var globalAttributes: Set<String>
    /// Further attributes allowed per element, such as `["a": ["href"]]`.
    public var attributes: [String: Set<String>]
    /// URL schemes allowed in `href`, `cite` and `longdesc`, such as `https`.
    public var linkSchemes: Set<String>
    /// URL schemes allowed in `src` and `poster`.
    public var imageSchemes: Set<String>
    /// Whether relative URLs, such as `images/a.png`, are allowed. Fragment
    /// links such as `#intro` are always allowed in link attributes.
    public var allowsRelativeURLs: Bool
    /// Whether `src` may be a base64 `data:` URL of a PNG, GIF, JPEG or WebP image.
    public var allowsDataImages: Bool
    /// What happens to `id` attributes that the policy allows.
    public var idHandling: IDHandling
    /// The largest input, in UTF-8 bytes, that is sanitized. Larger input throws.
    public var maximumInputBytes: Int

    /// Creates a policy. Names are lowercased.
    public init(
        elements: Set<String>,
        globalAttributes: Set<String> = [],
        attributes: [String: Set<String>] = [:],
        linkSchemes: Set<String> = ["https", "http", "mailto"],
        imageSchemes: Set<String> = ["https", "http"],
        allowsRelativeURLs: Bool = true,
        allowsDataImages: Bool = false,
        idHandling: IDHandling = .remove,
        maximumInputBytes: Int = 4 * 1024 * 1024
    ) {
        self.elements = Set(elements.map { $0.lowercased() })
        self.globalAttributes = Set(globalAttributes.map { $0.lowercased() })
        var lowered: [String: Set<String>] = [:]
        for (element, names) in attributes {
            lowered[element.lowercased(), default: []].formUnion(names.map { $0.lowercased() })
        }
        self.attributes = lowered
        self.linkSchemes = Set(linkSchemes.map { $0.lowercased() })
        self.imageSchemes = Set(imageSchemes.map { $0.lowercased() })
        self.allowsRelativeURLs = allowsRelativeURLs
        self.allowsDataImages = allowsDataImages
        self.idHandling = idHandling
        self.maximumInputBytes = maximumInputBytes
    }

    /// Inline formatting and absolute `https`/`mailto` links only. No images,
    /// relative URLs, ids or classes.
    public static let strict = HTMLSanitizerPolicy(
        elements: [
            "a", "abbr", "b", "br", "code", "del", "em", "i", "ins", "kbd", "mark",
            "q", "s", "samp", "small", "strong", "sub", "sup", "u", "var", "wbr",
        ],
        globalAttributes: ["title", "lang", "dir"],
        attributes: ["a": ["href"], "q": ["cite"], "del": ["cite", "datetime"], "ins": ["cite", "datetime"]],
        linkSchemes: ["https", "mailto"],
        imageSchemes: [],
        allowsRelativeURLs: false
    )

    /// The HTML people commonly write in Markdown documents: text structure,
    /// lists, tables, images, `details`/`summary`, `kbd`, `sup` and alignment.
    /// Allows relative URLs, ids and classes; no forms, media players, styles or scripts.
    public static let markdown = HTMLSanitizerPolicy(
        elements: [
            "a", "abbr", "b", "bdi", "bdo", "blockquote", "br", "caption", "center", "cite", "code",
            "col", "colgroup", "dd", "del", "details", "dfn", "div", "dl", "dt", "em", "figcaption",
            "figure", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "img", "ins", "kbd", "li",
            "mark", "ol", "p", "picture", "pre", "q", "rp", "rt", "ruby", "s", "samp", "small",
            "span", "strike", "strong", "sub", "summary", "sup", "table", "tbody", "td", "tfoot",
            "th", "thead", "time", "tr", "tt", "u", "ul", "var", "wbr",
        ],
        globalAttributes: ["title", "lang", "dir", "id", "class"],
        attributes: [
            "a": ["href"],
            "img": ["src", "alt", "width", "height", "align"],
            "blockquote": ["cite"], "q": ["cite"],
            "del": ["cite", "datetime"], "ins": ["cite", "datetime"], "time": ["datetime"],
            "details": ["open"],
            "ol": ["start", "type"], "ul": ["type"], "li": ["value"],
            "td": ["colspan", "rowspan", "align", "valign"],
            "th": ["colspan", "rowspan", "align", "valign", "abbr", "scope"],
            "tr": ["align", "valign"], "col": ["span", "align", "valign"], "colgroup": ["span"],
            "table": ["align"], "p": ["align"], "div": ["align"],
            "h1": ["align"], "h2": ["align"], "h3": ["align"],
            "h4": ["align"], "h5": ["align"], "h6": ["align"],
        ],
        linkSchemes: ["https", "http", "mailto"],
        imageSchemes: ["https", "http"],
        allowsRelativeURLs: true,
        idHandling: .keep
    )
}

/// The sanitizer could not process the input.
public enum HTMLSanitizerError: Error, Sendable, Equatable {
    /// The input is larger than the policy's ``HTMLSanitizerPolicy/maximumInputBytes``.
    case inputTooLarge(limit: Int)
    /// Balancing the sanitized markup failed in the parser.
    case balancing(String)
}

/// Which elements a sanitizer removed, counted by name.
///
/// An element inside content that was removed is not counted by itself: a
/// `script` within an `svg` is part of the one removed `svg`.
public struct HTMLRemovedElements: Sendable, Equatable {
    /// Start tags counted by lowercase element name.
    ///
    /// Names come from the input. At most ``maximumNames`` different names of at
    /// most ``maximumNameBytes`` bytes are listed, in the order they first
    /// appear in the input. All further elements are counted in ``other``.
    public struct Counts: Sendable, Equatable {
        /// The largest number of different names that are listed.
        public static let maximumNames = 64
        /// The longest name, in UTF-8 bytes, that is listed.
        public static let maximumNameBytes = 64

        /// The number of removed elements for each listed name.
        public private(set) var byName: [String: Int] = [:]
        /// Removed elements whose names are not listed.
        public private(set) var other = 0
        /// All removed elements, listed or not.
        public private(set) var total = 0

        init() {}

        mutating func add(_ name: String) {
            total += 1
            if let count = byName[name] {
                byName[name] = count + 1
            } else if byName.count < Self.maximumNames, name.utf8.count <= Self.maximumNameBytes {
                byName[name] = 1
            } else {
                other += 1
            }
        }
    }

    /// Elements that lost only their tags. Their content was sanitized and kept.
    public internal(set) var tagsOnly = Counts()
    /// Elements that were removed together with their content, such as `math`
    /// or `script`. Text can be missing from the output where they stood.
    public internal(set) var withContent = Counts()

    /// All removed elements.
    public var total: Int { tagsOnly.total + withContent.total }

    init() {}
}

/// Sanitized markup and what was removed to produce it.
public struct HTMLSanitizationResult: Sendable, Equatable {
    /// The sanitized HTML.
    public let html: String
    /// Start tags of elements that were removed, with or without their content.
    public var removedElements: Int { removedElementDetails.total }
    /// The removed elements by name, separated by whether their content was kept.
    public let removedElementDetails: HTMLRemovedElements
    /// Attributes that were removed from kept elements.
    public let removedAttributes: Int
    /// Comments, doctypes and processing instructions that were removed.
    public let removedOther: Int

    /// Whether anything was removed.
    public var removedAnything: Bool { removedElements + removedAttributes + removedOther > 0 }
}

/// Removes everything from untrusted HTML that a policy does not allow.
///
/// The sanitizer never copies markup from its input. It reads tags, checks
/// them against the ``HTMLSanitizerPolicy``, and writes new, normalized tags with
/// escaped attribute values. Text is copied with every `<` and `>` it does not
/// recognize as an allowed tag escaped, so its output can only contain the
/// elements and attributes the policy allows. Attribute values are decoded by
/// the HTML parser before URL schemes are checked.
///
/// The content of `script`, `style`, `textarea`, `title`, `iframe`, `noscript`,
/// `template`, `svg`, `math`, `object` and similar elements is removed with the
/// element. The tags of other elements that are not allowed are removed and
/// their content is kept. Comments are removed.
///
/// A sanitizer is a value and can be used from any isolation domain.
public struct HTMLSanitizer: Sendable {
    /// The policy this sanitizer applies.
    public let policy: HTMLSanitizerPolicy

    /// Creates a sanitizer for a policy.
    public init(policy: HTMLSanitizerPolicy = .markdown) {
        self.policy = policy
    }

    /// Sanitizes a piece of HTML tag by tag, without balancing it.
    ///
    /// Use this for markup that is part of a larger document, such as the raw
    /// HTML of one Markdown block or a single inline tag like `<kbd>` whose end
    /// tag comes later. Allowed start and end tags are kept even when they do not
    /// match, so the output need not be well-formed, and an allowed end tag can
    /// close an element of the surrounding document. The output is HTML, not XHTML.
    public func sanitizeTags(_ html: String) throws -> HTMLSanitizationResult {
        let bytes = Array(html.utf8)
        guard bytes.count <= policy.maximumInputBytes else {
            throw HTMLSanitizerError.inputTooLarge(limit: policy.maximumInputBytes)
        }
        var scanner = TagStreamSanitizer(bytes: bytes, policy: policy)
        scanner.run()
        return HTMLSanitizationResult(
            html: String(decoding: scanner.output, as: UTF8.self),
            removedElementDetails: scanner.removedElements,
            removedAttributes: scanner.removedAttributes,
            removedOther: scanner.removedOther
        )
    }

    /// Sanitizes a body fragment and returns balanced markup.
    ///
    /// The result of ``sanitizeTags(_:)`` is parsed in a body context and
    /// serialized again, so every element is closed and nested as an HTML
    /// parser would nest it.
    public func sanitizeFragment(_ html: String) throws -> HTMLSanitizationResult {
        let tags = try sanitizeTags(html)
        do {
            let document = try SwiftHTMLBackend.parseBodyFragment(tags.html)
            // The XHTML escape mode also turns off the backend's reuse of source
            // slices, which would copy misnested input such as `<p><b>x</p>`
            // without the end tags the parser added.
            document.outputSettings().prettyPrint(pretty: false).escapeMode(.xhtml)
            let balanced = try document.body()?.html() ?? ""
            return HTMLSanitizationResult(
                html: balanced,
                removedElementDetails: tags.removedElementDetails,
                removedAttributes: tags.removedAttributes,
                removedOther: tags.removedOther
            )
        } catch {
            throw HTMLSanitizerError.balancing(String(describing: error))
        }
    }
}

// MARK: - Fixed rules

enum SanitizerRules {
    /// Elements removed together with their content, ending at the next matching end tag.
    static let rawTextElements: Set<String> = [
        "script", "style", "textarea", "title", "xmp", "iframe", "noembed", "noframes", "noscript",
    ]
    /// Elements removed together with their content, counting nested elements of the same name.
    static let nestedContentElements: Set<String> = [
        "svg", "math", "template", "object", "applet", "select", "frameset", "head", "audio", "video",
    ]
    /// Elements no policy can allow. Those not listed above lose only their tags.
    static let neverAllowed: Set<String> = rawTextElements.union(nestedContentElements).union([
        "plaintext", "base", "basefont", "body", "button", "embed", "fencedframe", "form", "frame",
        "html", "image", "input", "isindex", "keygen", "link", "meta", "param", "portal",
        "source", "track", "option", "optgroup", "datalist", "output", "dialog",
    ])
    /// Attributes no policy can allow, besides every `on*` attribute.
    static let neverAllowedAttributes: Set<String> = [
        "style", "srcset", "srcdoc", "sizes", "action", "formaction", "background", "dynsrc", "lowsrc",
        "codebase", "data", "ping", "http-equiv", "is", "nonce", "xmlns", "autofocus", "popover",
        "contenteditable", "draggable", "tabindex", "accesskey", "slot", "part", "exportparts",
        "integrity", "crossorigin", "referrerpolicy", "usemap", "ismap", "manifest", "target",
    ]
    static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source",
        "track", "wbr",
    ]
    static let linkAttributes: Set<String> = ["href", "cite", "longdesc"]
    static let imageAttributes: Set<String> = ["src", "poster"]
}

// MARK: - Tag stream

private enum ASCII {
    static let lessThan: UInt8 = 0x3C, greaterThan: UInt8 = 0x3E, slash: UInt8 = 0x2F
    static let bang: UInt8 = 0x21, question: UInt8 = 0x3F, equals: UInt8 = 0x3D
    static let doubleQuote: UInt8 = 0x22, singleQuote: UInt8 = 0x27, hyphen: UInt8 = 0x2D

    static func isLetter(_ c: UInt8) -> Bool { (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A }
    static func isDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }
    static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D }
    static func lower(_ c: UInt8) -> UInt8 { c >= 0x41 && c <= 0x5A ? c | 0x20 : c }
}

struct TagStreamSanitizer {
    let bytes: [UInt8]
    let policy: HTMLSanitizerPolicy
    var index = 0
    var output: [UInt8] = []
    var removedElements = HTMLRemovedElements()
    var removedAttributes = 0
    var removedOther = 0

    init(bytes: [UInt8], policy: HTMLSanitizerPolicy) {
        self.bytes = bytes
        self.policy = policy
        output.reserveCapacity(bytes.count)
    }

    mutating func run() {
        var textStart = 0
        while index < bytes.count {
            switch bytes[index] {
            case ASCII.lessThan:
                output.append(contentsOf: bytes[textStart..<index])
                if !markup() {
                    output.append(contentsOf: Array("&lt;".utf8))
                    index += 1
                }
                textStart = index
            case ASCII.greaterThan:
                output.append(contentsOf: bytes[textStart..<index])
                output.append(contentsOf: Array("&gt;".utf8))
                index += 1
                textStart = index
            case 0:
                output.append(contentsOf: bytes[textStart..<index])
                output.append(contentsOf: [0xEF, 0xBF, 0xBD])
                index += 1
                textStart = index
            default:
                index += 1
            }
        }
        output.append(contentsOf: bytes[textStart..<bytes.count])
    }

    /// Handles markup at a `<`. Returns false, without moving, when it is text.
    private mutating func markup() -> Bool {
        let start = index
        guard start + 1 < bytes.count else { return false }
        let next = bytes[start + 1]
        if next == ASCII.bang {
            if matches("<!--", at: start) {
                index = find(Array("-->".utf8), from: start + 2).map { $0 + 3 } ?? bytes.count
            } else {
                index = find([ASCII.greaterThan], from: start + 2).map { $0 + 1 } ?? bytes.count
            }
            removedOther += 1
            return true
        }
        if next == ASCII.question {
            index = find([ASCII.greaterThan], from: start + 2).map { $0 + 1 } ?? bytes.count
            removedOther += 1
            return true
        }
        var cursor = start + 1
        let isEndTag = next == ASCII.slash
        if isEndTag { cursor += 1 }
        guard cursor < bytes.count, ASCII.isLetter(bytes[cursor]) else { return false }
        let nameStart = cursor
        while cursor < bytes.count,
              ASCII.isLetter(bytes[cursor]) || ASCII.isDigit(bytes[cursor]) || bytes[cursor] == ASCII.hyphen {
            cursor += 1
        }
        let name = String(decoding: bytes[nameStart..<cursor].map(ASCII.lower), as: UTF8.self)
        if cursor < bytes.count, !(ASCII.isSpace(bytes[cursor]) || bytes[cursor] == ASCII.slash
            || bytes[cursor] == ASCII.greaterThan) {
            return false
        }
        guard let close = tagEnd(from: cursor) else { return false }
        index = close + 1

        if isEndTag {
            if isAllowed(name), !SanitizerRules.voidElements.contains(name) {
                output.append(contentsOf: Array("</\(name)>".utf8))
            }
            return true
        }

        let selfClosing = close > cursor && bytes[close - 1] == ASCII.slash
        if name == "plaintext" {
            removedElements.withContent.add(name)
            index = bytes.count
            return true
        }
        if SanitizerRules.rawTextElements.contains(name) {
            removedElements.withContent.add(name)
            skipRawText(name)
            return true
        }
        if SanitizerRules.nestedContentElements.contains(name) {
            removedElements.withContent.add(name)
            if !(selfClosing && (name == "svg" || name == "math")) { skipNested(name) }
            return true
        }
        guard isAllowed(name) else {
            removedElements.tagsOnly.add(name)
            return true
        }
        writeStartTag(name, attributeBytes: bytes[cursor..<close])
        return true
    }

    private func isAllowed(_ name: String) -> Bool {
        policy.elements.contains(name) && !SanitizerRules.neverAllowed.contains(name)
    }

    /// The index of the `>` that ends a tag, ignoring `>` inside quoted attribute values.
    private func tagEnd(from start: Int) -> Int? {
        var cursor = start
        var quote: UInt8?
        while cursor < bytes.count {
            let c = bytes[cursor]
            if let open = quote {
                if c == open { quote = nil }
            } else if c == ASCII.greaterThan {
                return cursor
            } else if c == ASCII.doubleQuote || c == ASCII.singleQuote, followsEquals(cursor) {
                quote = c
            }
            cursor += 1
        }
        return nil
    }

    private func followsEquals(_ position: Int) -> Bool {
        var cursor = position - 1
        while cursor >= 0, ASCII.isSpace(bytes[cursor]) { cursor -= 1 }
        return cursor >= 0 && bytes[cursor] == ASCII.equals
    }

    private func matches(_ text: String, at position: Int) -> Bool {
        let pattern = Array(text.utf8)
        guard position + pattern.count <= bytes.count else { return false }
        for offset in 0..<pattern.count where ASCII.lower(bytes[position + offset]) != pattern[offset] {
            return false
        }
        return true
    }

    private func find(_ pattern: [UInt8], from start: Int) -> Int? {
        guard !pattern.isEmpty, start <= bytes.count - pattern.count else { return nil }
        var cursor = start
        while cursor + pattern.count <= bytes.count {
            if bytes[cursor] == pattern[0], Array(bytes[cursor..<cursor + pattern.count]) == pattern {
                return cursor
            }
            cursor += 1
        }
        return nil
    }

    /// Whether a tag named `name` (start or end) begins at `position`.
    private func tagNamed(_ name: String, at position: Int, endTag: Bool) -> Bool {
        let prefix = endTag ? "</" + name : "<" + name
        guard matches(prefix, at: position) else { return false }
        let after = position + prefix.utf8.count
        return after >= bytes.count || ASCII.isSpace(bytes[after]) || bytes[after] == ASCII.slash
            || bytes[after] == ASCII.greaterThan
    }

    private mutating func skipPastTag(at position: Int) {
        index = find([ASCII.greaterThan], from: position).map { $0 + 1 } ?? bytes.count
    }

    private mutating func skipRawText(_ name: String) {
        var cursor = index
        while cursor < bytes.count {
            if bytes[cursor] == ASCII.lessThan, tagNamed(name, at: cursor, endTag: true) {
                skipPastTag(at: cursor)
                return
            }
            cursor += 1
        }
        index = bytes.count
    }

    private mutating func skipNested(_ name: String) {
        var depth = 1
        var cursor = index
        while cursor < bytes.count {
            if bytes[cursor] == ASCII.lessThan {
                if tagNamed(name, at: cursor, endTag: true) {
                    depth -= 1
                    if depth == 0 {
                        skipPastTag(at: cursor)
                        return
                    }
                } else if tagNamed(name, at: cursor, endTag: false) {
                    depth += 1
                }
            }
            cursor += 1
        }
        index = bytes.count
    }

    // MARK: Attributes

    private mutating func writeStartTag(_ name: String, attributeBytes: ArraySlice<UInt8>) {
        var tag = "<" + name
        for (key, value) in Self.parseAttributes(attributeBytes) {
            guard let safe = AttributeRules.sanitize(element: name, key: key, value: value, policy: policy) else {
                removedAttributes += 1
                continue
            }
            tag += safe.isEmpty && key == "open" ? " open" : " \(key)=\"\(AttributeRules.escape(safe))\""
        }
        output.append(contentsOf: Array((tag + ">").utf8))
    }

    /// Decodes attributes the way the HTML parser does, on a neutral element.
    private static func parseAttributes(_ source: ArraySlice<UInt8>) -> [(String, String)] {
        guard source.contains(where: { !ASCII.isSpace($0) && $0 != ASCII.slash }) else { return [] }
        let markup = "<span " + String(decoding: source, as: UTF8.self) + ">"
        guard let document = try? SwiftHTMLBackend.parseBodyFragment(markup),
              let body = document.body(), body.childNodeSize() > 0,
              let span = body.childNode(0) as? SwiftHTMLBackend.Element,
              let attributes = span.getAttributes() else { return [] }
        return attributes.map { ($0.getKey().lowercased(), $0.getValue()) }
    }
}

// MARK: - Attribute values

enum AttributeRules {
    static func sanitize(element: String, key: String, value: String, policy: HTMLSanitizerPolicy) -> String? {
        guard isSimpleName(key), !key.hasPrefix("on"),
              !SanitizerRules.neverAllowedAttributes.contains(key) else { return nil }
        guard policy.globalAttributes.contains(key) || policy.attributes[element]?.contains(key) == true else {
            return nil
        }
        if SanitizerRules.linkAttributes.contains(key) {
            return URLRules.isAllowed(value, schemes: policy.linkSchemes, relative: policy.allowsRelativeURLs,
                                      fragments: true, dataImages: false) ? value : nil
        }
        if SanitizerRules.imageAttributes.contains(key) {
            return URLRules.isAllowed(value, schemes: policy.imageSchemes, relative: policy.allowsRelativeURLs,
                                      fragments: false, dataImages: policy.allowsDataImages) ? value : nil
        }
        switch key {
        case "id":
            guard isToken(value) else { return nil }
            switch policy.idHandling {
            case .remove: return nil
            case .keep: return value
            case .prefix(let prefix): return prefix + value
            }
        case "class":
            let names = value.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\u{0C}" })
                .map(String.init).filter(isToken)
            return names.isEmpty ? nil : names.joined(separator: " ")
        case "colspan", "rowspan", "span":
            return isNumber(value, maximumDigits: 4, signed: false, percent: false) && value != "0" ? value : nil
        case "start", "value":
            return isNumber(value, maximumDigits: 9, signed: true, percent: false) ? value : nil
        case "width", "height":
            return isNumber(value, maximumDigits: 5, signed: false, percent: true) ? value : nil
        case "align":
            return oneOf(value, ["left", "right", "center", "justify"])
        case "valign":
            return oneOf(value, ["top", "middle", "bottom", "baseline"])
        case "dir":
            return oneOf(value, ["ltr", "rtl", "auto"])
        case "scope":
            return oneOf(value, ["row", "col", "rowgroup", "colgroup"])
        case "type":
            if element == "ol" { return ["1", "a", "A", "i", "I"].contains(value) ? value : nil }
            if element == "ul" { return oneOf(value, ["disc", "circle", "square"]) }
            return nil
        case "open":
            return ""
        default:
            return value
        }
    }

    static func escape(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.utf8.count)
        for scalar in value.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "\"": result += "&quot;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\u{0}": result += "\u{FFFD}"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private static func isSimpleName(_ name: String) -> Bool {
        guard let first = name.utf8.first, ASCII.isLetter(first) else { return false }
        return name.utf8.allSatisfy { ASCII.isLetter($0) || ASCII.isDigit($0) || $0 == ASCII.hyphen }
    }

    /// Letters, digits, `-`, `_`, `.` and `:`; at most 200 bytes.
    private static func isToken(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 200 && value.utf8.allSatisfy {
            ASCII.isLetter($0) || ASCII.isDigit($0) || $0 == ASCII.hyphen || $0 == 0x5F || $0 == 0x2E || $0 == 0x3A
        }
    }

    private static func isNumber(_ value: String, maximumDigits: Int, signed: Bool, percent: Bool) -> Bool {
        var digits = Substring(value)
        if signed, digits.first == "-" { digits = digits.dropFirst() }
        if percent, digits.last == "%" { digits = digits.dropLast() }
        return !digits.isEmpty && digits.utf8.count <= maximumDigits && digits.utf8.allSatisfy(ASCII.isDigit)
    }

    private static func oneOf(_ value: String, _ options: [String]) -> String? {
        let lowered = value.lowercased()
        return options.contains(lowered) ? lowered : nil
    }
}

// MARK: - URLs

enum URLRules {
    /// Whether a decoded attribute value is a URL the policy allows.
    static func isAllowed(
        _ raw: String, schemes: Set<String>, relative: Bool, fragments: Bool, dataImages: Bool
    ) -> Bool {
        // URL parsers drop tabs and newlines anywhere and C0 controls and spaces at both ends.
        var scalars = Array(raw.unicodeScalars.filter { $0 != "\t" && $0 != "\n" && $0 != "\r" })
        while let first = scalars.first, first.value <= 0x20 { scalars.removeFirst() }
        while let last = scalars.last, last.value <= 0x20 { scalars.removeLast() }
        guard !scalars.isEmpty else { return false }
        var text = ""
        text.unicodeScalars.append(contentsOf: scalars)

        if let end = text.firstIndex(where: { $0 == ":" || $0 == "/" || $0 == "?" || $0 == "#" || $0 == "\\" }),
           text[end] == ":" {
            // A colon before any path, query or fragment: only a known scheme is
            // accepted. Anything else fails closed, such as a scheme hidden behind
            // an entity the backend parser does not decode.
            let candidate = text[..<end]
            guard isScheme(candidate) else { return false }
            let scheme = candidate.lowercased()
            if scheme == "data" { return dataImages && isDataImage(text) }
            return schemes.contains(scheme)
        }
        if text.hasPrefix("#") { return fragments || relative }
        let slashes: Set<Character> = ["/", "\\"]
        if text.count >= 2, slashes.contains(text.first!), slashes.contains(text[text.index(after: text.startIndex)]) {
            // Scheme-relative: a different host over the document's scheme.
            return relative && (schemes.contains("https") || schemes.contains("http"))
        }
        return relative
    }

    private static func isScheme(_ candidate: Substring) -> Bool {
        guard let first = candidate.utf8.first, ASCII.isLetter(first) else { return false }
        return candidate.utf8.allSatisfy { ASCII.isLetter($0) || ASCII.isDigit($0) || $0 == 0x2B || $0 == 0x2D || $0 == 0x2E }
    }

    private static func isDataImage(_ url: String) -> Bool {
        let lowered = url.lowercased()
        let types = ["png", "gif", "jpeg", "jpg", "webp"]
        guard let type = types.first(where: { lowered.hasPrefix("data:image/\($0);base64,") }) else { return false }
        let payload = lowered.dropFirst("data:image/\(type);base64,".count)
        return payload.utf8.allSatisfy {
            ASCII.isLetter($0) || ASCII.isDigit($0) || $0 == 0x2B || $0 == 0x2F || $0 == ASCII.equals || ASCII.isSpace($0)
        }
    }
}
