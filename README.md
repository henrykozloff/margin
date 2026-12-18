<p align="center">
  <img src="Branding/AppIcon.appiconset/icon_256.png" width="128" alt="Margin icon">
</p>

<h1 align="center">Margin</h1>

<p align="center">A note in the margin of anything you read.</p>

<p align="center">
  <a href="https://github.com/henrykozloff/margin/releases/latest"><b>Download for Mac</b></a>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  <a href="https://henrykozloff.github.io/margin/">Website</a>
</p>

Highlight text in any app, press ⌥Space, and a small note pops out beside the selection explaining it. Margin reads the rest of the paper too, so it knows what an abbreviation from page 2 means. Ask a follow-up underneath, press Esc, and keep reading.

## Install

1. Download `Margin-<version>.dmg` from [Releases](https://github.com/henrykozloff/margin/releases/latest). Margin needs macOS 14 Sonoma or later and runs on Apple silicon and Intel Macs.
2. Open the .dmg and drag Margin into Applications, then open it from there. It's signed with a Developer ID and notarized by Apple, so it opens without warnings.
3. The first run screen asks for two things:
   - **Accessibility access.** Switch Margin on in System Settings > Privacy & Security > Accessibility. Margin can't read selections without it, and it only reads one when you press the shortcut.
   - **Your Anthropic API key**, from [console.anthropic.com](https://console.anthropic.com). Notes are written by Claude and billed to your Anthropic account. Margin checks the key with a free call and keeps it in your login keychain.
4. Leave "Open Margin when you log in" ticked so it's always ready. You can change that later in Settings.

Margin lives in the menu bar and has no Dock icon.

## Using it

1. Highlight text anywhere and press ⌥Space. The note streams in beside the selection. Drag the panel from anywhere on it to move it off the text. Esc or a click elsewhere closes it and stops the note, and Pin keeps it open. Right-click a note to copy it.
2. To ask something without highlighting, press ⌥Space with nothing selected. The panel opens with an empty question box, and the answer uses the paper you have open as context.
3. Once the note is written, type a follow-up in the box under it and press Return. Answers appear under each question, and the whole exchange stays in the panel until you close it.
4. ⌃⌥M, or the menu bar icon, turns Margin off and on. When it's off, ⌥Space types as usual.
5. **Settings…** in the menu (⌘,) holds everything else on one page: opening at login, the default style and length, your background, the styles themselves (edit any built-in one, or add your own), a style per app, where the panel goes (beside the selection or docked to the right edge), dark or light, and both shortcuts.
6. **History…** in the menu (⌘Y) lists every paper you've made notes in, most recent first, with its notes and follow-ups. The search box looks through paper titles, highlights, notes and questions, and a paper whose title matches shows all of its notes. Hover over a note to copy or delete it, and click **Open** to open the paper again.

History keeps a note once its first reply finishes, and adds each follow-up that gets an answer. Notes that were declined, failed or closed halfway aren't kept. It's stored with SwiftData in `~/Library/Application Support/Margin/History.store`, on this Mac only.

## How notes are written

Notes come from Claude through the Anthropic API, streamed as they're written. The model is set in `MarginKit/Sources/MarginKit/LLM/AnthropicProvider.swift`. The system prompt is assembled from `Presets/presets.json` (see `Presets/README.md`), with the style and length you pick. Short and one-line notes use low effort so the first words show up fast; detailed notes use medium.

- **Refusals.** Claude's safety classifiers occasionally decline a request. Margin turns on Anthropic's server-side fallback, so when that happens another Claude model finishes the note instead, and the panel only says Claude declined if every model does.
- **Caching.** The system prompt and the conversation are marked for prompt caching, so follow-up questions on the same highlight reread the earlier turns at the cached rate.
- **Errors.** A busy or failing API is retried twice before any text shows; after that the panel says what went wrong and offers Try Again.
- **Privacy.** Only the highlighted text and parts of the open document are sent, and only when you press the shortcut.

## Paper context

When you highlight text, Margin looks for the document it came from:

- **Preview** and other document apps: the window's file, through Accessibility.
- **Safari, Chrome, Arc, Brave, Edge**: the page's address. PDFs are downloaded once (arXiv abstract pages fetch the PDF), and ordinary web pages are read as they are on screen.
- **Acrobat**: AppleScript for Acrobat Pro, the window title and Spotlight for Reader.
- **Zotero**: the reader's title, matched against the PDFs in `~/Zotero/storage`.

AppleScript is only a fallback, so the "Margin wants to control …" prompt only shows up for apps that don't say through Accessibility. Reading a PDF in Documents, Desktop or Downloads asks once for access to that folder.

The paper's text is pulled out with PDFKit and cached (in `~/Library/Caches/com.hkozloff4.margin`), so each paper is read once. Every request then carries the paper's title, abstract and the abbreviations it defines ("Long Name (LN)"), with the passages around the highlight. Follow-up questions also get the passages that best match them, found with a local keyword search. The panel's header shows the paper's title. When there's no document, or it can't be read (a paywall, a scanned PDF), the panel says it's explaining the selection alone.

The provider sits behind the `LLMProvider` protocol in MarginKit, so a local Ollama model can be added later without touching the panel.

## Building

You need Xcode 26 or later. The Xcode project is generated from `project.yml` by [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Run `xcodegen generate` after changing `project.yml`. `Margin.xcodeproj` is committed too, so Xcode and the release workflow can use it as is.

```sh
scripts/build.sh            # Debug build into build/Margin.app
scripts/build.sh Release
```

Builds are signed with the Developer ID in `project.yml`, so macOS keeps the Accessibility permission, and keychain access to the API key, from one build to the next. Signing needs the Mac unlocked. While it's locked, `SIGN=adhoc scripts/build.sh` signs ad hoc instead; without the certificate, run `CODE_SIGNING_ALLOWED=NO scripts/build.sh`. Either way you will have to grant Accessibility again after each build, and macOS asks before an ad hoc build reads the saved key.

Releases are built, signed, notarized and published as described in [docs/RELEASING.md](docs/RELEASING.md).

## Tests

```sh
(cd MarginKit && swift test)
(cd PaperContext && swift test)
```

The Anthropic client is tested against a fake server inside the test process (`StubServer`), so the tests never reach the network or spend anything: streaming, refusals, model fallbacks, retries, dropped connections and the exact request body.

Debug builds can also draw the panel's states to PNG files, which is handy for checking the look without clicking through the app:

```sh
build/Margin.app/Contents/MacOS/Margin --render-previews /tmp/margin-previews
build/Margin.app/Contents/MacOS/Margin --render-settings /tmp/margin-settings.png
build/Margin.app/Contents/MacOS/Margin --render-history /tmp/margin-history.png dark
```

And they can run the panel's note and follow-up flow against a scripted model, with the real presets, to check the app side end to end without an API key:

```sh
build/Margin.app/Contents/MacOS/Margin --self-test
```

## Layout

- `Margin/` is the app: menu bar icon, hotkeys, reading the selection, the panel, the first run screen and the API key window. `Margin/Notes/` drives one panel's note.
- `MarginKit/` holds the logic that doesn't need the app around it, with tests: where the panel goes, the Cmd+C fallback that puts your clipboard back afterwards, the streaming Anthropic client (`LLM/`), and prompt assembly from the presets (`Prompts/`).
- `Margin/Documents/` finds the open document in each app.
- `Margin/History/` is the history window. MarginKit's `History/` keeps notes with SwiftData (`HistoryStore`) and groups and searches them by paper (`HistoryIndex`).
- `Margin/Settings/` is the settings window and the store behind it (UserDefaults). MarginKit's `StyleCatalog` merges the preset styles with your edits and your own styles.
- `PaperContext/` splits a paper's text into passages, finds its abbreviations, title and abstract, and ranks passages for a question. MarginKit's `Documents/` reads PDFs, downloads and caches them.
- `Presets/` holds the explanation styles, lengths and prompt text.
- `docs/app-notes.md` covers how each app (Preview, Acrobat, Chrome, Safari, Zotero) exposes its selection and open document.
