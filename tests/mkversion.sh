#!/usr/bin/env bash
# mkversion: release tags, the clean-tree rule, and version files.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
cd "$P"
MK=release-tools/mkversion

# json DESCRIPTION FILTER -- the build info just written satisfies FILTER
json() {
    jq -e "$2" "$T/v.json" >/dev/null && passes=$((passes+1)) || fail "$1: $(cat "$T/v.json")"
}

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

#
# HEAD is now one commit past release-0.1.1. A build of it is not that release,
# and saying so would have the gate check the wrong release's fixes.
#
expect 0 "buildinfo runs on a dirty tree" -- $MK buildinfo-make-json "$T/v.json"
json "a commit after a release is untagged, not that release" '.version == "(untagged)"'
json "buildinfo reports dirty" '.dirty == true'
json "describe says which release it follows, the commit, and dirty" \
    '.describe | test("^release-0\\.1\\.1\\+.*-1-g[0-9a-f]+-dirty$")'
git checkout -q -- release-tools.ini

SEMVER=release-0.0.0+abc expect 0 "buildinfo with SEMVER" -- $MK buildinfo-make-json "$T/v.json"
json "SEMVER is used as given" '.version == "release-0.0.0+abc"'

# version-make-* runs in every local build, so it does use the nearest release.
expect 0 "version-make-txt" -- $MK version-make-txt tool "$T/v.txt"
grep -qE '^0\.1\.1\+' "$T/v.txt" && passes=$((passes+1)) || fail "version txt: $(cat "$T/v.txt")"

#
# The untracked count covers the repository, wherever it is asked from.
#
mkdir sub
touch untracked-at-top
(cd sub && "../$MK" buildinfo-make-json "$T/v.json" 2>/dev/null)
json "an untracked file outside the current directory counts" '.untracked == 1'
rm -r sub untracked-at-top

#
# From here each case is a history of its own. history NAME starts one, with an
# origin next to it; release VERSION makes a commit and tags it by hand, with a
# stamp no real run can produce, so a tag mkversion cuts is always told apart.
#
history() {
    git init -q --bare "$T/$1.origin.git"
    git init -q -b main "$T/$1"
    cd "$T/$1"
    git remote add origin "$T/$1.origin.git"
}
commit() { git commit -q --allow-empty -m "$1"; }
release() { commit "$1"; git tag "release-$1+2001-01-01-00-00-00"; }
MK=$P/$MK

# cut_as DESCRIPTION VERSION -- HEAD carries exactly one release tag, for VERSION
cut_as() {
    case "$(git tag --points-at HEAD --list 'release-[0-9]*')" in
        *$'\n'*) fail "$1: more than one release tag on HEAD" ;;
        "release-$2+20"*) passes=$((passes+1)) ;;
        *) fail "$1: HEAD is '$(git tag --points-at HEAD)', wanted $2" ;;
    esac
}

#
# A commit between two releases is in the later one, but is not a release.
#
history between
release 1.0.0
commit between
release 1.1.0
expect 0 "buildinfo on a release" -- $MK buildinfo-make-json "$T/v.json"
json "buildinfo names the release on HEAD" '.version == "release-1.1.0+2001-01-01-00-00-00"'
json "describe on a release is the release" '.describe == .version'
git checkout -q HEAD~1
expect 1 "verify-tag fails between two releases" -- $MK verify-tag
said "says why" "isn't tagged"
expect 0 "buildinfo between two releases" -- $MK buildinfo-make-json "$T/v.json"
json "a commit between releases is untagged" '.version == "(untagged)"'
json "describe names the release before it" \
    '.describe | test("^release-1\\.0\\.0\\+2001-01-01-00-00-00-1-g[0-9a-f]+$")'
expect 1 "a commit already in a later release cannot be tagged" -- $MK repo-tag-patch
said "names the release it is in" "already in release-1.1.0+"
expect 1 "nor as a minor release" -- $MK repo-tag-minor
[ "$(git tag -l | wc -l | tr -d ' ')" = 2 ] && passes=$((passes+1)) || fail "a refused repo-tag left a tag"

