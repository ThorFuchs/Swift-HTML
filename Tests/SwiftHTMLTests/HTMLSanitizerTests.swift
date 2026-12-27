// SPDX-License-Identifier: Apache-2.0
import XCTest
@testable import SwiftHTML

final class HTMLSanitizerTests: XCTestCase {
    private let markdown = HTMLSanitizer(policy: .markdown)
    private let strict = HTMLSanitizer(policy: .strict)

    private func tags(_ html: String, _ sanitizer: HTMLSanitizer? = nil) throws -> String {
        try (sanitizer ?? markdown).sanitizeTags(html).html
    }

    private func fragment(_ html: String, _ sanitizer: HTMLSanitizer? = nil) throws -> String {
        try (sanitizer ?? markdown).sanitizeFragment(html).html
    }

    // MARK: Kept markup

    func testKeepsAllowedMarkupNormalized() throws {
        XCTAssertEqual(try tags("<P ALIGN=Center>Hi <b>there</b></P>"), "<p align=\"center\">Hi <b>there</b></p>")
        XCTAssertEqual(try tags("<a href='https://example.com/?a=1&amp;b=2' title=\"x\">x</a>"),
                       "<a href=\"https://example.com/?a=1&amp;b=2\" title=\"x\">x</a>")
        XCTAssertEqual(try tags("<details open><summary>More</summary>"), "<details open><summary>More</summary>")
        XCTAssertEqual(try tags("<br/><hr>"), "<br><hr>")
        XCTAssertEqual(try tags("<img src=\"images/a.png\" alt=\"A > B\" width=\"120\">"),
                       "<img src=\"images/a.png\" alt=\"A &gt; B\" width=\"120\">")
    }

    func testUnbalancedTagsStayUnbalanced() throws {
        XCTAssertEqual(try tags("<kbd>"), "<kbd>")
        XCTAssertEqual(try tags("</kbd>"), "</kbd>")
        XCTAssertEqual(try tags("</details>"), "</details>")
        XCTAssertEqual(try fragment("<details><summary>X"), "<details><summary>X</summary></details>")
        XCTAssertEqual(try fragment("<p>a<b>b</p>c</b>"), "<p>a<b>b</b></p><b>c</b>")
    }

    func testTextIsKeptAndStrayBracketsEscaped() throws {
        XCTAssertEqual(try tags("1 < 2 > 0 &amp; &copy; Grüße 🙂"), "1 &lt; 2 &gt; 0 &amp; &copy; Grüße 🙂")
        XCTAssertEqual(try tags("<a href=\"x"), "&lt;a href=\"x")
        XCTAssertEqual(try tags("<3 and </ >"), "&lt;3 and &lt;/ &gt;")
        XCTAssertEqual(try tags("a\u{0}b"), "a\u{FFFD}b")
    }

    // MARK: Removed markup

    func testRemovesScriptsStylesAndTheirContent() throws {
        XCTAssertEqual(try tags("a<script>alert(1)</script>b"), "ab")
        XCTAssertEqual(try tags("a<SCRIPT type=module>alert('</p>')</ScRiPt >b"), "ab")
        XCTAssertEqual(try tags("a<style>body{}</style>b"), "ab")
        XCTAssertEqual(try tags("a<script>never closed"), "a")
        XCTAssertEqual(try tags("a<textarea><b>x</b></textarea>b"), "ab")
        XCTAssertEqual(try tags("a<noscript><p>x</p></noscript>b"), "ab")
        XCTAssertEqual(try tags("a<iframe src=//evil></iframe>b"), "ab")
        XCTAssertEqual(try tags("a<plaintext>rest <b>"), "a")
    }

    func testRemovesForeignContentWithNesting() throws {
        XCTAssertEqual(try tags("a<svg><svg></svg><script>x</script></svg>b"), "ab")
        XCTAssertEqual(try tags("a<svg/>b"), "ab")
        XCTAssertEqual(try tags("a<math><mi>x</mi></math>b"), "ab")
        XCTAssertEqual(try tags("a<template><img src=x onerror=alert(1)></template>b"), "ab")
        XCTAssertEqual(try tags("a<object data=x><embed src=y></object>b"), "ab")
    }

    func testUnwrapsUnknownElementsAndDropsComments() throws {
        XCTAssertEqual(try tags("<font color=red>red</font>"), "red")
        XCTAssertEqual(try tags("<form action=x><p>in</p></form>"), "<p>in</p>")
        XCTAssertEqual(try tags("a<!-- c -->b<!-->c<!DOCTYPE html>d<?xml x?>e"), "abcde")
        XCTAssertEqual(try tags("a<!-- never closed"), "a")
        XCTAssertEqual(try tags("<custom-el>x</custom-el>"), "x")
    }

