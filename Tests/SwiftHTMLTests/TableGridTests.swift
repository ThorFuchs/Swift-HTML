// SPDX-License-Identifier: Apache-2.0
import XCTest
import SwiftHTML

final class TableGridTests: XCTestCase {
    private func grid(_ html: String, maximumSlots: Int = 1_000_000) throws -> HTMLTableGrid {
        let document = try HTMLDocument.parseFragment(html)
        return try XCTUnwrap(document.select("table").first).tableGrid(maximumSlots: maximumSlots)
    }

    /// One string per row, with the text of the covering cell or `.` for each slot.
    private func picture(_ grid: HTMLTableGrid) throws -> [String] {
        try (0..<grid.rowCount).map { row in
            try (0..<grid.columnCount).map { column in
                try grid.cell(row: row, column: column)?.element.text() ?? "."
            }.joined()
        }
    }

    func testSpansMoveFollowingCells() throws {
        let grid = try grid("""
        <table>
          <tr><th rowspan=2>a</th><th colspan=2>b</th><th>c</th></tr>
          <tr><td>d</td><td rowspan=2>e</td></tr>
          <tr><td>f</td><td>g</td><td>h</td></tr>
        </table>
        """)
        XCTAssertEqual(try picture(grid), ["abbc", "ade.", "fgeh"])
        XCTAssertEqual(grid.cells.count, 8)
        XCTAssertEqual(try grid.cells.map { try $0.element.text() }.joined(), "abcdefgh")
        XCTAssertEqual(grid.cells.map(\.isHeader), [true, true, true, false, false, false, false, false])
        let h = try XCTUnwrap(grid.cells.last)
        XCTAssertEqual([h.row, h.column, h.rowSpan, h.columnSpan], [2, 3, 1, 1])
        let b = grid.cells[1]
        XCTAssertEqual([b.row, b.column, b.rowSpan, b.columnSpan], [0, 1, 1, 2])
        XCTAssertNil(grid.cell(row: 1, column: 3))
        XCTAssertNil(grid.cell(row: -1, column: 0))
        XCTAssertNil(grid.cell(row: 3, column: 0))
        XCTAssertNil(grid.cell(row: 0, column: 4))
    }

    func testRowspansEndWithTheirRowGroup() throws {
        let grid = try grid("""
        <table>
          <tbody><tr><td rowspan=0>a</td><td>b</td></tr><tr><td>c</td></tr><tr></tr></tbody>
          <tbody><tr><td>d</td><td rowspan=99999999999999999999>e</td></tr><tr><td>f</td></tr></tbody>
          <tbody><tr><td>g</td></tr></tbody>
        </table>
        """)
        XCTAssertEqual(try picture(grid), ["ab", "ac", "a.", "de", "fe", "g."])
        XCTAssertEqual(grid.cells[0].rowSpan, 3)
        XCTAssertEqual(grid.rowGroups.map(\.rows), [0..<3, 3..<5, 5..<6])
    }

    func testRowGroupsAndCaption() throws {
        let grid = try grid("""
        <table><caption>Title</caption><thead><tr><th>h</th></tr></thead>
        <tfoot><tr><td>f</td></tr></tfoot><tbody></tbody><tbody><tr><td>b</td></tr></tbody></table>
        """)
        XCTAssertEqual(try grid.caption?.text(), "Title")
        XCTAssertEqual(try picture(grid), ["h", "b", "f"])
        XCTAssertEqual(grid.rowGroups.map(\.kind), [.head, .body, .foot])
        XCTAssertEqual(grid.rowGroups.map { $0.element?.tagName }, ["thead", "tbody", "tfoot"])
        XCTAssertEqual(grid.cells.map(\.rowGroupKind), [.head, .body, .foot])
        XCTAssertNil(try self.grid("<table><tr><td>a</td></tr></table>").caption)
    }

