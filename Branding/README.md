# Margin logo

A page with one highlighted line and a yellow note stuck in its margin. That is the whole app in one picture: you highlight something and a note pops out beside it.

## Files

- `app-icon.svg` is the full app icon source (1024 canvas).
- `menubar-icon.svg` is the 18pt menu bar icon. It is black only so macOS can tint it.
- `AppIcon.appiconset` holds every macOS app icon size. Drop it into `Assets.xcassets`.
- `MenuBarIcon.imageset` is the menu bar icon, already marked as a template image. Drop it into `Assets.xcassets` too.
- `dmg/` is the page behind the window that opens with the .dmg, at 1x and 2x. `scripts/release/dmg-background.swift` draws it.
- `alternates/` holds earlier directions that were not picked.

## Using the menu bar icon

```swift
let image = NSImage(named: "MenuBarIcon")
image?.isTemplate = true
statusItem.button?.image = image
```

## Colors

| Name | Hex |
| --- | --- |
| Ink | `#141414` |
| Highlighter | `#FFD43B` |
| Margin rule | `#FF6B4A` |
| Paper | `#FAF7F0` |
