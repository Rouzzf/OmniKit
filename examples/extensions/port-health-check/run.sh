#!/usr/bin/env bash
set -euo pipefail

PORT="${OMNIKIT_ARG:-${1:-3000}}"
PORT="$(echo "$PORT" | tr -cd '0-9')"

if [[ -z "$PORT" ]]; then
  echo "Invalid port number."
  exit 1
fi

echo "Probing localhost TCP port :$PORT ..."
echo ""

if nc -z -w 1 127.0.0.1 "$PORT" >/dev/null 2>&1; then
  echo "Status: LISTENING on 127.0.0.1:$PORT"
else
  echo "Status: CLOSED on 127.0.0.1:$PORT"
fi

echo ""
echo "lsof -nP -iTCP:$PORT -sTCP:LISTEN:"
lsof -nP -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null || echo "(No listening process found)"
