<img src="Resources/AppIcon.png" alt="iNotch icon" width="128">

# iNotch

<img src="docs/media/inotch-demo.gif" alt="iNotch demo: a script posts to the notch, a banner drops down when it finishes, and built in sources for terminal commands, Claude Code and git push" width="720">

iNotch turns the MacBook notch into a live status surface, the way the iPhone
Dynamic Island shows what is going on right now. The part that makes it
different: anything on your Mac can post to it. A deploy script, a long build,
a git push, an AI coding agent. Two commands are enough:

```bash
notch push "Deploying site" --progress 40
notch done "Build finished" --sound
```

While something runs, a small pill sits either side of the notch with the title
and progress. When it finishes or fails, a banner drops down under the notch for
a few seconds, plays a sound if you asked for one, and the activity stays in the
list for a minute. Hover the notch to open it.

iNotch is a native app: SwiftUI for the content, AppKit for the window. No
Electron. macOS 14 or later.

## Status

Version 0.1.0 is not released yet. Everything below is in the tree and builds,
but the project has not had its first public release. See
[CHANGELOG.md](CHANGELOG.md) for what each step added.

## Features

| Feature | What it does | Status |
| --- | --- | --- |
| iNotch shell | A black shape exactly over the notch. Opens on hover, closes when you leave. Spring animation. Screens without a notch get a pill at the top. | Working |
| `notch` command | Post, update and finish activities from any shell. Prints ids so scripts can track them. `notch run` wraps a command and reports its exit status. `notch timer` counts down, `notch wait` says something needs you. | In 0.1.0 |
| Live activity pill | A running activity shows a compact pill either side of the notch. Finished ones show a banner under it. One that needs you pulses. Click a row or banner to open its link. | In 0.1.0 |
| Built in sources | `notch install shell`, `notch install claude`, `notch install git`: terminal commands over 10 seconds, Claude Code sessions, and git pushes, with nothing to write. A push to GitHub can be followed into its GitHub Actions runs (`--ci`, uses your `gh`). | In 0.1.0 |
| Downloads | Browser downloads into ~/Downloads show in the notch with size, speed and (for Safari) a percentage. Click a finished one to show it in Finder. | In 0.1.0 |
| Local socket and URL scheme | Any language can talk to the app over a Unix socket with one JSON line per request. `notch://` links work from the bundled app. | In 0.1.0 |
| Now playing | Music and Spotify, read through Apple events. Title, artist, artwork and play controls in the open notch. | In 0.1.0, deliberately small |
| Volume and brightness HUD | A small indicator in the notch when volume or brightness changes. | In 0.1.0 |
| File shelf | Drop files on the notch, drag them out again later. | In 0.1.0 |
| Terminal in the notch | A home icon and a terminal icon sit in the top left of the open notch. The terminal is a full shell (your login shell, colours, vim and htop work) that keeps running while the notch is closed. | In 0.1.0 |
| System monitor | A gauge icon next to the terminal opens CPU use, memory, storage, network speed and temperatures, with small graphs for the last minute. Reads only while the tab is open. | In 0.1.0 |
| Clipboard history | A clipboard icon in the top right of the open notch shows what you copied recently. Click an entry to copy it again. Kept in memory only, never written to disk; password manager entries are skipped. | In 0.1.0 |
| Battery | Battery level and charging state in the top right of the open notch. | In 0.1.0 |
| Month calendar | Current month with navigation controls, today highlight, and a marker for the next event. Event data needs the bundled app and calendar permission. | In 0.1.0 |
| Settings window | Settings in the status bar menu: switch each feature on or off, including terminal commands and git push, see which permission is missing and jump to it, connect Claude Code, open at login. | In 0.1.0 |

