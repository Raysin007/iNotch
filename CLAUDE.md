# Project context: MacBook notch app

## What this is
A macOS app that turns the MacBook notch into a live status surface, similar to
the iPhone Dynamic Island. Working name "Notch" (placeholder, package is `NotchApp`).
I am new to Swift and building this part-time.

## Decisions already made
- Native Swift: SwiftUI for content, AppKit for the window. No Electron or Tauri.
- Target macOS 14+, Swift tools 5.9, Swift Package Manager (no .xcodeproj yet).
- Distribution: GitHub Releases plus a Homebrew tap. Not the Mac App Store.
- Open source first. Paid features later via an open-core model
  (free local core, paid hosted or team features).
- Because of that: write original code only. Do NOT copy or fork GPL projects
  (Boring Notch, Atoll are GPL v3). Use only MIT, Apache or BSD dependencies.
- License not chosen yet (MIT/Apache vs GPL v3 plus a CLA). Do not add a LICENSE
  file until I decide. A CLA is needed before accepting outside pull requests.
- Audience: developer-leaning users who install from GitHub and Homebrew.

## Signature feature (the reason this app exists)
Scriptable live activities: anything on the Mac can post a status to the notch.

    notch push "Deploying site" --progress 40
    notch done "Build finished" --sound

The notch shows a small live pill while something runs and expands when it
finishes or fails. Planned built-in sources: long terminal commands, AI coding
agent sessions, git pushes, builds and deploys (GitHub Actions, Vercel),
downloads, timers and focus sessions. Implementation idea: a small CLI plus a
URL scheme or local socket feeding an activity queue in the app.

## Build order
1. Notch shell and animation (compiles, NOT yet run or tested)
2. The `notch` command and live activity pill
3. Now playing and volume/brightness HUD
4. File shelf (drag in, drag out)
5. Calendar next event with a join-meeting button
6. Public plugin docs, then launch on GitHub

## Explicitly out of scope for v1
Mirror, games, weather, habit trackers, clipboard manager, notes, teleprompter,
screen recorder, color picker, notification quick-reply, AI features.

## Later paid candidates (not now)
Hosted integrations (GitHub, Vercel, CI), activities relayed from remote
machines, iPhone companion, activity history, team channels.

## Current code
```
Package.swift                    targets: NotchProtocol (lib), NotchCore (lib),
                                 NotchApp (exec), NotchCLI (exec, product "notch"),
                                 NotchAppTests, NotchProtocolTests
Sources/NotchProtocol/           shared by app and CLI
  Activity.swift         Activity + ActivityState (Codable)
  Messages.swift         Request / Response wire types, WireCoding (NDJSON)
  SocketPath.swift       socket location, NOTCH_SOCKET override, support dir
Sources/NotchApp/
  NotchAppMain.swift     @main entry, NSApplication setup, accessory activation policy
Sources/NotchCore/               everything else, a library so tests can import it
  AppDelegate.swift      starts NotchController and NotchServices, status bar item, URL handler
  NotchController.swift  owns the panel, pointer tracking, open/close logic
  NotchGeometry.swift    notch size and position from NSScreen
  NotchPanel.swift       borderless NSPanel above the menu bar
  NotchViewModel.swift   state machine: Presentation (closed/compact/alert/open), sizes
  NotchModels.swift      HUDState, NowPlayingInfo, ShelfItem, CalendarEvent, FeatureStatus
  NotchShape.swift       animatable notch outline (Shape)
  NotchView.swift        root view, compact wings, alert, open layout
  NotchServices.swift    creates and starts every feature service
  NotchLog.swift         os.Logger plus stderr when NOTCH_DEBUG=1
  Theme/NotchTheme.swift colours, spacing (base 4), radii, fonts, sizes, motion,
                         Local (stand-in for @State), button styles, progress bar, card, hint
  Activities/            step 2: ActivityStore, ActivityServer (unix socket), URL handler, views
  Media/                 step 3: NowPlayingService and views
  HUD/                   step 3: HUDMonitor (volume, brightness) and views
  Shelf/                 step 4: ShelfStore and views
  Calendar/              step 5: CalendarService and views
Sources/NotchCLI/        the `notch` command
```

How it works:
- Notch size comes from `NSScreen.safeAreaInsets.top` and
  `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`. Screens without a notch get
  a 190pt fallback pill at menu bar height.
- `NotchPanel` is a transparent `NSPanel` (`.borderless`, `.nonactivatingPanel`),
  level `mainMenu + 3`, joins all Spaces, never becomes key, and overrides
  `constrainFrameRect` so it can sit over the menu bar.
- The panel is always the size of the open state plus a 40pt shadow margin.
  While closed it has `ignoresMouseEvents = true` so clicks pass through.
- Hover is detected with global and local `NSEvent` monitors for `.mouseMoved`
  and `.leftMouseDragged`, comparing `NSEvent.mouseLocation` with a hot zone
  around the notch. Leaving the open rect closes it after 250 ms.
- Open size is 560 x 190. Animation is a spring (response 0.38, damping 0.78).
- All controller and model classes are `@MainActor`.
- Only one screen is used: the built-in notched display, else the main screen.

## Build environment constraints
- The machine has Command Line Tools only, no Xcode. With this SDK, SwiftUI's
  `@State` is a macro whose plugin ships only with Xcode, so `@State` does not
  compile. Use `@StateObject private var x = Local(value)` (see NotchTheme.swift)
  and read `x.value`. `@StateObject`, `@ObservedObject`, `@Binding`,
  `@Environment`, `@AppStorage`, `@Observable` all work.
- Tests use swift-testing (`import Testing`), which works with `swift test` here.
  XCTest is not available.

## Known risks
- Now-playing data relies on Apple's private MediaRemote framework, which has
  been blocked for third-party apps since macOS 15.4. The open-source
  MediaRemoteAdapter project is the current workaround. Keep media a minor
  feature, never the core.
- Without an Apple Developer account the app is unsigned, so users must bypass
  Gatekeeper. Acceptable for a developer audience at launch.

## Immediate task
1. Run `swift build` and fix any compile errors in the step 1 code.
2. Run `swift run` and verify: the shape lines up with the notch, it opens on
   hover and closes on leave, menu bar items next to the notch stay clickable
   while closed.
3. Then start step 2: design the activity model, the `notch` CLI and the pill UI.

## Working preferences
- Explain Swift concepts briefly when they first appear, I come from web work.
- Keep changes small and tell me how to test each one.
- No em dashes in docs, README or comments. Plain, human-sounding writing.
- Back factual claims about APIs or other apps with a source link.