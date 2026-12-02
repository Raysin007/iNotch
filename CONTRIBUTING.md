# Contributing to iNotch

Thanks for looking. iNotch is a small project built part time. Issues, bug
reports and ideas are welcome now. Pull requests from outside the project are
not accepted yet, see [Licence and CLA](#licence-and-cla) at the end.

## Build and test

Requirements: macOS 14 or later, Swift 5.9 or later. The Command Line Tools are
enough; you do not need Xcode.

```bash
xcode-select --install          # once, if you have no compiler yet
swift build                     # builds the app and the notch command
swift test                      # runs the swift-testing suites
swift run NotchApp              # starts the app, quit from the menu bar icon
NOTCH_DEBUG=1 swift run NotchApp   # same, with log lines on stderr
```

The CLI ends up at `.build/debug/notch`. To test it against a second copy of the
app without touching your real one, point both at another socket:

```bash
export NOTCH_SOCKET="$PWD/.build/dev.sock"
NOTCH_DEBUG=1 .build/debug/NotchApp &
.build/debug/notch ping
```

For the bundled app (needed for `notch://` links and the calendar feature) run
`Scripts/bundle.sh` and open `dist/iNotch.app`.

## The no Xcode caveat

The project is developed on a machine with Command Line Tools only. With this
SDK, SwiftUI's `@State` is a macro whose plugin ships only inside Xcode, so
`@State` does not compile here. Do not write `@State`.

Use the stand in from `Sources/NotchCore/Theme/NotchTheme.swift` instead:

```swift
@StateObject private var hover = Local(false)
// read: hover.value     write: hover.value = true
```

`@StateObject`, `@ObservedObject`, `@Binding`, `@Environment`, `@AppStorage`
and `@Observable` all work. If you do have Xcode, please still use `Local` so
the project keeps building for everyone.

Tests use swift-testing (`import Testing`, `@Suite`, `@Test`, `#expect`). XCTest
is not available in this setup. App code is tested with
`@testable import NotchCore`; new test files go in `Tests/NotchAppTests/`, or in
`Tests/NotchProtocolTests/` for the wire protocol.

## Where things live

- `Sources/NotchProtocol/` is shared by the app and the CLI. Changing the wire
  format means bumping `Response.currentVersion` and updating `docs/PROTOCOL.md`.
- `Sources/NotchCore/` is the app. The core files (`NotchViewModel`,
  `NotchView`, `NotchTheme`, `NotchModels`, `NotchServices`, `NotchController`,
  `AppDelegate`, `NotchLog`) define the shape, the state machine and the look.
  Feature folders (`Activities`, `Media`, `HUD`, `Shelf`, `Calendar`) fill the
  slots the core gives them.
- Every colour, spacing, radius, font and animation comes from `NotchTheme`.
  Views do not use literal values.
- Anything clickable is a `Button` with `NotchButtonStyle` or
  `NotchIconButtonStyle`. Empty states and failures are one `NotchHint` line,
  never an alert or a modal.

More in `docs/ARCHITECTURE.md`.

## Style rules

- Plain, human writing in code comments, docs and strings. Short sentences.
- No em dashes. The long dash character (Unicode U+2014) must not appear
  anywhere in the repository. Use a comma, a colon or a new sentence.
- The maintainer comes from web work and is new to Swift. When a Swift concept
  first appears in a file, add a one or two line `// Swift note:` comment that
  explains it.
- Logging goes through `NotchLog.debug("category", "message")` and
  `NotchLog.error(...)`. With `NOTCH_DEBUG=1` the lines also print to stderr.
- Every factual claim about an Apple API, Homebrew or another app carries a
  source link in the comment or document that makes it.
- Keep changes small and say how to test each one in the pull request text.

## Original code and dependencies

- Write original code. Do not copy or adapt code from GPL projects. Boring
  Notch and Atoll are GPL v3 and are off limits, even for small snippets.
- No third party dependencies at the moment. If one becomes necessary, it must
  be MIT, Apache 2.0 or BSD licensed, and the pull request must say why it is
  needed.
- Private Apple APIs are allowed only where a feature cannot work otherwise
  (brightness on Apple Silicon is the current case). Keep them isolated in one
  file with a comment that says the API is private, and make the feature fail
  quietly when the API is missing.

## Licence and CLA

The licence is not chosen yet. The options are a permissive licence (MIT or
Apache 2.0) or GPL v3 together with a contributor licence agreement. Until the
decision is made there is no LICENSE file.

Because the project plans an open core model, a contributor licence agreement
(CLA) will be required before any outside pull request is merged, whichever
licence is picked. The CLA is not in place yet, so pull requests from outside
the project will be held, not merged, until it is. Issues and discussions are
open in the meantime.
