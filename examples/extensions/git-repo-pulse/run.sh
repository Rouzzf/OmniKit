#!/usr/bin/env bash
set -euo pipefail

TARGET="${OMNIKIT_ARG:-${1:-$PWD}}"
TARGET="${TARGET/#\~/$HOME}"

if [[ ! -d "$TARGET" ]]; then
  echo "Directory does not exist: $TARGET"
  exit 1
fi

cd "$TARGET"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Not a Git repository: $TARGET"
  echo "Pass a Git repo path, e.g. gpulse ~/Projects/OmniKit"
  exit 0
fi

ROOT="$(git rev-parse --show-toplevel)"
BRANCH="$(git branch --show-current || echo 'detached')"
CHANGES="$(git status --short | wc -l | tr -d ' ')"

echo "Repository : $ROOT"
echo "Branch     : $BRANCH"
echo "Dirty Files: $CHANGES"
echo ""
echo "Recent Commits:"
git log -n 5 --oneline --decorate
