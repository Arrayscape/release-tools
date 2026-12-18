#!/usr/bin/env bash
# What each tool refuses before it would touch GitHub. Everything past that
# point needs a real repository and is checked by using the tools, not here.
. "$(dirname "$0")/helpers.sh"

P=$T/p
make_project "$P"
cd "$P"

for t in fixes issue-sync issue-gate issue-close target-release ci-explain release-tools ; do
    expect 0 "$t --help" -- release-tools/$t --help
    said "$t prints its manual" "$t "
done

expect 2 "fixes needs an issue" -- release-tools/fixes
expect 2 "fixes refuses a non-number" -- release-tools/fixes abc
expect 2 "fixes refuses an unknown option" -- release-tools/fixes --nope 12
expect 2 "issue-sync refuses an unknown argument" -- release-tools/issue-sync --nope
expect 2 "issue-gate takes no arguments" -- release-tools/issue-gate now
expect 2 "issue-close needs --since" -- release-tools/issue-close
said "and says why" "needs --since RELEASE"
expect 2 "release-tools needs a command" -- release-tools/release-tools
expect 2 "serving takes staging or production" -- release-tools/release-tools serving elsewhere

if command -v gh >/dev/null 2>&1 ; then
    expect 2 "fixes refuses a commit that does not exist" -- release-tools/fixes 12 0000000
    said "and says so" "is not a commit"
fi

#
# Nothing listens at the configured addresses, so the gate cannot learn what
# staging serves -- and must say so, not pass.
#
if command -v gh >/dev/null 2>&1 ; then
    expect 2 "the gate stops when staging does not answer" -- release-tools/issue-gate
    said "names the environment by its configured name" "test is not reporting a release"
fi

finish
