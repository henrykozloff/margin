# Margin

A macOS menu bar app for reading. Highlight text in any app, press ⌥Space, and a small note appears beside the selection, like one written in the margin.

## Status

| Milestone | State |
| --- | --- |
| 1. Menu bar app, hotkey, read the selection, panel showing it | Built. Needs a hands-on check with Accessibility switched on. |
| 2. Streaming explanation | Built and tested against a fake server. Needs your API key for a real run. |
| 3. Follow-up chat | Built. Needs your API key for a real run. |
| 4. Paper context | Not started. The `PaperContext` package waits on its own branch. |
| 5. Settings and presets | Not started. The prompts are in `Presets/`. |
| 6. History | Not started |
| 7. Signed .dmg release | The workflow waits on its own branch. |

## Using it

1. Build it (below) and open `build/Margin.app`.
2. The first run screen asks for Accessibility access. Switch Margin on in System Settings. Margin can't read selections without it.
3. Add your Anthropic API key, from the first run screen or **Add API Key…** in the menu bar menu. Margin checks it with Anthropic (a free call) and keeps it in your login keychain.
4. Highlight text anywhere and press ⌥Space. The note streams in beside the selection. Esc or a click elsewhere closes the panel and stops the note. Pin keeps it open, and a pinned panel can be dragged.
5. Once the note is written, type a follow-up in the box under it and press Return. Answers appear under each question, and the whole exchange stays in the panel until you close it.
6. ⌃⌥M, or the menu bar icon, turns Margin off and on. When it's off, ⌥Space types as usual.

## How notes are written

Notes come from Claude Opus 5.5 through the Anthropic API, streamed as they're written. The system prompt is assembled from `Presets/presets.json` (see `Presets/README.md`), with the style and length you pick. Short and one-line notes use low effort so the first words show up fast; detailed notes use medium.

- **Refusals.** Opus 5.5's safety classifiers occasionally decline a request. Margin turns on Anthropic's server-side fallback, so when that happens another Claude model finishes the note instead, and the panel only says Claude declined if every model does.
- **Caching.** The system prompt and the conversation are marked for prompt caching, so follow-up questions on the same highlight reread the earlier turns at the cached rate.
- **Errors.** A busy or failing API is retried twice before any text shows; after that the panel says what went wrong and offers Try Again.
- **Privacy.** Only the highlighted text (and, from milestone 4, parts of the open document) is sent, and only when you press the shortcut.

The provider sits behind the `LLMProvider` protocol in MarginKit, so a local Ollama model can be added later without touching the panel.

## Building

You need Xcode 26 or later. The Xcode project is generated from `project.yml` by [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Run `xcodegen generate` after changing `project.yml`. `Margin.xcodeproj` is committed too, so Xcode and the release workflow can use it as is.

```sh
scripts/build.sh            # Debug build into build/Margin.app
scripts/build.sh Release
```

Builds are signed with the Developer ID in `project.yml`, so macOS keeps the Accessibility permission, and keychain access to the API key, from one build to the next. Signing needs the Mac unlocked. While it's locked, `SIGN=adhoc scripts/build.sh` signs ad hoc instead; without the certificate, run `CODE_SIGNING_ALLOWED=NO scripts/build.sh`. Either way you will have to grant Accessibility again after each build, and macOS asks before an ad hoc build reads the saved key.

## Tests

```sh
cd MarginKit && swift test
```

The Anthropic client is tested against a fake server inside the test process (`StubServer`), so the tests never reach the network or spend anything: streaming, refusals, model fallbacks, retries, dropped connections and the exact request body.

Debug builds can also draw the panel's states to PNG files, which is handy for checking the look without clicking through the app:

```sh
build/Margin.app/Contents/MacOS/Margin --render-previews /tmp/margin-previews
```

And they can run the panel's note and follow-up flow against a scripted model, with the real presets, to check the app side end to end without an API key:

```sh
build/Margin.app/Contents/MacOS/Margin --self-test
```

## Layout

- `Margin/` is the app: menu bar icon, hotkeys, reading the selection, the panel, the first run screen and the API key window. `Margin/Notes/` drives one panel's note.
- `MarginKit/` holds the logic that doesn't need the app around it, with tests: where the panel goes, the Cmd+C fallback that puts your clipboard back afterwards, the streaming Anthropic client (`LLM/`), and prompt assembly from the presets (`Prompts/`).
- `Presets/` holds the explanation styles, lengths and prompt text.
- `docs/app-notes.md` covers how each app (Preview, Acrobat, Chrome, Safari, Zotero) exposes its selection and open document.
