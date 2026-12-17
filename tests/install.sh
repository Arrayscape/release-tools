#!/usr/bin/env bash
# install, and release-tools check: copies that say what they are, and notice edits.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
cd "$P"
RT=tools/release-tools

expect 0 "a fresh install checks clean" -- $RT check

grep -rn '@@[A-Z_]*@@' tools .githooks .github >"$T/out" 2>&1 \
    && fail "placeholders left after install: $(cat "$T/out")" || passes=$((passes+1))
grep -q -- '--add-assignee triage-person' .github/workflows/auto-assign.yml \
    && passes=$((passes+1)) || fail "assignee not filled in"
grep -q 'Deploy test' .github/workflows/record-fix.yml \
    && passes=$((passes+1)) || fail "staging.name not filled in"
[ -x tools/fixes ] && [ -x .githooks/pre-push ] && [ ! -x tools/release-tools-lib.sh ] \
    && passes=$((passes+1)) || fail "file modes"

echo "# a local edit" >> tools/issue-gate
expect 1 "an edited copy fails the check" -- $RT check
said "names the file" "changed since the install: tools/issue-gate"
git checkout -q -- tools/issue-gate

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
echo "file tools/retired-tool 0" >> tools/release-tools.manifest
touch tools/retired-tool tools/projects-own-tool
expect 0 "reinstall" -- "$ROOT/install" --unreleased .
said "removes what it no longer installs" "removed  tools/retired-tool"
[ ! -e tools/retired-tool ] && [ -e tools/projects-own-tool ] \
    && passes=$((passes+1)) || fail "removal touched the wrong files"

expect 2 "install refuses an untagged checkout without --unreleased" -- "$ROOT/install" .
said "says what to do" "Check out a release tag"

mv release-tools.ini "$T/cfg"
expect 2 "install needs the settings" -- "$ROOT/install" --unreleased .
said "says which file" "no release-tools.ini"

finish
