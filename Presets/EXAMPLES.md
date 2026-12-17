# Target notes

No API key was available when these presets were written, so these are hand-written targets rather than model output. They show the tone the prompts are aiming for. Each case is in `samples.json`, and the reader background is "econ + stats student at Penn".

## Card and Krueger, minimum wage

Highlight: "Relative to stores in PA, FTE employment rose in NJ after the increase."

**Plain English, short**
New Jersey raised its minimum wage and Pennsylvania didn't, so Pennsylvania shows what New Jersey would have looked like without the raise. Compared with that baseline, New Jersey's fast-food stores ended up with more staff, not fewer. FTE means full-time-equivalent, so two part-timers count as one full-time worker.

**Technical, short**
This is the difference-in-differences result: the change in FTE employment in NJ minus the change in eastern PA, with PA as the control for common shocks. A positive estimate contradicts the competitive model's prediction of job losses. It rests on parallel trends, meaning NJ and PA stores would have moved together absent the increase.

**Define terms only, short**
FTE: full-time-equivalent employment, where the paper counts a part-time worker as half a full-time one.
NJ: New Jersey, which raised its minimum wage.
PA: Pennsylvania, the comparison state where the minimum stayed the same.

**With an example, one line**
If a NJ store went from 20 to 21 FTE workers while a similar PA store went from 20 to 19, the relative gain is 2 workers.

**Analogy, short**
It's like testing a new fertilizer on one field and leaving the field next door alone, then comparing how both grew over the same season. Weather hits both fields, so the gap is the fertilizer. The analogy breaks down because states aren't randomly assigned, so other differences between NJ and PA could still matter.

## Imbens and Angrist, LATE

Highlight: "Under monotonicity, the IV estimand equals the LATE."

**Technical, one line**
With a binary instrument and no defiers, the Wald ratio identifies the local average treatment effect, the mean effect for compliers only.

**Plain English, short**
IV doesn't give you the effect for everyone. It gives the average effect for the people whose treatment was actually changed by the instrument, which the paper calls the local average treatment effect. Monotonicity is the assumption that nobody does the opposite of what the instrument pushes them toward.

## Transformer, multi-head attention

Highlight: "Multi-head attention allows the model to jointly attend to information from different representation subspaces at different positions."

**Analogy, short**
Think of several readers going through the same sentence at once, each looking for something different: one tracks who did what, another tracks tense. Their notes get combined at the end. Where it breaks down: the "readers" aren't assigned topics, they learn whatever split happens to help.

## Web page, no document found

Panel note: "No document found. Explaining the selection alone."
Highlight: "The Fed's dot plot shifted hawkish, with the median dot implying two fewer cuts."

**Plain English, short**
The dot plot is the chart where each Fed official marks where they expect interest rates to go. "Hawkish" means leaning toward keeping rates higher to fight inflation. The middle official now expects two fewer rate cuts than before.

## What to check when testing with a real key

- The note never opens with a restatement or "This passage".
- Acronyms come from the glossary (FTE as full-time-equivalent, not a generic guess).
- No markdown, headings or bullets show up, except the per-term lines in Define terms only.
- One line really is one sentence.
- Follow-ups that go beyond the paper say so.
