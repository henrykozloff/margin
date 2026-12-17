# Margin logo

A bold yellow asterisk beside a coral margin rule. The asterisk is the classic mark for a note in the margin.

## Files

- `app-icon.svg` is the full app icon source (1024 canvas).
- `mark.svg` is the mark alone, with no background, for the website or README.
- `menubar-icon.svg` is the 18pt menu bar icon. It is black only so macOS can tint it.
- `AppIcon.appiconset` holds every macOS app icon size. Drop it into `Assets.xcassets`.
- `MenuBarIcon.imageset` is the menu bar icon, already marked as a template image. Drop it into `Assets.xcassets` too.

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
