#!/usr/bin/env python3
import json
import os
import sys

ITEMS = [
    {
        "title": "Git: Undo last commit (keep changes staged)",
        "subtitle": "git reset --soft HEAD~1",
        "value": "git reset --soft HEAD~1",
        "sfSymbol": "arrow.uturn.backward",
        "badge": "git",
    },
    {
        "title": "Git: Clean untracked files & directories (dry-run first)",
        "subtitle": "git clean -fdn",
        "value": "git clean -fdn",
        "sfSymbol": "trash",
        "badge": "git",
    },
    {
        "title": "Docker: Remove stopped containers & dangling images",
        "subtitle": "docker system prune -f",
        "value": "docker system prune -f",
        "sfSymbol": "shippingbox",
        "badge": "docker",
    },
    {
        "title": "macOS: Find process listening on TCP port 3000",
        "subtitle": "lsof -nP -iTCP:3000 -sTCP:LISTEN",
        "value": "lsof -nP -iTCP:3000 -sTCP:LISTEN",
        "sfSymbol": "network",
        "badge": "port",
    },
    {
        "title": "macOS: Strip quarantine extended attributes",
        "subtitle": "xattr -cr /Applications/OmniKit.app",
        "value": "xattr -cr /Applications/OmniKit.app",
        "sfSymbol": "checkmark.shield",
        "badge": "macos",
    },
    {
        "title": "SwiftPM: Clear build artifacts & rebuild",
        "subtitle": "swift package clean && swift test",
        "value": "swift package clean && swift test",
        "sfSymbol": "hammer",
        "badge": "swift",
    },
]

query = (os.environ.get("OMNIKIT_ARG") or (sys.argv[1] if len(sys.argv) > 1 else "")).strip().lower()
if query:
    filtered = [
        item for item in ITEMS
        if query in item["title"].lower()
        or query in item["subtitle"].lower()
        or query in item["badge"].lower()
    ]
else:
    filtered = ITEMS

print(json.dumps(filtered, ensure_ascii=False))
