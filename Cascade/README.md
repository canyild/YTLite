# Cascade

A list-style app launcher for iOS with a wave alphabet scroller and a Home Screen widget.

## Build

Requires Xcode 26 or later (iOS 26 SDK, for Liquid Glass).

    brew install xcodegen
    cd Cascade && xcodegen && open Cascade.xcodeproj

Select your Team on both targets. If you change the bundle id, also change the
App Group in `project.yml` and `Shared/AppLibrary.swift`.

## Limits set by iOS

- Apps are opened through URL schemes or Shortcuts; iOS does not let an app list what is installed.
- Other apps' icons are not available, so rows show a letter tile.
- Widgets cannot scroll. The widget pages through the list with its arrow buttons.
- Tapping a widget row opens Cascade briefly, which then opens the app.
