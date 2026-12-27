# Sanitizing

Remove everything from untrusted HTML that a policy does not allow.

## Overview

``HTMLSanitizer`` applies an allowlist ``HTMLSanitizerPolicy``. It never copies
markup from its input. It reads each tag, checks the element and its attributes,
and writes a new, normalized tag with escaped attribute values. Text is copied,
with every `<` and `>` that is not part of an allowed tag escaped. The output can
therefore only contain the elements and attributes the policy allows.

```swift
import SwiftHTML

let sanitizer = HTMLSanitizer(policy: .markdown)
let result = try sanitizer.sanitizeFragment(
    "<p onclick=x>Hi <a href='javascript:alert(1)'>you</a><script>alert(2)</script></p>"
)
print(result.html)              // <p>Hi <a>you</a></p>
print(result.removedAttributes) // 2
```

## See what was removed

``HTMLSanitizationResult/removedElementDetails`` counts removed elements by name
and separates those that lost only their tags from those that were removed with
their content. Check the second group to find out whether text is missing:

```swift
let result = try sanitizer.sanitizeFragment("<p>Area <math><mi>a</mi></math> in <font>red</font></p>")
result.removedElementDetails.withContent.byName // ["math": 1]
result.removedElementDetails.tagsOnly.byName    // ["font": 1]
result.removedElements                          // 2
```

Names come from the input, so their number and length are limited. Elements
beyond the limits are counted in ``HTMLRemovedElements/Counts/other``.

## Two modes

- ``HTMLSanitizer/sanitizeTags(_:)`` works tag by tag and does not balance the
  markup. Use it for markup that is part of a larger document, such as the raw
  HTML of one Markdown block. An opening `<details>` stays open, so content that
  follows in later blocks ends up inside it. An allowed end tag can close an
  element of the surrounding document; the output is HTML, not XHTML.
- ``HTMLSanitizer/sanitizeFragment(_:)`` sanitizes and then parses and serializes
  the result in a body context, so every element is closed.

## Policies

``HTMLSanitizerPolicy/markdown`` allows the HTML people commonly write in
Markdown: text structure, lists, tables, images, `details` and `summary`, `kbd`,
`sup`, `sub` and `align`, with relative URLs, ids and classes.
``HTMLSanitizerPolicy/strict`` allows inline formatting and absolute `https` or
`mailto` links only. Both are values you can change:

```swift
var policy = HTMLSanitizerPolicy.markdown
policy.idHandling = .prefix("user-content-")
policy.allowsDataImages = true
```

## Fixed rules

No policy can allow these:

- `script`, `style`, `textarea`, `title`, `iframe`, `noscript`, `template`,
  `svg`, `math`, `object`, `audio` and `video`, which are removed with their
  content.
- `form`, `input`, `button`, `embed`, `base`, `link`, `meta`, `html` and
  `body`, whose tags are removed.
- Event handler attributes (`on*`), `style`, `srcset`, `target`, `tabindex` and
  similar attributes, and any attribute name with characters other than
  letters, digits and `-`.

URLs in `href`, `cite`, `longdesc`, `src` and `poster` are checked after entity
decoding, with tabs, newlines and surrounding control characters removed the
way browsers do. A colon before any `/`, `?` or `#` must start a scheme the
policy allows. `data:` URLs are only accepted in `src`, only as base64 PNG, GIF,
JPEG or WebP, and only when ``HTMLSanitizerPolicy/allowsDataImages`` is set.

Comments, doctypes and processing instructions are removed. Input larger than
``HTMLSanitizerPolicy/maximumInputBytes`` throws
``HTMLSanitizerError/inputTooLarge(limit:)``.

## Limits

Sanitizing removes active content; it does not make a page look right. Combine
it with a Content Security Policy that blocks scripts, and decide separately
whether remote images may load. Classes and ids from untrusted input can match
your own CSS and fragment links; use ``HTMLSanitizerPolicy/IDHandling/prefix(_:)``
or remove them where that matters.
