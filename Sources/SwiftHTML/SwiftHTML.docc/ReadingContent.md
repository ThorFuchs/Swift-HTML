# Reading text and tables

Get the text a reader sees, and the rows and columns of a table.

## Readable text

``HTMLElement/readableText(limits:maximumBytes:excluding:)`` returns the text of
an element without the elements you leave out. The document stays unchanged.

```swift
let document = try HTMLDocument.parseFragment("""
<p>The tower<sup class="reference">[1]</sup> is 330 m high.</p><ul><li>Paris</li><li>1889</li></ul>
""")
let text = try document.body!.readableText(limits: HTMLTraversalLimits()) { element in
    try element.attribute("class") == "reference"
}
// The tower is 330 m high.
// Paris
// 1889
```

- Blocks, list items, table rows and `br` start a new line. Table cells in a row
  are separated by a tab.
- White space is collapsed, except in `pre`. No-break spaces are kept.
- Elements that browsers never render, such as `script`, `style`, `template` and
  `head`, are always left out. SwiftHTML does not read style sheets, inline
  styles or the `hidden` attribute. Check those in your rule if they matter.
- ``HTMLTraversalLimits`` bounds the nodes and the depth, and `maximumBytes` the
  length of the text. The content of elements you leave out does not count.

``HTMLElement/text()`` still returns everything below an element on one line.

## Tables

``HTMLElement/tableGrid(maximumSlots:)`` resolves `rowspan` and `colspan` the way
browsers do. Every cell appears once, with its position and spans.

```swift
let document = try HTMLDocument.parseFragment("""
<table><tr><th rowspan="2">Year</th><th colspan="2">Visitors</th></tr>
<tr><th>Paid</th><th>Free</th></tr></table>
""")
let grid = try document.select("table").first!.tableGrid()
grid.rowCount                                       // 2
grid.columnCount                                    // 3
try grid.cell(row: 1, column: 0)?.element.text()    // Year
try grid.cell(row: 1, column: 2)?.element.text()    // Free
```

``HTMLTableGrid/rowGroups`` tells `thead`, `tbody` and `tfoot` apart, and
``HTMLTableGrid/caption`` is the caption. The grid does not guess which header
belongs to which cell.

A few short tags can describe a very large table. Rows times columns are
therefore limited, by default to one million, and a larger table throws
``HTMLTableGridError/tooManySlots(limit:)``.
