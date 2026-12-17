# Margin

A macOS menu bar app for reading. Highlight text in any app, press ⌥Space, and a small note appears beside the selection, like one written in the margin.

## Status

| Milestone | State |
| --- | --- |
| 1. Menu bar app, hotkey, read the selection, panel showing it | Built. Needs a hands-on check with Accessibility switched on. |
| 2. Streaming explanation | Not started |
| 3. Follow-up chat | Not started |
| 4. Paper context | Not started. The `PaperContext` package waits on its own branch. |
| 5. Settings and presets | Not started. The prompts wait on their own branch. |
| 6. History | Not started |
| 7. Signed .dmg release | The workflow waits on its own branch. |

## Using it

1. Build it (below) and open `build/Margin.app`.
2. The first run screen asks for Accessibility access. Switch Margin on in System Settings. Margin can't read selections without it.
3. Highlight text anywhere and press ⌥Space. Esc or a click elsewhere closes the panel. Pin keeps it open, and a pinned panel can be dragged.
4. ⌃⌥M, or the menu bar icon, turns Margin off and on. When it's off, ⌥Space types as usual.

## Building

You need Xcode 26 or later. The Xcode project is generated from `project.yml` by [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Run `xcodegen generate` after changing `project.yml`. `Margin.xcodeproj` is committed too, so Xcode and the release workflow can use it as is.

```sh
scripts/build.sh            # Debug build into build/Margin.app
scripts/build.sh Release
```

Builds are signed with the Developer ID in `project.yml`, so macOS keeps the Accessibility permission from one build to the next. Signing needs the Mac unlocked. Without the certificate, run `CODE_SIGNING_ALLOWED=NO scripts/build.sh`. You will then have to grant Accessibility again after each build.

## Tests

```sh
cd MarginKit && swift test
```

Debug builds can also draw the panel's states to PNG files, which is handy for checking the look without clicking through the app:

```sh
build/Margin.app/Contents/MacOS/Margin --render-previews /tmp/margin-previews
```

## Layout

- `Margin/` is the app: menu bar icon, hotkeys, reading the selection, the panel and the first run screen.
- `MarginKit/` holds the logic that doesn't need the app around it, with tests: where the panel goes, and the Cmd+C fallback that puts your clipboard back afterwards.
- `docs/app-notes.md` covers how each app (Preview, Acrobat, Chrome, Safari, Zotero) exposes its selection and open document.
