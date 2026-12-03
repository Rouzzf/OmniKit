#!/usr/bin/env python3
import os
import re
import sys
import unicodedata

raw = os.environ.get("OMNIKIT_ARG") or (sys.argv[1] if len(sys.argv) > 1 else "")
normalized = unicodedata.normalize("NFKD", raw).encode("ascii", "ignore").decode("ascii")
slug = re.sub(r"[^a-zA-Z0-9]+", "-", normalized).strip("-").lower()
print(slug or "omnikit-slug")
