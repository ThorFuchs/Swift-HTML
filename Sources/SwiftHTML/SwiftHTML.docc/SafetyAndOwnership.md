# Safety and ownership

Understand what parsing, mutation, and element references do and do not provide.

## Input and output trust

Parsing, selecting and serializing do not sanitize HTML, URLs, CSS, scripts,
or SVG. To clean untrusted markup, use ``HTMLSanitizer`` (see <doc:Sanitizing>);
the DOM APIs themselves never sanitize. Only pass markup to HTML insertion APIs when it is appropriate
for the caller's trust boundary. Text and attribute setters are not general
HTML sanitizers, particularly for raw-text elements such as `script` or
`style`. SwiftHTML does not offer byte-preserving SVG insertion.

The package does not enforce time, memory, or document-size limits. A caller
processing untrusted or large documents must choose appropriate external limits
and isolation.

## Shared tree and concurrency

``HTMLDocument`` and ``HTMLElement`` refer to a mutable tree and are not
`Sendable`. Keep each tree within one isolation domain or synchronize all
access externally. An element retains its owning document. Detached parent links
are weak; retain an ancestor explicitly if a detached subtree must outlive
other references.

## Errors

``HTMLFailure`` distinguishes parser, selector, and operation failures. Its
underlying strings are diagnostic details, not a stable error-message API.

## Structural DOM and isolation

Introduced in 0.2.0, live `HTMLNode` views retain the same
mutable document as `HTMLElement` and are equally non-Sendable. The bounded
`walk(limits:_:)` callback must not mutate the document: even if child-count
changes are detected, equally sized reorderings and text edits cannot be
safely supported during traversal. Capture an independent checked Sendable
projection before crossing actor boundaries. Postparse traversal limits do
not constrain parser peak memory or execution time; bound inputs separately.
