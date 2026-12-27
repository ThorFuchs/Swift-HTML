# Getting started

Add SwiftHTML to a Swift package and parse your first fragment.

## Add the dependency

Use the **published SwiftHTML 0.4.0** package:

```swift
.package(url: "https://github.com/ThorFuchs/Swift-HTML.git", from: "0.4.0")
```

For an exact version pin, use `exact: "0.4.0"`. Readable text and table
grids need 0.4.0, and `HTMLSanitizer` needs 0.3.0;
the structural DOM alone works with `from: "0.2.0"`. Applications that
must remain on Swift 6.0 and the earlier deployment minimums can use
`exact: "0.1.1"` instead. See the
[0.4.0 release notes](https://github.com/ThorFuchs/Swift-HTML/blob/0.4.0/Documentation/Releases/0.4.0.md).

```swift
.product(name: "SwiftHTML", package: "Swift-HTML")
```

Releases 0.2.0 to 0.4.0 require **Swift tools 6.4+** (qualified on 6.4.2).
Declared Apple minimums: macOS 15, iOS 15, tvOS 15, watchOS 9,
Mac Catalyst 15 and visionOS 1. macOS 15 Intel and Linux x86_64 have
native test/consumer proof; WASI has executed a compiled public consumer.
The Xcode 27 simulator build matrix for other Apple platforms was skipped,
so these minimums are declarations, not full 0.2.0 runtime qualification.
0.1.1 retains its earlier compiler and platform contract.
See [Qualification 0.2.0](https://github.com/ThorFuchs/Swift-HTML/blob/main/Documentation/Qualification/0.2.0.md).

## Parse and select

```swift
import SwiftHTML

let document = try HTMLDocument.parseFragment("<p>Hello <strong>Swift</strong></p>")
if let element = try document.select("strong").first {
    print(try element.text()) // Swift
}
```

``HTMLDocument/parseFragment(_:)`` parses in an HTML body context. To parse a
whole document use ``HTMLDocument/parse(_:)``. Parsing can repair malformed
HTML, and does not sanitize the input.
