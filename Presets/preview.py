#!/usr/bin/env python3
"""Print the exact prompt Margin would send, built from presets.json.

Usage:
  python3 preview.py                      # list the sample cases
  python3 preview.py minwage technical short
  python3 preview.py late define_terms one_line --followup "how is this used today?"

It only prints. It never calls an API.
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
P = json.load(open(os.path.join(HERE, "presets.json")))
CASES = json.load(open(os.path.join(HERE, "samples.json")))


def fill(template, values):
    return re.sub(r"\{\{(\w+)\}\}", lambda m: values.get(m.group(1), ""), template)


def document_block(case):
    block = P["system"]["document"]
    if not case.get("abstract"):
        block = re.sub(r"<abstract>.*?</abstract>\n", "", block)
    if not case.get("glossary"):
        block = re.sub(r"<glossary>.*?</glossary>\n.*$", "", block, flags=re.S)
    glossary = "\n".join(f"{k}: {v}" for k, v in case.get("glossary", {}).items())
    return fill(block, {**case, "glossary": glossary}).strip()


def build_system(case, style_id, length_id, follow_up):
    s = P["system"]
    style = next(x for x in P["styles"] if x["id"] == style_id)
    length = next(x for x in P["lengths"] if x["id"] == length_id)
    parts = [s["base"]]
    if case.get("background"):
        parts.append(fill(s["background"], case))
    parts.append(document_block(case) if case.get("title") else s["noDocument"])
    parts += [style["instruction"], length["instruction"]]
    if follow_up:
        parts.append(s["followUp"])
    return P["assembly"]["joiner"].join(parts)


def build_user(case):
    u = P["user"]
    nearby = fill(u["nearbyBlock"], case) if case.get("nearby") else ""
    return fill(u["explain"], {**case, "nearbyBlock": nearby})


def main():
    args = sys.argv[1:]
    if len(args) < 3:
        print("Cases:", ", ".join(CASES))
        print("Styles:", ", ".join(x["id"] for x in P["styles"]))
        print("Lengths:", ", ".join(x["id"] for x in P["lengths"]))
        return
    case, style_id, length_id = CASES[args[0]], args[1], args[2]
    question = args[args.index("--followup") + 1] if "--followup" in args else None
    print("=== SYSTEM ===\n" + build_system(case, style_id, length_id, bool(question)))
    print("\n=== USER ===\n" + build_user(case))
    if question:
        print("\n=== ASSISTANT ===\n(the first note)")
        print("\n=== USER ===\n" + fill(P["user"]["followUp"], {"passagesBlock": "", "question": question}))


if __name__ == "__main__":
    main()
