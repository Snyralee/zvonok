#!/usr/bin/env python3
"""Adds a release to altstore/source.json (AltStore Source format).

Run by CI on a `v*` tag after the .ipa is built. The newest version goes first;
an entry with the same version and build is replaced.

Usage: update_source.py --version 1.0.0 --build 1 --url URL --size BYTES [--date ISO] [--notes FILE]
"""
import argparse
import datetime
import json
import pathlib
import re

SOURCE = pathlib.Path(__file__).resolve().parent.parent / "altstore" / "source.json"
MIN_OS = "16.0"


def plain_text(markdown):
    """AltStore shows plain text: drop admonition markers, emphasis and link syntax."""
    lines = []
    for line in markdown.splitlines():
        if line.strip() == "---" or line.startswith("<!-- Not shown in AltStore"):
            break  # Install instructions and the Russian part stay on GitHub.
        line = re.sub(r"^>\s?", "", line)
        if re.fullmatch(r"\[!\w+\]", line.strip()):
            continue
        line = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r"\1 (\2)", line)
        line = line.replace("**", "").replace("`", "")
        line = re.sub(r"^- ", "• ", line)
        lines.append(line.rstrip())
    return "\n".join(lines).strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--url", required=True)
    parser.add_argument("--size", required=True, type=int)
    parser.add_argument("--date", default=datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
    parser.add_argument("--notes")
    args = parser.parse_args()

    notes = ""
    if args.notes and pathlib.Path(args.notes).is_file():
        notes = plain_text(pathlib.Path(args.notes).read_text(encoding="utf-8"))

    source = json.loads(SOURCE.read_text(encoding="utf-8"))
    app = source["apps"][0]
    entry = {
        "version": args.version,
        "buildVersion": args.build,
        "date": args.date,
        "localizedDescription": notes or f"Bell {args.version}",
        "downloadURL": args.url,
        "size": args.size,
        "minOSVersion": MIN_OS,
    }
    versions = [v for v in app.get("versions", [])
                if not (v.get("version") == args.version and v.get("buildVersion") == args.build)]
    app["versions"] = [entry] + versions

    SOURCE.write_text(json.dumps(source, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"source.json: {args.version} ({args.build}), {args.size} bytes, {args.url}")


if __name__ == "__main__":
    main()
