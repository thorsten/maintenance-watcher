#!/bin/sh
# Points git at the versioned hooks in scripts/hooks. Run once after cloning.
set -eu
cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath scripts/hooks
echo "Git hooks installed from scripts/hooks."