What is not here: see [Out of scope for v1](#out-of-scope-for-v1).

A note on media. Apple's private MediaRemote framework, which most notch apps
used for now playing, has been blocked for third party apps since macOS 15.4
([ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter),
[nowplaying-cli issue 28](https://github.com/kirtan-shah/nowplaying-cli/issues/28)).
iNotch reads Music and Spotify through their scripting interfaces instead, so
media support is small on purpose and will stay a side feature.

## Install

Requirements: macOS 14 or later. A Mac with a notch for the full effect; other
screens get a pill at the top.

### Download the app

Once a release is published, download the DMG for your Mac from the project's
GitHub Releases page. Open it, drag **iNotch** into **Applications**, then
launch iNotch from Applications. The release filename identifies its processor
architecture: `arm64` for Apple silicon or `x86_64` for Intel. The DMG does
not install the optional `notch` command on your PATH; see
[installation instructions](docs/INSTALL.md) for that step and Gatekeeper.

### From source

Command Line Tools are enough. You do not need Xcode.

```bash
git clone https://github.com/GITHUB_USER/notch.git
cd notch
swift build
swift run NotchApp
```

Quit from the capsule icon in the menu bar. The `notch` command is built too, at
`.build/debug/notch`.

Running from source has two limits: `notch://` links do not work, and the
calendar section stays empty, because both need an app bundle with an
Info.plist. The bundled app fixes both.

### Bundled app

```bash
Scripts/bundle.sh
open dist/iNotch.app
```

Put the command on your PATH with a symlink:

```bash
ln -s "$PWD/dist/iNotch.app/Contents/Helpers/notch" /usr/local/bin/notch
```

The app is not signed with an Apple Developer certificate, only ad hoc signed.
On macOS 15 and later the first launch is blocked. Open System Settings, go to
Privacy & Security, scroll down and click Open Anyway
([Apple support](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac)).
Details, including the `xattr` command, are in [docs/INSTALL.md](docs/INSTALL.md).

### Homebrew

Once the tap exists:

```bash
brew tap GITHUB_USER/notch
brew install --cask notch
```

This installs iNotch.app and puts `notch` on your PATH. The Gatekeeper step above
still applies.

## The CLI in 60 seconds

```bash
# Is the app running?
notch ping                                  # ok (protocol 1)

# Start something. The id is printed so you can keep it.
ID=$(notch push "Deploying site" --progress 0 --icon paperplane)

# Update only the fields you pass.
notch update "$ID" --progress 60 --subtitle "Uploading assets"

# Finish it. The banner shows for a few seconds and plays a sound.
notch done "Site is live" --id "$ID" --sound

# Or wrap a command. Its exit status becomes done or fail.
notch run --title "Tests" --sound -- npm test

# A one off announcement, no running activity needed.
notch done "Build finished" --sound

# A link opens when you click the row or the banner.
notch done "Preview deployed" --url "https://my-app-git-feature.vercel.app"

# Something needs you: announced, then pulsing until the next update.
notch wait "Claude needs you" --id claude --subtitle "Allow Bash?" --sound

# A countdown the app runs by itself.
notch timer 25m "Focus" --sound

# See what the app holds, then clear it.
notch list
notch clear

# Turn on the built in sources. Each has a matching uninstall, and each is
# also a switch in the settings window.
notch install shell          # terminal commands longer than 10 seconds
notch install claude         # Claude Code sessions
notch install git            # git push in this repository
notch install git --global   # git push in every repository
notch install git --global --ci   # ...and follow its GitHub Actions runs
```

Full reference: [docs/CLI.md](docs/CLI.md).

## Write your own source

Anything that can open a Unix socket can post to the notch: a shell script, a
Python job, a Node service, a git hook, a Makefile, a Claude Code hook. The
protocol is one JSON line per request. Start with
[docs/PLUGINS.md](docs/PLUGINS.md), then [docs/PROTOCOL.md](docs/PROTOCOL.md)
for the wire format. Ready to copy examples live in [examples/](examples/).

## Permissions

iNotch asks for permission only when a feature needs it.

- Automation (control Music and Spotify). Asked the first time now playing
  reads a player. iNotch sends Apple events to the music app, which macOS gates
  behind this prompt
  ([NSAppleEventsUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription)).
  When you run from source the prompt names your terminal instead of iNotch,
  because macOS attributes the request to the responsible app
  ([Apple forums](https://developer.apple.com/forums/thread/697278)).
- Calendars (full access). Asked when the bundled app starts the calendar
  feature. macOS 14 requires full access to read events
  ([requestFullAccessToEvents](https://developer.apple.com/documentation/eventkit/ekeventstore/requestfullaccesstoevents(completion:))).
  Without the bundle the section shows a hint and never asks.
- Downloads folder. The Downloads source reads the names and sizes in
  ~/Downloads, which macOS asks about once
  ([NSDownloadsFolderUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsdownloadsfolderusagedescription)).
  It never opens the files.
- Paste from Other Apps (macOS 15.4 and later). Clipboard history reads the
  clipboard in the background, which macOS only allows silently when iNotch is
  set to Allow under Privacy & Security > Paste from Other Apps
  ([NSPasteboard](https://developer.apple.com/documentation/appkit/nspasteboard),
  see `accessBehavior` in AppKit's NSPasteboard.h). Until then iNotch reads
  nothing and the clipboard tab shows a button that takes you there.
- Nothing else. Battery level comes from IOKit's power source API, which needs
  no permission
  ([IOPowerSources.h](https://developer.apple.com/documentation/iokit/iopowersources_h)).
  Hover detection uses a global mouse monitor, which needs no
  Accessibility permission; only key events do
  ([addGlobalMonitorForEvents](https://developer.apple.com/documentation/appkit/nsevent/addglobalmonitorforevents(matching:handler:))).

Brightness has no supported API on Apple Silicon
([Apple forums](https://developer.apple.com/forums/thread/666383)), so the HUD
reads it through a private framework. That code lives in one file, is marked as
private, and the HUD simply does nothing if it stops working.

CPU temperature has no public API on Apple Silicon either. The system monitor
reads the temperature sensors through private IOKit functions, kept in one file
(`Monitor/TemperatureSensors.swift`). If they stop working it shows the public
thermal state instead
([ProcessInfo.thermalState](https://developer.apple.com/documentation/foundation/processinfo/thermalstate)).
CPU, memory, storage and network use public APIs. None of it needs a permission.

Every feature apart from live activities can be switched off in Settings
(status bar icon, then Settings). The same switches are plain defaults keys,
read at launch: `nowPlaying`, `volumeHUD`, `brightnessHUD`, `shelf`,
`calendar`, `clipboard`, `battery`, `systemMonitor`, `downloads`, for example
`defaults write com.notchapp.Notch brightnessHUD -bool false`.

## Out of scope for v1

Mirror, games, weather, habit trackers, notes, teleprompter,
screen recorder, colour picker, notification quick reply, AI features.

## Project layout

```
Package.swift                  SwiftPM manifest, no Xcode project
Sources/NotchProtocol/         shared by the app and the CLI
  Activity.swift               Activity and ActivityState
  Messages.swift               Request and Response, NDJSON coding
  SocketPath.swift             socket location, NOTCH_SOCKET override
Sources/NotchApp/
  NotchAppMain.swift           entry point, NSApplication setup
Sources/NotchCore/             the app as a library so tests can import it
  AppDelegate.swift            starts the controller and services, status bar item
  NotchController.swift        owns the panel, pointer tracking, open and close
  NotchGeometry.swift          notch size and position from NSScreen
  NotchPanel.swift             borderless NSPanel above the menu bar
  NotchViewModel.swift         presentation state machine and sizes
  NotchModels.swift            HUDState, NowPlayingInfo, ShelfItem, CalendarEvent
  NotchShape.swift             animatable notch outline
  NotchView.swift              root view, compact wings, alert, open layout
  NotchServices.swift          creates and starts every feature service
  NotchLog.swift               logging, stderr when NOTCH_DEBUG=1
  Theme/NotchTheme.swift       colours, spacing, radii, fonts, motion, shared controls
  Activities/                  activity store, socket server, URL handler, views
  Media/                       now playing service and views
  HUD/                         volume and brightness monitor and views
  Shelf/                       file shelf store and views
  Calendar/                    calendar service and views
  Terminal/                    the notch terminal (SwiftTerm)
  Clipboard/                   clipboard history store and views
  Battery/                     battery monitor and the top right bar
  Monitor/                     system monitor readers, temperature sensors, views
  Downloads/                   download tracker and the ~/Downloads watcher
Sources/NotchCLI/              the notch command
Tests/NotchAppTests/           swift-testing tests for NotchCore
Tests/NotchProtocolTests/      swift-testing tests for the protocol
Scripts/bundle.sh              builds dist/iNotch.app with the CLI inside
Scripts/release.sh             builds the release ZIP and DMG and prints release steps
packaging/homebrew/            Homebrew cask template
docs/                          CLI, protocol, plugins, install, architecture
examples/                      scripts and hooks you can copy
```

More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the build setup, the no Xcode
caveat and the style rules. A contributor licence agreement will be needed
before outside pull requests are accepted; it is not in place yet.

## Licence

Not chosen yet. The choice is between a permissive licence (MIT or Apache 2.0)
and GPL v3 with a contributor licence agreement. Until it is made there is no
LICENSE file and the code is not yet licensed for reuse. The code is original;
nothing is copied from GPL notch apps.

## Credits

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza
  draws and runs the terminal in the notch. MIT licence; the notice ships in
  `iNotch.app/Contents/Resources/ThirdPartyLicenses`.

