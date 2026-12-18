# Presets

The prompts behind Margin's explanation panel. Everything lives in `presets.json` so the app can load it as data and the settings window can edit it without touching code.

## What's in the file

`system.base` sets the voice. It tells the model it is writing a note in the margin, not chatting: no greeting, no restating the highlight, plain text with no markdown, no em dashes, and no invented results. It also tells the model to resolve acronyms and symbols from the paper before falling back on generic meanings.

`system.background` holds the "my background" field. It is skipped when the field is empty.

`system.document` carries the paper's title, abstract and abbreviation glossary. When no document is found, `system.noDocument` takes its place, and the panel shows `panelNotes.noDocument` above the note.

`styles` holds the five built-in presets (Plain English, Technical, Define terms only, With an example, Analogy). Each one is a short instruction added after the base rules, so a custom style only has to say how it differs. `customStyleTemplate` shows the shape of a user-made style.

`lengths` holds One line, Short and Detailed, each with a word target and a suggested `maxTokens` cap.

`system.question` takes its place when the reader presses the shortcut with nothing highlighted and types a question instead. It goes in right after that first question, and covers the questions after it too.

`system.followUp` is added once the reader starts asking follow-up questions. It lifts the length limit for those answers and asks the model to flag anything that comes from general knowledge rather than the paper.

`user` holds the message templates. Nearby paragraphs and the highlight go in the user message because they change with every selection.

## How a request is built

The system prompt is the blocks below, joined with a blank line, in this order:

1. `base`
2. `background` (if set)
3. `document`, or `noDocument`
4. the chosen style
5. the chosen length

The order puts the parts that change least at the top. The paper block stays the same for every highlight in a paper, so it can be cached with prompt caching, and switching style or length only changes the tail.

The app never changes a panel's system prompt once its note is written, because Claude's earlier replies (and their cached prefix) are only valid against the exact conversation that produced them. So `followUp` is not appended to the system prompt. It goes in once, as a system message right after the reader's first follow-up question, and stays in the conversation from then on. `preview.py` still shows it appended, which reads the same.

The first user message is `user.explain`: optional `<nearby_text>`, then `<highlight>`. Follow-ups are plain user turns, with `<relevant_passages>` in front when the chunk search finds something.

Empty pieces are dropped rather than sent blank: no abstract tag without an abstract, no glossary without entries, no nearby block without nearby text.

## Trying it

```
python3 preview.py                               # list sample cases, styles, lengths
python3 preview.py minwage plain_english short
python3 preview.py late define_terms one_line --followup "how is this used today?"
```

`preview.py` only prints the assembled prompt from `samples.json`. It never calls an API, so you can paste the output into the Anthropic console to check the tone with your own key.

`EXAMPLES.md` has the notes these prompts are aiming for, written by hand, plus what to look for when you test.

## Editing

Placeholders use `{{name}}`. Style ids are stable keys for per-app defaults and history, so rename `name` freely but keep `id` once it ships. The em dash rule in `base` is a personal preference and can be removed there.
