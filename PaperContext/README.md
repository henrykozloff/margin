# PaperContext

Plain Swift logic that turns a paper's text into context for a prompt. It has no
PDFKit or AppKit code and no dependencies, so it builds and tests on macOS and Linux.
The app reads the PDF with PDFKit and hands the page strings to this package.

## What it does

- **Glossary.** Finds abbreviations the paper defines with the pattern "Long Name (LN)".
- **Chunker.** Splits the text into passages of about 180 words, ending at sentence breaks.
- **Ranker.** Scores passages against a question with BM25, a local keyword search.
- **Paper.** Ties it together: title, abstract, glossary, the passages around a selection
  and the passages that match a follow-up question.

## Use

```swift
import PDFKit
import PaperContext

let pdf = PDFDocument(url: url)!
let pages = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }

let paper = Paper(pages: pages)   // build once per document and cache it
let context = paper.context(for: selection, question: followUp)
```

`context` is plain text with a title, an abstract, a list of abbreviations, the
passages around the selection and, when there is a question, the passages that match it.
Put it in the prompt before the selection.

## Add it to the app

In Xcode, choose File, Add Package Dependencies, then Add Local, and pick this folder.

## Tests

```sh
cd PaperContext
swift test
```
