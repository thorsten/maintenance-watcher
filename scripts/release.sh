#!/bin/sh
# The release command. Prepares a release locally; it pushes nothing.
# Usage: scripts/release.sh <version, for example 1.2.3>
#
# It checks that the working tree is clean and on main, runs every check, sets the version in
# project.yml, regenerates CHANGELOG.md, commits both and creates the tag. Pushing the commit and the tag
# is left to you; the tag starts the Release workflow.
set -eu
cd "$(dirname "$0")/.."

version="${1:?usage: scripts/release.sh <version, for example 1.2.3>}"
printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || {
    echo "release: the version must look like 1.2.3" >&2
    exit 1
}
tag="v$version"

[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || { echo "release: not on main" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "release: the working tree is not clean" >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    echo "release: tag $tag exists already" >&2
    exit 1
fi

sed -i.bak -E "s/^(    MARKETING_VERSION: )\"[^\"]*\"/\1\"$version\"/" project.yml && rm project.yml.bak
grep -q "MARKETING_VERSION: \"$version\"" project.yml || { echo "release: could not set the version" >&2; exit 1; }

scripts/check.sh

scripts/changelog.sh --next "$tag" >CHANGELOG.md
git add project.yml CHANGELOG.md
git commit -m "chore(release): $tag"
git tag -a "$tag" -m "$tag"

cat <<DONE

Prepared $tag locally. To publish:

    git push origin main
    git push origin $tag

The tag starts the Release workflow (docs/RELEASING.md).
DONE
