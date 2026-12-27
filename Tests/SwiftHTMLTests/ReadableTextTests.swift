// SPDX-License-Identifier: Apache-2.0
import XCTest
import SwiftHTML

final class ReadableTextTests: XCTestCase {
    private func text(
        _ html: String, excluding isExcluded: (HTMLElement) throws -> Bool = { _ in false }
    ) throws -> String {
        try XCTUnwrap(HTMLDocument.parseFragment(html).body).readableText(limits: .init(), excluding: isExcluded)
    }

    func testLeavesOutChosenElementsAndKeepsTheDocument() throws {
        let html = "<p>48° 51′ N<span class=\"geo\">48.858</span>, high<sup class=\"reference\"><a>[1]</a></sup>.</p>"
        let document = try HTMLDocument.parseFragment(html)
        let before = try document.html()
        let paragraph = try XCTUnwrap(document.select("p").first)
        var asked: [String] = []
        let result = try paragraph.readableText(limits: .init()) { element in
            asked.append(element.tagName)
            return try ["geo", "reference"].contains(element.attribute("class"))
        }
        XCTAssertEqual(result, "48° 51′ N, high.")
        XCTAssertEqual(asked, ["span", "sup"])
        XCTAssertEqual(try document.html(), before)
        XCTAssertEqual(try paragraph.text(), "48° 51′ N48.858, high[1].")
    }

    func testCollapsesWhiteSpace() throws {
        XCTAssertEqual(try text("  a \n\t b<b> c </b> d  "), "a b c d")
        XCTAssertEqual(try text("a <!-- x --> b"), "a b")
        XCTAssertEqual(try text("a&nbsp;&nbsp;b"), "a\u{A0}\u{A0}b")
        XCTAssertEqual(try text("a <i>x</i> b") { $0.tagName == "i" }, "a b")
        XCTAssertEqual(try text(" <p> </p> "), "")
    }

    func testSeparatesLines() throws {
        XCTAssertEqual(try text("<h1>T</h1>\n<p>a</p><p></p><div><div>b</div></div>c"), "T\na\nb\nc")
        XCTAssertEqual(try text("<ul><li>a</li> <li>b<ul><li>c</li></ul></li></ul>"), "a\nb\nc")
        XCTAssertEqual(try text("a <br> b<br><br>c<br>"), "a\nb\n\nc")
        XCTAssertEqual(try text("<p>a<br></p><p>b</p>"), "a\nb")
    }

    func testKeepsPreformattedText() throws {
        XCTAssertEqual(try text("<p>x</p><pre>\n  a\n\n    b  c\n</pre>y"), "x\n  a\n\n    b  c\ny")
        XCTAssertEqual(try text("<pre>a<b>  b\n</b> c</pre>"), "a  b\n c")
        let document = try HTMLDocument.parseFragment("<pre><code>a  b\n  c</code></pre>")
        let code = try XCTUnwrap(document.select("code").first)
        XCTAssertEqual(try code.readableText(limits: .init()), "a  b\n  c")
    }

    func testSeparatesTableCells() throws {
        XCTAssertEqual(try text("""
        <table><caption>C</caption>
          <tr><th>a</th> <th>b</th></tr>
          <tr><td></td><td><br></td><td><p>c</p><p>d</p></td><td><p>e</p></td><td></td></tr>
          <tr><td></td></tr>
          <tr><td>f</td></tr>
        </table>
        """), "C\na\tb\n\t\tc\nd\te\nf")
        XCTAssertEqual(try text("<table><tr><td>a<table><tr><td>x</td><td>y</td></tr></table></td><td>b</td></tr></table>"),
                       "a\nx\ty\tb")
    }

    func testNeverRenderedElements() throws {
        XCTAssertEqual(try text("a<script>s</script><style>t</style><template>u</template>b<p hidden>c</p>"), "ab\nc")
        let document = try HTMLDocument.parse("<title>T</title><body>x")
        XCTAssertEqual(try document.rootNode.readableText(limits: .init()), "x")
        XCTAssertEqual(try document.select("title").first?.readableText(limits: .init()), "T")
    }

    func testLimits() throws {
        let document = try HTMLDocument.parseFragment("<div><i><b>äb</b></i><u>c</u></div>")
        let div = try XCTUnwrap(document.select("div").first)
        XCTAssertEqual(try div.readableText(limits: .init(), maximumBytes: 4), "äbc")
        XCTAssertThrowsError(try div.readableText(limits: .init(), maximumBytes: 3)) {
            XCTAssertEqual($0 as? HTMLReadableTextError, .outputTooLarge(limit: 3))
        }
        // div, i, u and the text "c": the content of i is not visited.
        let four = try HTMLTraversalLimits(maximumNodes: 4, maximumDepth: 2)
        XCTAssertEqual(try div.readableText(limits: four) { $0.tagName == "i" }, "c")
        XCTAssertThrowsError(try div.readableText(limits: .init(maximumNodes: 4))) {
            XCTAssertEqual($0 as? HTMLTraversalError, .nodeLimit)
        }
        XCTAssertThrowsError(try div.readableText(limits: .init(maximumDepth: 2))) {
            XCTAssertEqual($0 as? HTMLTraversalError, .depthLimit)
        }
        struct RuleFailed: Error {}
        XCTAssertThrowsError(try div.readableText(limits: .init()) { _ in throw RuleFailed() }) {
            XCTAssertTrue($0 is RuleFailed)
        }
    }

    func testCancellation() async throws {
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            let document = try HTMLDocument.parseFragment("<p>a</p>")
            return try document.rootNode.readableText(limits: .init())
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }
}
