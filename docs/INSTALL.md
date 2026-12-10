# Installing iNotch

Requirements: macOS 14 (Sonoma) or later. A Mac with a notch for the full
effect; on other screens iNotch draws a pill at the top instead.

Choose a download, build from source, or use Homebrew. The optional `notch`
command is included in the app bundle and can be added to your PATH.

## Download the DMG

Once a release is published, open the project's GitHub Releases page and
download the DMG matching your Mac: `arm64` for Apple silicon or `x86_64` for
Intel. Open the DMG and drag **iNotch** onto the **Applications** shortcut.
Eject the disk image, then launch iNotch from Applications. See Gatekeeper
below if macOS blocks its first launch.

To use the optional command-line tool, link it from the installed app into a
directory on your PATH, for example:

```bash
ln -s /Applications/iNotch.app/Contents/Helpers/notch /usr/local/bin/notch
```

The release maintainer can build a DMG and ZIP with
`Scripts/release.sh 0.1.0`, then upload both files to a GitHub Release. The DMG
contains a build for the architecture of the Mac that ran the script; build on
each architecture to offer both. The ZIP remains available for the Homebrew
cask.

## 1. From source

Needs Swift 5.9 or later. The Command Line Tools are enough, you do not need
Xcode.

```bash
xcode-select --install     # once, if you have no Swift compiler yet
git clone https://github.com/GITHUB_USER/notch.git
cd notch
swift build
swift run NotchApp
```

The app appears as a capsule icon in the menu bar; quit from there. The command
is at `.build/debug/notch`:

```bash
.build/debug/notch ping
```

Limits when running from source:

- `notch://` links do not work. macOS reads URL schemes from an app bundle's
  Info.plist, and `swift run` produces a bare executable
  ([Apple docs](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app)).
- The month grid is shown, but calendar event markers are unavailable. On
  macOS 14 calendar access needs the
  `NSCalendarsFullAccessUsageDescription` key in Info.plist
  ([Apple docs](https://developer.apple.com/documentation/bundleresources/information-property-list/nscalendarsfullaccessusagedescription)),
  so iNotch only asks when it runs from a bundle.
- Permission prompts for Music and Spotify name your terminal, not iNotch,
  because macOS attributes Apple events to the responsible app
  ([Apple forums](https://developer.apple.com/forums/thread/697278)).

## 2. The bundled app

```bash
Scripts/bundle.sh
open dist/iNotch.app
```

`Scripts/bundle.sh` builds a release binary, wraps it in `dist/iNotch.app` with
an Info.plist that declares the URL scheme and the permission strings, puts
the `notch` command at `dist/iNotch.app/Contents/Helpers/notch`, and ad hoc
signs the bundle.

Put the command on your PATH:

```bash
ln -s "$PWD/dist/iNotch.app/Contents/Helpers/notch" /usr/local/bin/notch
notch ping
```

To start iNotch at login, add `dist/iNotch.app` under System Settings > General
> Login Items.

### Gatekeeper

iNotch is ad hoc signed, not signed with an Apple Developer certificate and not
notarised. macOS will block the first launch.

On macOS 15 (Sequoia) and later, the Control-click Open shortcut is gone. The
steps are:

1. Double-click iNotch.app. macOS says it could not verify the app. Click Done.
2. Open System Settings > Privacy & Security.
3. Scroll down to the Security section. Next to the message about iNotch, click
   Open Anyway.
4. Confirm with your password or Touch ID, then click Open Anyway again.

Apple's own instructions:
[Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

The alternative is to remove the quarantine attribute that Safari, the
Finder and Homebrew put on downloaded files:

```bash
xattr -r -d com.apple.quarantine /Applications/iNotch.app
```

An app you build yourself with `Scripts/bundle.sh` carries no quarantine flag,
so this only matters for a copy downloaded from GitHub Releases or installed by
Homebrew.

On macOS 26, apps with no signature at all are blocked everywhere, and only ad
hoc signed apps can be allowed through
([Eclectic Light](https://eclecticlight.co/2026/08/11/how-can-you-run-code-that-hasnt-been-notarised/)).
That is why `bundle.sh` signs with `codesign -s -`.

## 3. Homebrew

iNotch is distributed through a personal tap, a Git repository named
`homebrew-notch` with the cask in `Casks/notch.rb`
([How to create and maintain a tap](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)).

```bash
brew tap GITHUB_USER/notch
brew install --cask notch
```

The cask installs `iNotch.app` into `/Applications` and links the `notch`
command into Homebrew's `bin`. Homebrew removed the `--no-quarantine` flag in
version 4.7 and 5.0 ([Homebrew 5.0.0 release notes](https://brew.sh/2025/11/12/homebrew-5.0.0/)),
so the Gatekeeper step above still applies after a Homebrew install. The cask's
install message repeats the two options.

Upgrade and remove:

```bash
brew upgrade --cask notch
brew uninstall --cask notch
brew uninstall --zap --cask notch     # also deletes ~/Library/Application Support/Notch
```

## Permissions you will be asked for

| Prompt | When | Why |
| --- | --- | --- |
| Automation: control Music or Spotify | First time now playing reads a player | iNotch sends Apple events to the music app ([NSAppleEventsUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription)). |
| Calendars: full access | When the bundled app starts the calendar feature | macOS 14 requires full access to read events ([requestFullAccessToEvents](https://developer.apple.com/documentation/eventkit/ekeventstore/requestfullaccesstoevents(completion:))). |

No Accessibility permission is needed. Hover detection uses a global mouse
monitor, and only key event monitors require Accessibility
([addGlobalMonitorForEvents](https://developer.apple.com/documentation/appkit/nsevent/addglobalmonitorforevents(matching:handler:))).

If you decline a prompt, the related section shows a one line hint and the rest
of iNotch keeps working. Change your mind later under System Settings > Privacy
& Security > Automation or Calendars.

## Files iNotch writes

| Path | What |
| --- | --- |
| `~/Library/Application Support/Notch/notch.sock` | The socket the `notch` command connects to. |
| `~/Library/Application Support/Notch/` | Shelf contents and other small state. |

Delete the folder to reset. `brew uninstall --zap` does this for you.

## Troubleshooting

`notch: cannot reach the iNotch app. Is it running?`
: The app is not running, or the CLI and app use different socket paths. Start
  the app, and check `echo $NOTCH_SOCKET` in the shell that runs the command.

The shape does not line up with the notch
: Quit and relaunch after changing displays or scaling. The app repositions on
  display changes, but a scaling change while it was closed can leave it a few
  points off. Please file an issue with your Mac model and resolution.

Nothing shows for Music or Spotify
: Open System Settings > Privacy & Security > Automation and make sure iNotch
  (or your terminal, when running from source) is allowed to control the
  player. Only Music and Spotify are supported; see the README for why.

The log
: Run the app with `NOTCH_DEBUG=1` to get log lines on stderr, or, for the
  bundled app, `log stream --predicate 'subsystem == "com.notchapp"' --level debug`.
