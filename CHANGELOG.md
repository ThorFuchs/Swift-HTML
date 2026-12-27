# Changelog

## Unreleased

- `HTMLNode.traverse(limits:enter:leave:)` walks a tree like `walk`, but can skip what is
  below a node and also reports the end of each node.
- `HTMLElement.tokens(of:)` reads attributes that hold a list of words, such as `class`.

## 0.4.0 — 2026-12-27

- `HTMLSanitizationResult.removedElementDetails` counts removed elements by name and
  separates elements that lost only their tags from elements removed with their content.
  The number and length of listed names are limited. `removedElements` is unchanged. (#10)
- `readableText(limits:maximumBytes:excluding:)` on `HTMLElement` and `HTMLNode` returns the
  text a reader sees, without elements the caller leaves out and without changing the
  document. `text()` is unchanged. (#9)
- `HTMLElement.tableGrid(maximumSlots:)` resolves `rowspan` and `colspan` into an
  `HTMLTableGrid` with every cell once, its position and its row group. (#8)
- No change to the Swift tools 6.4, platform or WASI requirements of 0.2.0.

## 0.3.0 — 2026-12-14

- Add `HTMLSanitizer` with allowlist `HTMLSanitizerPolicy` presets `.strict` and `.markdown`.
  `sanitizeTags(_:)` cleans markup tag by tag without balancing it, for raw HTML inside
  Markdown; `sanitizeFragment(_:)` also balances the result. Output never copies input
  markup: allowed tags are rewritten with escaped attributes, URL schemes are checked
  after entity decoding, and `script`, `style`, `iframe`, `svg`, `math`, event handlers,
  inline styles and `srcset` cannot be allowed by any policy. Input size is limited.
- The sanitizer is a `Sendable` value with a `String` in, `String` out API.
- Known issue: with pretty printing off, the backend can copy the source of misnested
  input unchanged, without the end tags the parser added. `sanitizeFragment(_:)`
  avoids this; `HTMLDocument` serialization is unchanged in 0.3.0.
- No change to the Swift tools 6.4, platform or WASI requirements of 0.2.0.

## 0.2.0 — 2026-11-21 (published)

- Raise Swift tools requirement to 6.4 (CI baseline 6.4.2), with macOS 15 as the deployment floor; align other Apple platform floors with supported Xcode 27 targets.
- Add owner-retaining, typed HTMLNode views for document, element, text, comment and data nodes, with indexed children and sibling/parent navigation.
- Add iterative preorder traversal, explicit postparse node/depth budgets, cancellation checks and a typed completion report.
- Add eight structural DOM tests (22 in total), DocC API guide, updated Linux/macOS CI and a WASI cross-build **plus actual runtime-executed public consumer** gate.
- The vendored SwiftSoup 2.14.4 tree is unchanged except for an exact, documented WASI-only NSLock shim; verification reverses that shim and checks original upstream hashes.
- Compatibility note: Swift tools 6.4 and higher Apple deployment floors are **breaking requirements relative to 0.1.1**, even though the existing public API is source-additive.
- Platform qualification is scoped to tested macOS 15 Intel, Linux x86_64 and WASI consumer execution. The optional Xcode 27 Apple cross-build matrix was skipped, not passed. See [release notes](Documentation/Releases/0.2.0.md) and [qualification](Documentation/Qualification/0.2.0.md).


## 0.1.1 — 2026-11-20

- Declare explicit Apple deployment targets required by the bundled backend,
  fixing SwiftPM builds that otherwise compile it for an unsupported OS version.
- Add macOS Intel and Apple-platform build checks and a macOS 15 consumer check.

## 0.1.0 — 2026-11-19

- Add document and body-context fragment parsing, CSS selection, text and
  attribute access, mutable elements, and HTML serialization.
- Add direct text-node inspection, parent access, and targeted text and HTML
  mutations for structured consumers such as SwiftMD.
- Bundle SwiftSoup 2.14.4 with an isolated backend module and include its MIT
  notices and the MIT notice for LRUCache as SwiftPM resources.
- License SwiftHTML's own code under Apache 2.0. Document trust boundaries,
  provenance, platforms tested, and binary redistribution considerations.
