#!/usr/bin/env python3
"""Writes assets/about/licences.txt: the licences of everything in yfme that is not a Dart package.

    (cd rust && cargo metadata --offline --locked --format-version 1) | python3 tool/licences.py

Flutter collects those of the Dart packages itself. This file adds the Rust libraries (with the texts their makers ship),
the models, yt-dlp and Python, ffmpeg, and the fonts and sounds of nobody else. About shows both. Run it again after a
change of rust/Cargo.lock.

One entry: a line with `== name, name, name`, then its text up to the next such line.
"""
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/about/licences.txt"
FILES = re.compile(r"^(licen[cs]e|copying|unlicense|notice|copyright)", re.I)

OWN = [
    (
        "ffmpeg (Windows and Linux)",
        "ffmpeg edits videos on Windows and Linux. yfme runs it as a program of its own and is not linked with it.\n"
        "It is an LGPL build by BtbN (https://github.com/BtbN/FFmpeg-Builds), without any GPL part, under the GNU Lesser General\n"
        "Public License, version 2.1 or later. Its source: https://ffmpeg.org/download.html\n"
        "The whole text lies beside the program as ffmpeg-LICENSE.txt, and at https://www.gnu.org/licenses/lgpl-2.1.html",
    ),
    (
        "yt-dlp",
        "yt-dlp finds the video behind a link. It is released into the public domain (The Unlicense).\n"
        "https://github.com/yt-dlp/yt-dlp",
    ),
    (
        "Python",
        "Copyright (c) 2001 Python Software Foundation. All rights reserved.\n"
        "Python runs yt-dlp. Python Software Foundation License Version 2: https://docs.python.org/3/license.html",
    ),
    (
        "Model: Whisper base (speech into words)",
        "Copyright (c) 2022 OpenAI. MIT License. https://github.com/openai/whisper\n"
        "In the form of whisper.cpp, Copyright (c) 2023-2026 The ggml authors. MIT License.\n"
        "Only downloaded when \"Turn speech into words\" is on.",
    ),
    (
        "Model: Parakeet TDT 0.6B v3 (speech into words)",
        "Copyright (c) NVIDIA Corporation. Creative Commons Attribution 4.0: https://creativecommons.org/licenses/by/4.0/\n"
        "https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3. Changed: made smaller, to 8 bits, by the sherpa-onnx project.\n"
        "Only downloaded when \"Turn speech into words\" is on.",
    ),
    (
        "Model: multilingual-e5-small (finding by meaning)",
        "Copyright (c) Microsoft Corporation. MIT License. https://huggingface.co/intfloat/multilingual-e5-small\n"
        "Only downloaded when it is switched on.",
    ),
    (
        "Model: CLIP ViT-B/32 (finding by what a picture shows)",
        "Copyright (c) 2021 OpenAI. MIT License. https://github.com/openai/CLIP\nOnly downloaded when it is switched on.",
    ),
    (
        "Models: OPUS-MT (translating)",
        "Copyright (c) Helsinki-NLP, Language Technology Research Group at the University of Helsinki.\n"
        "Creative Commons Attribution 4.0: https://creativecommons.org/licenses/by/4.0/ Some languages Apache License 2.0.\n"
        "https://github.com/Helsinki-NLP/Opus-MT. Changed: made smaller, to 8 bits. Only downloaded when a language is picked.",
    ),
    (
        "OpenStreetMap",
        "Maps: © OpenStreetMap contributors, Open Database License (ODbL) 1.0. https://www.openstreetmap.org/copyright",
    ),
]


def main() -> int:
    meta = json.load(sys.stdin)
    packages = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    members = set(meta["workspace_members"])
    # Only what is built into the app: neither what tests need nor what builds it.
    seen, todo = set(), list(members)
    while todo:
        i = todo.pop()
        if i in seen:
            continue
        seen.add(i)
        for d in nodes[i]["deps"]:
            if any(k["kind"] is None for k in d["dep_kinds"]):
                todo.append(d["pkg"])
    texts: dict[str, set[str]] = defaultdict(set)
    kept: dict[str, str] = {}
    bare: dict[str, set[str]] = defaultdict(set)
    for i in sorted(seen - members):
        p = packages[i]
        name = f"{p['name']} {p['version']}"
        folder = Path(p["manifest_path"]).parent
        found = [f for f in sorted(folder.iterdir()) if f.is_file() and FILES.match(f.name)]
        # With a choice, the shortest text is the one that is used: MIT rather than Apache.
        choice = " OR " in (p["license"] or "") or "/" in (p["license"] or "")
        if choice and len(found) > 1:
            mit = [f for f in found if "mit" in f.name.lower()]
            found = mit or found[:1]
        if not found:
            bare[p["license"] or "see its page"].add(f"{name} ({p.get('repository') or 'crates.io'})")
            continue
        for f in found:
            text = f.read_text("utf-8", "replace").strip().replace("\r\n", "\n")
            key = re.sub(r"\s+", " ", text).lower()
            kept.setdefault(key, text)
            texts[key].add(name)
    out = []
    models = (ROOT / "assets/models/LICENSE.md").read_text("utf-8").split("\n\n")[0]
    for name, text in [*OWN, ("Models: ocrs (words in pictures)", models)]:
        out.append(f"== {name}\n{text}\n")
    for key, names in sorted(texts.items(), key=lambda x: sorted(x[1])[0].lower()):
        body = "\n".join(l if not l.startswith("== ") else " " + l for l in kept[key].split("\n"))
        out.append(f"== {', '.join(sorted(names, key=str.lower))}\n{body}\n")
    for licence, names in sorted(bare.items()):
        listed = "\n".join(sorted(names, key=str.lower))
        out.append(f"== Rust libraries under {licence}\nThese come without a text of their own:\n\n{listed}\n")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(out), "utf-8")
    print(f"{len(seen - members)} libraries, {len(out)} entries, {OUT.stat().st_size // 1024} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
