# Architecture

A short tour of how iNotch is put together, for people who want to read or
change the code. File names refer to `Sources/`.

## Targets

`Package.swift` defines five modules and two test targets, and one outside
package: [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT), the
terminal emulator behind the notch terminal.

| Target | Kind | What |
| --- | --- | --- |
| `NotchProtocol` | library | `Activity`, `Request`, `Response`, NDJSON coding, socket path. Shared by the app and the CLI. |
| `NotchInstall` | library | The hook installers for terminal commands, git push and Claude Code. Shared by the settings window and the CLI. |
| `NotchCore` | library | The whole app. A library so tests can `@testable import` it. Depends on SwiftTerm. |
| `NotchApp` | executable | One file that starts `NSApplication` with `AppDelegate`. |
| `NotchCLI` | executable, product `notch` | The command line tool. Depends on `NotchProtocol` only. |
| `NotchAppTests`, `NotchProtocolTests` | tests | swift-testing suites. |

There is no Xcode project. Everything builds with `swift build`.

## The window

`NotchPanel.swift` is a transparent `NSPanel`: `.borderless` and
`.nonactivatingPanel`, level `mainMenu + 3` so it sits above the menu bar,
joins all Spaces, never becomes main, and overrides
`constrainFrameRect(_:to:)` because AppKit would otherwise push it below the
menu bar. `hasShadow` is off; SwiftUI draws the shadow so it follows the shape.

It becomes key only for the terminal. `allowsKey` is true while the open notch
shows the terminal tab, so clicking the terminal icon or inside the terminal
gives it the keyboard. Because the panel is `.nonactivatingPanel`, iNotch does
not come to the front and the menu bar keeps the other app's menus. Hovering
never takes the keyboard. While the panel is key the notch does not close on
pointer exit; when the user clicks elsewhere the panel resigns key and the
usual close runs. Leaving the terminal tab orders the panel out and back in,
which hands the keyboard back to the app that had it.

The terminal itself lives in `NotchTerminalSession`, which owns the SwiftTerm
view and the shell for the life of the app. The SwiftUI tab only borrows the
view, so closing the notch never ends a running command.

The panel is always the size of the open state plus a 40 point margin for the
shadow. It does not resize when the notch opens; the SwiftUI shape inside it
does. While the notch is closed the panel has `ignoresMouseEvents = true`, so
menu bar items next to the notch stay clickable. `NotchController` flips that
flag whenever the model's `isOpen` changes.

## Geometry