    func testRemovesEventHandlersAndDangerousAttributes() throws {
        XCTAssertEqual(try tags("<img src=x.png onerror=alert(1)>"), "<img src=\"x.png\">")
        XCTAssertEqual(try tags("<p style=\"color:red\" onclick='x' data-x=1 tabindex=1>t</p>"), "<p>t</p>")
        XCTAssertEqual(try tags("<a href=x target=_blank ping=y>t</a>"), "<a href=\"x\">t</a>")
        XCTAssertEqual(try tags("<img srcset=\"x 1x\" src=y>"), "<img src=\"y\">")
        let result = try markdown.sanitizeTags("<p onclick=x style=y>t</p><script>s</script>")
        XCTAssertEqual(result.removedAttributes, 2)
        XCTAssertEqual(result.removedElements, 1)
        XCTAssertTrue(result.removedAnything)
    }

    func testReportsRemovedElementsByName() throws {
        let html = "<FONT>a</FONT><font>b</font><math><mi>x</mi></math><math/>"
            + "<svg><script>s</script></svg><script>t</script><input><p>c</p>"
        for result in [try markdown.sanitizeTags(html), try markdown.sanitizeFragment(html)] {
            let details = result.removedElementDetails
            XCTAssertEqual(details.tagsOnly.byName, ["font": 2, "input": 1])
            XCTAssertEqual(details.withContent.byName, ["math": 2, "svg": 1, "script": 1])
            XCTAssertEqual(details.tagsOnly.other, 0)
            XCTAssertEqual(details.withContent.other, 0)
            XCTAssertEqual(details.tagsOnly.total, 3)
            XCTAssertEqual(details.withContent.total, 4)
            XCTAssertEqual(result.removedElements, 7)
        }
        XCTAssertEqual(try markdown.sanitizeTags("a<plaintext>b<i>").removedElementDetails.withContent.byName,
                       ["plaintext": 1])
        XCTAssertEqual(try markdown.sanitizeTags("<p>a</p>").removedElements, 0)
        XCTAssertNotEqual(try markdown.sanitizeTags("<font></font>"), try markdown.sanitizeTags("<blink></blink>"))
    }

    func testRemovedElementNamesAreLimited() throws {
        typealias Counts = HTMLRemovedElements.Counts
        let longest = String(repeating: "a", count: Counts.maximumNameBytes)
        var html = "<\(longest)><\(longest)a>"
        for number in 0..<100 { html += "<x-\(number)>" }
        html += "<x-0><math></math>"
        let result = try markdown.sanitizeTags(html)
        let counts = result.removedElementDetails.tagsOnly
        XCTAssertEqual(counts.byName.count, Counts.maximumNames)
        XCTAssertEqual(counts.byName[longest], 1)
        XCTAssertNil(counts.byName[longest + "a"])
        XCTAssertEqual(counts.byName["x-0"], 2)
        XCTAssertEqual(counts.byName.values.reduce(0, +) + counts.other, counts.total)
        XCTAssertEqual(counts.total, 103)
        // Made-up names cannot push out elements that were removed with content.
        XCTAssertEqual(result.removedElementDetails.withContent.byName, ["math": 1])
        XCTAssertEqual(result.removedElements, 104)
    }

    func testAttributesCannotBreakOutOfTags() throws {
        XCTAssertEqual(try tags("<a title='\"><script>alert(1)</script>'>x</a>"),
                       "<a title=\"&quot;&gt;&lt;script&gt;alert(1)&lt;/script&gt;\">x</a>")
        XCTAssertEqual(try tags("<img alt=\"a>b\" src=c>"), "<img alt=\"a&gt;b\" src=\"c\">")
    }

    // MARK: URLs

    func testRejectsScriptURLsInAllSpellings() throws {
        for value in [
            "javascript:alert(1)", "JaVaScRiPt:alert(1)", " javascript:alert(1)", "java\tscript:alert(1)",
            "java&#x09;script:alert(1)", "&#106;avascript:alert(1)", "jav&NewLine;ascript:alert(1)",
            "\u{1}javascript:alert(1)", "vbscript:msgbox(1)", "data:text/html,<script>alert(1)</script>",
            "data:image/svg+xml;base64,PHN2Zz4=", "file:///etc/passwd",
        ] {
            XCTAssertEqual(try tags("<a href=\"\(value)\">x</a>"), "<a>x</a>", value)
            XCTAssertEqual(try tags("<img src=\"\(value)\">"), "<img>", value)
        }
    }

    func testAllowsPolicyURLs() throws {
        XCTAssertEqual(try tags("<a href=\"#intro\">x</a>"), "<a href=\"#intro\">x</a>")
        XCTAssertEqual(try tags("<a href=\"mailto:a@b.c\">x</a>"), "<a href=\"mailto:a@b.c\">x</a>")
        XCTAssertEqual(try tags("<a href=\"docs/a:b.md\">x</a>"), "<a href=\"docs/a:b.md\">x</a>")
        XCTAssertEqual(try tags("<a href=\"#intro\">x</a>", strict), "<a href=\"#intro\">x</a>")
        XCTAssertEqual(try tags("<a href=\"docs/a.md\">x</a>", strict), "<a>x</a>")
        XCTAssertEqual(try tags("<a href=\"http://example.com\">x</a>", strict), "<a>x</a>")
        XCTAssertEqual(try tags("<a href=\"//example.com\">x</a>", strict), "<a>x</a>")
    }

