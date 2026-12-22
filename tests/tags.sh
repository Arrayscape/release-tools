#!/usr/bin/env bash
# A release named from outside git -- what a site serves, or one given on the
# command line -- counts only if the tag exists. git rev-parse would also take
# `git describe` output, which names a commit, not a release.
. "$(dirname "$0")/helpers.sh"

# issue-gate and issue-close need gh installed, though nothing here uses it.
command -v gh >/dev/null 2>&1 || { echo "  skipped: gh is not installed"; exit 0; }

P=$T/p
make_project "$P"
cd "$P"

REL=release-1.0.0+2001-01-01-00-00-00
git commit -q --allow-empty -m released
git tag "$REL"
git commit -q --allow-empty -m after
DESCRIBED=$(git describe --tags --match 'release-*')
case "$DESCRIBED" in
    "$REL"-1-g*) passes=$((passes+1)) ;;
    *) fail "git describe gave '$DESCRIBED', so this tests nothing" ;;
esac

# What staging serves, from a file rather than a site.
git config -f release-tools.ini staging.version-url "file://$T/staging.json"
serve() { printf '{"version":"%s"}\n' "$1" > "$T/staging.json"; }

serve "$DESCRIBED"
expect 2 "the gate refuses a described commit as a release" -- release-tools/issue-gate
said "says it is not a tag" "which is not a tag"

serve "$REL"
expect 0 "the gate takes the release itself" -- release-tools/issue-gate
said "and finds nothing to verify" "nothing to verify"

expect 2 "issue-close refuses a described commit as the release" -- \
    release-tools/issue-close --since "$REL" "$DESCRIBED"
said "says it is not a tag" "is not a tag"
expect 2 "or as the release before it" -- release-tools/issue-close --since "$DESCRIBED" "$REL"
expect 0 "issue-close takes releases" -- release-tools/issue-close --since "$REL" "$REL"
said "and finds nothing promoted" "nothing was promoted"

finish
