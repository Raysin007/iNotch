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

## Build order (status as of 2026-12-02)
1. Notch shell and animation: compiles and runs; hover and layout not yet checked by eye
2. The `notch` command and live activity pill: built, unit tested, CLI checked end to end.
   Also done: clickable links (--url), `notch wait` (waiting state, pulses), `notch timer`
   (app side countdown), and the built in sources `notch install shell|claude|git`
   (zsh snippet, Claude Code hooks via `notch hook claude`, git pre-push hook with a
   detached waiter). All checked end to end against the running app from a shell.
   Also: `--ci` follows the GitHub Actions runs of a push with the user's own `gh`
   (checked end to end with a fake gh), dry runs and tag pushes fixed, and a push
   claimed once per git process so the global plus a repository hook do not double it.
   Downloads source: step 11 below.
3. Now playing (Music, Spotify over Apple events) and volume/brightness HUD: built,
   volume HUD checked live; media and brightness not checked live
4. File shelf: built, store unit tested; real drag in and out not yet tried by hand
5. Month calendar with a dot on the next event's day: built, selection and link detection
   unit tested; needs the bundle (Scripts/bundle.sh) for permission; not yet granted and
   seen. The next event row with Join was removed on 2026-12-03 (rarely had anything to
   show); the activities list now fills the middle column
6. Public docs, cask template, release script, launch checklist: written. Launch
   itself waits on the licence decision and the user creating the repos
7. Settings window (status bar menu > Settings): feature switches that start and stop
   services live, permission hints with a System Settings button, open at login
   (bundle only). Terminal commands and git push (every repository) are switches in
   Features; Claude Code sits under Integrations. Each switch installs or removes its hook. Built and unit tested; the
   installers checked end to end from a shell; the window not yet opened by eye
8. Terminal in the notch: home and terminal icons in the top left of the open notch.
   SwiftTerm runs the user's login shell; the panel may become key only while the
   terminal tab shows (hover never takes the keyboard); stays open while typing,
   closes after a click elsewhere. Shell run, output, exit and restart unit tested;
   the look, typing, Cmd-C/V and focus hand back not yet checked by eye
9. Clipboard history and battery: top right of the open notch. A clipboard icon
   switches to a history tab (memory only, 50 items, skips concealed entries such
   as passwords, click to copy again). Reads only when macOS allows it in Privacy &
   Security > Paste from Other Apps (macOS 15.4+), otherwise shows a hint and a
   button. Battery level and charging from IOKit power sources. Store and battery
   parsing unit tested; the tab, the permission flow and the icons not yet seen
10. System monitor: a gauge icon next to the terminal icon opens a tab with CPU use
   (with a one minute graph), memory, storage, network speed (graph) and temperatures
   (CPU, SSD, battery). Samples once a second only while the tab shows. Temperatures use
   private IOHIDEventSystemClient functions via dlsym, isolated in TemperatureSensors.swift,
   falling back to ProcessInfo.thermalState. Maths, formatting and live readers unit
   tested; the tab not yet seen
11. Downloads source: browser temporary files in ~/Downloads (Safari .download,
   Chromium .crdownload, Firefox .part) become activities with size, speed and, for
   Safari, a percentage; a finished one reveals the file in Finder. Read off the main
   thread because the first read waits on macOS's Downloads prompt. Tracker and
   watcher unit tested with a real folder; not yet tried with a real browser

## Explicitly out of scope for v1
Mirror, games, weather, habit trackers, notes, teleprompter,
screen recorder, color picker, notification quick-reply, AI features.

## Later paid candidates (not now)
Decided 2026-12-04: following GitHub Actions locally with the user's own `gh` is
free core (nothing hosted). Paid stays for hosted versions of these.
Hosted integrations (GitHub, Vercel, CI), activities relayed from remote
machines, iPhone companion, activity history, team channels.

