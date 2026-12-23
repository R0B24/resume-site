#!/usr/bin/env python3
"""Builds the deployable site into dist/.

Fills in the placeholders (domain, profile links, build info) and inlines
the architecture diagram so it follows the light/dark theme.

Usage: SITE_DOMAIN=... LINKEDIN_URL=... GH_PROFILE_URL=... python3 scripts/render.py
"""

import datetime as dt
import os
import re
import shutil
import sys
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "site"
OUT = ROOT / "dist"
TEXT_SUFFIXES = {".html", ".xml", ".txt", ".json", ".svg"}


def require_https(name):
    value = os.environ.get(name, "").strip()
    parsed = urlparse(value)
    if parsed.scheme != "https" or not parsed.netloc:
        sys.exit(f"{name} must be a full https:// URL, got {value!r}")
    if any(c in value for c in "\"'<> "):
        sys.exit(f"{name} contains characters that aren't allowed")
    return value


def main():
    domain = os.environ.get("SITE_DOMAIN", "").strip().lower()
    if not re.fullmatch(r"[a-z0-9-]+(\.[a-z0-9-]+)+", domain):
        sys.exit(f"SITE_DOMAIN must be a bare domain like example.com, got {domain!r}")

    now = dt.datetime.now(dt.timezone.utc)
    values = {
        "__SITE_DOMAIN__": domain,
        "__LINKEDIN_URL__": require_https("LINKEDIN_URL"),
        "__GITHUB_URL__": require_https("GH_PROFILE_URL"),
        "__BUILD_SHA__": (os.environ.get("GITHUB_SHA") or "local")[:7],
        "__BUILD_DATE__": now.date().isoformat(),
        "__SECURITY_TXT_EXPIRES__": (now + dt.timedelta(days=365)).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }

    if OUT.exists():
        shutil.rmtree(OUT)
    shutil.copytree(SRC, OUT)

    for path in OUT.rglob("*"):
        if path.is_file() and path.suffix in TEXT_SUFFIXES:
            text = path.read_text(encoding="utf-8")
            for key, val in values.items():
                text = text.replace(key, val)
            path.write_text(text, encoding="utf-8")

    # Inline the diagram without its <style> block: the page CSP forbids inline
    # styles, and site.css carries the same rules with theme colors.
    svg = (OUT / "assets" / "architecture.svg").read_text(encoding="utf-8")
    svg = re.sub(r"<style>.*?</style>", "", svg, flags=re.S)
    index = OUT / "index.html"
    html = index.read_text(encoding="utf-8")
    if "<!-- ARCH_DIAGRAM -->" not in html:
        sys.exit("index.html is missing the ARCH_DIAGRAM marker")
    index.write_text(html.replace("<!-- ARCH_DIAGRAM -->", svg), encoding="utf-8")

    leftovers = []
    for path in OUT.rglob("*"):
        if path.is_file() and path.suffix in TEXT_SUFFIXES:
            leftovers += [f"{path.relative_to(OUT)}: {m}" for m in set(re.findall(r"__[A-Z_]+__", path.read_text(encoding="utf-8")))]
    if leftovers:
        sys.exit("Unfilled placeholders:\n" + "\n".join(leftovers))

    print(f"Built {OUT} for https://{domain}/")


if __name__ == "__main__":
    main()
