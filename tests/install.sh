#!/usr/bin/env bash
# install, and release-tools check: copies that say what they are, and notice edits.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
cd "$P"
RT=release-tools/release-tools

expect 0 "a fresh install checks clean" -- $RT check

grep -rn '@@[A-Z_]*@@' release-tools .github >"$T/out" 2>&1 \
    && fail "placeholders left after install: $(cat "$T/out")" || passes=$((passes+1))
grep -q -- '--add-assignee triage-person' .github/workflows/auto-assign.yml \
    && passes=$((passes+1)) || fail "assignee not filled in"
grep -q 'Deploy test' .github/workflows/record-fix.yml \
    && passes=$((passes+1)) || fail "staging.name not filled in"
[ -x release-tools/fixes ] && [ -x release-tools/hooks/pre-push ] \
    && [ ! -x release-tools/release-tools-lib.sh ] \
    && passes=$((passes+1)) || fail "file modes"

echo "# a local edit" >> release-tools/issue-gate
expect 1 "an edited copy fails the check" -- $RT check
said "names the file" "changed since the install: release-tools/issue-gate"
git checkout -q -- release-tools/issue-gate

sed -i.bak 's/^assignee = .*/assignee = somebody-else/' release-tools.ini && rm release-tools.ini.bak
expect 1 "a setting install wrote in, changed, fails the check" -- $RT check
said "says which kind" "changed since the install"
expect 0 "installing again" -- "$ROOT/install" --unreleased .
said "reports the update" "updated  .github/workflows/auto-assign.yml"
expect 0 "and then it checks clean" -- $RT check

#
# A file the last install put there and this one does not have is removed;
# a file the project put there itself is left alone.
#
echo "file release-tools/retired-tool 0" >> release-tools/release-tools.manifest
touch release-tools/retired-tool release-tools/projects-own-tool
expect 0 "reinstall" -- "$ROOT/install" --unreleased .
said "removes what it no longer installs" "removed  release-tools/retired-tool"
[ ! -e release-tools/retired-tool ] && [ -e release-tools/projects-own-tool ] \
    && passes=$((passes+1)) || fail "removal touched the wrong files"
rm release-tools/projects-own-tool

#
# The version install records comes from the release tag on the checkout it
# runs from. A copy of this checkout, so the answer does not depend on whether
# the one under test happens to be tagged: committed and untagged first, then
# tagged the way mkversion tags a release.
#
cp -R "$ROOT" "$T/rt"
git -C "$T/rt" add -A
git -C "$T/rt" commit -q --allow-empty -m "as tested"
expect 2 "install refuses an untagged checkout without --unreleased" -- "$T/rt/install" .
said "says what to do" "Check out a release tag"

git -C "$T/rt" tag 'release-0.9.0+2026-01-01-00-00-00'
expect 0 "install from a release tag needs no --unreleased" -- "$T/rt/install" .
said "names the release" "release-tools release-0.9.0+2026-01-01-00-00-00 ->"
grep -qx 'version release-0.9.0+2026-01-01-00-00-00' release-tools/release-tools.manifest \
    && passes=$((passes+1)) || fail "the manifest does not record the release"

echo dirt >> "$T/rt/README.md"
expect 2 "a release tag with uncommitted changes is not that release" -- "$T/rt/install" .
said "says why" "uncommitted changes"

mv release-tools.ini "$T/cfg"
expect 2 "install needs the settings" -- "$ROOT/install" --unreleased .
said "says which file" "no release-tools.ini"

#
# Moving the tools: change the two folders and install again. The previous
# install's copies, its manifest and the folders it emptied go, wherever they
# were; a file the project keeps in the old folder stays.
#
Q=$T/q
git init -q -b main "$Q"
write_settings "$Q"
sed -i.bak -e 's|^tools-dir = .*|tools-dir = scripts|' -e 's|^hooks-dir = .*|hooks-dir = .githooks|' \
    "$Q/release-tools.ini" && rm "$Q/release-tools.ini.bak"
"$ROOT/install" --unreleased "$Q" >/dev/null
touch "$Q/scripts/projects-own-tool"
git -C "$Q" add -A
git -C "$Q" commit -q -m "the tools, the old way"
git -C "$Q" config core.hooksPath .githooks

cd "$Q"
write_settings "$Q"
expect 0 "installing into new folders" -- "$ROOT/install" --unreleased .
said "removes the old copies" "removed  scripts/fixes"
said "and the old hooks" "removed  .githooks/pre-push"
said "and the old manifest" "removed  scripts/release-tools.manifest"
said "and says this clone's hooks are now elsewhere" "runs its hooks from .githooks, so the installed ones do not"
[ -x release-tools/fixes ] && [ -x release-tools/hooks/pre-push ] && [ ! -e scripts/fixes ] \
    && [ ! -e .githooks ] && [ -e scripts/projects-own-tool ] \
    && passes=$((passes+1)) || fail "the move left the wrong files"

#
# Every clone made before the move still points git at the old hooks folder,
# where git now finds nothing and so runs nothing, silently.
#
expect 1 "check fails on a clone whose hooks are elsewhere" -- $RT check
said "and says how to fix it" "git config core.hooksPath release-tools/hooks"
git config core.hooksPath release-tools/hooks/
expect 0 "the installed hooks folder passes" -- $RT check
git config core.hooksPath "$Q/release-tools/hooks"
expect 0 "so does its full path" -- $RT check
git config --unset core.hooksPath
expect 0 "and so does a clone with no hooks switched on, like a CI runner's" -- $RT check

#
# Two old manifests and none where the settings say: install will not guess
# which install's files to remove.
#
git add -A && git commit -q -m "the tools, the new way"
mkdir elsewhere && cp release-tools/release-tools.manifest elsewhere/
sed -i.bak 's|^tools-dir = .*|tools-dir = tools2|' release-tools.ini && rm release-tools.ini.bak
expect 2 "two old manifests" -- "$ROOT/install" --unreleased .
said "says why" "more than one release-tools.manifest"
[ ! -e tools2 ] && passes=$((passes+1)) || fail "it installed anyway"

finish
