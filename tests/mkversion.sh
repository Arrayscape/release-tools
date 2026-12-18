#!/usr/bin/env bash
# mkversion: release tags, the clean-tree rule, and version files.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
cd "$P"
MK=release-tools/mkversion

expect 1 "verify-tag fails on an untagged commit" -- $MK verify-tag

expect 0 "the first release" -- $MK repo-tag-minor
first=$(git tag -l 'release-*')
case "$first" in
    release-0.1.0+20[0-9][0-9]-*) passes=$((passes+1)) ;;
    *) fail "first release is '$first'" ;;
esac
git ls-remote --tags origin | grep -qF "refs/tags/$first" && passes=$((passes+1)) \
    || fail "the release tag was not pushed"

expect 0 "verify-tag passes on a release" -- $MK verify-tag
expect 1 "a commit cannot be tagged twice" -- $MK repo-tag-patch

#
# A stale local tag -- one moved on the remote since it was fetched -- must not
# fail a release. Pushing every tag did; pushing only the new one does not.
#
git commit -q --allow-empty -m one
git tag fixes/1
git push -q origin refs/tags/fixes/1
git commit -q --allow-empty -m two
git push -q origin HEAD:main
git push -q -f origin HEAD:refs/tags/fixes/1      # moved on the remote...
git tag -f fixes/1 HEAD~1 >/dev/null              # ...and stale here
expect 0 "a stale local tag does not fail the release" -- $MK repo-tag-patch
said "pushes only its own tag" "refs/tags/release-0.1.1"
[ "$(git ls-remote origin refs/tags/fixes/1 | cut -f1)" = "$(git rev-parse HEAD)" ] \
    && passes=$((passes+1)) || fail "the remote fixes/1 was overwritten"

git commit -q --allow-empty -m three
echo "# dirt" >> release-tools.ini
expect 1 "repo-tag refuses a dirty tree" -- $MK repo-tag-patch
said "says why" "uncommitted changes"
expect 1 "verify-tag refuses a dirty tree" -- $MK verify-tag

expect 0 "buildinfo runs on a dirty tree" -- $MK buildinfo-make-json "$T/v.json"
jq -e '.version == "release-0.1.1" or (.version | startswith("release-0.1.1+"))' "$T/v.json" >/dev/null \
    && passes=$((passes+1)) || fail "buildinfo json version: $(cat "$T/v.json")"
jq -e '.dirty == true' "$T/v.json" >/dev/null && passes=$((passes+1)) || fail "buildinfo did not report dirty"
git checkout -q -- release-tools.ini

expect 0 "version-make-txt" -- $MK version-make-txt tool "$T/v.txt"
grep -qE '^0\.1\.1\+' "$T/v.txt" && passes=$((passes+1)) || fail "version txt: $(cat "$T/v.txt")"

finish
