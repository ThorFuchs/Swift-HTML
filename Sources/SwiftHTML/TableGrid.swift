// SPDX-License-Identifier: Apache-2.0

/// The rows and columns of a `table`, with `rowspan` and `colspan` resolved.
///
/// Get a grid from ``HTMLElement/tableGrid(maximumSlots:)``. It describes the
/// table at that moment and does not follow later changes of the document. Its
/// elements are live references into the document, so a grid is not `Sendable`.
///
/// Cells are placed as the HTML standard describes and browsers do it. Cells do
/// not reach beyond their row group. Rows of a `tfoot` come last, wherever it
/// stands. Rows of a table inside a cell belong to that table only.
public struct HTMLTableGrid {
    /// The kind of a group of rows.
    public enum RowGroupKind: Sendable, Equatable {
        /// Rows in a `thead`.
        case head
        /// Rows in a `tbody`, or directly in the table.
        case body
        /// Rows in a `tfoot`.
        case foot
    }

    /// Consecutive rows that belong together.
    public struct RowGroup {
        /// The kind of the group.
        public let kind: RowGroupKind
        /// The rows of the group. Never empty.
        public let rows: Range<Int>
        /// The `thead`, `tbody` or `tfoot`, or nil for rows directly in the table.
        public let element: HTMLElement?
    }

    /// A `td` or `th` and the slots it covers.
    public struct Cell {
        /// The `td` or `th`.
        public let element: HTMLElement
        /// The first row, counted from zero.
        public let row: Int
        /// The first column, counted from zero.
        public let column: Int
        /// The number of rows the cell covers, at least one.
        public let rowSpan: Int
        /// The number of columns the cell covers, from 1 to 1000.
        public let columnSpan: Int
        /// Whether the cell is a `th`.
        public let isHeader: Bool
        /// The kind of row group the cell is in.
        public let rowGroupKind: RowGroupKind
    }

    /// The first `caption` of the table.
    public let caption: HTMLElement?
    /// The number of `tr` elements, including those without cells.
    public let rowCount: Int
    /// The number of columns that cells reach. `col` elements do not count.
    public let columnCount: Int
    /// The groups that have rows, from top to bottom.
    public let rowGroups: [RowGroup]
    /// Every cell once, by row and then by column.
    public let cells: [Cell]

    /// For each slot, row by row, an index into `cells`, or -1 for none.
    private let slots: [Int32]

    /// The cell that covers a slot, or nil if there is none or the slot is
    /// outside the grid.
    ///
    /// Faulty markup can make two cells overlap. The slot then belongs to the
    /// one that comes first in ``cells``.
    public func cell(row: Int, column: Int) -> Cell? {
        guard row >= 0, row < rowCount, column >= 0, column < columnCount else { return nil }
        let index = Int(slots[row * columnCount + column])
        return index < 0 ? nil : cells[index]
    }
}

/// A table grid could not be produced.
public enum HTMLTableGridError: Error, Sendable, Equatable {
    /// The element is not a `table`.
    case notATable
    /// Rows times columns exceed the caller's limit.
    case tooManySlots(limit: Int)
}

extension HTMLElement {
    /// Resolves the rows, columns and spans of this `table`.
    ///
    /// Missing and invalid spans count as one. `colspan` is limited to 1000, and
    /// `rowspan`, including `rowspan="0"`, to the end of the row group.
    ///
    /// - Parameter maximumSlots: The largest allowed number of rows times
    ///   columns. It bounds the memory of the grid, because a few short tags can
    ///   describe a very large table.
    /// - Throws: ``HTMLTableGridError``, or `CancellationError` if the task is cancelled.
    public func tableGrid(maximumSlots: Int = 1_000_000) throws -> HTMLTableGrid {
        guard tagName == "table" else { throw HTMLTableGridError.notATable }
        let source = TableSource(self)
        let rowCount = source.groups.reduce(0) { $0 + $1.rows.count }

        var cells: [HTMLTableGrid.Cell] = []
        var rowGroups: [HTMLTableGrid.RowGroup] = []
        // For each column, the first row that no earlier cell covers.
        var freeFrom: [Int] = []
        var row = 0

        for group in source.groups {
            let groupEnd = row + group.rows.count
            rowGroups.append(.init(kind: group.kind, rows: row..<groupEnd, element: group.element))
            for rowElement in group.rows {
                try Task.checkCancellation()
                var column = 0
                for element in rowElement.childElements(named: ["td", "th"]) {
                    while column < freeFrom.count, freeFrom[column] > row { column += 1 }
                    let columnSpan = min(max(try element.span("colspan") ?? 1, 1), 1000)
                    let declaredRows = try element.span("rowspan") ?? 1
                    let rowSpan = declaredRows == 0 ? groupEnd - row : min(declaredRows, groupEnd - row)

                    let columnEnd = column + columnSpan
                    if columnEnd > freeFrom.count {
                        let (slotCount, overflow) = rowCount.multipliedReportingOverflow(by: columnEnd)
                        guard !overflow, slotCount <= maximumSlots else {
                            throw HTMLTableGridError.tooManySlots(limit: maximumSlots)
                        }
                        freeFrom.append(contentsOf: repeatElement(0, count: columnEnd - freeFrom.count))
                    }
                    for covered in column..<columnEnd {
                        freeFrom[covered] = max(freeFrom[covered], row + rowSpan)
                    }
                    cells.append(.init(
                        element: element, row: row, column: column, rowSpan: rowSpan, columnSpan: columnSpan,
                        isHeader: element.tagName == "th", rowGroupKind: group.kind
                    ))
                    column = columnEnd
                }
                row += 1
            }
        }
        return HTMLTableGrid(
            caption: source.caption, rowCount: rowCount, columnCount: freeFrom.count,
            rowGroups: rowGroups, cells: cells
        )
    }

