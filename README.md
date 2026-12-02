# Notch (working name)

A MacBook notch app. This is step 1 of the build: the notch shell.

## What works in this step

- A black shape that sits exactly over the notch
- Hover the notch to expand it, move away to close it
- Spring animation on the shape and its content
- A fallback pill on screens without a notch
- Repositions when displays change
- A status bar item with Quit

## Requirements

- macOS 14 or later
- Xcode 15 or later

## Run it

In Xcode: open `Package.swift`, pick the `NotchApp` scheme and "My Mac", press Run.

In Terminal:

```bash
swift run
```

Quit from the capsule icon in the menu bar.

## Project layout

```
Sources/NotchApp/
  NotchAppMain.swift     Entry point
  AppDelegate.swift      Starts the controller, status bar item
  NotchController.swift  Panel, pointer tracking, open and close logic
  NotchGeometry.swift    Finds the notch size and position on a screen
  NotchPanel.swift       The transparent window above the menu bar
  NotchViewModel.swift   State shared with SwiftUI
  NotchShape.swift       The animatable notch outline
  NotchView.swift        SwiftUI view, placeholder content
```

## Build order

1. Notch shell and animation (this step)
2. The `notch` command and live activity pill
3. Now playing and HUD
4. File shelf
5. Calendar with join button
6. Plugin docs and public launch

## License

Not chosen yet.