#
# A hotfix from an old release, on its own branch, is a normal thing to cut. But
# a version is cut once: issue-gate cannot tell two of the same apart.
#
history hotfix
release 1.0.0
git branch hot
release 1.1.0
git checkout -q hot
commit fix
expect 1 "a version that exists is not cut again" -- $MK repo-tag-minor
said "names the release that has it" "release-1.1.0+2001-01-01-00-00-00"
expect 0 "a hotfix from an old release" -- $MK repo-tag-patch
cut_as "the hotfix" 1.0.1

#
# Merged back, the hotfix is nearer to HEAD than the release main was on. The
# next version still follows the highest.
#
git checkout -q main
commit more; commit and; commit more
git merge -q --no-ff -m "merge the hotfix" hot
case "$(git describe --abbrev=0 --tags --match 'release-*')" in
    release-1.0.1+*) passes=$((passes+1)) ;;
    *) fail "the hotfix is not the nearest release, so this tests nothing" ;;
esac
expect 0 "a release after merging a hotfix" -- $MK repo-tag-patch
cut_as "the release after the merge" 1.1.1

#
# Highest by number, not by spelling, with a pre-release below its release and
# a tag that only looks like a release ignored.
#
history order
release 1.9.0
release 1.10.0-rc1
release 1.10.0
commit notes; git tag release-notes
expect 0 "a release after 1.10.0" -- $MK repo-tag-patch
cut_as "after 1.9.0, 1.10.0-rc1 and 1.10.0" 1.10.1

#
# A release cut from another clone, whose tag this one has not fetched.
#
history stale
release 1.0.0
git push -q origin main 'refs/tags/release-*'
commit theirs
git push -q origin 'HEAD:refs/tags/release-1.0.1+2001-01-01-00-00-00'
expect 1 "a version that exists only on origin is not cut again" -- $MK repo-tag-patch
said "says to fetch" "git fetch --tags"
expect 0 "the next minor is free" -- $MK repo-tag-minor
cut_as "the next minor" 1.1.0

commit unreachable
git remote set-url origin "$T/nowhere.git"
expect 1 "repo-tag stops when origin cannot be asked" -- $MK repo-tag-patch
[ -z "$(git tag --points-at HEAD)" ] && passes=$((passes+1)) || fail "a tag was left behind with no origin"

#
# The stamp is UTC, and ends in Z to say so. TZ is set to fixed offsets far
# either side of UTC, written so they need no time zone data: a local stamp
# lands hours outside the moments around each cut, and puts the later release
# before the earlier one.
#
history utc
release 1.0.0
commit east
before=$(date -u +%Y-%m-%d-%H-%M-%SZ)
TZ=XST-14 expect 0 "a release cut fourteen hours east of UTC" -- $MK repo-tag-patch
commit west
TZ=YST11 expect 0 "the next, cut eleven hours west" -- $MK repo-tag-patch
after=$(date -u +%Y-%m-%d-%H-%M-%SZ)
east=$(git tag -l 'release-1.0.1+*'); east=${east#*+}
west=$(git tag -l 'release-1.0.2+*'); west=${west#*+}
for stamp in "$east" "$west" ; do
    case "$stamp" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9]Z) passes=$((passes+1)) ;;
        *) fail "the stamp '$stamp' is not YYYY-MM-DD-HH-MM-SSZ" ;;
    esac
done
printf '%s\n' "$before" "$east" "$west" "$after" | LC_ALL=C sort -c 2>/dev/null && passes=$((passes+1)) \
    || fail "stamps $east then $west are not UTC, cut between $before and $after"

history none
commit only
git tag release-notes
expect 0 "buildinfo with no release at all" -- $MK buildinfo-make-json "$T/v.json"
json "describe is the commit, and not a tag that is no release" '.describe == .short'

#
# Two releases on one commit: which one is it? Not guessed.
#
history twice
release 1.0.0
git tag release-1.0.1+2001-01-01-00-00-00
expect 1 "verify-tag refuses two releases on one commit" -- $MK verify-tag
said "names the first" "release-1.0.0+2001"
said "names the second" "release-1.0.1+2001"

finish
