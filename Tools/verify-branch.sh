#!/bin/bash
# verify-branch.sh — run the AGENTS.md section 9 proof gates on the current
# branch and print paste-ready output for the branch report (reports/).
# Must be run from the repository root of your own checkout (never the
# maintainer's primary checkout). Exits nonzero if any gate fails.
set -u

BRANCH="$(git branch --show-current)"
SLUG="$(echo "$BRANCH" | tr '/ ' '--')"
FAIL=0

say() { printf '\n### %s\n' "$1"; }
fail() { printf 'GATE FAILED: %s\n' "$1"; FAIL=1; }

git fetch origin main --quiet 2>/dev/null \
    || echo "(warning: could not refresh origin/main; using cached ref)"

say "1. git log --oneline origin/main..HEAD"
git log --oneline origin/main..HEAD || fail "git log"

say "2. git status --short (must be clean apart from this report)"
git status --short || fail "git status"

say "3. git ls-remote --heads origin $BRANCH"
REMOTE_SHA="$(git ls-remote --heads origin "$BRANCH" | awk '{print $1}')"
if [ -z "$REMOTE_SHA" ]; then
    echo "(branch not yet pushed)"
elif [ "$REMOTE_SHA" != "$(git rev-parse HEAD)" ]; then
    fail "remote SHA ($REMOTE_SHA) != HEAD ($(git rev-parse HEAD))"
else
    echo "remote matches HEAD: $REMOTE_SHA"
fi

say "4. swift test --package-path BakeCore"
swift test --package-path BakeCore || fail "swift test"

say "5. xcodebuild BAKE (macOS)"
xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE \
    -destination 'platform=macOS' \
    -derivedDataPath "/tmp/bake-dd-$SLUG" build \
    || fail "xcodebuild"

say "RESULT"
if [ "$FAIL" -ne 0 ]; then
    echo "RED — one or more gates failed."
    exit 1
fi
echo "GREEN — all gates passed. Paste this output into your branch report."