    func testDataImagesOnlyWhenEnabled() throws {
        let png = "data:image/png;base64,iVBORw0KGgo="
        XCTAssertEqual(try tags("<img src=\"\(png)\">"), "<img>")
        var policy = HTMLSanitizerPolicy.markdown
        policy.allowsDataImages = true
        XCTAssertEqual(try tags("<img src=\"\(png)\">", HTMLSanitizer(policy: policy)), "<img src=\"\(png)\">")
        XCTAssertEqual(try tags("<a href=\"\(png)\">x</a>", HTMLSanitizer(policy: policy)), "<a>x</a>")
    }

    // MARK: Values

    func testValidatesConstrainedValues() throws {
        XCTAssertEqual(try tags("<td colspan=2 rowspan=0 align=evil valign=TOP>"), "<td colspan=\"2\" valign=\"top\">")
        XCTAssertEqual(try tags("<ol start=-3 type=i><li value=x>"), "<ol start=\"-3\" type=\"i\"><li>")
        XCTAssertEqual(try tags("<img width=50% height=\"10px\">"), "<img width=\"50%\">")
        XCTAssertEqual(try tags("<p class=\"note  big<x>\" dir=RTL>"), "<p class=\"note\" dir=\"rtl\">")
    }

    func testIDHandling() throws {
        XCTAssertEqual(try tags("<h2 id=\"setup\">"), "<h2 id=\"setup\">")
        XCTAssertEqual(try tags("<h2 id=\"a b\">"), "<h2>")
        var policy = HTMLSanitizerPolicy.markdown
        policy.idHandling = .prefix("user-content-")
        XCTAssertEqual(try tags("<h2 id=\"setup\">", HTMLSanitizer(policy: policy)), "<h2 id=\"user-content-setup\">")
        policy.idHandling = .remove
        XCTAssertEqual(try tags("<h2 id=\"setup\">", HTMLSanitizer(policy: policy)), "<h2>")
    }

    func testPolicyCannotAllowForbiddenMarkup() throws {
        let policy = HTMLSanitizerPolicy(
            elements: ["script", "iframe", "svg", "form", "input", "p"],
            globalAttributes: ["onclick", "style", "srcset", "title"]
        )
        let sanitizer = HTMLSanitizer(policy: policy)
        XCTAssertEqual(try tags("<script>x</script><iframe></iframe><svg></svg><form><input></form><p onclick=x style=y title=t>",
                                sanitizer), "<p title=\"t\">")
    }

    func testStrictPolicy() throws {
        XCTAssertEqual(try tags("<p><b>x</b><img src=https://a/b.png></p>", strict), "<b>x</b>")
        XCTAssertEqual(try tags("<span id=a class=b>x</span>", strict), "x")
    }

    // MARK: Limits and invariants

    func testInputLimit() throws {
        var policy = HTMLSanitizerPolicy.markdown
        policy.maximumInputBytes = 4
        XCTAssertThrowsError(try HTMLSanitizer(policy: policy).sanitizeTags("12345")) {
            XCTAssertEqual($0 as? HTMLSanitizerError, .inputTooLarge(limit: 4))
        }
    }

    func testOutputIsStableAndHasNoForbiddenElements() throws {
        let inputs = [
            "<p>a<b>b</p>c</b>", "<table><tr><td>x<script>y</script></td></tr></table>",
            "<a href=\"https://x\"><img src=\"y.png\" onerror=\"z\"></a>",
            "<div><style>@import 'x'</style><details><summary>s</summary>t</details></div>",
            "<ul><li>a<li>b</ul><x-y onclick=1>z</x-y>", "<<script>>alert(1)<</script>",
            "<scr<script>ipt>alert(1)</scr</script>ipt>", "<img src=\"x\"/onerror=alert(1)>",
            "<svg><p><style><img src=x onerror=alert(1)></style></p></svg>",
            "<math><mtext><table><mglyph><style><img src=x onerror=alert(1)>",
            "<noscript><p title=\"</noscript><img src=x onerror=alert(1)>\">",
        ]
        for input in inputs {
            let once = try fragment(input)
            XCTAssertEqual(try fragment(once), once, input)
            let document = try HTMLDocument.parseFragment(once)
            XCTAssertTrue(try document.select("script, style, svg, math, iframe, noscript, template, form").isEmpty, input)
            XCTAssertTrue(try document.select("[onerror], [onclick], [style]").isEmpty, input)
            XCTAssertFalse(once.lowercased().contains("<script"), input)
        }
    }

    func testSanitizerIsSendable() async throws {
        let sanitizer = markdown
        let html = try await Task.detached { try sanitizer.sanitizeTags("<b onclick=x>y</b>").html }.value
        XCTAssertEqual(html, "<b>y</b>")
    }
}
