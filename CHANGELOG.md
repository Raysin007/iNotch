# Changelog

All notable changes to iNotch are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - Unreleased

First public version. Nothing has shipped before this.

### Added

- iNotch shell: a shape that sits over the physical notch, opens on hover,
  closes on leave, with a spring animation. Fallback pill on screens without a
  notch. Repositions when displays change. Status bar item with Quit.
- The `notch` command: `push`, `update`, `done`, `fail`, `remove`, `clear`,
  `list`, `ping`, `run`, plus `--help` and `--version`. Prints the activity id
  on `push` so scripts can keep it.
- Live activities: a compact pill either side of the notch while something
  runs, a banner under the notch when it finishes or fails, optional sound,
  and a list in the open notch.
- Clickable activities: `--url` on every command. Clicking a row or the banner
  opens the link.
- `notch wait`: a waiting state for things that need you, announced and then
  pulsing until the next update.
- `notch timer 25m "Focus"`: countdowns the app runs on its own.
- Built in sources with `notch install shell`, `notch install claude` and
  `notch install git`, each with an `uninstall`.
- A terminal inside the notch: home and terminal icons in the top left of the
  open notch switch between the usual layout and a full shell, drawn by
  SwiftTerm (MIT). The shell keeps running while the notch is closed; Cmd-C,
  Cmd-V, Cmd-A and Cmd-K work; the notch stays open while you type and closes
  when you click elsewhere.
- Downloads as a built in source: browser downloads into ~/Downloads show
  with size, speed and, for Safari, a percentage. Clicking a finished one
  shows it in Finder.
- `notch install git --ci` and a switch in Settings: a push to GitHub stays in
  the notch while its GitHub Actions runs go, then shows passed or failed with
  a link to the run. Uses your own `gh` and its sign in.
- System monitor tab next to the terminal: CPU use, memory, storage, network
  speed and CPU, SSD and battery temperatures, with one minute graphs. It
  reads only while the tab is open.
- Clipboard history and battery in the top right of the open notch. The
  history is kept in memory only, skips password manager entries, and reads
  only once iNotch is allowed under Paste from Other Apps (macOS 15.4+).
- App icon: a notch over a blue night sky, with a status light and a level meter.
- Settings window from the status bar menu: feature switches with permission
  status and a button to the right System Settings pane, switches for the
  built in sources (git for every repository through a global hooks folder
  that still runs each repository's own hooks), open at login, and where the
  command line tool is.
- Local Unix socket with a one JSON line per request protocol (version 1).
  `NOTCH_SOCKET` overrides the socket path.
- `notch://` URL scheme, available from the bundled app.
- Now playing for Music and Spotify through Apple events, with play controls.
- Volume and brightness HUD.
- File shelf: drop files on the notch, drag them back out.
- Month calendar with a marker on the day of the next event (event data needs
  the bundled app).
- `Scripts/bundle.sh` to build `dist/iNotch.app` with the CLI inside, and
  `Scripts/release.sh` to zip it and print the release steps.
- Homebrew cask template under `packaging/homebrew`.
- Documentation: CLI reference, protocol, plugin guide, install guide,
  architecture notes, launch checklist, and copyable examples.

### Fixed

- `git push --dry-run` no longer shows a failed push, and a push of tags only
  is no longer reported as failed.
- With both the global git hook and a repository's own iNotch hook, a push
  showed twice and one copy said it failed. It now shows once.

### Known limitations

- The app is ad hoc signed, not notarised. macOS 15 and later block the first
  launch until you click Open Anyway in System Settings.
- Now playing covers Music and Spotify only. Apple's MediaRemote framework is
  blocked for third party apps since macOS 15.4, so other players are not read.
- Brightness has no public API on Apple Silicon. The HUD uses a private
  framework and does nothing if that stops working.
- CPU temperature has no public API on Apple Silicon. The monitor reads it
  through a private framework and shows the thermal state if that stops working.
- No licence chosen yet, so no LICENSE file in this version.