    func testRowsDirectlyInTheTable() throws {
        let document = try HTMLDocument.parseFragment("<table><tbody><tr><td>a</td></tr></tbody></table>")
        let table = try XCTUnwrap(document.select("table").first)
        try XCTUnwrap(document.select("tbody").first).insertHTMLBefore("<tr><td rowspan=0>x</td></tr><tr></tr>")
        try XCTSkipUnless(table.node.child(at: 0)?.name == "tr", "The parser added a tbody")
        let grid = try table.tableGrid()
        XCTAssertEqual(try picture(grid), ["x", "x", "a"])
        XCTAssertNil(grid.rowGroups[0].element)
    }

    func testNestedTablesAreSeparate() throws {
        let grid = try grid("<table><tr><td><table><tr><td>x</td><td>y</td></tr><tr><td>z</td></tr></table></td><td>b</td></tr></table>")
        XCTAssertEqual([grid.rowCount, grid.columnCount, grid.cells.count], [1, 2, 2])
        let inner = try XCTUnwrap(grid.cells[0].element.select("table").first).tableGrid()
        XCTAssertEqual(try picture(inner), ["xy", "z."])
    }

    func testInvalidSpans() throws {
        for (value, expected) in [
            ("", 1), ("0", 1), ("-2", 1), ("x", 1), (" +2", 2), ("2.9", 2), ("3px", 3), ("1000", 1000), ("5000", 1000),
            ("99999999999999999999999", 1000),
        ] {
            let grid = try grid("<table><tr><td colspan=\"\(value)\">a</td></tr></table>")
            XCTAssertEqual(grid.cells[0].columnSpan, expected, value)
            XCTAssertEqual(grid.columnCount, expected, value)
        }
        for (value, expected) in [("", 1), ("-1", 1), ("x", 1), ("0", 3), ("2", 2), ("70000", 3)] {
            let grid = try grid("<table><tr><td rowspan=\"\(value)\">a</td></tr><tr></tr><tr></tr></table>")
            XCTAssertEqual(grid.cells[0].rowSpan, expected, value)
        }
    }

    func testOverlappingCells() throws {
        let grid = try grid("""
        <table><tr><td>a</td><td rowspan=2>b</td></tr><tr><td colspan=3>c</td></tr><tr><td>d</td></tr></table>
        """)
        XCTAssertEqual(try picture(grid), ["ab.", "cbc", "d.."])
        XCTAssertEqual(grid.cells.count, 4)
        XCTAssertEqual(grid.cells[2].columnSpan, 3)
    }

    func testSlotLimit() throws {
        let wide = "<table>" + String(repeating: "<tr><td colspan=1000>", count: 20) + "</table>"
        XCTAssertEqual(try grid(wide, maximumSlots: 20_000).columnCount, 1000)
        XCTAssertThrowsError(try grid(wide, maximumSlots: 19_999)) {
            XCTAssertEqual($0 as? HTMLTableGridError, .tooManySlots(limit: 19_999))
        }
        let huge = "<table><tr>" + String(repeating: "<td colspan=1000>", count: 200)
            + String(repeating: "<tr>", count: 200) + "</table>"
        XCTAssertThrowsError(try grid(huge)) {
            XCTAssertEqual($0 as? HTMLTableGridError, .tooManySlots(limit: 1_000_000))
        }
    }

    func testEmptyTablesAndOtherElements() throws {
        let empty = try grid("<table></table>")
        XCTAssertEqual([empty.rowCount, empty.columnCount, empty.cells.count, empty.rowGroups.count], [0, 0, 0, 0])
        XCTAssertNil(empty.cell(row: 0, column: 0))
        let noCells = try grid("<table><tr></tr><tr></tr></table>", maximumSlots: 1)
        XCTAssertEqual([noCells.rowCount, noCells.columnCount], [2, 0])
        let document = try HTMLDocument.parseFragment("<p>a</p>")
        XCTAssertThrowsError(try XCTUnwrap(document.select("p").first).tableGrid()) {
            XCTAssertEqual($0 as? HTMLTableGridError, .notATable)
        }
    }
}