## Current code
```
Package.swift                    one dependency: SwiftTerm (MIT, terminal emulator, notice copied into the
                                 bundle by Scripts/bundle.sh)
                                 targets: NotchProtocol (lib), NotchInstall (lib), NotchCore (lib),
                                 NotchApp (exec), NotchCLI (exec, product "notch"),
                                 NotchAppTests, NotchProtocolTests
Sources/NotchInstall/            hook installers shared by the CLI and the settings window
                                 (also GitPush ref parsing and GitHubActions, the gh based CI
                                 follower, kept here so tests can reach them):
                                 InstallEnvironment (home, how hooks spell the tool), ShellHook,
                                 ClaudeHook, GitHook (per repository, or global core.hooksPath with
                                 delegates to each repository's own hooks)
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
  NotchServices.swift    creates every feature service, runs the ones NotchSettings allows
  NotchLog.swift         os.Logger plus stderr when NOTCH_DEBUG=1
  Theme/NotchTheme.swift colours, spacing (base 4), radii, fonts, sizes, motion,
                         Local (stand-in for @State), button styles, progress bar, card, hint
  Activities/            step 2: ActivityStore, ActivityServer (unix socket), URL handler, views
  Media/                 step 3: NowPlayingService, NowPlayingProvider, ScriptingNowPlayingProvider, views
  HUD/                   step 3: HUDMonitor, VolumeMonitor (CoreAudio), BrightnessMonitor (private
                         DisplayServices via dlopen, isolated), views
  Shelf/                 step 4: ShelfStore (shelf.json), ShelfDragSource (AppKit drag out),
                         ShelfThumbnails (Quick Look), views incl. ShelfDropTarget
  Calendar/              step 5: CalendarService (EventKit), CalendarSelection, MeetingLinkDetector, views
  Terminal/              step 8: NotchTerminalSession (owns the SwiftTerm view and the login shell for
                         the app's life), TerminalViews (NotchTerminalPanel, host view, NotchTabBar)
  Clipboard/             step 9: ClipboardStore (polls changeCount, permission check), ClipboardViews
  Downloads/             step 11: DownloadTracker (pure: listings in, events out), DownloadsWatcher
                         (folder event source, background reads, posts to ActivityStore)
  Monitor/               step 10: SystemReadings (CPU, memory, disk, network counters, SystemMath,
                         MonitorText), TemperatureSensors (private HID sensors, isolated),
                         SystemMonitor (samples into model.systemStats), MonitorViews
  Battery/               step 9: BatteryMonitor (IOKit power sources), BatteryViews incl. NotchTrailingBar
  Settings/              step 7: NotchSettings (UserDefaults backed switches), SettingsWindow
                         (NSWindow + SwiftUI Form, system look rather than the notch theme)
Sources/NotchCLI/        the `notch` command: main, CLIArguments, CLICommands, RunCommand, NotchClient, Usage,
                         HookCommands (`notch hook claude`, `git-pre-push`, `git-wait`),
                         InstallCommand (thin: maps arguments to NotchInstall and prints)
Sources/NotchProtocol/   also ActivityLimits, DurationText, RequestURL (notch:// parsing)
Tests/                   NotchAppTests (@testable import NotchCore), NotchProtocolTests
Scripts/                 bundle.sh, release.sh, test.sh, make-icon.sh (+ make-icon.swift)
Resources/Info.plist     template for the bundle (placeholder bundle id com.notchapp.Notch)
Resources/AppIcon.*      app icon: AppIcon.png (1024 px, transparent) and AppIcon.icns, both made
                         from the designer's PNG by Scripts/make-icon.sh; bundle.sh copies the .icns
docs/                    CLI, PROTOCOL, PLUGINS, INSTALL, ARCHITECTURE, LAUNCH_CHECKLIST
examples/                demo script, git hook, Makefile, npm scripts, Claude Code hooks, deploy script
packaging/homebrew/      cask template for a personal tap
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
- Open size is 680 x 290: now playing (200 wide), activities in the middle,
  month calendar (196 wide), file shelf along the bottom. Every
  column has a fixed width or height so content changes cannot move neighbours.
  Animation is a spring (response 0.38, damping 0.78).
- All controller and model classes are `@MainActor`.
- Only one screen is used: the built-in notched display, else the main screen.

## Build environment constraints
- The machine has Command Line Tools only, no Xcode. With this SDK, SwiftUI's
  `@State` is a macro whose plugin ships only with Xcode, so `@State` does not
  compile. Use `@StateObject private var x = Local(value)` (see NotchTheme.swift)
  and read `x.value`. `@StateObject`, `@ObservedObject`, `@Binding`,
  `@Environment`, `@AppStorage`, `@Observable` all work.
- Tests use swift-testing (`import Testing`). XCTest is not available. The default
  build backend does not always find the Testing macro plugin, so run tests with
  `Scripts/test.sh`, which passes `-Xswiftc -plugin-path -Xswiftc <CLT>/usr/lib/swift/host/plugins/testing`.
- A test target may not depend on an executable target here (same plugin problem),
  which is why all app code lives in the NotchCore library.
- Views reach their service through a weak static (ShelfStore.active,
  NowPlayingService.current, ActivityStore.active) because views are built with
  only the model. Passing services through the SwiftUI environment is the planned
  cleanup.

## Known risks
- Now-playing data relies on Apple's private MediaRemote framework, which has
  been blocked for third-party apps since macOS 15.4. The open-source
  MediaRemoteAdapter project is the current workaround. Keep media a minor
  feature, never the core.
- CPU temperature has no public API on Apple Silicon. The monitor reads it through
  private IOKit HID functions; if they go away it shows the thermal state instead.
- Without an Apple Developer account the app is unsigned, so users must bypass
  Gatekeeper. Acceptable for a developer audience at launch.

## How to build, test, run
- `swift build`, then `.build/debug/NotchApp` (add `NOTCH_DEBUG=1` to see logs on stderr)
- `Scripts/test.sh` runs both test suites (plain `swift test` is flaky here, see below)
- `.build/debug/notch ping` talks to the running app over the socket
- `Scripts/bundle.sh [version]` builds dist/iNotch.app (needed for the URL scheme,
  calendar access and a proper Automation prompt); `Scripts/release.sh <version>` zips it
- Only one app instance can own the socket; set `NOTCH_SOCKET` to run a second copy
- If `open "notch://..."` starts a second copy of the app instead of reaching the
  running one, Launch Services knows another iNotch.app with the same bundle id
  (an old build somewhere). Delete the old copy and re-register the right one:
  `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f dist/iNotch.app`

## Immediate task
Hands-on checks the user must do at the Mac (nothing here can be seen from a shell):
0. Open the notch, click the terminal icon (top left), type `ls`, run `htop` or `vim`,
   try Cmd-C / Cmd-V, click outside: the notch closes and typing goes back to the app.
   Status bar icon > Settings: toggles switch features live; the window reads well.
   `notch timer 1m Tea --sound`, `notch wait "Needs you" --sound`, a `--url` click.
   Top right: battery reads right; the clipboard icon opens the history, "Open System
   Settings" lists iNotch under Paste from Other Apps, set Allow, copy things, click one.
   Gauge icon next to the terminal: numbers move once a second, graphs fill from the right,
   values match Activity Monitor roughly.
   Download something in Safari and in Chrome: pill with size and speed, then
   "Downloaded", click shows it in Finder (macOS asks for Downloads access once).
   With gh signed in, Settings > git push > Follow GitHub Actions, push to a repo
   with a workflow: "CI running" with jobs, then passed or failed with a link.
1. Shape lines up with the notch, opens on hover, closes on leave, menu bar items
   beside the notch stay clickable while closed.
2. Run `examples/notch-run-demo.sh` and watch the pill, the ring, the banner.
3. Play something in Music, check the compact equalizer and the card controls
   (an Automation prompt appears the first time).
4. Drag a file from Finder onto the notch, then drag it back out to the Desktop.
5. Open dist/iNotch.app, grant Calendars, and check the month grid.
6. Decide the licence, then follow docs/LAUNCH_CHECKLIST.md.

## Working preferences
- Explain Swift concepts briefly when they first appear, I come from web work.
- Keep changes small and tell me how to test each one.
- No em dashes in docs, README or comments. Plain, human-sounding writing.
- Back factual claims about APIs or other apps with a source link.