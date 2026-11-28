<img src="assets/preview.jpg" alt="The 0tab disk open on a macOS desktop, showing Finder, Messages, Linear, Helium, Device Hub and Rex">

# 0tab

A ⌘Tab replacement for macOS. Hold ⌘, press Tab, and a disk of your running apps opens around
the cursor. Point towards an app and release ⌘ to switch.

Heavily inspired by [Pieoneer](https://appahead.studio/apps/pieoneer/), but it fixes some
parts I was not satisfied with. The main one: the app closest to the cursor is selected from
anywhere on screen, so you never have to land on an icon.

## Build and install

Needs macOS 14 or later and Xcode 16 or later.

```sh
xcodebuild -project 0tab.xcodeproj -scheme 0tab -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/0tab.app /Applications/
open /Applications/0tab.app
```

On first launch, allow 0tab under System Settings → Privacy & Security → Accessibility.
macOS requires this before an app may take over a keyboard shortcut.

The project is signed with my development team. To build it yourself, set your own
`DEVELOPMENT_TEAM` in the build settings.

## Use

| Input | Action |
| --- | --- |
| ⌘Tab | Open the disk |
| Mouse, Tab, ⇧Tab | Choose an app |
| Release ⌘ or click | Switch to it |
| esc | Close |
| ⌘, or double click the centre | Settings |
