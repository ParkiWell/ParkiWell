#!/usr/bin/env python3
"""Sync motion-coach reference assets from the motion-coach-cv engine repo.

The Dart engine is data-driven: `RoutineSession` needs the same
`exercise-template.v1` documents the Python reference engine uses. They are
generated artifacts of the engine repo, so they are copied (minified) rather
than hand-maintained here.

The routines in `assets/motion/routines/` belong to this repository, because
they hold only exercises that the app can count.

Usage:
    python3 scripts/sync-motion-assets.py [path-to-motion-coach-cv] [--check]

--check compares what would be written against the committed assets and
fails on drift, so a stale vendored asset cannot ship silently.
"""

from __future__ import annotations

import glob
import json
import os
import sys

APP_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Sibling checkout by convention; pass an explicit path otherwise.
DEFAULT_ENGINE_REPO = os.path.join(os.path.dirname(APP_ROOT), "motion-coach-cv")


_OUTPUTS: dict[str, str] = {}


def _write(path: str, document: object) -> int:
    rendered = json.dumps(document, separators=(",", ":"), sort_keys=True)
    _OUTPUTS[path] = rendered
    return len(rendered.encode("utf-8"))


def sync_templates(engine_repo: str) -> None:
    source = os.path.join(engine_repo, "fixtures", "references")
    for path in sorted(glob.glob(f"{source}/*.template.v1.json")):
        size = _write(
            os.path.join(
                APP_ROOT, "assets", "motion", "templates", os.path.basename(path)
            ),
            json.load(open(path, encoding="utf-8")),
        )
        print(f"template  {os.path.basename(path):<52} {size:>7} B")


def main() -> int:
    arguments = [argument for argument in sys.argv[1:] if argument != "--check"]
    check = "--check" in sys.argv[1:]
    engine_repo = arguments[0] if arguments else DEFAULT_ENGINE_REPO
    if not os.path.isdir(engine_repo):
        print(f"engine repo not found: {engine_repo}", file=sys.stderr)
        return 1
    sync_templates(engine_repo)

    if check:
        stale = []
        for path, rendered in _OUTPUTS.items():
            try:
                with open(path, encoding="utf-8") as handle:
                    current = handle.read()
            except FileNotFoundError:
                current = None
            if current != rendered:
                stale.append(os.path.relpath(path, APP_ROOT))
        if stale:
            print("stale motion assets:", ", ".join(sorted(stale)), file=sys.stderr)
            return 1
        print(f"{len(_OUTPUTS)} motion assets are current")
        return 0

    for path, rendered in _OUTPUTS.items():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(rendered)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