    /// Direct child elements with one of the names, in order.
    fileprivate func childElements(named names: Set<String>) -> [HTMLElement] {
        let node = self.node
        return (0..<node.childCount).compactMap { index in
            guard let child = node.child(at: index)?.element, names.contains(child.tagName) else { return nil }
            return child
        }
    }

    /// Reads an attribute the way HTML reads non-negative integers: leading white
    /// space and a sign are allowed and anything after the digits is ignored.
    /// Returns nil if it is missing or invalid. Large values are cut off.
    fileprivate func span(_ name: String) throws -> Int? {
        guard let value = try attribute(name) else { return nil }
        var bytes = Substring(value).utf8.drop { [0x20, 0x09, 0x0A, 0x0C, 0x0D].contains($0) }
        let isNegative = bytes.first == UInt8(ascii: "-")
        if isNegative || bytes.first == UInt8(ascii: "+") { bytes = bytes.dropFirst() }
        let digits = bytes.prefix { $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }
        guard !digits.isEmpty else { return nil }
        var number = 0
        for digit in digits { number = min(number * 10 + Int(digit - UInt8(ascii: "0")), 65_534) }
        return isNegative && number > 0 ? nil : number
    }
}

extension HTMLTableGrid {
    fileprivate init(
        caption: HTMLElement?, rowCount: Int, columnCount: Int, rowGroups: [RowGroup], cells: [Cell]
    ) {
        self.caption = caption
        self.rowCount = rowCount
        self.columnCount = columnCount
        self.rowGroups = rowGroups
        self.cells = cells
        var slots = [Int32](repeating: -1, count: rowCount * columnCount)
        // Fill each column downward from the last covered row, so that every slot
        // is written once even if many cells overlap.
        var freeFrom = [Int](repeating: 0, count: columnCount)
        for (index, cell) in cells.enumerated() {
            let end = cell.row + cell.rowSpan
            for column in cell.column..<cell.column + cell.columnSpan where freeFrom[column] < end {
                for row in max(cell.row, freeFrom[column])..<end {
                    slots[row * columnCount + column] = Int32(index)
                }
                freeFrom[column] = end
            }
        }
        self.slots = slots
    }
}

/// The caption and rows of a table, in the order the grid numbers them.
private struct TableSource {
    struct Group {
        let kind: HTMLTableGrid.RowGroupKind
        let element: HTMLElement?
        var rows: [HTMLElement]
    }

    var caption: HTMLElement?
    var groups: [Group] = []

    init(_ table: HTMLElement) {
        var feet: [Group] = []
        var continuesLooseRows = false
        for child in table.childElements(named: ["caption", "thead", "tbody", "tfoot", "tr"]) {
            switch child.tagName {
            case "caption":
                if caption == nil { caption = child }
            case "tr":
                if continuesLooseRows {
                    groups[groups.count - 1].rows.append(child)
                } else {
                    groups.append(Group(kind: .body, element: nil, rows: [child]))
                    continuesLooseRows = true
                }
            default:
                continuesLooseRows = false
                let rows = child.childElements(named: ["tr"])
                if rows.isEmpty { continue }
                switch child.tagName {
                case "thead": groups.append(Group(kind: .head, element: child, rows: rows))
                case "tfoot": feet.append(Group(kind: .foot, element: child, rows: rows))
                default: groups.append(Group(kind: .body, element: child, rows: rows))
                }
            }
        }
        groups += feet
    }
}