`NotchGeometry.swift` reads the notch from `NSScreen`: `safeAreaInsets.top` is
the notch height, and the gap between `auxiliaryTopLeftArea` and
`auxiliaryTopRightArea` is its width. Those properties exist since macOS 12 and
are nil on screens without a notch
([NSScreen.safeAreaInsets](https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets),
[auxiliaryTopLeftArea](https://developer.apple.com/documentation/appkit/nsscreen/auxiliarytopleftarea-uglc)).
Without a notch the fallback is a 190 point pill at menu bar height.

Only one screen is used: the built in notched display when there is one,
otherwise the main screen. `topCenteredRect(size:)` places any size hanging
from the top centre of that screen, in global coordinates.

## Pointer tracking

`NotchController.swift` installs a global and a local `NSEvent` monitor for
`.mouseMoved` and `.leftMouseDragged`. The global monitor receives events that
other apps get, which is the normal case since Notch never activates. Mouse
monitors need no Accessibility permission; only key event monitors do
([addGlobalMonitorForEvents](https://developer.apple.com/documentation/appkit/nsevent/addglobalmonitorforevents(matching:handler:))).

On every move the controller compares `NSEvent.mouseLocation` with a hot zone
around the notch (the notch rect plus whatever the shape currently covers). Entering
it sets `isHovering`; leaving the open rect schedules a close 250 ms later, which
is cancelled if the pointer comes back.

## The state machine

`NotchViewModel.swift` is an `ObservableObject` on the main actor. The
controller and the services write into it, SwiftUI reads from it. The key
property is computed:

```
presentation = open     if isHovering or isDragHovering
             = alert    if a just finished activity is being announced
             = compact  if there is something for the wings: HUD, running activity, now playing
             = closed   otherwise
```

Compact content has a priority order: HUD first, then the most recently
updated running activity, then now playing when something plays. Each
presentation has its own size, top radius and bottom radius, all read from
`NotchTheme`. Open is 600 by 260 points.

Swift note: a computed property like `presentation` is recalculated every time
it is read, like a getter in JavaScript. SwiftUI re-renders when any
`@Published` input it depends on changes.

## Views

`NotchView.swift` draws `NotchShape` filled black, puts the content for the
current presentation in an overlay, clips the content to the shape and
animates the whole thing with one spring. Putting the content in an overlay
means it can never change the size of the shape mid animation.

- Closed: nothing.
- Compact: `CompactWingsView` with a leading and trailing slot, each
  `NotchTheme.Size.wing` (104 points) wide and as tall as the notch. The middle
  stays empty because the physical notch is there.
- Alert: `ActivityAlertView` in a banner that hangs under the notch.
- Open: `OpenContentView`. Left: now playing card. Right: the activities panel
  above the next calendar event. Bottom: the shelf strip.

Feature folders provide the views for those slots and nothing else. Every
colour, spacing step, radius, font and animation comes from
`Theme/NotchTheme.swift`, which also holds the shared controls:
`NotchButtonStyle`, `NotchIconButtonStyle`, `NotchProgressBar`, `NotchCard`,
`NotchHint`, and `Local`, the stand in for `@State` (see CONTRIBUTING.md).

## Services

`NotchServices.swift` creates and starts one object per feature. Each gets the
view model and writes its own properties.

| Service | Writes | Notes |
| --- | --- | --- |
| `Activities/ActivityStore` | `activities`, `alert` | Applies `Request`s, announces finished activities, expires old ones. |
| `Activities/ActivityServer` | | Listens on the Unix socket and hands each line to the store. |
| `Activities/ActivityURLHandler` | | Turns `notch://` URLs into requests. Called from `AppDelegate.application(_:open:)`. |
| `Media/NowPlayingService` | `nowPlaying`, `mediaStatus` | Music and Spotify through Apple events. |
| `HUD/HUDMonitor` | `hud` | Volume through CoreAudio listeners, brightness through a private framework isolated in one file. |
| `Shelf/ShelfStore` | `shelfItems` | Dropped files, persisted between launches. |
| `Calendar/CalendarService` | `nextEvent`, `calendarStatus` | EventKit, only asks for access when running from a bundle. |
| `Clipboard/ClipboardStore` | `clipboardItems`, `clipboardStatus` | Checks `NSPasteboard.changeCount` every 500 ms. Reads the contents only when macOS allows background reads (`accessBehavior`, macOS 15.4+), so it never makes macOS ask on every copy. Memory only. |
| `Downloads/DownloadsWatcher` | `downloadsStatus`, activities | Watches ~/Downloads with a file system event source, reads it on a background queue (the first read waits for the permission prompt), and turns browser temporary files into activities through `DownloadTracker`, which is pure and tested with scripted listings. |
| `Monitor/SystemMonitor` | `systemStats` | CPU, memory, storage and network from public kernel counters, temperatures from private HID sensors in `TemperatureSensors.swift`. Sampled once a second by the monitor tab's view while it is on screen, so a closed notch costs nothing. |
| `Battery/BatteryMonitor` | `battery` | IOKit power sources, updated by a run loop notification rather than polling. |

All controller, model and service classes are `@MainActor`.

Swift note: `@MainActor` means every method of the class runs on the main
thread, the one that owns the UI. Code from another thread has to hop over with
`Task { @MainActor in ... }`, a bit like `queueMicrotask` back to the UI thread.

## The protocol and the CLI

`NotchProtocol/Messages.swift` defines `Request` and `Response` as plain
`Codable` structs, and `WireCoding` fixes the JSON settings (ISO 8601 dates,
sorted keys) so both ends agree. Framing is one JSON object per line.
`SocketPath.swift` resolves the socket path, honouring `NOTCH_SOCKET`.

The CLI in `NotchCLI/main.swift` parses arguments, builds a `Request`, connects
to the socket, writes one line, reads one line and prints the result. `notch
run` is the one command that does more: it spawns the wrapped process, waits,
and posts `done` or `fail` from the exit status. Details in
[CLI.md](CLI.md) and [PROTOCOL.md](PROTOCOL.md).

## Logging

`NotchLog.swift` writes to the unified log under subsystem `com.notchapp` and,
when `NOTCH_DEBUG=1`, to stderr as well. Use `NotchLog.debug(category,
message)` and `NotchLog.error(...)`.

## Why media is small

Most notch apps read now playing from Apple's private MediaRemote framework.
Since macOS 15.4 it no longer works from third party apps; only processes with
an `com.apple.*` bundle id can use it
([mediaremote-adapter](https://github.com/ungive/mediaremote-adapter),
[nowplaying-cli issue 28](https://github.com/kirtan-shah/nowplaying-cli/issues/28)).
Notch reads Music and Spotify through their scripting dictionaries instead,
accepts that other players are not covered, and keeps the activity system as
the core of the app.
